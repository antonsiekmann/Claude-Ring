import AppKit
import Observation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let sessions = ClaudeSessionStore()
    private let tokenUsage = TokenUsageStore()
    private lazy var monitor = UsageMonitor(settings: settings)
    private lazy var notifier = UsageNotifier(settings: settings)
    // Created before WhatsNewPolicy records this launch, so it still sees the version before.
    private lazy var launchAtLogin = LaunchAtLogin(previousVersion: settings.lastLaunchedVersion.flatMap { AppVersion($0) })
    private lazy var hookInstaller = HookInstaller()
    private lazy var updater = AppUpdater(settings: settings)
    private lazy var uninstaller = AppUninstaller(
        footprint: .current, hookInstaller: hookInstaller, launchAtLogin: launchAtLogin, notifier: notifier
    )
    private var statusItemController: StatusItemController?
    private var settingsWindowController: SettingsWindowController?
    private var welcomeWindowController: WelcomeWindowController?
    private var whatsNewWindowController: WhatsNewWindowController?
    private var notificationTask: Task<Void, Never>?
    private var hookStatusTask: Task<Void, Never>?
    private var updateNotificationTask: Task<Void, Never>?
    private var sessionNotificationTask: Task<Void, Never>?
    private var tokenUsageTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !AppEnvironment.isRunningTests else { return }

        NSApp.mainMenu = MainMenu.make(settingsAction: #selector(showSettings), target: self)
        hookInstaller.repairScriptIfNeeded()
        hookInstaller.consolidateBackups()
        notifier.activate()
        notifier.removeAnnouncement(ifInstalled: updater.currentVersion)
        // Leftovers of an update that a crash or power loss cut short.
        Task.detached(priority: .utility) { AppFootprint.current.removeUpdateWorkspaces() }
        statusItemController = StatusItemController(
            monitor: monitor,
            settings: settings,
            sessions: sessions,
            updater: updater,
            openSettings: { [weak self] in self?.showSettings() },
            checkForUpdates: { [weak self] in self?.checkForUpdates() },
            openWelcome: { [weak self] in self?.showWelcome() },
            installer: hookInstaller,
            tokenUsage: tokenUsage,
            launchAtLogin: launchAtLogin
        )
        monitor.start()
        observeTokenUsageSetting()
        updater.start()
        observeSnapshotsForNotifications()
        observeUpdatesForNotifications()
        observeSessionsForNotifications()
        notifier.openUpdate = { [weak self] in self?.openSettings(tab: .general) }
        notifier.showSessions = { [weak self] in self?.statusItemController?.showPopover() }

        let monitor = monitor
        sessions.onRateLimited = { monitor.refreshUnlessBackingOff() }
        observeHookStatus()
        uninstaller.stopApp = { [weak self] in self?.stopEverything() }

        let showsWelcome = WelcomePolicy.shouldShow(
            settings: settings,
            loginItemEnabled: launchAtLogin.isEnabled || launchAtLogin.requiresApproval,
            hasUsageData: monitor.snapshot != nil
        )
        let update = WhatsNewPolicy.update(settings: settings, current: updater.currentVersion)
        if showsWelcome {
            showWelcome()
        } else if let update {
            showWhatsNew(update)
        }
    }

    /// After an update: what has changed since the version before.
    private func showWhatsNew(_ update: WhatsNewPolicy.Update) {
        let releases = WhatsNewPolicy.releases(for: update, in: .bundled)
        guard !releases.isEmpty else { return }
        whatsNewWindowController = WhatsNewWindowController(version: update.to, previous: update.from, releases: releases)
        whatsNewWindowController?.show()
    }

    /// Opening the running app again from Finder or Spotlight shows a window
    /// instead of doing nothing visible.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if welcomeWindowController?.window?.isVisible == true {
            welcomeWindowController?.show()
        } else {
            showSettings()
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        uninstaller.finishTermination()
    }

    /// Before the complete removal: nothing may write files or settings anymore.
    private func stopEverything() {
        notificationTask?.cancel()
        hookStatusTask?.cancel()
        updateNotificationTask?.cancel()
        sessionNotificationTask?.cancel()
        tokenUsageTask?.cancel()
        monitor.stop()
        updater.stop()
        sessions.stop()
        tokenUsage.stop()
        statusItemController?.remove()
        statusItemController = nil
        welcomeWindowController?.close()
        whatsNewWindowController?.close()
    }

    @objc func showSettings() {
        openSettings(tab: nil)
    }

    private func openSettings(tab: SettingsWindowController.Tab?) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(
                settings: settings,
                monitor: monitor,
                launchAtLogin: launchAtLogin,
                notifier: notifier,
                sessions: sessions,
                hookInstaller: hookInstaller,
                uninstaller: uninstaller,
                updater: updater,
                openWelcome: { [weak self] in self?.showWelcome() }
            )
        }
        settingsWindowController?.show(tab: tab)
    }

    private func showWelcome() {
        if welcomeWindowController?.window?.isVisible != true {
            let monitor = monitor
            welcomeWindowController = WelcomeWindowController(
                model: WelcomeModel(
                    installer: hookInstaller,
                    launchAtLogin: launchAtLogin,
                    onSignedIn: { monitor.refreshNow() }
                ),
                settings: settings,
                isIconVisible: { [weak self] in self?.statusItemController?.isIconVisible ?? false },
                showIcon: { [weak self] in self?.statusItemController?.showPopover() }
            )
        }
        welcomeWindowController?.show()
    }

    /// The result shows in the general settings, next to the install button.
    private func checkForUpdates() {
        if updater.availableRelease == nil {
            updater.checkNow()
        }
        openSettings(tab: .general)
    }

    /// The sessions folder only exists while the hooks are set up, so watch it
    /// whenever that changes.
    private func observeHookStatus() {
        let installer = hookInstaller
        let sessions = sessions
        hookStatusTask = Task {
            for await status in Observations({ installer.status }) {
                if status == .notInstalled {
                    sessions.stop()
                } else {
                    sessions.start()
                }
            }
        }
    }

    /// Reads Claude Code's transcripts only while the popover shows the tokens.
    private func observeTokenUsageSetting() {
        let settings = settings
        let tokenUsage = tokenUsage
        tokenUsageTask = Task {
            for await isShown in Observations({ settings.showsTokenUsage }) {
                if isShown {
                    tokenUsage.start()
                } else {
                    tokenUsage.stop()
                }
            }
        }
    }

    private func observeUpdatesForNotifications() {
        let updater = updater
        let notifier = notifier
        updateNotificationTask = Task {
            await notifier.announceUpdates(of: { updater.availableRelease?.version })
        }
    }

    private func observeSessionsForNotifications() {
        let sessions = sessions
        let notifier = notifier
        sessionNotificationTask = Task {
            for await list in Observations({ sessions.sessions }) {
                notifier.sessionsChanged(list)
            }
        }
    }

    private func observeSnapshotsForNotifications() {
        let monitor = monitor
        let notifier = notifier
        notificationTask = Task {
            for await snapshot in Observations({ monitor.snapshot }) {
                if let snapshot {
                    notifier.evaluate(snapshot)
                }
            }
        }
    }
}
