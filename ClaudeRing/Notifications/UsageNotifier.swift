import AppKit
import Observation
@preconcurrency import UserNotifications

/// Sends a notification when a usage window crosses the warning or critical
/// threshold, optionally when a nearly used up session has been reset, when a
/// Claude Code session waits for an answer, and once per new version of the app.
@MainActor
@Observable
final class UsageNotifier: NSObject, UNUserNotificationCenterDelegate {
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    /// Called when the user clicks the update notification.
    @ObservationIgnored var openUpdate: () -> Void = {}
    /// Called when the user clicks the notification of a waiting session that
    /// runs in no app, such as a background session.
    @ObservationIgnored var showSessions: () -> Void = {}
    /// Called for every response to a notification, before it is handled;
    /// the app delegate tells usernoted's reopen from one people asked for.
    @ObservationIgnored var onResponse: () -> Void = {}
    /// Brings the terminal forward or gives the focus back after a click.
    /// Internal for tests.
    @ObservationIgnored var focus = NotificationFocus()
    /// Finds a session's terminal for a click. Internal for tests.
    @ObservationIgnored var locator = SessionLocator()
    /// What a session's notification stores for its click; tests decide
    /// themselves. Internal for tests.
    @ObservationIgnored var sessionInfo: @MainActor (ClaudeSession) -> SessionNotificationInfo = { SessionNotificationInfo.of($0) }

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let authorizationStatus: @Sendable () async -> UNAuthorizationStatus
    @ObservationIgnored private let deliver: @MainActor (UNNotificationRequest) -> Void
    @ObservationIgnored private var isRecheckingAuthorization = false
    @ObservationIgnored private var comebackObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var center: UNUserNotificationCenter { .current() }
    @ObservationIgnored private let waitingDelay: Duration
    @ObservationIgnored private var waitingTracker = WaitingAlertTracker()
    @ObservationIgnored private var pendingWaitingAlerts: [String: Task<Void, Never>] = [:]
    /// Warns ahead of the session limit; see `ForecastAlert`. Internal for tests.
    @ObservationIgnored var forecastAlert = ForecastAlert()
    /// Warns ahead of the weekly limit; see `WeeklyForecastAlert`. Internal for tests.
    @ObservationIgnored var weeklyForecastAlert = WeeklyForecastAlert()
    private static let stateKey = "thresholdStates"
    private static let announcedVersionKey = "announcedUpdateVersion"
    nonisolated private static let updateNotificationID = "update"
    nonisolated private static let waitingPrefix = "waiting-"
    /// The key of a project budget's project, for the statistics to show it.
    nonisolated private static let projectKey = "project"

    /// - Parameters:
    ///   - waitingDelay: How long a session waits before its notification
    ///     goes out; an answer given right away at the terminal needs none.
    ///     The footer in the settings names this time.
    ///   - deliver: Hands a notification to macOS; tests collect them instead.
    init(
        settings: AppSettings,
        defaults: UserDefaults = .standard,
        waitingDelay: Duration = .seconds(10),
        authorizationStatus: @escaping @Sendable () async -> UNAuthorizationStatus = {
            await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        },
        deliver: @escaping @MainActor (UNNotificationRequest) -> Void = {
            UNUserNotificationCenter.current().add($0)
        }
    ) {
        self.settings = settings
        self.defaults = defaults
        self.waitingDelay = waitingDelay
        self.authorizationStatus = authorizationStatus
        self.deliver = deliver
        super.init()
    }

    /// "1 Stunde pausieren" under every notification of the app.
    nonisolated static let categoryID = "claude-ring"
    nonisolated static let pauseActionID = "pause-hour"

    /// Must run early, so notifications also show while the app is frontmost.
    func activate() {
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(
            identifier: Self.categoryID,
            actions: [UNNotificationAction(identifier: Self.pauseActionID, title: String(localized: "1 Stunde pausieren"), options: [])],
            intentIdentifiers: [],
            options: []
        )])
        Task { await refreshAuthorization() }
        focus.start()
        observeComebacks()
    }

    /// Permission given in System Settings counts as soon as people come
    /// back, also to the popover alone. Internal for tests.
    func observeComebacks(in notificationCenter: NotificationCenter = .default) {
        comebackObservers = AppActivation.comebackNotifications.map { name in
            notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    Task { await self.refreshAuthorization() }
                }
            }
        }
    }

    func refreshAuthorization() async {
        authorization = await authorizationStatus()
    }

    private var isAuthorized: Bool {
        authorization == .authorized || authorization == .provisional
    }

    /// The stored answer may be outdated, because permission can be given in
    /// System Settings at any time; asks again and continues if it is there now.
    private func recheckAuthorization(then action: @escaping () -> Void) {
        guard !isRecheckingAuthorization else { return }
        isRecheckingAuthorization = true
        Task {
            await refreshAuthorization()
            isRecheckingAuthorization = false
            if isAuthorized { action() }
        }
    }

    /// Asks for permission the first time; afterwards macOS remembers the answer.
    @discardableResult
    func requestAuthorization() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        await refreshAuthorization()
        return granted
    }

    func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
            NSWorkspace.shared.open(url)
        }
    }

    func removeAllNotifications() {
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
    }

    func sendTest() {
        post(id: "test", title: String(localized: "Mitteilungen sind aktiv"),
             body: String(localized: "So sieht eine Warnung von Claude Ring aus."), ignoresPause: true)
    }

    /// Call with every new snapshot.
    func evaluate(_ snapshot: UsageSnapshot) {
        guard settings.notificationsEnabled else { return }
        guard isAuthorized else {
            recheckAuthorization { [weak self] in self?.evaluate(snapshot) }
            return
        }

        var states = loadStates()
        let thresholds = settings.thresholds
        var windows: [(UsageWindowInfo, Limit)] = []
        if let session = snapshot.session { windows.append((session, .session)) }
        if settings.notifiesForWeekly {
            if let weekly = snapshot.weekly { windows.append((weekly, .weekly)) }
            // The limit of a single model is often the first one reached.
            windows += snapshot.scopedWeekly.map { ($0, .model) }
        }

        for (window, limit) in windows {
            let result = ThresholdEvaluator.evaluate(
                window: window,
                state: states[window.id],
                thresholds: thresholds,
                notifiesOnReset: limit == .session && settings.notifiesOnSessionReset,
                now: .now
            )
            states[window.id] = result.state
            for event in result.events {
                send(event, for: window, limit: limit)
            }
        }
        saveStates(states)
        if let alert = forecastAlert.alert(for: snapshot, isEnabled: settings.notifiesBeforeSessionLimit, defaults: defaults, now: .now) {
            post(id: alert.id, title: alert.title, body: alert.body)
        }
        if let alert = weeklyForecastAlert.alert(for: snapshot, isEnabled: settings.notifiesBeforeWeeklyLimit, defaults: defaults, now: .now) {
            post(id: alert.id, title: alert.title, body: alert.body)
        }
    }

    /// Which limit a window stands for; each kind has its own titles.
    private enum Limit {
        case session
        /// The weekly limit across all models.
        case weekly
        /// The weekly limit of a single model.
        case model
    }

    /// Call with every change of the Claude Code sessions. A session that
    /// still waits after `waitingDelay` gets a notification; it disappears
    /// from the Notification Center as soon as the wait is over.
    func sessionsChanged(_ sessions: [ClaudeSession]) {
        let changes = waitingTracker.update(sessions)
        for id in changes.ended {
            pendingWaitingAlerts.removeValue(forKey: id)?.cancel()
            center.removeDeliveredNotifications(withIdentifiers: [Self.waitingPrefix + id])
        }
        announceFinishedTurns(in: sessions)
        guard settings.notificationsEnabled, settings.notifiesWhenWaiting else { return }
        for session in changes.started {
            let delay = waitingDelay - .seconds(Date.now.timeIntervalSince(session.since))
            pendingWaitingAlerts[session.id] = Task { [weak self] in
                if delay > .zero { try? await Task.sleep(for: delay) }
                guard !Task.isCancelled else { return }
                self?.pendingWaitingAlerts[session.id] = nil
                self?.announceWaiting(session)
            }
        }
    }

    private func announceWaiting(_ session: ClaudeSession) {
        guard settings.notificationsEnabled, settings.notifiesWhenWaiting,
              waitingTracker.isWaiting(session)
        else { return }
        guard isAuthorized else {
            recheckAuthorization { [weak self] in self?.announceWaiting(session) }
            return
        }
        postSession(session, id: Self.waitingPrefix + session.id,
                    title: String(localized: "Claude Code wartet auf dich"),
                    body: String(localized: "„\(session.projectName)“ braucht deine Antwort oder Freigabe."),
                    threadIdentifier: "waiting",
                    isStillDue: { [weak self] in self?.waitingTracker.isWaiting(session) == true })
    }

    // MARK: Finished turns

    nonisolated private static let donePrefix = "done-"
    @ObservationIgnored private var doneTracker = DoneAlertTracker()
    @ObservationIgnored private var pendingDoneAlerts: [String: Task<Void, Never>] = [:]
    /// How long a session stays idle before its end is announced, so a turn
    /// that goes on right away, such as after a Stop hook, gets none.
    /// Internal for tests.
    @ObservationIgnored var doneDelay: Duration = .seconds(5)
    /// How the turn of a session ended, from its hook file. Internal for tests.
    @ObservationIgnored var turnEnding: @MainActor (ClaudeSession) -> TurnEnding? = {
        TurnEnding.read(sessionID: $0.id, in: HookInstaller.Paths.standard.sessions)
    }
    /// Takes notifications back from the Notification Center; tests collect
    /// the identifiers instead. Internal for tests.
    @ObservationIgnored var withdrawDelivered: @MainActor ([String]) -> Void = {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: $0)
    }

    /// Announces the turns of Claude Code sessions that are done after
    /// working at least the time from the settings, and takes announcements
    /// back once their session goes on or ends.
    private func announceFinishedTurns(in sessions: [ClaudeSession]) {
        let changes = doneTracker.update(sessions, minimumWork: settings.doneAlertMinimum.timeInterval)
        if !changes.outdated.isEmpty {
            for id in changes.outdated {
                pendingDoneAlerts.removeValue(forKey: id)?.cancel()
            }
            withdrawDelivered(changes.outdated.map { Self.donePrefix + $0 })
        }
        guard settings.notificationsEnabled, settings.notifiesWhenDone else { return }
        for finished in changes.finished {
            // Read right away: the file holds the next event soon.
            guard let ending = turnEnding(finished.session) else { continue }
            let id = finished.session.id
            let delay = doneDelay
            pendingDoneAlerts[id]?.cancel()
            pendingDoneAlerts[id] = Task { [weak self] in
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                // The transcripts hold the turn's last answers by now.
                let cost = await self.turnCost(finished.session, finished.interval)
                guard !Task.isCancelled else { return }
                self.pendingDoneAlerts[id] = nil
                self.announceDone(finished, ending: ending, cost: cost)
            }
        }
    }

    /// What a finished turn cost at API prices, from Claude Code's
    /// transcripts; nil leaves it out. Set by the app delegate. Internal for tests.
    @ObservationIgnored var turnCost: @MainActor (ClaudeSession, DateInterval) async -> Double? = { _, _ in nil }

    /// Whether the app a session runs in is the active one; tests decide
    /// themselves. Internal for tests.
    @ObservationIgnored var isInFront: @MainActor (ClaudeSession) -> Bool = { HostApp.of($0)?.isActive == true }

    private func announceDone(_ finished: DoneAlertTracker.Finished, ending: TurnEnding, cost: Double?) {
        guard settings.notificationsEnabled, settings.notifiesWhenDone else { return }
        // Whoever looks at the terminal sees that it's done.
        guard !isInFront(finished.session) else { return }
        guard isAuthorized else {
            recheckAuthorization { [weak self] in self?.announceDone(finished, ending: ending, cost: cost) }
            return
        }
        let session = finished.session
        let title = switch ending {
        case .finished: String(localized: "Claude Code ist fertig")
        case .usageLimit: String(localized: "Claude Code hat das Nutzungslimit erreicht")
        case .failed: String(localized: "Claude Code wurde unterbrochen")
        }
        var body = String(localized: "\(session.projectName) · nach \(DoneAlertTracker.durationText(finished.worked))")
        if let cost, cost >= 0.01 {
            body += " · " + String(localized: "\(cost.formatted(.currency(code: "USD"))) zu API-Preisen")
        }
        postSession(session, id: Self.donePrefix + session.id, title: title, body: body, threadIdentifier: "done",
                    isStillDue: { [weak self] in self?.doneTracker.isAnnounced(session.id) == true })
    }

    // MARK: Claude status

    nonisolated private static let incidentPrefix = "incident-"

    /// Announces an incident that appeared on the status page since the
    /// last check.
    func announceIncident(_ incident: AnthropicStatus.Incident, in status: AnthropicStatus) {
        guard settings.notificationsEnabled, settings.checksAnthropicStatus, settings.notifiesAboutIncidents else { return }
        guard isAuthorized else {
            recheckAuthorization { [weak self] in self?.announceIncident(incident, in: status) }
            return
        }
        post(id: Self.incidentPrefix + incident.id, title: status.headline, body: incident.name,
             threadIdentifier: "status")
    }

    /// Announces that an incident is over. Same identifier as its
    /// announcement, which this replaces in the Notification Center.
    func announceResolved(_ incident: AnthropicStatus.Incident) {
        guard settings.notificationsEnabled, settings.checksAnthropicStatus, settings.notifiesAboutIncidents else { return }
        guard isAuthorized else {
            recheckAuthorization { [weak self] in self?.announceResolved(incident) }
            return
        }
        let isMaintenance = incident.phase == .maintenance || incident.phase == .verifying
        post(id: Self.incidentPrefix + incident.id,
             title: isMaintenance ? String(localized: "Wartung bei Claude beendet") : String(localized: "Störung bei Claude behoben"),
             body: incident.name, threadIdentifier: "status")
    }

    /// In the browser, which keeps the focus also when usernoted brings
    /// Claude Ring forward before the browser is in front.
    private func openStatusPage() {
        focus.openPage(AnthropicStatus.pageURL)
    }

    // MARK: Context, budget and weekly digest

    nonisolated private static let contextPrefix = "context-"
    @ObservationIgnored private var contextAlert = ContextAlert()
    /// Opens the statistics window, for a click on a budget, a digest or an
    /// expensive session that ended.
    @ObservationIgnored var openStatistics: () -> Void = {}
    /// Opens the statistics with one project chosen, for a click on its
    /// budget's notification.
    @ObservationIgnored var openProjectStatistics: (String) -> Void = { _ in }
    /// The notifications that open the statistics when clicked: the budgets
    /// and the digests. Internal for tests.
    nonisolated static let statisticsNotificationIDs: Set<String> = [
        BudgetAlert.notificationID, WeeklyBudgetAlert.notificationID, WeeklyDigest.notificationID, MonthlyDigest.notificationID,
        DailyDigest.notificationID,
    ]

    /// Call after each scan of the transcripts and with every change of the
    /// sessions. A session whose context passes 90 % gets one notification.
    func contextChanged(sessions: [ClaudeSession], usage: [String: SessionUsage]) {
        var contexts: [String: SessionUsage.Context] = [:]
        for session in sessions {
            if let id = session.sessionID, let context = usage[id]?.context {
                contexts[id] = context
            }
        }
        // Updated also while switched off, so switching on doesn't bring old news.
        let due = contextAlert.due(contexts)
        guard settings.notificationsEnabled, settings.notifiesWhenContextFull, !due.isEmpty, isAuthorized else { return }
        for item in due {
            guard let session = sessions.first(where: { $0.sessionID == item.sessionID }) else { continue }
            postSession(session, id: Self.contextPrefix + session.id,
                        title: String(localized: "Kontext fast voll"),
                        body: String(localized: "„\(session.projectName)“ hat \(item.percent) % des Kontexts belegt; Claude Code komprimiert die Unterhaltung bald."),
                        threadIdentifier: "context")
        }
    }

    /// Call after each scan with today's cost at API prices.
    func dailyCostChanged(_ todayCost: Double, now: Date = .now, calendar: Calendar = .current) {
        // Asked only while it can go out: a pause or the quiet hours keep the day's notification for later.
        guard settings.notificationsEnabled, !settings.notificationsArePaused(at: now, calendar: calendar), isAuthorized,
              let alert = BudgetAlert.alert(todayCost: todayCost, budget: settings.dailyBudget, now: now, calendar: calendar, defaults: defaults)
        else { return }
        post(id: BudgetAlert.notificationID, title: alert.title, body: alert.body, now: now, calendar: calendar)
    }

    /// Call after each scan with the cost at API prices since `week` began.
    /// Only asked while it can go out, so a pause, the quiet hours or
    /// missing permission keep the week's notification for later.
    func weeklyCostChanged(_ cost: Double, in week: WeeklyBudgetAlert.Week, now: Date = .now, calendar: Calendar = .current) {
        guard settings.notificationsEnabled, !settings.notificationsArePaused(at: now, calendar: calendar), isAuthorized,
              let alert = WeeklyBudgetAlert.alert(cost: cost, budget: settings.weeklyBudget, week: week, now: now, defaults: defaults)
        else { return }
        post(id: WeeklyBudgetAlert.notificationID, title: alert.title, body: alert.body, now: now, calendar: calendar)
    }

    /// Call after each scan with the transcripts' answers. A project whose
    /// cost since the first of the month passes its budget gets one
    /// notification that month; see `ProjectBudgetAlert`. Only asked while
    /// it can go out, so a pause, the quiet hours or missing permission
    /// keep it for later.
    func checkProjectBudgets(records: [TokenUsageRecord], now: Date = .now, calendar: Calendar = .current) {
        guard settings.notificationsEnabled, !settings.notificationsArePaused(at: now, calendar: calendar), isAuthorized else { return }
        let due = ProjectBudgetAlert.due(budgets: settings.projectBudgets, records: records, now: now, calendar: calendar,
                                         defaults: defaults)
        for item in due {
            let text = ProjectBudgetAlert.text(for: item)
            post(id: ProjectBudgetAlert.notificationPrefix + item.budget.project, title: text.title, body: text.body,
                 userInfo: [Self.projectKey: item.budget.project], threadIdentifier: "project-budget", now: now, calendar: calendar)
        }
    }

    /// Call after each scan with the running sessions and their usage. A
    /// session that passes the amount from the settings gets one
    /// notification; see `SessionCostAlert`. Only asked while it can go out,
    /// so a pause, the quiet hours or missing permission keep it for later.
    func sessionCostChanged(
        sessions: [ClaudeSession], usage: [String: SessionUsage], now: Date = .now, calendar: Calendar = .current
    ) {
        guard settings.notificationsEnabled, !settings.notificationsArePaused(at: now, calendar: calendar), isAuthorized,
              let amount = settings.expensiveSessionAmount
        else { return }
        // A session without an id can't be found in the transcripts.
        var costs: [String: Double] = [:]
        for session in sessions {
            if let id = session.sessionID, let cost = usage[id]?.cost {
                costs[id] = cost
            }
        }
        for item in SessionCostAlert.due(costs: costs, amount: amount, now: now, defaults: defaults) {
            guard let session = sessions.first(where: { $0.sessionID == item.sessionID }) else { continue }
            let cost = item.cost.formatted(.currency(code: "USD"))
            postSession(session, id: SessionCostAlert.notificationPrefix + session.id,
                        title: String(localized: "Teure Sitzung"),
                        body: String(localized: "„\(session.projectName)“ hat schon \(cost) zu API-Preisen gekostet."),
                        threadIdentifier: "session-cost", now: now, calendar: calendar)
        }
    }

    /// After a weekly reset and after each scan: the week that ended, once.
    /// Only asked while it can go out, so a pause, the quiet hours or
    /// missing permission keep it for later.
    func checkWeeklyDigest(samples: [UsageSample], records: [TokenUsageRecord], now: Date = .now, calendar: Calendar = .current) {
        guard settings.notificationsEnabled, settings.notifiesWeeklyDigest,
              !settings.notificationsArePaused(at: now, calendar: calendar), isAuthorized,
              let end = WeeklyDigest.due(now: now, defaults: defaults)
        else { return }
        let text = WeeklyDigest.text(for: WeeklyDigest.summary(end: end, samples: samples, records: records))
        post(id: WeeklyDigest.notificationID, title: text.title, body: text.body, now: now, calendar: calendar)
    }

    /// After each scan: the month before, once. Only asked while it can go
    /// out, so a pause, the quiet hours or missing permission keep it for later.
    func checkMonthlyDigest(ledger: CostLedger, monthlyPrice: Double?, now: Date = .now, calendar: Calendar = .current) {
        guard settings.notificationsEnabled, settings.notifiesMonthlyDigest,
              !settings.notificationsArePaused(at: now, calendar: calendar), isAuthorized,
              let summary = MonthlyDigest.endedMonth(in: ledger, monthlyPrice: monthlyPrice, now: now, calendar: calendar,
                                                     defaults: defaults)
        else { return }
        let text = MonthlyDigest.text(for: summary, calendar: calendar)
        post(id: MonthlyDigest.notificationID, title: text.title, body: text.body, now: now, calendar: calendar)
    }

    /// After each scan: today's summary once, from the hour in the settings
    /// on. Only asked while it can go out, so a pause, the quiet hours or
    /// missing permission keep the day for later.
    func checkDailyDigest(records: [TokenUsageRecord], samples: [UsageSample], now: Date = .now, calendar: Calendar = .current) {
        guard settings.notificationsEnabled, settings.notifiesDailyDigest,
              !settings.notificationsArePaused(at: now, calendar: calendar), isAuthorized,
              let summary = DailyDigest.due(hour: settings.dailyDigestHour, records: records, samples: samples, now: now,
                                            calendar: calendar, defaults: defaults)
        else { return }
        let text = DailyDigest.text(for: summary)
        post(id: DailyDigest.notificationID, title: text.title, body: text.body, now: now, calendar: calendar)
    }

    /// Once that version or a newer one runs, its announcement goes from the
    /// Notification Center.
    func removeAnnouncement(ifInstalled currentVersion: AppVersion?) {
        guard let currentVersion,
              let announced = defaults.string(forKey: Self.announcedVersionKey).flatMap(AppVersion.init),
              announced <= currentVersion
        else { return }
        center.removeDeliveredNotifications(withIdentifiers: [Self.updateNotificationID])
    }

    /// Announces every new version `availableVersion` reports, once each,
    /// until the task is cancelled. Also looks again when notifications
    /// become possible, so a version that arrived while they were off or not
    /// allowed yet is announced then, and when a pause or the quiet hours
    /// change, so one they held comes when they are lifted.
    func announceUpdates(of availableVersion: @escaping @MainActor @Sendable () -> AppVersion?) async {
        for await (version, _, _) in Observations({ (availableVersion(), self.canAnnounceUpdates, self.settings.notificationHold()) }) {
            if let version {
                announceUpdate(version)
            }
        }
    }

    private var canAnnounceUpdates: Bool {
        settings.notificationsEnabled && settings.notifiesAboutUpdates && isAuthorized
    }

    /// Tries a held update announcement again when the pause or the quiet
    /// hours end.
    @ObservationIgnored private var heldUpdateAnnouncement: Task<Void, Never>?

    /// Remembers the announced version, so it doesn't come again.
    private func announceUpdate(_ version: AppVersion) {
        guard settings.notificationsEnabled, settings.notifiesAboutUpdates else { return }
        guard isAuthorized else {
            recheckAuthorization { [weak self] in self?.announceUpdate(version) }
            return
        }
        if let announced = defaults.string(forKey: Self.announcedVersionKey).flatMap(AppVersion.init), announced >= version {
            return
        }
        // Held: not remembered yet, or posting would drop it for good.
        if let hold = settings.notificationHold() {
            let end = switch hold {
            case .paused(let until), .quietHours(let until): until
            }
            heldUpdateAnnouncement?.cancel()
            heldUpdateAnnouncement = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
                guard !Task.isCancelled else { return }
                self?.announceUpdate(version)
            }
            return
        }
        defaults.set(version.description, forKey: Self.announcedVersionKey)
        post(id: Self.updateNotificationID,
             title: String(localized: "Claude Ring \(version.description) ist verfügbar"),
             body: String(localized: "Klicke hier, um das Update anzusehen und zu installieren."))
    }

    private func send(_ event: ThresholdEvaluator.Event, for window: UsageWindowInfo, limit: Limit) {
        let remaining = Int(window.remainingPercent.rounded())
        let resetText = window.resetsAt.map {
            String(localized: "Reset \($0.formatted(.relative(presentation: .named)))")
        } ?? ""
        // A model's limit is named like its card in the popover, as there
        // can be several.
        switch event {
        case .warning(let used):
            let title = switch limit {
            case .session: String(localized: "Claude-Sitzung zu \(used) % genutzt")
            case .weekly: String(localized: "Claude-Wochenlimit zu \(used) % genutzt")
            case .model: String(localized: "Claude-Limit „\(window.title)“ zu \(used) % genutzt")
            }
            post(id: "\(window.id)-warning", title: title,
                 body: String(localized: "Noch \(remaining) % übrig. \(resetText)"))
        case .critical(let used):
            let title = switch limit {
            case .session: String(localized: "Claude-Sitzung fast aufgebraucht")
            case .weekly: String(localized: "Claude-Wochenlimit fast aufgebraucht")
            case .model: String(localized: "Claude-Limit „\(window.title)“ fast aufgebraucht")
            }
            post(id: "\(window.id)-critical", title: title,
                 body: String(localized: "\(used) % genutzt. \(resetText)"))
        case .reset:
            post(id: "\(window.id)-reset",
                 title: String(localized: "Claude-Sitzung zurückgesetzt"),
                 body: String(localized: "Das 5-Stunden-Limit steht wieder voll zur Verfügung."))
        }
    }

    /// - Parameters:
    ///   - now: When the caller checked that it may go out, so both checks
    ///     agree about the pause and the quiet hours.
    private func post(
        id: String, title: String, body: String,
        userInfo: [String: Any] = [:], threadIdentifier: String = "", ignoresPause: Bool = false,
        now: Date = .now, calendar: Calendar = .current
    ) {
        // Paused from the status item's menu or within the quiet hours:
        // dropped, not queued for later; what comes once per period asks
        // before and stays due. The test notification was asked for and
        // comes anyway.
        guard ignoresPause || !settings.notificationsArePaused(at: now, calendar: calendar) else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = userInfo
        content.threadIdentifier = threadIdentifier
        content.categoryIdentifier = Self.categoryID
        content.sound = .default
        deliver(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// A session's notification, with what a click needs. For a session in
    /// tmux, tmux first names the terminal that shows its pane, so a click
    /// after the pane closed still finds the tab; it goes out only if still
    /// due by then. Others go out at once.
    private func postSession(
        _ session: ClaudeSession, id: String, title: String, body: String, threadIdentifier: String,
        now: Date = .now, calendar: Calendar = .current, isStillDue: @escaping @MainActor () -> Bool = { true }
    ) {
        let info = sessionInfo(session)
        guard let pane = info.tmuxPane else {
            post(id: id, title: title, body: body, userInfo: info.userInfo, threadIdentifier: threadIdentifier, now: now, calendar: calendar)
            return
        }
        let locator = locator
        Task { [weak self] in
            let terminal = await locator.locate(pane)
            guard let self, isStillDue() else { return }
            self.post(id: id, title: title, body: body, userInfo: info.showing(terminal).userInfo, threadIdentifier: threadIdentifier,
                      now: now, calendar: calendar)
        }
    }

    private func loadStates() -> [String: ThresholdEvaluator.State] {
        guard let data = defaults.data(forKey: Self.stateKey) else { return [:] }
        return (try? JSONDecoder().decode([String: ThresholdEvaluator.State].self, from: data)) ?? [:]
    }

    private func saveStates(_ states: [String: ThresholdEvaluator.State]) {
        defaults.set(try? JSONEncoder().encode(states), forKey: Self.stateKey)
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let request = response.notification.request
        let click = Click(
            action: response.actionIdentifier,
            identifier: request.identifier,
            session: SessionNotificationInfo(userInfo: request.content.userInfo),
            project: request.content.userInfo[Self.projectKey] as? String,
            deliveredAt: response.notification.date
        )
        await handle(click)
    }

    /// A response to a notification, in values that can cross to the main
    /// actor. Internal for tests.
    struct Click: Sendable {
        var action = UNNotificationDefaultActionIdentifier
        var identifier: String
        var session = SessionNotificationInfo()
        var project: String?
        var deliveredAt: Date
    }

    /// Where a click on a notification leads. Internal for tests.
    enum Route: Equatable {
        /// The settings with the new version.
        case update
        /// The session's terminal: waiting, done, context almost full.
        case session
        /// The terminal while the session runs, the statistics afterwards.
        case expensiveSession
        case statusPage
        case projectBudget
        case statistics
        /// Limits, resets, forecasts, the test: nothing to show.
        case nothing
    }

    /// Internal for tests.
    nonisolated static func route(for identifier: String) -> Route {
        if identifier == updateNotificationID { return .update }
        if identifier.hasPrefix(waitingPrefix) || identifier.hasPrefix(donePrefix) || identifier.hasPrefix(contextPrefix) {
            return .session
        }
        if identifier.hasPrefix(incidentPrefix) { return .statusPage }
        if identifier.hasPrefix(SessionCostAlert.notificationPrefix) { return .expensiveSession }
        if identifier.hasPrefix(ProjectBudgetAlert.notificationPrefix) { return .projectBudget }
        if statisticsNotificationIDs.contains(identifier) { return .statistics }
        return .nothing
    }

    /// Internal for tests.
    func handle(_ click: Click) {
        onResponse()
        // A hand-over left by an earlier click must not take the focus from
        // what this one opens.
        focus.cancelPendingHandOver()
        if click.action == Self.pauseActionID {
            pauseForAnHour()
            return
        }
        guard click.action == UNNotificationDefaultActionIdentifier else { return }
        switch Self.route(for: click.identifier) {
        case .update: showUpdate()
        case .session: showSession(click.session, deliveredAt: click.deliveredAt)
        case .expensiveSession: showExpensiveSession(click.session, deliveredAt: click.deliveredAt)
        case .statusPage: openStatusPage()
        case .projectBudget: showProjectBudget(click.project)
        case .statistics: showStatistics()
        // usernoted brought Claude Ring forward, which has no window to show.
        case .nothing: focus.returnFocus()
        }
    }

    private func showUpdate() {
        openUpdate()
    }

    /// The action under a notification: none for an hour, like the menu's
    /// pause. Internal for tests.
    func pauseForAnHour(now: Date = .now) {
        // A longer pause from the menu stays.
        settings.notificationsPausedUntil = max(settings.notificationsPausedUntil ?? now, now.addingTimeInterval(3_600))
    }

    private func showStatistics() {
        openStatistics()
    }

    /// The statistics with the project of a budget's notification chosen;
    /// all projects for a notification that names none. Internal for tests.
    func showProjectBudget(_ project: String?) {
        guard let project else {
            showStatistics()
            return
        }
        openProjectStatistics(project)
    }

    /// Brings the terminal or editor of the session to the front, in iTerm2
    /// and Terminal with its tab; the popover when nothing is known. Internal
    /// for tests.
    ///
    /// A notification can outlive its session, also across a restart of the
    /// app, and macOS reuses pids: a process that started after the
    /// notification is another program, whose app must not come forward.
    /// The terminal and tty stored with the notification still lead to the
    /// tab whose shell outlived the session.
    ///
    /// For a session in tmux, tmux is asked which terminal shows its pane;
    /// once the pane is gone, what the notification stored leads to the
    /// terminal that showed it. A stored pane whose socket or server fails
    /// the check counts as none.
    func showSession(_ info: SessionNotificationInfo, deliveredAt date: Date) {
        if let pane = locator.tmuxPane(of: info, deliveredAt: date) {
            let locator = locator
            focus.showTerminal(lookingUp: {
                if let location = await locator.locate(pane, startedBy: date) { return location }
                return locator.locate(info, deliveredAt: date)
            }, otherwise: { [weak self] in
                self?.showSessions()
            })
            return
        }
        guard let location = locator.locate(info, deliveredAt: date) else {
            showSessions()
            return
        }
        focus.showTerminal(location)
    }

    /// Brings the terminal of an expensive session forward like the context
    /// notification while the session runs; once it ended, the statistics
    /// show what it cost. Internal for tests.
    func showExpensiveSession(_ info: SessionNotificationInfo, deliveredAt date: Date) {
        guard let pid = info.pid, locator.isAlive(pid, date) else {
            showStatistics()
            return
        }
        showSession(info, deliveredAt: date)
    }
}
