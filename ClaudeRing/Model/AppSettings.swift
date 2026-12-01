import Foundation
import Observation

/// The usage endpoint limits requests strictly, so there is no option below
/// one minute.
enum RefreshInterval: Int, CaseIterable, Identifiable, Sendable {
    case minute1 = 60
    case minutes2 = 120
    case minutes5 = 300
    case minutes10 = 600

    var id: Int { rawValue }
    var duration: Duration { .seconds(rawValue) }

    var label: LocalizedStringResource {
        switch self {
        case .minute1: "Jede Minute"
        case .minutes2: "Alle 2 Minuten"
        case .minutes5: "Alle 5 Minuten"
        case .minutes10: "Alle 10 Minuten"
        }
    }
}

enum MenuBarStyle: String, CaseIterable, Identifiable, Sendable {
    case ring
    case bars
    case numbers

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .ring: "Ring und Zahl"
        case .bars: "Zwei Balken"
        case .numbers: "Nur Zahlen"
        }
    }
}

/// Which limit the ring (or the first number) in the menu bar shows.
enum MenuBarLimit: String, CaseIterable, Identifiable, Sendable {
    case session
    case weekly

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .session: "Aktuelle Sitzung"
        case .weekly: "Woche"
        }
    }
}

enum MenuBarValue: String, CaseIterable, Identifiable, Sendable {
    case remaining
    case used
    /// What Claude Code used today, at API list prices. The ring stays on
    /// the remaining share.
    case costToday
    /// What Claude Code used since the current 5-hour session began, at API
    /// list prices, like the token card's "Sitzung" row.
    case sessionCost
    /// The time until the session resets, like the popover's countdown.
    case sessionReset
    /// The time until the weekly limit resets; days and hours from a day on.
    case weeklyReset
    /// How long Claude Code worked today, measured like the statistics'
    /// working time. The ring stays on the remaining share.
    case workingTimeToday

    var id: String { rawValue }

    var label: LocalizedStringResource {
        switch self {
        case .remaining: "Übrig"
        case .used: "Genutzt"
        case .costToday: "Kosten heute"
        case .sessionCost: "Kosten der Sitzung"
        case .sessionReset: "Reset in"
        case .weeklyReset: "Reset der Woche in"
        case .workingTimeToday: "Arbeitszeit heute"
        }
    }

    /// A cost or a time from Claude Code's transcripts, which the app then
    /// reads also without the popover's token card.
    var readsTranscripts: Bool {
        switch self {
        case .costToday, .sessionCost, .workingTimeToday: true
        case .remaining, .used, .sessionReset, .weeklyReset: false
        }
    }
}

/// All user preferences. Every property writes through to `UserDefaults`.
@MainActor
@Observable
final class AppSettings {
    var refreshInterval: RefreshInterval {
        didSet { defaults.set(refreshInterval.rawValue, forKey: Key.refreshInterval) }
    }
    var checksForUpdates: Bool {
        didSet { defaults.set(checksForUpdates, forKey: Key.checksForUpdates) }
    }

    // MARK: Keyboard shortcut
    /// A shortcut that opens and closes the popover from any app. Off by
    /// default: while on, no other app receives the combination.
    var opensWithHotKey: Bool {
        didSet { defaults.set(opensWithHotKey, forKey: Key.opensWithHotKey) }
    }
    var hotKey: HotKeyCombination {
        didSet { defaults.set(hotKey.rawValue, forKey: Key.hotKey) }
    }

    // MARK: Menu bar
    var menuBarStyle: MenuBarStyle {
        didSet { defaults.set(menuBarStyle.rawValue, forKey: Key.menuBarStyle) }
    }
    var menuBarLimit: MenuBarLimit {
        didSet { defaults.set(menuBarLimit.rawValue, forKey: Key.menuBarLimit) }
    }
    var menuBarValue: MenuBarValue {
        didSet { defaults.set(menuBarValue.rawValue, forKey: Key.menuBarValue) }
    }
    var colorsRing: Bool {
        didSet { defaults.set(colorsRing, forKey: Key.colorsRing) }
    }
    var showsStatusDot: Bool {
        didSet { defaults.set(showsStatusDot, forKey: Key.showsStatusDot) }
    }

    // MARK: Popover
    var showsModelLimits: Bool {
        didSet { defaults.set(showsModelLimits, forKey: Key.showsModelLimits) }
    }
    var showsBreakdown: Bool {
        didSet { defaults.set(showsBreakdown, forKey: Key.showsBreakdown) }
    }
    /// A mark at the ring and the bars where an even pace would stand.
    var showsPaceMarks: Bool {
        didSet { defaults.set(showsPaceMarks, forKey: Key.showsPaceMarks) }
    }
    var showsClaudeSessions: Bool {
        didSet { defaults.set(showsClaudeSessions, forKey: Key.showsClaudeSessions) }
    }
    /// Tokens of Claude Code and what they would cost on the API. Off also
    /// stops reading the transcripts.
    var showsTokenUsage: Bool {
        didSet { defaults.set(showsTokenUsage, forKey: Key.showsTokenUsage) }
    }
    /// Whether the transcripts are read at all: for the popover's card, for
    /// a cost or the working time in the menu bar, the daily, weekly or
    /// project budgets, expensive sessions or the summaries.
    var readsTokenUsage: Bool {
        showsTokenUsage || menuBarValue.readsTranscripts
            || (notificationsEnabled && (dailyBudget != nil || weeklyBudget != nil || expensiveSessionAmount != nil
                || !projectBudgets.isEmpty || notifiesWeeklyDigest || notifiesMonthlyDigest || notifiesDailyDigest))
    }

    // MARK: Notifications
    var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Key.notificationsEnabled) }
    }
    /// Percent used at which a warning is sent.
    var warningThreshold: Int {
        didSet { defaults.set(warningThreshold, forKey: Key.warningThreshold) }
    }
    /// Percent used at which a second, critical notification is sent.
    var criticalThreshold: Int {
        didSet { defaults.set(criticalThreshold, forKey: Key.criticalThreshold) }
    }
    var notifiesForWeekly: Bool {
        didSet { defaults.set(notifiesForWeekly, forKey: Key.notifiesForWeekly) }
    }
    var notifiesOnSessionReset: Bool {
        didSet { defaults.set(notifiesOnSessionReset, forKey: Key.notifiesOnSessionReset) }
    }
    /// About half an hour before the session limit is reached at the pace so far.
    var notifiesBeforeSessionLimit: Bool {
        didSet { defaults.set(notifiesBeforeSessionLimit, forKey: Key.notifiesBeforeSessionLimit) }
    }
    /// Warns up to a day ahead when the weekly limit runs out before its reset.
    var notifiesBeforeWeeklyLimit: Bool {
        didSet { defaults.set(notifiesBeforeWeeklyLimit, forKey: Key.notifiesBeforeWeeklyLimit) }
    }
    var notifiesAboutUpdates: Bool {
        didSet { defaults.set(notifiesAboutUpdates, forKey: Key.notifiesAboutUpdates) }
    }
    /// A Claude Code session waits for an answer or an approval.
    var notifiesWhenWaiting: Bool {
        didSet { defaults.set(notifiesWhenWaiting, forKey: Key.notifiesWhenWaiting) }
    }
    /// A Claude Code session finished a turn it worked on for a while.
    var notifiesWhenDone: Bool {
        didSet { defaults.set(notifiesWhenDone, forKey: Key.notifiesWhenDone) }
    }
    /// How long a turn must have worked for its end to be announced.
    var doneAlertMinimum: DoneAlertMinimum {
        didSet { defaults.set(doneAlertMinimum.rawValue, forKey: Key.doneAlertMinimum) }
    }

    /// The thresholds for colors and notifications alike.
    var thresholds: UsageThresholds {
        UsageThresholds(warning: warningThreshold, critical: criticalThreshold)
    }

    /// The hint in the popover to set up the status dot was put away.
    var dismissedStatusDotTip: Bool {
        didSet { defaults.set(dismissedStatusDotTip, forKey: Key.dismissedStatusDotTip) }
    }

    // MARK: Claude Code
    /// Claude Code config folders besides `~/.claude`, such as `~/.claude-work`
    /// of a second profile (`CLAUDE_CONFIG_DIR`), whose `projects` folders
    /// hold more transcripts; in the order they were added. Plain paths: the
    /// app isn't sandboxed and needs no bookmarks to read them.
    var extraTranscriptFolders: [URL] {
        didSet { defaults.set(extraTranscriptFolders.map(\.path), forKey: Key.extraTranscriptFolders) }
    }
    /// Claude Ring's line in Claude Code's status line: the app keeps its
    /// file current only while this is on. Flipped through
    /// `StatusLineInstaller`, which also changes Claude Code's settings.
    var showsLimitsInStatusLine: Bool {
        didSet { defaults.set(showsLimitsInStatusLine, forKey: Key.showsLimitsInStatusLine) }
    }

    // MARK: Claude status
    /// Asks Anthropic's public status page and shows incidents in the
    /// popover. Off asks nothing on its own; only the Shortcuts action
    /// still asks when someone runs it.
    var checksAnthropicStatus: Bool {
        didSet { defaults.set(checksAnthropicStatus, forKey: Key.checksAnthropicStatus) }
    }
    /// A new incident on the status page sends a notification.
    var notifiesAboutIncidents: Bool {
        didSet { defaults.set(notifiesAboutIncidents, forKey: Key.notifiesAboutIncidents) }
    }
    /// What the status note in the popover covered when it was put away
    /// (`AnthropicStatus.dismissalKey`).
    var dismissedStatusNote: String? {
        didSet { defaults.set(dismissedStatusNote, forKey: Key.dismissedStatusNote) }
    }

    // MARK: Welcome
    /// The version of the welcome window last finished; nil before the first.
    var completedWelcomeVersion: Int? {
        didSet { defaults.set(completedWelcomeVersion, forKey: Key.completedWelcomeVersion) }
    }
    /// The highest app version that has run, to show its changes once after
    /// an update; nil before 1.2.4.
    var lastLaunchedVersion: String? {
        didSet { defaults.set(lastLaunchedVersion, forKey: Key.lastLaunchedVersion) }
    }

    // MARK: Statistics
    /// What the subscription costs per month in US dollars, to compare with
    /// the API value in the statistics window; nil until entered.
    var monthlyPlanPrice: Double? {
        didSet { defaults.set(monthlyPlanPrice, forKey: Key.monthlyPlanPrice) }
    }
    /// The cards people hid from the statistics window with its menu „Karten“.
    var hiddenStatisticsCards: Set<StatisticsCardID> {
        didSet { defaults.set(hiddenStatisticsCards.map(\.rawValue).sorted(), forKey: Key.hiddenStatisticsCards) }
    }
    /// The days the statistics window shows from the transcripts, chosen in its header.
    var statisticsPeriod: StatisticsPeriod {
        didSet { defaults.set(statisticsPeriod.rawValue, forKey: Key.statisticsPeriod) }
    }
    /// A Claude Code session's context window is nearly full.
    var notifiesWhenContextFull: Bool {
        didSet { defaults.set(notifiesWhenContextFull, forKey: Key.notifiesWhenContextFull) }
    }
    /// US dollars at API list prices per day; nil sends nothing.
    var dailyBudget: Double? {
        didSet { defaults.set(dailyBudget, forKey: Key.dailyBudget) }
    }
    /// US dollars at API list prices per week of the weekly limit; nil
    /// sends nothing.
    var weeklyBudget: Double? {
        didSet { defaults.set(weeklyBudget, forKey: Key.weeklyBudget) }
    }
    /// US dollars at API list prices from which a running Claude Code
    /// session counts as expensive and gets a notification; nil sends nothing.
    var expensiveSessionAmount: Double? {
        didSet { defaults.set(expensiveSessionAmount, forKey: Key.expensiveSessionAmount) }
    }
    /// Monthly budgets of single projects, in the order they were added;
    /// none sends nothing.
    var projectBudgets: [ProjectBudget] {
        didSet {
            // An amount JSON can't hold, such as infinity, keeps what is stored
            // rather than removing every budget.
            guard let data = try? JSONEncoder().encode(projectBudgets) else { return }
            defaults.set(data, forKey: Key.projectBudgets)
        }
    }
    /// A look back at the week after the weekly limit started over.
    var notifiesWeeklyDigest: Bool {
        didSet { defaults.set(notifiesWeeklyDigest, forKey: Key.notifiesWeeklyDigest) }
    }
    /// The month before at API prices next to the subscription, on the first.
    var notifiesMonthlyDigest: Bool {
        didSet { defaults.set(notifiesMonthlyDigest, forKey: Key.notifiesMonthlyDigest) }
    }
    /// In the evening, a look at the day: cost, tokens, working time and the
    /// weekly limit.
    var notifiesDailyDigest: Bool {
        didSet { defaults.set(notifiesDailyDigest, forKey: Key.notifiesDailyDigest) }
    }
    /// The hour from which the daily digest comes, one of `DailyDigest.hours`.
    var dailyDigestHour: Int {
        didSet { defaults.set(dailyDigestHour, forKey: Key.dailyDigestHour) }
    }
    /// No notifications until then, from the status item's menu.
    var notificationsPausedUntil: Date? {
        didSet { defaults.set(notificationsPausedUntil, forKey: Key.notificationsPausedUntil) }
    }
    /// No notifications every day from `quietHoursStart` to `quietHoursEnd`;
    /// see `QuietHours`.
    var quietHoursEnabled: Bool {
        didSet { defaults.set(quietHoursEnabled, forKey: Key.quietHoursEnabled) }
    }
    /// Minutes after midnight on the clock.
    var quietHoursStart: Int {
        didSet { defaults.set(quietHoursStart, forKey: Key.quietHoursStart) }
    }
    /// Minutes after midnight on the clock; earlier than the start for quiet
    /// hours across midnight.
    var quietHoursEnd: Int {
        didSet { defaults.set(quietHoursEnd, forKey: Key.quietHoursEnd) }
    }

    /// Whether notifications are held right now: paused from the status
    /// item's menu, or within the quiet hours.
    func notificationsArePaused(at now: Date = .now, calendar: Calendar = .current) -> Bool {
        if let notificationsPausedUntil, notificationsPausedUntil > now { return true }
        return quietPeriod(at: now, calendar: calendar) != nil
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Key.refreshInterval)) ?? .minutes5
        checksForUpdates = defaults.bool(forKey: Key.checksForUpdates, default: true)
        opensWithHotKey = defaults.bool(forKey: Key.opensWithHotKey, default: false)
        hotKey = defaults.string(forKey: Key.hotKey).flatMap(HotKeyCombination.init) ?? .controlOptionCommandC
        menuBarStyle = defaults.string(forKey: Key.menuBarStyle).flatMap(MenuBarStyle.init) ?? .ring
        menuBarLimit = defaults.string(forKey: Key.menuBarLimit).flatMap(MenuBarLimit.init) ?? .session
        menuBarValue = defaults.string(forKey: Key.menuBarValue).flatMap(MenuBarValue.init) ?? .remaining
        colorsRing = defaults.bool(forKey: Key.colorsRing, default: true)
        showsStatusDot = defaults.bool(forKey: Key.showsStatusDot, default: true)
        showsModelLimits = defaults.bool(forKey: Key.showsModelLimits, default: true)
        showsBreakdown = defaults.bool(forKey: Key.showsBreakdown, default: true)
        showsPaceMarks = defaults.bool(forKey: Key.showsPaceMarks, default: true)
        showsClaudeSessions = defaults.bool(forKey: Key.showsClaudeSessions, default: true)
        showsTokenUsage = defaults.bool(forKey: Key.showsTokenUsage, default: true)
        notificationsEnabled = defaults.bool(forKey: Key.notificationsEnabled, default: false)
        warningThreshold = defaults.object(forKey: Key.warningThreshold) as? Int ?? 80
        criticalThreshold = defaults.object(forKey: Key.criticalThreshold) as? Int ?? 95
        notifiesForWeekly = defaults.bool(forKey: Key.notifiesForWeekly, default: true)
        notifiesOnSessionReset = defaults.bool(forKey: Key.notifiesOnSessionReset, default: false)
        notifiesBeforeSessionLimit = defaults.bool(forKey: Key.notifiesBeforeSessionLimit, default: false)
        notifiesBeforeWeeklyLimit = defaults.bool(forKey: Key.notifiesBeforeWeeklyLimit, default: false)
        notifiesAboutUpdates = defaults.bool(forKey: Key.notifiesAboutUpdates, default: true)
        notifiesWhenWaiting = defaults.bool(forKey: Key.notifiesWhenWaiting, default: true)
        notifiesWhenDone = defaults.bool(forKey: Key.notifiesWhenDone, default: true)
        doneAlertMinimum = DoneAlertMinimum(rawValue: defaults.integer(forKey: Key.doneAlertMinimum)) ?? .minute1
        dismissedStatusDotTip = defaults.bool(forKey: Key.dismissedStatusDotTip, default: false)
        extraTranscriptFolders = (defaults.stringArray(forKey: Key.extraTranscriptFolders) ?? [])
            .map { URL(filePath: $0, directoryHint: .isDirectory) }
        showsLimitsInStatusLine = defaults.bool(forKey: Key.showsLimitsInStatusLine, default: false)
        checksAnthropicStatus = defaults.bool(forKey: Key.checksAnthropicStatus, default: true)
        notifiesAboutIncidents = defaults.bool(forKey: Key.notifiesAboutIncidents, default: false)
        dismissedStatusNote = defaults.string(forKey: Key.dismissedStatusNote)
        // integer(forKey:) also reads "-completedWelcomeVersion 0" from the
        // command line, which arrives as text, to show the window for a test.
        completedWelcomeVersion = defaults.object(forKey: Key.completedWelcomeVersion) == nil
            ? nil : defaults.integer(forKey: Key.completedWelcomeVersion)
        lastLaunchedVersion = defaults.string(forKey: Key.lastLaunchedVersion)
        monthlyPlanPrice = defaults.object(forKey: Key.monthlyPlanPrice) == nil
            ? nil : defaults.double(forKey: Key.monthlyPlanPrice)
        // A card this version doesn't know, such as one it no longer has, is left out.
        hiddenStatisticsCards = Set((defaults.stringArray(forKey: Key.hiddenStatisticsCards) ?? [])
            .compactMap(StatisticsCardID.init(rawValue:)))
        statisticsPeriod = StatisticsPeriod(rawValue: defaults.integer(forKey: Key.statisticsPeriod)) ?? .thirtyDays
        notifiesWhenContextFull = defaults.bool(forKey: Key.notifiesWhenContextFull, default: true)
        dailyBudget = defaults.object(forKey: Key.dailyBudget) == nil ? nil : defaults.double(forKey: Key.dailyBudget)
        weeklyBudget = defaults.object(forKey: Key.weeklyBudget) == nil ? nil : defaults.double(forKey: Key.weeklyBudget)
        expensiveSessionAmount = defaults.object(forKey: Key.expensiveSessionAmount) == nil
            ? nil : defaults.double(forKey: Key.expensiveSessionAmount)
        projectBudgets = defaults.data(forKey: Key.projectBudgets)
            .flatMap { try? JSONDecoder().decode([ProjectBudget].self, from: $0) } ?? []
        notifiesWeeklyDigest = defaults.bool(forKey: Key.notifiesWeeklyDigest, default: false)
        notifiesMonthlyDigest = defaults.bool(forKey: Key.notifiesMonthlyDigest, default: false)
        notifiesDailyDigest = defaults.bool(forKey: Key.notifiesDailyDigest, default: false)
        // An hour the picker doesn't offer would leave it without a selection.
        let digestHour = defaults.object(forKey: Key.dailyDigestHour) as? Int ?? DailyDigest.defaultHour
        dailyDigestHour = DailyDigest.hours.contains(digestHour) ? digestHour : DailyDigest.defaultHour
        quietHoursEnabled = defaults.bool(forKey: Key.quietHoursEnabled, default: false)
        // A minute outside the day would leave the pickers without a time.
        let minutes = 0..<QuietHours.minutesPerDay
        let quietStart = defaults.object(forKey: Key.quietHoursStart) as? Int ?? QuietHours.standard.start
        quietHoursStart = minutes.contains(quietStart) ? quietStart : QuietHours.standard.start
        let quietEnd = defaults.object(forKey: Key.quietHoursEnd) as? Int ?? QuietHours.standard.end
        quietHoursEnd = minutes.contains(quietEnd) ? quietEnd : QuietHours.standard.end
        notificationsPausedUntil = defaults.object(forKey: Key.notificationsPausedUntil) as? Date
    }

    private enum Key {
        static let refreshInterval = "refreshInterval"
        static let checksForUpdates = "checksForUpdates"
        static let opensWithHotKey = "opensWithHotKey"
        static let hotKey = "hotKey"
        static let menuBarStyle = "menuBarStyle"
        static let menuBarLimit = "menuBarLimit"
        static let menuBarValue = "menuBarValue"
        static let colorsRing = "colorsRing"
        static let showsStatusDot = "showsStatusDot"
        static let showsModelLimits = "showsModelLimits"
        static let showsBreakdown = "showsBreakdown"
        static let showsPaceMarks = "showsPaceMarks"
        static let showsClaudeSessions = "showsClaudeSessions"
        static let showsTokenUsage = "showsTokenUsage"
        static let notificationsEnabled = "notificationsEnabled"
        static let warningThreshold = "warningThreshold"
        static let criticalThreshold = "criticalThreshold"
        static let notifiesForWeekly = "notifiesForWeekly"
        static let notifiesOnSessionReset = "notifiesOnSessionReset"
        static let notifiesBeforeSessionLimit = "notifiesBeforeSessionLimit"
        static let notifiesBeforeWeeklyLimit = "notifiesBeforeWeeklyLimit"
        static let notifiesAboutUpdates = "notifiesAboutUpdates"
        static let notifiesWhenWaiting = "notifiesWhenWaiting"
        static let completedWelcomeVersion = "completedWelcomeVersion"
        static let lastLaunchedVersion = "lastLaunchedVersion"
        static let dismissedStatusDotTip = "dismissedStatusDotTip"
        static let extraTranscriptFolders = "extraTranscriptFolders"
        static let showsLimitsInStatusLine = "showsLimitsInStatusLine"
        static let monthlyPlanPrice = "monthlyPlanPrice"
        static let hiddenStatisticsCards = "hiddenStatisticsCards"
        static let statisticsPeriod = "statisticsPeriod"
        static let notifiesWhenContextFull = "notifiesWhenContextFull"
        static let dailyBudget = "dailyBudget"
        static let weeklyBudget = "weeklyBudget"
        static let expensiveSessionAmount = "expensiveSessionAmount"
        static let projectBudgets = "projectBudgets"
        static let notifiesWeeklyDigest = "notifiesWeeklyDigest"
        static let notifiesMonthlyDigest = "notifiesMonthlyDigest"
        static let notifiesDailyDigest = "notifiesDailyDigest"
        static let dailyDigestHour = "dailyDigestHour"
        static let notificationsPausedUntil = "notificationsPausedUntil"
        static let quietHoursEnabled = "quietHoursEnabled"
        static let quietHoursStart = "quietHoursStart"
        static let quietHoursEnd = "quietHoursEnd"
        static let notifiesWhenDone = "notifiesWhenDone"
        static let doneAlertMinimum = "doneAlertMinimum"
        static let checksAnthropicStatus = "checksAnthropicStatus"
        static let notifiesAboutIncidents = "notifiesAboutIncidents"
        static let dismissedStatusNote = "dismissedStatusNote"
    }
}

private extension UserDefaults {
    func bool(forKey key: String, default defaultValue: Bool) -> Bool {
        object(forKey: key) as? Bool ?? defaultValue
    }
}
