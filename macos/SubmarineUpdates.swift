import AppKit
import Combine

#if SUBMARINE_SPARKLE
import Sparkle
#endif

/// Owned by the AppKit delegate, which is only created on the GUI entry path.
///
/// Updates arrive the way they do in T3 Code: Sparkle checks and downloads in the background, verifies the EdDSA
/// signature, and then the app offers "Restart to update" in the sea instead of an alert. Submarine lives in the menu
/// bar and is rarely quit, so waiting for a quit alone would leave people on an old version for weeks.
@MainActor final class SubmarineUpdates: NSObject, ObservableObject {
    static let releasePage = URL(string: "https://github.com/YasirKhan36/Submarine/releases/latest")!
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development build"

    @Published private(set) var isConfigured = false
    @Published private(set) var canCheck = false
    @Published private(set) var checksAutomatically = false
    /// Version of a downloaded, verified update waiting for a restart.
    @Published private(set) var readyVersion: String?
    private var installNow: (() -> Void)?

    #if SUBMARINE_SPARKLE
    private var controller: SPUStandardUpdaterController?
    private var observations: [NSKeyValueObservation] = []
    #endif

    func start() {
        #if SUBMARINE_SPARKLE
        guard controller == nil,
              let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String, !feed.isEmpty,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String, !key.isEmpty else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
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

    /// The same silent check Sparkle schedules on its own; the updater GUI probe uses it to avoid waiting a day.
    func checkInBackground() {
        #if SUBMARINE_SPARKLE
        controller?.updater.checkForUpdatesInBackground()
        #endif
    }

    /// Quits, installs the downloaded update, and reopens. Pending edits are flushed by the normal quit path.
    func restartToUpdate() {
        installNow?()
    }

    func setChecksAutomatically(_ enabled: Bool) {
        #if SUBMARINE_SPARKLE
        guard let updater = controller?.updater else { return }
        updater.automaticallyChecksForUpdates = enabled
        checksAutomatically = updater.automaticallyChecksForUpdates
        #endif
    }
}

#if SUBMARINE_SPARKLE
extension SubmarineUpdates: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                             immediateInstallationBlock: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        DispatchQueue.main.async { [weak self] in
            self?.readyVersion = version
            self?.installNow = immediateInstallationBlock
        }
        return true   // we offer the restart; if it's never taken, Sparkle still installs on the next quit
    }
}
#endif
