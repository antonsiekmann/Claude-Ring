import AppKit
import Observation
import ServiceManagement

/// Wraps the login item of the app itself.
@MainActor
@Observable
final class LaunchAtLogin {
    private(set) var status: SMAppService.Status = .notRegistered
    private(set) var lastError: String?

    /// Login items register the path the app runs from. Only offer them for an
    /// installed copy, not for a build in DerivedData that moves on every build.
    let isAvailable = AppEnvironment.isInstalled()

    var isEnabled: Bool { status == .enabled }
    var requiresApproval: Bool { status == .requiresApproval }

    @ObservationIgnored private let readStatus: () -> SMAppService.Status
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    init(
        readStatus: @escaping () -> SMAppService.Status = { SMAppService.mainApp.status },
        notificationCenter: NotificationCenter = .default
    ) {
        self.readStatus = readStatus
        refresh()
        // The approval, or switching the item off, happens in System Settings;
        // the welcome window and the settings show it once people come back.
        activationObserver = notificationCenter.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        status = readStatus()
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
