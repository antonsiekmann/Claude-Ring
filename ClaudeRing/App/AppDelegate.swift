import AppKit
import Observation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let sessions = ClaudeSessionStore()
    // With the folders of further profiles from the start, so the first scan reads them too.
    private lazy var tokenUsage = TokenUsageStore(extraConfigFolders: settings.extraTranscriptFolders)
    /// Daily totals beyond the 30 days in memory, for months.
    private let costLedger = CostLedger.standard
    private let anthropicStatus = AnthropicStatusStore()
    private lazy var monitor = UsageMonitor(settings: settings)
    private lazy var notifier = UsageNotifier(settings: settings)
    // Created before WhatsNewPolicy records this launch, so it still sees the version before.
    private lazy var launchAtLogin = LaunchAtLogin(previousVersion: settings.lastLaunchedVersion.flatMap { AppVersion($0) })
    private lazy var hookInstaller = HookInstaller()
    private lazy var statusLine = StatusLineInstaller(settings: settings)
    /// Wakes the status line's file at each minute of its countdown.
    private let statusLineClock = MenuBarClock()
    private lazy var updater = AppUpdater(settings: settings)
    private lazy var uninstaller = AppUninstaller(
        footprint: .current, hookInstaller: hookInstaller, launchAtLogin: launchAtLogin, notifier: notifier
    )
    private var statusItemController: StatusItemController?
    private var settingsWindowController: SettingsWindowController?
    private var welcomeWindowController: WelcomeWindowController?
    private var whatsNewWindowController: WhatsNewWindowController?
    private var statisticsWindowController: StatisticsWindowController?
    private var notificationTask: Task<Void, Never>?
    private var hookStatusTask: Task<Void, Never>?
    private var updateNotificationTask: Task<Void, Never>?
    private var sessionNotificationTask: Task<Void, Never>?
    private var tokenUsageTask: Task<Void, Never>?
    private var transcriptFoldersTask: Task<Void, Never>?
    private var tokenAlertTask: Task<Void, Never>?
    private var weeklyDigestTask: Task<Void, Never>?
    private var planTask: Task<Void, Never>?
    private var anthropicStatusTask: Task<Void, Never>?
    private var statusLineTask: Task<Void, Never>?

    private lazy var hotKey = GlobalHotKey()
    private var hotKeyTask: Task<Void, Never>?
    /// Keeps usernoted's reopen for a notification click from opening the settings.
    private let reopenGate = ReopenGate()

    /// Before an action from Shortcuts can ask for the app's data.
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !AppEnvironment.isRunningTests else { return }
        let windows = AppWindows()
        windows.openStatistics = { [weak self] in self?.showStatistics() }
        IntentDependencies.register(monitor: monitor, tokenUsage: tokenUsage, anthropicStatus: anthropicStatus,
                                    settings: settings, windows: windows)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !AppEnvironment.isRunningTests else { return }

        NSApp.mainMenu = MainMenu.make(settingsAction: #selector(showSettings), statisticsAction: #selector(showStatistics), target: self)
        hookInstaller.repairScriptIfNeeded()
        hookInstaller.consolidateBackups()
        statusLine.repairScriptIfNeeded()
        // Before the delegate is set: a click may have launched the app.
        notifier.onResponse = { [reopenGate] in reopenGate.noteNotificationResponse() }
        AppActivation.willShowOwnUI = { [notifier] in notifier.focus.cancelPendingHandOver() }
        // A session in the popover leads to its tab, like its notification.
        SessionRowAction.show = { [notifier] session in
            guard let location = SessionLocator().locate(session) else { return false }
            notifier.focus.showSession(location)
            return true
        }
        // A session in tmux leads to the terminal that shows it, which tmux
        // names for the row and again at the click.
        SessionRowAction.locateInTmux = { session in
            await SessionLocator().locateInTmux(session)
        }
        SessionRowAction.showInTmux = { [notifier] known in
            notifier.focus.showSession(lookingUp: {
                guard let pane = known.tmux?.pane else { return known }
                return await SessionLocator().locate(pane) ?? known
            })
            return true
        }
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
            launchAtLogin: launchAtLogin,
            anthropicStatus: anthropicStatus
        )
        monitor.start()
        observeTranscriptFolders()
        observeTokenUsageSetting()
        observeTokenUsageForNotifications()
        observeWeeklyReset()
        observePlanForWeeklyPeaks()
        observeAnthropicStatusSetting()
        observeStatusLine()
        updater.start()
        observeSnapshotsForNotifications()
        observeUpdatesForNotifications()
        observeSessionsForNotifications()
        notifier.openUpdate = { [weak self] in self?.openSettings(tab: .general) }
        notifier.showSessions = { [weak self] in self?.statusItemController?.showPopover() }
        // Budgets, digests and ended sessions speak of all projects.
        notifier.openStatistics = { [weak self] in self?.showProjectStatistics(nil) }
        notifier.openProjectStatistics = { [weak self] in self?.showProjectStatistics($0) }
        // The done notification names what the turn cost.
        notifier.turnCost = { [settings, tokenUsage] session, interval in
            guard settings.readsTokenUsage, let id = session.sessionID else { return nil }
            await tokenUsage.scan()
            // A little room for the clocks of the hook and the transcript.
            return tokenUsage.cost(ofSession: id, in: DateInterval(start: interval.start.addingTimeInterval(-2),
                                                                   end: interval.end.addingTimeInterval(10)))
        }
        statusItemController?.openStatistics = { [weak self] in self?.showStatistics() }

        let monitor = monitor
        sessions.onRateLimited = { monitor.refreshUnlessBackingOff() }
        observeHookStatus()
        uninstaller.stopApp = { [weak self] in self?.stopEverything() }
        hotKey.onPress = { [weak self] in self?.statusItemController?.togglePopover(fromKeyboard: true) }
        observeHotKeySetting()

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
    /// instead of doing nothing visible. usernoted opens it the same way for
    /// a notification click, which leads elsewhere.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reopenGate.reopen { [weak self] in
            guard let self else { return }
            if welcomeWindowController?.window?.isVisible == true {
                welcomeWindowController?.show()
            } else {
                showSettings()
            }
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
        transcriptFoldersTask?.cancel()
        tokenAlertTask?.cancel()
        weeklyDigestTask?.cancel()
        planTask?.cancel()
        anthropicStatusTask?.cancel()
        anthropicStatus.stop()
        statusLineTask?.cancel()
        statusLineClock.wake(at: nil)
        hotKeyTask?.cancel()
        hotKey.update(nil)
        monitor.stop()
        updater.stop()
        sessions.stop()
        tokenUsage.stop()
        statusItemController?.remove()
        statusItemController = nil
        welcomeWindowController?.close()
        whatsNewWindowController?.close()
        statisticsWindowController?.close()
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
                statusLine: statusLine,
                uninstaller: uninstaller,
                updater: updater,
                openWelcome: { [weak self] in self?.showWelcome() },
                tokenUsage: tokenUsage,
                hotKey: hotKey,
                // Only what the app gathered over time; settings, the hooks,
                // the sign-in and Claude Code's files stay.
                eraseCollectedData: { [monitor, costLedger] in
                    monitor.history?.removeAll()
                    monitor.weeklyPeaks?.removeAll()
                    costLedger.removeAll()
                }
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

    /// The window reads the transcripts itself when the popover doesn't show
    /// the tokens, so it works with the token card switched off too. From
    /// the menu, the popover and Shortcuts it shows the project it showed.
    @objc func showStatistics() {
        if statisticsWindowController == nil {
            statisticsWindowController = StatisticsWindowController(tokenUsage: tokenUsage, settings: settings, monitor: monitor,
                                                                    ledger: costLedger)
        }
        statisticsWindowController?.show()
    }

    /// The statistics as a notification's click asks for them: one project,
    /// as if it was chosen in the window's menu, for a click on its budget's
    /// notification; all projects for nil, whatever the window showed.
    private func showProjectStatistics(_ project: String?) {
        showStatistics()
        statisticsWindowController?.showProject(project)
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

    /// After each scan of the transcripts: the running sessions' contexts and
    /// costs and the cost of today and of the week go to the notifier, for
    /// "Kontext fast voll", expensive sessions and the budgets.
    private func observeTokenUsageForNotifications() {
        let tokenUsage = tokenUsage
        let sessions = sessions
        let notifier = notifier
        let costLedger = costLedger
        let settings = settings
        let monitor = monitor
        tokenAlertTask = Task {
            for await scan in Observations({ tokenUsage.lastScan }) {
                guard scan != nil else { continue }
                costLedger.update(from: tokenUsage.records)
                notifier.checkMonthlyDigest(
                    ledger: costLedger,
                    monthlyPrice: settings.monthlyPlanPrice ?? SubscriptionValue.suggestedMonthlyPrice(forPlan: monitor.planName)
                )
                let running = sessions.sessions
                let usage = SessionUsage.bySession(tokenUsage.records, sessionIDs: Set(running.compactMap(\.sessionID)))
                notifier.contextChanged(sessions: running, usage: usage)
                notifier.sessionCostChanged(sessions: running, usage: usage)
                notifier.dailyCostChanged(tokenUsage.totals(since: Calendar.current.startOfDay(for: .now)).cost)
                // Each project's cost since the first of the month against its budget.
                notifier.checkProjectBudgets(records: tokenUsage.records)
                // The first scan from the evening's hour on, also after the Mac woke later.
                notifier.checkDailyDigest(records: tokenUsage.records, samples: monitor.history?.samples ?? [])
                // A week that ended during a pause or the quiet hours.
                notifier.checkWeeklyDigest(samples: monitor.history?.samples ?? [], records: tokenUsage.records)
                // The token card's "Woche" row, and after a reset the week that began then.
                let now = Date.now
                if let week = WeeklyBudgetAlert.checkedWeek(
                    weeklyReset: monitor.snapshot?.weekly?.resetsAt,
                    lastReset: UserDefaults.standard.object(forKey: WeeklyDigest.lastResetKey) as? Date,
                    now: now
                ) {
                    notifier.weeklyCostChanged(tokenUsage.totals(since: week.start).cost, in: week, now: now)
                }
            }
        }
    }

    /// A new weekly reset time means a week ended: its highest usage is kept
    /// for the statistics, and its summary goes to the notifier, which sends
    /// it if the person wants it.
    /// Notes each plan the app shows, so the weekly peaks know which limit
    /// a week was measured against when the plan changes during it.
    private func observePlanForWeeklyPeaks() {
        let monitor = monitor
        planTask = Task {
            for await plan in Observations({ monitor.planName }) {
                monitor.weeklyPeaks?.notePlan(plan)
            }
        }
    }

    private func observeWeeklyReset() {
        let monitor = monitor
        let notifier = notifier
        let tokenUsage = tokenUsage
        let settings = settings
        weeklyDigestTask = Task {
            for await reset in Observations({ monitor.snapshot?.weekly?.resetsAt }) {
                // From the history, which also holds a week that ended while
                // the app wasn't running; at launch, before a new reading
                // thins out its older days.
                monitor.weeklyPeaks?.recordEndedWeeks(in: monitor.history?.samples ?? [], planName: monitor.planName)
                guard WeeklyDigest.endedWeek(newReset: reset, defaults: .standard) != nil else { continue }
                // Right after launch the first reading of the transcripts may
                // still run; this waits for it or reads what is new.
                if settings.notifiesWeeklyDigest {
                    await tokenUsage.scan()
                }
                // Held by a pause or the quiet hours, a later scan sends it.
                notifier.checkWeeklyDigest(samples: monitor.history?.samples ?? [], records: tokenUsage.records)
            }
        }
    }

    /// Reads Claude Code's transcripts only while the popover shows the tokens
    /// or the menu bar today's cost.
    private func observeTokenUsageSetting() {
        let settings = settings
        let tokenUsage = tokenUsage
        tokenUsageTask = Task {
            for await isShown in Observations({ settings.readsTokenUsage }) {
                if isShown {
                    tokenUsage.start()
                } else {
                    tokenUsage.stop()
                }
            }
        }
    }

    /// Reads the transcripts of the folders added under Einstellungen ▸
    /// Claude Code too, from scratch whenever the list changes.
    private func observeTranscriptFolders() {
        let settings = settings
        let tokenUsage = tokenUsage
        transcriptFoldersTask = Task {
            for await folders in Observations({ settings.extraTranscriptFolders }) {
                tokenUsage.setExtraConfigFolders(folders)
            }
        }
    }

    /// Asks Anthropic's status page only while the check is switched on; a
    /// new incident goes to the notifier, which knows whether to tell.
    private func observeAnthropicStatusSetting() {
        let settings = settings
        let anthropicStatus = anthropicStatus
        let notifier = notifier
        anthropicStatus.onNewIncident = { notifier.announceIncident($0, in: $1) }
        anthropicStatus.onResolvedIncident = { notifier.announceResolved($0) }
        anthropicStatusTask = Task {
            for await isOn in Observations({ settings.checksAnthropicStatus }) {
                if isOn {
                    anthropicStatus.start()
                } else {
                    anthropicStatus.stop()
                }
            }
        }
    }

    /// Keeps the file of Claude Code's status line current while the switch
    /// is on: whenever the usage data, today's cost or a setting it shows
    /// changes, at each minute of the session's countdown, and otherwise
    /// now and then, so the script still finds it fresh. Writes nothing
    /// while the switch is off.
    private func observeStatusLine() {
        let settings = settings
        let monitor = monitor
        let tokenUsage = tokenUsage
        let statusLine = statusLine
        let clock = statusLineClock
        statusLineTask = Task {
            let lines = Observations { () -> StatusLineText? in
                guard settings.showsLimitsInStatusLine else { return nil }
                let now = clock.now
                // Only while the app reads the logs anyway, for whatever else.
                let cost = settings.readsTokenUsage ? MenuBarDisplay.costToday(in: tokenUsage, now: now) : nil
                return StatusLineText.make(
                    snapshot: monitor.snapshot, showsUsed: settings.menuBarValue == .used,
                    hasError: monitor.needsAttention, costToday: cost, now: now
                )
            }
            for await line in lines {
                guard let line else {
                    clock.wake(at: nil)
                    continue
                }
                statusLine.publish(line.text)
                clock.wake(at: line.nextRefresh(after: .now))
            }
        }
    }

    /// Registers the global shortcut while it is switched on, and again
    /// whenever another combination is chosen.
    private func observeHotKeySetting() {
        let settings = settings
        let hotKey = hotKey
        hotKeyTask = Task {
            for await combination in Observations({ settings.opensWithHotKey ? settings.hotKey : nil }) {
                hotKey.update(combination)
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
