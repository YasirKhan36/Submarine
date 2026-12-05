import AppKit
import Foundation

/// Runs the real app delegate and standard Sparkle UI in a disposable test bundle.
/// The process only presses its own buttons and never uses Accessibility.
@MainActor private final class UpdateProbe {
    let root: URL
    let mode: String
    let build: String
    let defaults = UserDefaults.standard
    private var delegate: SubmarineApp?
    private var updates: SubmarineUpdates?
    private var model: SeaModel?
    private var clickedInstall = false
    private var clickedRelaunch = false
    private var seen = Set<String>()
    private var timer: Timer?

    init() throws {
        root = Bundle.main.bundleURL.deletingLastPathComponent()
        mode = try String(contentsOf: root.appendingPathComponent("scenario"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as! String
    }

    func run() {
        setenv("SUBMARINE_HOME", root.appendingPathComponent("sea").path, 1)
        defaults.register(defaults: ["welcomeDone": true, "tipsOff": true, "AppleLanguages": ["en"],
                                     "SULastCheckTime": Date()])
        let app = NSApplication.shared
        let delegate = SubmarineApp()
        self.delegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.begin() }
        withExtendedLifetime(self) { app.run() }
    }

    private func record(_ event: String) {
        let url = root.appendingPathComponent("events")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let file = try! FileHandle(forWritingTo: url)
        try! file.seekToEnd()
        try! file.write(contentsOf: Data((event + "\n").utf8))
        try! file.close()
    }

    func begin() {
        let delegate = self.delegate!
        model = Mirror(reflecting: delegate).descendant("model") as? SeaModel
        updates = Mirror(reflecting: delegate).descendant("updates") as? SubmarineUpdates
        record("launched build \(build), pid \(ProcessInfo.processInfo.processIdentifier)")
        guard let updates, updates.isConfigured, let model else {
            finish("ERROR: App delegate did not configure its updater")
            return
        }
        if mode == "background" {
            if build == "7" {
                let saved = (try? model.store.load())?.contains { $0.title == "Edit pending before Sparkle relaunched" } == true
                finish(saved && updates.readyVersion == nil ? "restarted into the update, pending edit survived" :
                    "ERROR: Background relaunch state edit=\(saved), ready=\(updates.readyVersion ?? "nil")")
            } else {
                waitForBackgroundDownload(updates, model: model)
            }
            return
        }
        if mode == "install" && build == "7" {
            let saved = (try? model.store.load())?.contains { $0.title == "Edit pending before Sparkle relaunched" } == true
            let preference = defaults.string(forKey: "calendarID") == "isolated-calendar-fixture"
            finish(saved && preference && !updates.checksAutomatically ? "relaunch, pending edit and preferences survived" :
                "ERROR: Relaunch state edit=\(saved), preference=\(preference), automatic=\(updates.checksAutomatically)")
            return
        }
        guard updates.checksAutomatically else {
            finish("ERROR: Configured fixture did not default to automatic checks")
            return
        }
        updates.setChecksAutomatically(false)
        defaults.set("isolated-calendar-fixture", forKey: "calendarID")
        guard !updates.checksAutomatically else {
            finish("ERROR: Settings toggle did not reach Sparkle")
            return
        }
        // Changing the automatic preference reschedules Sparkle's background
        // cycle. Wait for that housekeeping before initiating a manual check.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.checkWhenReady() }
    }

    /// Nothing may appear on screen: the update downloads quietly and the app offers a restart.
    private func waitForBackgroundDownload(_ updates: SubmarineUpdates, model: SeaModel) {
        guard updates.checksAutomatically else { finish("ERROR: Configured fixture did not default to automatic checks"); return }
        var started = false
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !started {
                    guard updates.canCheck else { return }
                    started = true
                    self.record("starting background check")
                    updates.checkInBackground()
                    return
                }
                if let window = NSApp.windows.first(where: { $0.isVisible && !$0.className.contains("StatusBar") }) {
                    self.finish("ERROR: A background update put up a window: \(window.title)")
                    return
                }
                guard let ready = updates.readyVersion else { return }
                guard let thing = model.things.first else { self.finish("ERROR: Fixture sea has no editable task"); return }
                self.timer?.invalidate()
                model.updateDebounced(thing.id) { $0.title = "Edit pending before Sparkle relaunched" }
                let pending = (try? model.store.load())?.first?.title != "Edit pending before Sparkle relaunched"
                self.record("restart offered for \(ready), edit pending on disk: \(pending)")
                updates.restartToUpdate()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func checkWhenReady() {
        guard let updates, updates.canCheck else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.checkWhenReady() }
            return
        }
        record("starting manual check")
        if mode == "up-to-date" {
            updates.check() // the same entry point as the Settings button
        } else {
            guard let menu = NSApp.mainMenu?.items.first?.submenu,
                  let item = menu.items.first(where: { $0.title == "Check for Updates…" }),
                  NSApp.sendAction(item.action!, to: item.target, from: item) else {
                finish("ERROR: Submarine menu did not reach Sparkle")
                return
            }
        }
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.advance() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .modalPanel)
    }

    private func contents(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(contents)
    }

    private func advance() {
        for window in NSApp.windows where window.isVisible {
            guard let view = window.contentView else { continue }
            let controls = contents(view)
            let buttons = controls.compactMap { $0 as? NSButton }.filter { $0.isEnabled && !$0.isHiddenOrHasHiddenAncestor }
            let fields = controls.compactMap { ($0 as? NSTextField)?.stringValue }.filter { !$0.isEmpty }
            let status = ([window.title] + fields + buttons.map(\.title)).joined(separator: " | ")
            if seen.insert(status).inserted { record(status) }
            if let button = buttons.first(where: { $0.title == "Install Update" }), !clickedInstall {
                guard mode == "install" || mode == "tampered-zip" else {
                    finish("ERROR: Unexpected install offer")
                    return
                }
                clickedInstall = true
                record("confirmed Install Update")
                button.performClick(nil)
                return
            }
            if let button = buttons.first(where: { $0.title == "Install and Relaunch" }), !clickedRelaunch {
                guard mode == "install" else {
                    finish("ERROR: Untrusted archive got through verification")
                    return
                }
                guard let model = self.model, let thing = model.things.first else {
                    finish("ERROR: Fixture sea has no editable task")
                    return
                }
                clickedRelaunch = true
                model.updateDebounced(thing.id) { $0.title = "Edit pending before Sparkle relaunched" }
                let pending = (try? model.store.load())?.first?.title != "Edit pending before Sparkle relaunched"
                record("confirmed Install and Relaunch, edit pending on disk: \(pending)")
                button.performClick(nil)
                return
            }
            if let button = buttons.first(where: { $0.title == "OK" || $0.title == "Cancel Update" }) {
                button.performClick(nil)
                if mode == "install" { finish("ERROR: \(status)") }
                else { finish("completed \(mode): \(status)") }
                return
            }
        }
    }

    private func finish(_ result: String) {
        timer?.invalidate()
        record(result)
        try! result.write(to: root.appendingPathComponent("result"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }
}

@main struct SparkleGUIProbe {
    @MainActor static func main() throws { try UpdateProbe().run() }
}
