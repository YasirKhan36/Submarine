import AppKit
import Combine

#if SUBMARINE_SPARKLE
import Sparkle
#endif

/// Owned by the AppKit delegate, which is only created on the GUI entry path.
@MainActor final class SubmarineUpdates: ObservableObject {
    static let releasePage = URL(string: "https://github.com/YasirKhan36/Submarine/releases/latest")!
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development build"

    @Published private(set) var isConfigured = false
    @Published private(set) var canCheck = false
    @Published private(set) var checksAutomatically = false

    #if SUBMARINE_SPARKLE
    private var controller: SPUStandardUpdaterController?
    private var observations: [NSKeyValueObservation] = []
    #endif

    func start() {
        #if SUBMARINE_SPARKLE
        guard controller == nil,
              let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, !feed.isEmpty,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !key.isEmpty else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        let updater = controller.updater
        isConfigured = true
        canCheck = updater.canCheckForUpdates
        checksAutomatically = updater.automaticallyChecksForUpdates
        observations = [
            updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, change in
                DispatchQueue.main.async { if let value = change.newValue { self?.canCheck = value } }
            },
            updater.observe(\.automaticallyChecksForUpdates, options: [.new]) { [weak self] _, change in
                DispatchQueue.main.async { if let value = change.newValue { self?.checksAutomatically = value } }
            },
        ]
        #endif
    }

    func addMenuItem(to menu: NSMenu) {
        #if SUBMARINE_SPARKLE
        if let controller {
            menu.addItem(withTitle: "Check for Updates…",
                         action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "").target = controller
        }
        #endif
    }

    func check() {
        #if SUBMARINE_SPARKLE
        controller?.checkForUpdates(nil)
        #endif
    }

    func setChecksAutomatically(_ enabled: Bool) {
        #if SUBMARINE_SPARKLE
        guard let updater = controller?.updater else { return }
        updater.automaticallyChecksForUpdates = enabled
        checksAutomatically = updater.automaticallyChecksForUpdates
        #endif
    }
}
