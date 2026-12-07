import AppKit
import SwiftUI

@MainActor protocol CaptureKeyWindow: AnyObject {
    var captureKeyHandler: ((NSEvent) -> Bool)? { get set }
}

private final class SeaWindow: NSWindow, CaptureKeyWindow {
    var captureKeyHandler: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, captureKeyHandler?(event) == true { return }
        super.sendEvent(event)
    }
}

/// A borderless panel that can take keyboard focus (for the hatch text box) without activating the app.
final class PopupPanel: NSPanel, CaptureKeyWindow {
    var captureKeyHandler: ((NSEvent) -> Bool)?
    var onCancel: (() -> Bool)?
    var onKeyDown: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) {
        if onCancel?() == true { return }
        super.cancelOperation(sender)
    }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, captureKeyHandler?(event) == true { return }
        super.sendEvent(event)
    }
    override func keyDown(with event: NSEvent) {
        if onKeyDown?(event) == true { return }
        super.keyDown(with: event)
    }
}

@MainActor final class SubmarineApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = SeaModel(store: Store(url: Store.defaultURL()))
    private let services = Services()
    private let updates = SubmarineUpdates()
    private var item: NSStatusItem?
    private var panel: PopupPanel?
    private var window: NSWindow?
    private var outsideClick: Any?
    private var confirmingTermination = false
    private var restoringPanelAfterCancel = false
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []

    private var welcome: NSWindow?
    private var callout: NSPopover?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Opened straight from the download? Offer to move into Applications first (it reopens from there).
        if AppMover.offerIfNeeded() { NSApp.terminate(nil); return }
        updates.start()
        configureMainMenu()
        model.showWelcome = { [weak self] in self?.showWelcome() }
        model.openWindow = { [weak self] in self?.showWindow() }
        services.attach(model)
        installHideObservers()
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.statusImage()
        statusItem.button?.toolTip = "Submarine"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        item = statusItem
        // Development aid: `open Submarine.app --args -OpenWindowOnLaunch YES` (used for screenshots).
        if UserDefaults.standard.bool(forKey: "OpenWindowOnLaunch") {
            let d = UserDefaults.standard
            if let tabName = d.string(forKey: "WindowTab") {
                switch tabName {
                case "tides": model.windowTab = .tides
                case "settled": model.windowTab = .settled
                case "connections": model.windowTab = .connections
                case "settings": model.windowTab = .settings
                default: model.windowTab = .sea
                }
            }
            if let query = d.string(forKey: "SonarQuery"), !query.isEmpty { model.sonarQuery = query }
            let scrubDays = d.double(forKey: "TideScrubDays")
            if scrubDays > 0 { model.previewDaysOffset = scrubDays; model.previewScrubbing = true }
            if let selectTitle = d.string(forKey: "SelectTitle"),
               let match = model.things.first(where: { $0.title.localizedCaseInsensitiveContains(selectTitle) }) {
                model.selectedID = match.id
            }
            showWindow()
            if d.bool(forKey: "SonarPing") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.model.triggerSonarPing() }
            }
            return
        }
        // Development aid: `--args -DemoDrops YES` opens the popup and drops a task, a sinking task, and an idea.
        if UserDefaults.standard.bool(forKey: "DemoDrops") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showPanel() }
            let drops: [(Double, Thing)] = [
                (1.6, { var t = Thing(title: "Buy strings"); t.pinned = true; t.buoyancy = 0.75; return t }()),
                (4.6, { var t = Thing(title: "Renew passport"); t.buoyancy = 0.25; return t }()),
                (7.6, { var t = Thing(title: "Tide-powered synth"); t.kind = .idea; t.buoyancy = 0.88; return t }()),
            ]
            for (delay, thing) in drops {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.model.openCapture()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.model.captureOpen = false; self?.model.add(thing) }
                }
            }
        }
        // Development aid: `-HoldCapture "some text"` opens the popup with the hatch open and that text typed in.
        if let held = UserDefaults.standard.string(forKey: "HoldCapture") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                self.model.heldCaptureText = held
                self.showPanel()
                if self.panel?.isVisible == true {
                    self.model.openCapture(.popup)
                } else {
                    self.showWindow()
                    self.model.openCapture(.chart)
                }
            }
        }
        let defaults = UserDefaults.standard
        // Development aid: `-OpenPopupOnLaunch YES` opens the popup (with `-ShowTip dive` etc. to preview a tip).
        if defaults.bool(forKey: "OpenPopupOnLaunch") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.showPanel() }
        }
        if defaults.bool(forKey: "ShowWelcome") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.showWelcome() }
        } else if !defaults.bool(forKey: "welcomeDone")
            && !defaults.bool(forKey: "OpenPopupOnLaunch")
            && !defaults.bool(forKey: "DemoDrops")
            && defaults.string(forKey: "HoldCapture") == nil {
            if defaults.bool(forKey: "hasShownPopup") {
                // Here before the welcome existed: no need to introduce the basics.
                defaults.set(true, forKey: "welcomeDone")
                Tips.shared.skipBasicsForReturningPeople()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.showWelcome() }
            }
        }
    }

    // MARK: first run

    /// Whether the periscope is actually on screen (a crowded menu bar can hide it behind the notch).
    private func statusItemVisible() -> Bool {
        guard let window = item?.button?.window, window.occlusionState.contains(.visible) else { return false }
        return NSScreen.screens.contains { $0.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)) }
    }

    @objc func showWelcome() {
        hidePanel()
        callout?.performClose(nil)
        callout = nil
        if let old = welcome {
            old.delegate = nil
            welcome = nil
            old.close()
        }
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 460, height: 520),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.appearance = NSAppearance(named: .darkAqua)
        w.title = "Welcome to Submarine"
        w.standardWindowButton(.miniaturizeButton)?.isHidden = true
        w.standardWindowButton(.zoomButton)?.isHidden = true
        w.delegate = self
        w.contentView = NSHostingView(rootView: WelcomeView(
            iconVisible: { [weak self] in self?.statusItemVisible() ?? false },
            connect: { [weak self] in self?.finishWelcome(then: .connections) },
            finish: { [weak self] in self?.finishWelcome(then: .callout) }))
        w.center()
        welcome = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    private enum AfterWelcome { case callout, connections }

    private func finishWelcome(then next: AfterWelcome, closeWindow: Bool = true) {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: "welcomeDone")
        defaults.set(true, forKey: "hasShownPopup")
        if let old = welcome {
            old.delegate = nil
            welcome = nil
            if closeWindow { old.close() }
        }
        switch next {
        case .connections:
            showWindow()
            model.showConnectionsTab()
        case .callout:
            if statusItemVisible() { pointAtStatusItem() } else { showWindow() }
        }
    }

    /// A small callout under the periscope: "here I am". It goes away on its own, or when clicked.
    private func pointAtStatusItem() {
        guard let button = item?.button else { return }
        callout?.performClose(nil)
        callout = nil
        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = NSHostingController(rootView: StatusCallout { [weak self] in
            self?.callout?.performClose(nil)
            self?.showPanel()
        })
        callout = pop
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak pop] in pop?.performClose(nil) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow(); return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !confirmingTermination else { return .terminateCancel }
        let writesSaved = model.flushPendingWrites()
        let hasDraft = model.hasCaptureInput
        guard !writesSaved || hasDraft else { return .terminateNow }

        confirmingTermination = true
        let restorePanelLevel = panel?.isVisible == true ? panel?.level : nil
        if restorePanelLevel != nil { panel?.level = .normal }
        defer { confirmingTermination = false }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        if writesSaved {
            alert.messageText = "Discard the capture draft?"
            alert.informativeText = "Cancel to return to the hatch."
        } else {
            alert.messageText = "Some changes couldn’t be saved."
            alert.informativeText = model.problem ?? "Try again before quitting."
            if hasDraft { alert.informativeText += "\n\nQuitting will also discard the capture draft." }
        }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Anyway")
        if alert.runModal() == .alertSecondButtonReturn { return .terminateNow }
        if let restorePanelLevel, let panel {
            restoringPanelAfterCancel = true
            panel.level = restorePanelLevel
            panel.makeKeyAndOrderFront(nil)
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self else { return }
                if let panel, panel.isVisible {
                    panel.level = restorePanelLevel
                    panel.makeKeyAndOrderFront(nil)
                }
                self.restoringPanelAfterCancel = false
            }
        } else if model.isCapturing(in: .popup) {
            panel?.makeKeyAndOrderFront(nil)
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.flushPendingWrites()
        removeOutsideClickMonitor()
        for o in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        workspaceObservers.removeAll()
        for o in appObservers { NotificationCenter.default.removeObserver(o) }
        appObservers.removeAll()
    }

    private func installHideObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        let myPID = ProcessInfo.processInfo.processIdentifier
        workspaceObservers.append(ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                guard let self, pid != myPID else { return }
                self.hidePanel()
            }
        })
        workspaceObservers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hidePanel() }
        })
        appObservers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.hidePanel() }
        })
    }

    // MARK: popup

    private func isOnStatusButton(_ screenPoint: NSPoint) -> Bool {
        guard let button = item?.button, let buttonWindow = button.window else { return false }
        let frame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        return frame.contains(screenPoint)
    }

    private func removeOutsideClickMonitor() {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
    }

    @objc private func togglePanel() {
        if panel?.isVisible == true { hidePanel() } else { showPanel() }
    }

    private func showPanel() {
        guard let button = item?.button, let buttonWindow = button.window else { return }
        model.reload()           // pick up anything added from the command line
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        var origin = CGPoint(x: buttonFrame.midX - size.width / 2, y: buttonFrame.minY - size.height - 6)
        if let screen = buttonWindow.screen?.visibleFrame {
            origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - size.width - 8)
        }
        panel.setFrameOrigin(origin)
        panel.makeKeyAndOrderFront(nil)
        focusSeaView(in: panel)
        model.popupVisible = true
        button.highlight(true)
        callout?.performClose(nil)
        Tips.shared.popupOpened()
        Tips.shared.evaluate(model)
        removeOutsideClickMonitor()
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated {
                guard let self else { return }
                if type == .leftMouseDown && self.isOnStatusButton(NSEvent.mouseLocation) { return }
                self.hidePanel()
            }
        }
    }

    private func hidePanel() {
        guard !confirmingTermination && !restoringPanelAfterCancel else { return }
        if panel?.isVisible == true { Tips.shared.popupClosed() }
        panel?.orderOut(nil)
        model.popupVisible = false
        model.closeCapture(in: .popup)
        item?.button?.highlight(false)
        removeOutsideClickMonitor()
    }

    private func findSeaView(in view: NSView?) -> SeaView? {
        guard let view else { return nil }
        if let sea = view as? SeaView { return sea }
        for child in view.subviews {
            if let found = findSeaView(in: child) { return found }
        }
        return nil
    }

    private func focusSeaView(in panel: NSPanel) {
        guard !model.isCapturing(in: .popup) else { return }
        panel.contentView?.layoutSubtreeIfNeeded()
        if let sea = findSeaView(in: panel.contentView) {
            panel.makeFirstResponder(sea)
        } else {
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self, let panel, panel.isVisible, !self.model.isCapturing(in: .popup) else { return }
                panel.contentView?.layoutSubtreeIfNeeded()
                if let sea = self.findSeaView(in: panel.contentView) {
                    panel.makeFirstResponder(sea)
                }
            }
        }
    }

    private func makePanel() -> PopupPanel {
        let panel = PopupPanel(contentRect: CGRect(origin: .zero, size: SeaScene.popupSize),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.onCancel = { [weak self] in self?.model.escapeCapture(in: .popup) ?? false }
        panel.onKeyDown = { [weak self] event in
            guard let self, !self.model.isCapturing(in: .popup) else { return false }
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            guard mods.isEmpty, event.charactersIgnoringModifiers?.lowercased() == "n" else { return false }
            self.model.openCapture()
            return true
        }
        panel.contentView = NSHostingView(rootView: PopupRoot(model: model, updates: updates))
        appObservers.append(NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if (NSEvent.pressedMouseButtons & 1) != 0 && self.isOnStatusButton(NSEvent.mouseLocation) { return }
                self.hidePanel()
            }
        })
        return panel
    }

    // MARK: full window

    @objc func showWindow() {
        if model.isCapturing(in: .popup) {
            model.showSeaTab()
            model.openCapture(.chart)
        }
        hidePanel()
        if window == nil {
            let w = SeaWindow(contentRect: CGRect(x: 0, y: 0, width: 1060, height: 680),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Submarine"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 860, height: 560)
            w.contentView = NSHostingView(rootView: WindowRoot(model: model, services: services, updates: updates))
            if !w.setFrameUsingName("SubmarineWindow") {
                w.setContentSize(NSSize(width: 1060, height: 680))
                w.center()
            }
            w.setFrameAutosaveName("SubmarineWindow")
            w.delegate = self
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let window, !window.isVisible {
            // Rise and fade in rather than pop, most noticeably when a double-click in the popup opens it. Only the
            // origin moves, so the sea inside never re-lays itself out mid-animation.
            let target = window.frame
            window.setFrame(target.offsetBy(dx: 0, dy: -16), display: false)
            window.alphaValue = 0
            window.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.32
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                window.animator().alphaValue = 1
                window.animator().setFrame(target, display: true)
            }
        } else {
            window?.makeKeyAndOrderFront(nil)
        }
        model.windowVisible = true
        Tips.shared.done(.fullSea)
    }

    @objc private func dropSomethingIn() {
        if panel?.isVisible == true {
            model.openCapture()
            return
        }
        if window?.isVisible != true { showWindow() }
        model.showSeaTab()
        model.openCapture(.chart)
    }

    func windowWillClose(_ notification: Notification) {
        if let closing = notification.object as? NSWindow, closing == welcome {
            finishWelcome(then: .callout, closeWindow: false)
            return
        }
        guard (notification.object as? NSWindow) == window else { return }
        model.flushPendingWrites()
        model.windowVisible = false
        model.closeCapture(in: .chart)
        NSApp.setActivationPolicy(.accessory)
    }

    func windowDidMiniaturize(_ notification: Notification) {
        guard (notification.object as? NSWindow) == window else { return }
        model.windowVisible = false
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard (notification.object as? NSWindow) == window else { return }
        model.windowVisible = true
    }

    // MARK: menus (the Edit menu makes copy/paste work in text fields)

    private func configureMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Open Submarine", action: #selector(showWindow), keyEquivalent: "o").target = self
        updates.addMenuItem(to: appMenu)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Submarine", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let fileItem = NSMenuItem(); main.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Drop Something In", action: #selector(dropSomethingIn), keyEquivalent: "n").target = self
        fileItem.submenu = fileMenu
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        let windowItem = NSMenuItem(); main.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        NSApp.mainMenu = main
    }

    /// A small submarine silhouette, drawn as a template so it follows the menu bar's appearance.
    static func statusImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 2, y: 3, width: 15, height: 6.5), xRadius: 3.25, yRadius: 3.25).fill()
            NSBezierPath(roundedRect: NSRect(x: 6.5, y: 8.5, width: 5, height: 3.5), xRadius: 1.2, yRadius: 1.2).fill()
            let scope = NSBezierPath(); scope.move(to: NSPoint(x: 8.2, y: 12)); scope.line(to: NSPoint(x: 8.2, y: 14.5)); scope.line(to: NSPoint(x: 10.5, y: 14.5))
            scope.lineWidth = 1.3; NSColor.black.setStroke(); scope.stroke()
            let fin = NSBezierPath(); fin.move(to: NSPoint(x: 2.5, y: 6)); fin.line(to: NSPoint(x: 0.5, y: 9)); fin.line(to: NSPoint(x: 0.5, y: 3)); fin.close(); fin.fill()
            NSGraphicsContext.current?.compositingOperation = .clear
            for x in [7.0, 10.5, 14.0] { NSBezierPath(ovalIn: NSRect(x: x - 1.1, y: 5.2, width: 2.2, height: 2.2)).fill() }
            return true
        }
        image.isTemplate = true
        return image
    }
}

@main struct SubmarineMain {
    @MainActor static func main() {
        if let code = CommandLineTool.run(Array(CommandLine.arguments.dropFirst())) { exit(code) }
        let app = NSApplication.shared
        let delegate = SubmarineApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
