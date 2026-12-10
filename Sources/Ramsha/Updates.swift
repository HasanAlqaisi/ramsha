import AppKit
import Sparkle

/// Automatic updates through Sparkle. Ramsha checks the update feed once a day (Info.plist: SUFeedURL,
/// SUScheduledCheckInterval) and only installs updates signed with Ramsha's private key (SUPublicEDKey).
@MainActor
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    /// For testing a release locally: `defaults write app.tryramsha.ramsha Ramsha.feedURL http://localhost:8000/appcast.xml`
    nonisolated static let feedOverrideKey = "Ramsha.feedURL"

    /// Called when Sparkle is about to show a window (so Ramsha can come forward) and when it's done.
    var onShowWindow: (() -> Void)?
    var onFinish: (() -> Void)?

    @Published private(set) var canCheck = false

    private lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    private var observation: NSKeyValueObservation?

    /// Only a built Ramsha.app can update itself; `swift run` has no bundle or feed to check.
    var isAvailable: Bool { Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil }

    func start() {
        guard isAvailable else { return }
        controller.startUpdater()
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = can }
        }
        Log.updates.info("updater started, version \(Self.versionString, privacy: .public)")
    }

    func checkForUpdates() {
        guard isAvailable else { return }
        onShowWindow?()
        controller.checkForUpdates(nil)
    }

    var automaticallyChecks: Bool {
        get { isAvailable && controller.updater.automaticallyChecksForUpdates }
        set {
            objectWillChange.send()
            controller.updater.automaticallyChecksForUpdates = newValue
        }
    }

    nonisolated static var versionString: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info["CFBundleVersion"] as? String ?? "0"
        return "\(version) (\(build))"
    }

    // MARK: SPUUpdaterDelegate

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        UserDefaults.standard.string(forKey: Self.feedOverrideKey)
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        let nsError = error as NSError
        // "No update found" also arrives here; it's not a problem.
        if nsError.domain == SUSparkleErrorDomain, nsError.code == Int(SUError.noUpdateError.rawValue) { return }
        Log.updates.error("update check failed: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) \(nsError.localizedDescription, privacy: .public)")
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        Log.updates.info("update available: \(item.displayVersionString, privacy: .public) (\(item.versionString, privacy: .public))")
    }

    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        Log.updates.info("installing update \(item.displayVersionString, privacy: .public)")
    }

    // MARK: SPUStandardUserDriverDelegate

    // Ramsha lives in the menu bar, so scheduled update alerts need to bring it forward to be seen.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard handleShowingUpdate else { return }
        Task { @MainActor in self.onShowWindow?() }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        Task { @MainActor in self.onFinish?() }
    }
}
