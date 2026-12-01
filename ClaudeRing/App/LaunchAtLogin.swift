import AppKit
import Observation
import OSLog
import ServiceManagement

/// Wraps the login item of the app itself.
///
/// macOS ties the login item to the app's code signature, and every release
/// is signed anew, ad hoc and without a developer ID. After an update the
/// item therefore no longer counts for the new copy and the switch shows off.
/// The app remembers that the item was on, and for which build, and
/// registers the new copy again at its first launch after an update.
@MainActor
@Observable
final class LaunchAtLogin {
    private(set) var status: SMAppService.Status = .notRegistered
    private(set) var lastError: String?
    /// After an update from a version that didn't remember the switch (up to
    /// 1.2.5) nobody knows whether the item was on, so the popover asks once.
    private(set) var asksAfterUpdate = false

    /// Login items register the path the app runs from. Only offer them for an
    /// installed copy, not for a build in DerivedData that moves on every build.
    let isAvailable: Bool

    var isEnabled: Bool { status == .enabled }
    var requiresApproval: Bool { status == .requiresApproval }

    @ObservationIgnored private let readStatus: () -> SMAppService.Status
    @ObservationIgnored private let registerApp: () throws -> Void
    @ObservationIgnored private let unregisterApp: () throws -> Void
    /// Nil keeps nothing, as in tests.
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let build: String
    @ObservationIgnored private var comebackObservers: [NSObjectProtocol] = []
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "login-item")

    /// The version and build number: every release has its own signature.
    nonisolated static var currentBuild: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    init(
        readStatus: @escaping () -> SMAppService.Status = { SMAppService.mainApp.status },
        register: @escaping () throws -> Void = { try SMAppService.mainApp.register() },
        unregister: @escaping () throws -> Void = { try SMAppService.mainApp.unregister() },
        isAvailable: Bool = AppEnvironment.isInstalled(),
        defaults: UserDefaults? = AppEnvironment.isRunningTests ? nil : .standard,
        build: String = LaunchAtLogin.currentBuild,
        previousVersion: AppVersion? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.readStatus = readStatus
        registerApp = register
        unregisterApp = unregister
        self.isAvailable = isAvailable
        self.defaults = isAvailable ? defaults : nil
        self.build = build
        refresh()
        if let defaults, let previousVersion, previousVersion < Self.firstRememberingVersion,
           defaults.object(forKey: Key.wanted) == nil, !isEnabled, !requiresApproval {
            defaults.set(true, forKey: Key.asksAfterUpdate)
        }
        restoreAfterUpdate()
        updateQuestion()
        // The approval, or switching the item off, happens in System Settings;
        // the welcome window, the settings and the popover show it once people
        // come back, and an update after it leaves the item as they set it.
        comebackObservers = AppActivation.comebackNotifications.map { name in
            notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    func refresh() {
        status = readStatus()
        remember()
        updateQuestion()
    }

    /// "Nein danke" to the question after an update.
    func declineAfterUpdate() {
        defaults?.set(false, forKey: Key.wanted)
        defaults?.set(build, forKey: Key.build)
        defaults?.removeObject(forKey: Key.asksAfterUpdate)
        updateQuestion()
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try registerApp()
            } else {
                try unregisterApp()
            }
            lastError = nil
            defaults?.set(enabled, forKey: Key.wanted)
            defaults?.set(build, forKey: Key.build)
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    // MARK: - Across updates

    private enum Key {
        static let wanted = "launchAtLoginWanted"
        static let build = "launchAtLoginBuild"
        static let asksAfterUpdate = "launchAtLoginAsksAfterUpdate"
    }

    /// The first version that remembers the switch across updates.
    static let firstRememberingVersion = AppVersion("1.3.0")!

    private func updateQuestion() {
        let pending = defaults?.bool(forKey: Key.asksAfterUpdate) == true
        if pending && (isEnabled || requiresApproval) {
            defaults?.removeObject(forKey: Key.asksAfterUpdate)
        }
        asksAfterUpdate = pending && !isEnabled && !requiresApproval
    }

    /// Keeps track of the switch, wherever it was flipped: here, in the
    /// welcome window or in System Settings.
    private func remember() {
        guard let defaults else { return }
        switch status {
        case .enabled, .requiresApproval:
            defaults.set(true, forKey: Key.wanted)
            defaults.set(build, forKey: Key.build)
        case .notRegistered, .notFound:
            // Off for the very build that had it on: switched off on purpose.
            // For another build it is the signature, see restoreAfterUpdate().
            if defaults.string(forKey: Key.build) == build {
                defaults.set(false, forKey: Key.wanted)
            }
        @unknown default:
            break
        }
    }

    private func restoreAfterUpdate() {
        guard let defaults, status == .notRegistered || status == .notFound,
              defaults.string(forKey: Key.build) != build,
              defaults.object(forKey: Key.wanted) as? Bool == true
        else { return }
        logger.info("Registering the login item again after an update")
        setEnabled(true)
    }
}
