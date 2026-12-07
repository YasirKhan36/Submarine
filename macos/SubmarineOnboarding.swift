import AppKit
import Darwin
import SwiftUI

// First run: a short welcome, a pointer to the menu bar, and a handful of one-time tips that appear only at the
// moment they're useful. Everything here can be skipped, nothing comes back once dismissed, and nothing in it
// ever changes the sea. Settings has "Show tips again" and "Show the welcome again".

// MARK: - Tips

enum Tip: String, CaseIterable, Identifiable {
    case dropIn, throwBottle, dive, stillDeep, fullSea
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .dropIn: "plus.bubble"
        case .dive: "arrow.down.to.line"
        case .throwBottle: "bird"
        case .stillDeep: "sparkles"
        case .fullSea: "arrow.up.left.and.arrow.down.right"
        }
    }

    var text: String {
        switch self {
        case .dropIn: "Click the submarine, or press N, to drop in a new task."
        case .dive: "Scroll down to dive. The surface pushes back a little first."
        case .throwBottle: "Done with a task? Drag it up into the sky and hold until a bird takes it. Try it with this bottle."
        case .stillDeep: "Creatures with no date sink to the Still Deep and float there until you fetch them."
        case .fullSea: "Press ⌘O, or the corner button, to open the whole sea."
        }
    }
}

/// Which tip (if any) to show right now. One at a time, at most three times each, so nothing nags. A bottle stays
/// on the water until its action happens, it's thrown to the birds, or (once its tip has been read) the person moves
/// on: opens the hatch, dives, opens the full window, or closes the popup.
@MainActor final class Tips: ObservableObject {
    static let shared = Tips()
    @Published private(set) var current: Tip? {
        didSet {
            if current != oldValue {
                if oldValue != nil { open = false }
                openedCurrent = open
            }
        }
    }
    /// The bottle was clicked: show the tip above it. `anchor` is the bottle's spot in the popup (y down).
    @Published var open = UserDefaults.standard.bool(forKey: "TipOpen") {
        didSet { if open { openedCurrent = true } }
    }
    private var openedCurrent = UserDefaults.standard.bool(forKey: "TipOpen")
    @Published var anchor = CGPoint(x: SeaScene.popupSize.width / 2, y: 210)
    @Published var enabled: Bool { didSet { defaults.set(!enabled, forKey: "tipsOff"); if !enabled { current = nil } } }
    private let defaults = UserDefaults.standard
    private var observers: [NSObjectProtocol] = []

    static let didDive = Notification.Name("SubmarineDidDive")
    static let didSettle = Notification.Name("SubmarineDidSettle")

    private init() {
        enabled = !defaults.bool(forKey: "tipsOff")
        // The old "settle" tip taught the same gesture as the bottle-throwing one. Carried over once, then forgotten,
        // so "Show tips again" isn't undone on the next launch.
        if defaults.bool(forKey: "tip.settle") { defaults.set(true, forKey: "tip.\(Tip.throwBottle.rawValue)") }
        defaults.removeObject(forKey: "tip.settle"); defaults.removeObject(forKey: "tipShown.settle")
        if defaults.bool(forKey: "ResetTips") { reset() }
        for (name, tip) in [(Self.didDive, Tip.dive), (Self.didSettle, Tip.throwBottle)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    if name == Self.didDive { Tips.shared.movedOn() }
                    Tips.shared.done(tip)
                }
            })
        }
    }

    func isDone(_ tip: Tip) -> Bool { defaults.bool(forKey: "tip.\(tip.rawValue)") }

    func done(_ tip: Tip) {
        defaults.set(true, forKey: "tip.\(tip.rawValue)")
        if current == tip { withAnimation(.spring(response: 0.3)) { current = nil } }
    }

    /// The person closed the card. The bottle stays on the water until they move on.
    func close() { withAnimation(.spring(response: 0.3)) { open = false } }

    /// The person did something else after reading the current tip, so it has done its job.
    func movedOn() { if openedCurrent, let current { done(current) } }

    /// The bottle was carried off by a bird: that's the throwing lesson learned, and this bottle's tip is done.
    func thrownToBirds(_ tip: Tip?) {
        defaults.set(true, forKey: "tip.\(Tip.throwBottle.rawValue)")
        if let tip { done(tip) }   // only the tip that was in the bottle, even if another has come up since
    }

    func reset() {
        for tip in Tip.allCases { defaults.removeObject(forKey: "tip.\(tip.rawValue)"); defaults.removeObject(forKey: "tipShown.\(tip.rawValue)") }
        defaults.removeObject(forKey: "popupOpens")
        enabled = true
    }

    /// People who had Submarine before tips existed already know the basics.
    func skipBasicsForReturningPeople() {
        for tip in [Tip.dropIn, .throwBottle, .dive] { defaults.set(true, forKey: "tip.\(tip.rawValue)") }
    }

    func popupOpened() { defaults.set(defaults.integer(forKey: "popupOpens") + 1, forKey: "popupOpens") }

    func popupClosed() {
        // Closing the popup is moving on: a tip that was read is done.
        movedOn()
        current = nil
    }

    /// Pick the next useful tip for what's on screen now.
    func evaluate(_ model: SeaModel) {
        if let forced = UserDefaults.standard.string(forKey: "ShowTip").flatMap(Tip.init(rawValue:)) { current = forced; return }
        guard enabled, current == nil, model.popupVisible, !model.captureOpen else { return }
        let candidates: [(Tip, Bool)] = [
            (.dropIn, true),
            (.throwBottle, isDone(.dropIn)),
            (.dive, isDone(.throwBottle)),
            (.stillDeep, model.things.contains { $0.kind == .idea && Sea.isTimeless($0) }),
            (.fullSea, defaults.integer(forKey: "popupOpens") >= 3),
        ]
        guard let next = candidates.first(where: { !isDone($0.0) && $0.1 })?.0 else { return }
        let shownKey = "tipShown.\(next.rawValue)"
        let shown = defaults.integer(forKey: shownKey) + 1
        defaults.set(shown, forKey: shownKey)
        if shown >= 3 { defaults.set(true, forKey: "tip.\(next.rawValue)") }   // third time is the last time
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { current = next }
    }
}

/// A tip arrives as a message in a bottle floating on the water (it lives in the sea scene). Clicking the bottle
/// unrolls the tip in a small card just above it, in the sky; closing the card rolls it back up, and the bottle stays until the person moves on or throws it to the birds.
struct TipCard: View {
    @ObservedObject var tips: Tips
    private let width: CGFloat = 236

    var body: some View {
        GeometryReader { box in
            if let tip = tips.current, tips.open {
                let x = min(max(tips.anchor.x, width / 2 + 12), box.size.width - width / 2 - 12)
                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: tip.symbol).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Ink.brass)
                            .frame(width: 16).padding(.top, 1)
                        Text(tip.text).font(Ink.rounded(11.5, .medium)).foregroundStyle(Ink.ivory)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button { tips.close() } label: {
                            Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Ink.dim)
                                .frame(width: 18, height: 18).contentShape(Circle())
                        }
                        .buttonStyle(.plain).help("Roll it up").accessibilityLabel("Close tip")
                    }
                    .padding(.leading, 13).padding(.trailing, 8).padding(.vertical, 10)
                    .frame(width: width)
                    .background(Ink.glass, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Ink.brass.opacity(0.32), lineWidth: 0.9))
                    // A little tail pointing down at the bottle.
                    Triangle().fill(Ink.glass).frame(width: 14, height: 7)
                        .offset(x: min(max(tips.anchor.x - x, -width / 2 + 18), width / 2 - 18))
                }
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                .fixedSize(horizontal: false, vertical: true)
                .position(x: x, y: tips.anchor.y - 30)
                .offset(y: -20)
                .transition(.scale(scale: 0.5, anchor: .bottom).combined(with: .opacity))
            }
        }
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath() }
    }
}

// MARK: - Welcome

/// Three short pages: what it is, where it lives, and preferences. Skippable from the first page.
struct WelcomeView: View {
    var iconVisible: () -> Bool
    var connect: () -> Void
    var finish: () -> Void
    @State private var page = UserDefaults.standard.integer(forKey: "WelcomePage")
    @State private var openAtLogin = LaunchAtLogin.isEnabled
    @ObservedObject private var tips = Tips.shared
    @ObservedObject private var soundEffects = SoundEffects.shared
    private let pages = 3

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: hello
                case 1: menuBar
                default: choices
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 34).padding(.top, 28)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .id(page)

            HStack(spacing: 12) {
                if page == 0 {
                    Button("Skip") { finish() }.buttonStyle(.plain).foregroundStyle(Ink.dim).font(Ink.rounded(12.5, .medium))
                } else {
                    Button("Back") { go(page - 1) }.buttonStyle(.plain).foregroundStyle(Ink.dim).font(Ink.rounded(12.5, .medium))
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<pages, id: \.self) { i in
                        Capsule().fill(i == page ? Ink.brass : Ink.hairline).frame(width: i == page ? 16 : 6, height: 6)
                    }
                }
                .accessibilityHidden(true)
                Spacer()
                Button(page == pages - 1 ? "Start" : "Continue") { page == pages - 1 ? finish() : go(page + 1) }
                    .buttonStyle(BevelButtonStyle(tint: Ink.brass, height: 34))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.bottom, 22).padding(.top, 10)
        }
        .frame(width: 460, height: 520)
        .background(Ink.hullFill)
        .preferredColorScheme(.dark)
        .onExitCommand { finish() }
    }

    private func go(_ next: Int) { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { page = max(0, min(pages - 1, next)) } }

    private func heading(_ title: String, _ body: String) -> some View {
        VStack(spacing: 10) {
            Text(title).font(Ink.rounded(22, .bold)).foregroundStyle(Ink.ivory).multilineTextAlignment(.center)
            Text(body).font(Ink.rounded(13.5, .regular)).foregroundStyle(Ink.ivory.opacity(0.78))
                .multilineTextAlignment(.center).lineSpacing(2.5).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hello: some View {
        VStack(spacing: 26) {
            Porthole().frame(width: 176, height: 176)
            heading("Welcome aboard",
                    "Submarine keeps your to-dos and ideas in a small sea. What's on the surface is for now. Deeper is later, and things float back up when it's their time.")
        }
    }

    private var menuBar: some View {
        VStack(spacing: 26) {
            MenuBarSketch().frame(height: 132)
            if iconVisible() {
                heading("It lives in your menu bar",
                        "Click the periscope at the top of your screen whenever you want your sea. It's always there, and it stays out of the way.")
            } else {
                VStack(spacing: 14) {
                    heading("It lives in your menu bar",
                            "Your menu bar is a bit full, so macOS has tucked the periscope out of sight.")
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Hold ⌘ and drag other menu bar icons aside to make room.", systemImage: "hand.draw")
                        Label("Or open Submarine from Spotlight or your Applications folder any time.", systemImage: "magnifyingglass")
                    }
                    .font(Ink.rounded(12.5, .medium)).foregroundStyle(Ink.ivory.opacity(0.85))
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline))
                }
            }
        }
    }

    private var choices: some View {
        VStack(spacing: 22) {
            heading("Set up Submarine", "You can change these later in Settings.")
            VStack(spacing: 0) {
                choiceRow("Open Submarine when I sign in", detail: "So the periscope is always there.", isOn: $openAtLogin)
                    .disabled(!LaunchAtLogin.isSupported)
                    .onChange(of: openAtLogin) { try? LaunchAtLogin.setEnabled(openAtLogin) }
                Divider().overlay(Ink.hairline).padding(.horizontal, 14)
                choiceRow("Show me short tips as I go", detail: "A few one-time hints, then they're gone.", isOn: $tips.enabled)
                Divider().overlay(Ink.hairline).padding(.horizontal, 14)
                choiceRow("Sound effects", detail: "A livelier sea.", isOn: $soundEffects.enabled)
            }
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline))

            Button { connect() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "antenna.radiowaves.left.and.right").foregroundStyle(Ink.teal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Use it with Claude Desktop, Codex or Claude Code").font(Ink.rounded(12.5, .semibold)).foregroundStyle(Ink.ivory)
                        Text("Optional. Lets them add things when you ask.").font(Ink.rounded(11, .regular)).foregroundStyle(Ink.dim)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.dim)
                }
                .padding(14).contentShape(RoundedRectangle(cornerRadius: 12))
                .background(Ink.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline))
            }
            .buttonStyle(.plain)
        }
    }

    private func choiceRow(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Ink.rounded(12.5, .semibold)).foregroundStyle(Ink.ivory)
                Text(detail).font(Ink.rounded(11, .regular)).foregroundStyle(Ink.dim)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).tint(Ink.brass)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// The welcome's illustration: a round porthole onto sky, surface and water, a buoy at the surface and a creature below.
private struct Porthole: View {
    @State private var bob = false
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(stops: [
                .init(color: Color(red: 0.62, green: 0.76, blue: 0.86), location: 0),
                .init(color: Color(red: 0.86, green: 0.82, blue: 0.74), location: 0.44),
                .init(color: Color(red: 0.16, green: 0.44, blue: 0.60), location: 0.47),
                .init(color: Color(red: 0.05, green: 0.14, blue: 0.27), location: 1),
            ], startPoint: .top, endPoint: .bottom))
            KindMark(kind: .task, color: Ink.ivory).scaleEffect(2.6).offset(x: -26, y: bob ? -8 : -5)
            KindMark(kind: .idea, color: Ink.bloom).scaleEffect(2.2).shadow(color: Ink.bloom.opacity(0.8), radius: 8)
                .offset(x: 30, y: bob ? 44 : 50)
        }
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(LinearGradient(colors: [Ink.brass, Ink.brass.opacity(0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 7))
        .overlay(Circle().strokeBorder(Ink.ivory.opacity(0.25), lineWidth: 1).padding(7))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
        .onAppear { withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { bob = true } }
        .accessibilityHidden(true)
    }
}

/// A sketch of the top of the screen with the periscope highlighted.
private struct MenuBarSketch: View {
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.10, green: 0.18, blue: 0.26))
            HStack(spacing: 14) {
                Image(systemName: "apple.logo").font(.system(size: 13))
                Capsule().fill(Ink.ivory.opacity(0.25)).frame(width: 60, height: 6)
                Spacer()
                Image(systemName: "wifi").font(.system(size: 12)).opacity(0.6)
                ZStack {
                    Circle().fill(Ink.brass.opacity(0.22)).frame(width: 30, height: 30)
                    Circle().strokeBorder(Ink.brass, lineWidth: 1.5).frame(width: 30, height: 30)
                    Image(nsImage: SubmarineApp.statusImage()).renderingMode(.template).foregroundStyle(Ink.ivory)
                }
                Image(systemName: "battery.75percent").font(.system(size: 13)).opacity(0.6)
                Text("9:41").font(Ink.rounded(12, .semibold)).opacity(0.7)
            }
            .foregroundStyle(Ink.ivory)
            .padding(.horizontal, 16).frame(height: 34)
            .background(Color.black.opacity(0.28))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))
            // ...and the little sea that drops down when you click it.
            RoundedRectangle(cornerRadius: 9)
                .fill(LinearGradient(stops: [
                    .init(color: Color(red: 0.62, green: 0.76, blue: 0.86), location: 0),
                    .init(color: Color(red: 0.84, green: 0.80, blue: 0.72), location: 0.40),
                    .init(color: Color(red: 0.16, green: 0.44, blue: 0.60), location: 0.43),
                    .init(color: Color(red: 0.05, green: 0.14, blue: 0.27), location: 1),
                ], startPoint: .top, endPoint: .bottom))
                .overlay(KindMark(kind: .task, color: Ink.ivory).scaleEffect(1.3).offset(x: -14, y: -10))
                .overlay(KindMark(kind: .idea, color: Ink.bloom).scaleEffect(1.1).shadow(color: Ink.bloom, radius: 4).offset(x: 14, y: 16))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Ink.ivory.opacity(0.25), lineWidth: 1))
                .frame(width: 74, height: 78)
                .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                .offset(x: 88, y: 42)
        }
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.hairline))
        .accessibilityHidden(true)
    }
}

/// What the menu bar callout says.
struct StatusCallout: View {
    var open: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Ink.brass)
            VStack(alignment: .leading, spacing: 2) {
                Text("Submarine lives up here").font(Ink.rounded(12.5, .semibold))
                Text("Click the periscope any time.").font(Ink.rounded(11, .regular)).foregroundStyle(.secondary)
            }
            Button("Open") { open() }.buttonStyle(BevelButtonStyle(tint: Ink.brass, height: 26))
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }
}

// MARK: - Moving into Applications

/// The standard Mac courtesy: if Submarine was opened straight from the download (the disk image, Downloads, or a
/// quarantined copy macOS moved aside), offer to put itself in Applications, then reopen from there.
@MainActor enum AppMover {
    private static var bundleURL: URL { Bundle.main.bundleURL }

    /// Where the app really lives (macOS runs quarantined apps from a randomised read-only copy).
    static var originalURL: URL {
        typealias IsTranslocated = @convention(c) (CFURL, UnsafeMutablePointer<DarwinBoolean>, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> DarwinBoolean
        typealias OriginalPath = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY) else { return bundleURL }
        defer { dlclose(handle) }
        guard let isSym = dlsym(handle, "SecTranslocateIsTranslocatedURL"),
              let origSym = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else { return bundleURL }
        var translocated = DarwinBoolean(false)
        guard unsafeBitCast(isSym, to: IsTranslocated.self)(bundleURL as CFURL, &translocated, nil).boolValue, translocated.boolValue,
              let original = unsafeBitCast(origSym, to: OriginalPath.self)(bundleURL as CFURL, nil)?.takeRetainedValue() else { return bundleURL }
        return original as URL
    }

    /// If `url` lives inside a mounted disk image (not an external drive or secondary volume), return its mount point.
    private static func mountedDiskImageVolume(for url: URL) -> String? {
        let path = url.standardizedFileURL.path
        guard path.hasPrefix("/Volumes/") else { return nil }
        let pipe = Pipe()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        task.arguments = ["info", "-plist"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return nil }
        var best: String?
        for image in images {
            guard let entities = image["system-entities"] as? [[String: Any]] else { continue }
            for entity in entities {
                guard let raw = entity["mount-point"] as? String, !raw.isEmpty else { continue }
                let mount = URL(fileURLWithPath: raw).standardizedFileURL.path
                if (path == mount || path.hasPrefix(mount + "/")), mount.count > (best?.count ?? 0) {
                    best = mount
                }
            }
        }
        return best
    }

    private static var downloadsPath: String {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.standardizedFileURL.path
            ?? (NSHomeDirectory() + "/Downloads")
    }

    /// Only offer when it plainly came from a download. Builds run from a project folder are left alone.
    static var shouldOffer: Bool {
        if ProcessInfo.processInfo.environment["SUBMARINE_MOVE_TEST"] != nil { return true }
        let orig = originalURL.standardizedFileURL
        let path = orig.path
        if path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/") { return false }
        return mountedDiskImageVolume(for: orig) != nil
            || path.hasPrefix(downloadsPath + "/")
            || bundleURL.path.contains("/AppTranslocation/")
    }

    private static var destinationFolder: URL {
        if let test = ProcessInfo.processInfo.environment["SUBMARINE_MOVE_TARGET"] { return URL(fileURLWithPath: test) }
        let system = URL(fileURLWithPath: "/Applications")
        return FileManager.default.isWritableFile(atPath: system.path) ? system : URL(fileURLWithPath: NSHomeDirectory() + "/Applications")
    }

    /// Returns true when the app is moving (and will quit and reopen from Applications).
    static func offerIfNeeded() -> Bool {
        let isMoveTest = ProcessInfo.processInfo.environment["SUBMARINE_MOVE_TEST"] != nil
        guard shouldOffer, (isMoveTest || !UserDefaults.standard.bool(forKey: "neverOfferMove")) else { return false }
        let answer = UserDefaults.standard.string(forKey: "MoveAnswer")       // development aid for tests: move | later | never
        let choice: NSApplication.ModalResponse
        if let answer {
            choice = answer == "move" ? .alertFirstButtonReturn : answer == "never" ? .alertThirdButtonReturn : .alertSecondButtonReturn
        } else {
            let alert = NSAlert()
            alert.messageText = "Move Submarine to your Applications folder?"
            alert.informativeText = "That way it keeps working after you close the download, and it's easy to find later."
            alert.addButton(withTitle: "Move to Applications")
            alert.addButton(withTitle: "Not Now")
            alert.addButton(withTitle: "Don't Ask Again")
            alert.icon = NSApp.applicationIconImage
            NSApp.activate(ignoringOtherApps: true)
            choice = alert.runModal()
        }
        if choice == .alertThirdButtonReturn {
            if !isMoveTest { UserDefaults.standard.set(true, forKey: "neverOfferMove") }
            return false
        }
        guard choice == .alertFirstButtonReturn else { return false }
        do { try move(); return true } catch {
            if isMoveTest {
                FileHandle.standardError.write("MOVE failed: \(error)\n".data(using: .utf8)!)
                exit(1)
            }
            let failed = NSAlert()
            failed.messageText = "Submarine couldn't move itself"
            failed.informativeText = "Drag Submarine into your Applications folder in Finder instead. (\(error.localizedDescription))"
            if answer == nil { failed.runModal() } else { FileHandle.standardError.write("MOVE failed: \(error)\n".data(using: .utf8)!) }
            return false
        }
    }

    private enum MoveError: LocalizedError {
        case stillRunning
        var errorDescription: String? {
            switch self {
            case .stillRunning:
                return "Quit the open copy of Submarine before moving this one to Applications."
            }
        }
    }

    private static func move() throws {
        let fm = FileManager.default
        let isMoveTest = ProcessInfo.processInfo.environment["SUBMARINE_MOVE_TEST"] != nil
        let source = originalURL.standardizedFileURL
        let folder = destinationFolder
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent("Submarine.app")
        // Copy beside the destination first so a copy failure never leaves the user without an app.
        let staged = folder.appendingPathComponent(".Submarine-moving-\(UUID().uuidString).app")
        defer { try? fm.removeItem(at: staged) }
        try fm.copyItem(at: bundleURL, to: staged)
        // Clear quarantine on the staged copy, as LetsMove does. The user already passed Gatekeeper to open this
        // copy; left quarantined, a bundle that Finder didn't move launches under App Translocation from a random
        // read-only path, where this check thinks it's still outside Applications and Sparkle refuses to update it.
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-dr", "com.apple.quarantine", staged.path]
        xattr.standardInput = FileHandle.nullDevice
        xattr.standardOutput = FileHandle.nullDevice
        xattr.standardError = FileHandle.nullDevice
        if (try? xattr.run()) != nil { xattr.waitUntilExit() }

        // Quit any other running GUI Submarine instance (leaving `--mcp` connections alone) and wait for it to
        // flush and exit before replacing the bundle or reopening from Applications.
        let me = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? "local.submarine"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter { app in
            guard app.processIdentifier != me && app.activationPolicy != .prohibited else { return false }
            if isMoveTest { return app.bundleURL?.standardizedFileURL == destination.standardizedFileURL }
            return true
        }
        for app in others { app.terminate() }
        if !others.isEmpty {
            let deadline = Date().addingTimeInterval(2.0)
            while Date() < deadline && others.contains(where: { !$0.isTerminated }) {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
            }
            if others.contains(where: { !$0.isTerminated }) {
                throw MoveError.stillRunning
            }
        }
        if fm.fileExists(atPath: destination.path) {
            try fm.trashItem(at: destination, resultingItemURL: nil)
        }
        try fm.moveItem(at: staged, to: destination)
        // After this process exits: open the moved copy, then tidy up the download (eject a mounted disk image,
        // or bin the original if it was a plain copy in Downloads). The shell waits so copies never overlap.
        var afterExit: [String] = []
        if !isMoveTest {
            afterExit.append("/usr/bin/open \(shellQuote(destination.path))")
            if let volume = mountedDiskImageVolume(for: source) {
                afterExit.append("hdiutil detach \(shellQuote(volume)) -quiet >/dev/null 2>&1 || true")
            } else if source.path.hasPrefix(downloadsPath + "/") {
                try? fm.trashItem(at: source, resultingItemURL: nil)     // a plain copy in Downloads: into the Bin, recoverable
            }
        }
        if !afterExit.isEmpty {
            let waitPIDs = ([me] + others.map(\.processIdentifier)).map(String.init).joined(separator: " ")
            let waitLoop = "i=0; while [ $i -lt 50 ]; do alive=0; for p in \(waitPIDs); do kill -0 $p 2>/dev/null && alive=1; done; [ $alive -eq 0 ] && break; sleep 0.1; i=$((i+1)); done"
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/sh")
            task.arguments = ["-c", ([waitLoop] + afterExit).joined(separator: "; ")]
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            try task.run()
        }
    }

    private static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
