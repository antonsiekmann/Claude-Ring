import AppKit
import PDFKit
import ServiceManagement
import SwiftUI
import Testing
import UserNotifications
@testable import ClaudeRing

/// Renders SwiftUI screens offscreen to PNG files for a visual check. Runs
/// only when `SNAPSHOT_DIR` is set (`TEST_RUNNER_SNAPSHOT_DIR=… xcodebuild test`).
@MainActor
struct ViewSnapshotTests {
    nonisolated static let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]
    private let store = TestDefaults()

    @Test(.enabled(if: directory != nil))
    func `Render settings tabs`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let monitor = UsageMonitor(settings: settings)
        let sessions = ClaudeSessionStore()
        let notifier = UsageNotifier(settings: settings, defaults: defaults)
        let tabs: [(String, AnyView)] = [
            ("settings-general", AnyView(GeneralSettingsView(
                settings: settings,
                launchAtLogin: LaunchAtLogin(),
                uninstaller: AppUninstaller(
                    footprint: AppFootprint(home: FileManager.default.temporaryDirectory, bundleIdentifier: "test", executableName: "test"),
                    hookInstaller: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"))),
                    launchAtLogin: LaunchAtLogin(),
                    notifier: notifier
                ),
                updater: AppUpdater(settings: settings, defaults: defaults)
            ))),
            ("settings-menubar", AnyView(MenuBarSettingsView(
                settings: settings, monitor: monitor, sessions: sessions,
                installer: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")))
            ))),
            ("settings-popover", AnyView(PopoverSettingsView(settings: settings))),
            ("settings-notifications", AnyView(NotificationSettingsView(settings: settings, notifier: notifier))),
            ("settings-costs", AnyView(CostSettingsView(settings: settings))),
            ("settings-claudecode", AnyView(ClaudeCodeSettingsView(
                settings: settings,
                monitor: monitor,
                installer: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"))),
                sessions: sessions,
                statusLine: StatusLineInstaller(
                    settings: settings, paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"))
                )
            ))),
        ]
        for (name, view) in tabs {
            try Self.write(view.frame(width: 520), name: name)
        }

        // Switched on, but the permission prompt of macOS was never answered.
        settings.notificationsEnabled = true
        let undecided = UsageNotifier(settings: settings, defaults: defaults, authorizationStatus: { .notDetermined })
        try Self.write(NotificationSettingsView(settings: settings, notifier: undecided).frame(width: 520),
                       name: "settings-notifications-undecided")
    }

    /// Einstellungen ▸ Claude Code ▸ Statuszeile von Claude Code: switched
    /// off; set up, with the line Claude Code shows; next to a status line
    /// of one's own, with the lines to copy; and with settings that aren't
    /// valid JSON. Each in a temporary home folder.
    @Test(.enabled(if: directory != nil))
    func `Render the status line settings`() throws {
        let folder = TemporaryFolder("snapshot-status-line")
        let offStore = TestDefaults()
        let settings = AppSettings(defaults: store.defaults)
        func paths(_ name: String, settings text: String?) throws -> HookInstaller.Paths {
            let paths = HookInstaller.Paths(home: folder.url.appending(path: name, directoryHint: .isDirectory))
            try FileManager.default.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let text {
                try Data(text.utf8).write(to: paths.claudeSettings)
            }
            return paths
        }
        let line: String = "Sitzung 58\u{00A0}% (Reset in 1:23) · Woche 39\u{00A0}% · heute 12,40\u{00A0}$"

        let off = StatusLineInstaller(settings: AppSettings(defaults: offStore.defaults), paths: try paths("off", settings: nil))
        let installed = StatusLineInstaller(settings: settings, paths: try paths("installed", settings: "{\n  \"model\": \"opus\"\n}\n"))
        installed.setEnabled(true)
        installed.publish(line)
        let own = #"{"statusLine": {"type": "command", "command": "~/.claude/statusline.sh"}}"#
        let foreign = StatusLineInstaller(settings: settings, paths: try paths("foreign", settings: own))
        foreign.install()
        foreign.publish(line)
        let unreadable = StatusLineInstaller(settings: settings, paths: try paths("unreadable", settings: "{ not json"))
        unreadable.install()

        for (name, statusLine) in [("off", off), ("installed", installed), ("foreign", foreign), ("unreadable", unreadable)] {
            try Self.write(Form { StatusLineSection(statusLine: statusLine) }.formStyle(.grouped).frame(width: 520),
                           name: "settings-statusline-\(name)")
        }
    }

    @Test(.enabled(if: directory != nil))
    func `Render popover states`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let response = try UsageAPIClient.makeDecoder().decode(UsageResponse.self, from: Data(#"""
        { "limits": [
            { "kind": "session", "percent": 13, "resets_at": "\#(Date.now.addingTimeInterval(8040).formatted(.iso8601))" },
            { "kind": "weekly_all", "percent": 64, "resets_at": "\#(Date.now.addingTimeInterval(300_000).formatted(.iso8601))" },
            { "kind": "weekly_scoped", "percent": 91, "resets_at": "\#(Date.now.addingTimeInterval(300_000).formatted(.iso8601))",
              "scope": { "model": { "id": "fable", "display_name": "Fable" } } } ],
          "seven_day_breakdown": { "rows": [
            { "key": "claude_code", "display_name": "Claude Code", "percent": 52 },
            { "key": "chat", "display_name": "Chats", "percent": 12 } ] } }
        """#.utf8))
        let snapshot = UsageSnapshot(
            response: response,
            credentials: .init(accessToken: "t", expiresAt: nil, subscriptionType: "max", rateLimitTier: "default_claude_max_5x"),
            profile: .init(planDisplayName: "Ultra", organizationType: "claude_max", rateLimitTier: "default_claude_max_20x")
        )

        let sessionsDirectory = FileManager.default.temporaryDirectory.appending(path: "popover-\(UUID())")
        try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sessionsDirectory) }
        for (pid, event, project, kind) in [
            (11, "UserPromptSubmit", "claude-ring", "null"), (12, "Elicitation", "Ticketverkauf", "null"),
            (13, "Stop", "claude-ring", #""bg""#),
        ] {
            let json = #"{"pid":\#(pid),"event":"\#(event)","session":"s","cwd":"/Users/me/\#(project)","kind":\#(kind)}"#
            let url = sessionsDirectory.appending(path: "\(pid)-s.json")
            try Data(json.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-190)], ofItemAtPath: url.path)
        }
        let sessions = ClaudeSessionStore(directory: sessionsDirectory, processProbe: AlwaysAlive())
        sessions.reloadNow()

        let updater = AppUpdater(settings: settings, defaults: defaults)
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: snapshot)
        let tokens = TokenUsageStore(directory: sessionsDirectory.appending(path: "none"))
        tokens.showPreview(records: [
            .init(date: .now.addingTimeInterval(-1_800), model: "claude-opus-5-5",
                  counts: .init(input: 9_000, output: 2_400_000, cacheWrite5m: 6_100_000, cacheWrite1h: 2_000_000, cacheRead: 318_000_000), cost: 168.52),
            .init(date: .now.addingTimeInterval(-7_200), model: "claude-fable-5-2",
                  counts: .init(input: 3_000, output: 900_000, cacheWrite5m: 4_000_000, cacheWrite1h: 0, cacheRead: 95_000_000), cost: 95.04),
            .init(date: .now.addingTimeInterval(-3 * 86_400), model: "claude-sonnet-5",
                  counts: .init(input: 1_200, output: 700_000, cacheWrite5m: 2_500_000, cacheWrite1h: 0, cacheRead: 61_000_000), cost: 25.47),
            .init(date: .now.addingTimeInterval(-12 * 86_400), model: "claude-opus-5-5",
                  counts: .init(input: 5_000, output: 3_100_000, cacheWrite5m: 9_000_000, cacheWrite1h: 1_000_000, cacheRead: 410_000_000), cost: 199.80),
        ])
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, tokenUsage: tokens, openStatistics: {}), name: "popover-full")
        let smallScreen = PopoverLayout()
        smallScreen.maxHeight = 560
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, tokenUsage: tokens, layout: smallScreen), name: "popover-small-screen")
        settings.dailyBudget = 300
        settings.weeklyBudget = 1_000
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, tokenUsage: tokens), name: "popover-budget")
        settings.dailyBudget = nil
        settings.weeklyBudget = nil
        let askingLogin = LaunchAtLogin(
            readStatus: { .notRegistered }, register: {}, unregister: {}, isAvailable: true,
            defaults: TestDefaults().defaults, build: "1.3.0 (31)", previousVersion: AppVersion("1.2.5"),
            notificationCenter: NotificationCenter()
        )
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, launchAtLogin: askingLogin), name: "popover-login-tip")
        let scanning = TokenUsageStore(directory: sessionsDirectory.appending(path: "none"))
        settings.showsModelLimits = false
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, tokenUsage: scanning), name: "popover-tokens-loading")
        settings.showsModelLimits = true

        let loading = UsageMonitor(settings: settings)
        try Self.write(UsagePopoverView(monitor: loading, settings: settings, sessions: ClaudeSessionStore(directory: sessionsDirectory.appending(path: "none")), updater: updater, openSettings: {}), name: "popover-loading")

        let failing = UsageMonitor(settings: settings)
        failing.showPreview(snapshot: snapshot, problem: .signIn(UsageAPIError.unauthorized.localizedDescription))
        settings.showsBreakdown = false
        settings.showsModelLimits = false
        try Self.write(UsagePopoverView(monitor: failing, settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: "popover-error")

        let tipInstaller = HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")))
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, installer: tipInstaller), name: "popover-tip")

        let throttled = UsageMonitor(settings: settings)
        throttled.showPreview(snapshot: snapshot, problem: .rateLimited, nextAttempt: .now.addingTimeInterval(900))
        try Self.write(UsagePopoverView(monitor: throttled, settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: "popover-throttled")

        let updating = AppUpdater(settings: settings, defaults: defaults, currentVersion: AppVersion("1.0.0"))
        updating.showPreview(release: Self.previewRelease)
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updating, openSettings: {}), name: "popover-update")
    }

    /// The session running out before its reset and the week lasting, and
    /// the other way round.
    @Test(.enabled(if: directory != nil))
    func `Render usage forecasts in the popover`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let now = Date.now
        let sessionReset = now.addingTimeInterval(8_040)
        let weeklyReset = now.addingTimeInterval(300_000)
        let updater = AppUpdater(settings: settings, defaults: store.defaults)
        let sessions = ClaudeSessionStore(directory: FileManager.default.temporaryDirectory.appending(path: "none-\(UUID())"))
        for (name, sessionPerHour, weeklyPerDay) in [("popover-forecast", 35.0, 8.0), ("popover-forecast-weekly", 12.0, 20.0)] {
            // Three days of the week, the last hour in the current session.
            let history = UsageHistory(defaults: nil)
            var date = now.addingTimeInterval(-72 * 3_600)
            while date <= now {
                let hours = date.timeIntervalSince(now) / 3_600
                let inSession = hours >= -1
                history.record(UsageSnapshot(
                    session: UsageWindowInfo(id: "session", usedPercent: inSession ? 45 + sessionPerHour * hours : 0,
                                             resetsAt: inSession ? sessionReset : nil),
                    weekly: UsageWindowInfo(id: "weekly", usedPercent: 64 + weeklyPerDay * hours / 24, resetsAt: weeklyReset),
                    scopedWeekly: [], breakdown: [], planName: nil
                ), at: date)
                date.addTimeInterval(inSession || hours > -1.5 ? 300 : 1_800)
            }
            let monitor = UsageMonitor(settings: settings, history: history)
            monitor.showPreview(snapshot: UsageSnapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 45, resetsAt: sessionReset),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: weeklyReset),
                scopedWeekly: [UsageWindowInfo(id: "weekly_scoped_fable", modelName: "Fable", usedPercent: 91, resetsAt: weeklyReset)],
                breakdown: [], planName: "Max 20x"
            ))
            try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: name)
        }
    }

    /// The weekly card's daily allowance: what is left spread over four and
    /// a half days, a day that already used more than its share, and the
    /// last day before the reset. Today's use rises in four steps from the
    /// evening before. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the daily allowance in the popover`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let updater = AppUpdater(settings: settings, defaults: store.defaults)
        let sessions = ClaudeSessionStore(directory: FileManager.default.temporaryDirectory.appending(path: "none-\(UUID())"))
        let now: Date = Date.now
        let today: Date = Calendar.current.startOfDay(for: now)
        let elapsed: TimeInterval = now.timeIntervalSince(today)
        // Name, used at the end of yesterday, used now, time to the reset.
        let cases: [(String, Double, Double, TimeInterval)] = [
            ("popover-allowance", 55, 59, 4.5 * 86_400),
            ("popover-allowance-exceeded", 45, 59, 4.5 * 86_400),
            ("popover-allowance-last-day", 70, 80, 10 * 3_600),
        ]
        for (name, yesterday, used, resetsIn) in cases {
            let reset: Date = now.addingTimeInterval(resetsIn)
            var readings: [(date: Date, used: Double)] = []
            readings.append((today.addingTimeInterval(-26 * 3_600), yesterday - 3))
            readings.append((today.addingTimeInterval(-2 * 3_600), yesterday))
            for step in 1...4 {
                let share: Double = Double(step) / 4
                readings.append((today.addingTimeInterval(elapsed * share), yesterday + (used - yesterday) * share))
            }
            let history = UsageHistory(defaults: nil)
            for reading in readings {
                let weekly = UsageWindowInfo(id: "weekly", usedPercent: reading.used, resetsAt: reset)
                history.record(UsageSnapshot(session: nil, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil), at: reading.date)
            }
            let monitor = UsageMonitor(settings: settings, history: history)
            monitor.showPreview(snapshot: UsageSnapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 20, resetsAt: now.addingTimeInterval(8_040)),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: used, resetsAt: reset),
                scopedWeekly: [], breakdown: [], planName: "Max 20x"
            ))
            try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: name)
        }
    }

    /// A week with two blocks of work a day and a weekly reset four days ago.
    @Test(.enabled(if: directory != nil))
    func `Render the usage history chart`() throws {
        let now = Date.now
        let history = UsageHistory(defaults: nil)
        var session = 0.0
        var sessionReset: Date?
        var weekly = 35.0
        var weeklyReset = now.addingTimeInterval(-4 * 86_400)
        var date = now.addingTimeInterval(-7.5 * 86_400)
        while date <= now {
            let age = now.timeIntervalSince(date)
            let hourOfDay = age.truncatingRemainder(dividingBy: 86_400) / 3_600
            let day = Int(age / 86_400)
            if let reset = sessionReset, reset <= date {
                session = 0
                sessionReset = nil
            }
            if weeklyReset <= date {
                weekly = 0
                weeklyReset.addTimeInterval(7 * 86_400)
            }
            if (0.5...4).contains(hourOfDay) || (8...14).contains(hourOfDay) {
                if sessionReset == nil { sessionReset = date.addingTimeInterval(5 * 3_600) }
                let pace = Double(2 + day % 3)
                session = min(100, session + pace)
                weekly = min(100, weekly + pace / 8)
            }
            history.record(UsageSnapshot(
                session: UsageWindowInfo(id: "session", usedPercent: session, resetsAt: sessionReset),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: weekly, resetsAt: weeklyReset),
                scopedWeekly: [], breakdown: [], planName: nil
            ), at: date)
            date.addTimeInterval(600)
        }
        try Self.write(UsageHistoryChart(history: history, now: now).padding(20).frame(width: 560), name: "history-chart")
        try Self.write(UsageHistoryChart(history: UsageHistory(defaults: nil), now: now).padding(20).frame(width: 560),
                       name: "history-chart-empty")

        // The windows as they end the week: the session lasts until its
        // reset, the week runs out before its own.
        let current = UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: session, resetsAt: sessionReset),
            weekly: UsageWindowInfo(id: "weekly", usedPercent: weekly, resetsAt: weeklyReset),
            scopedWeekly: [], breakdown: [], planName: nil
        )
        try Self.write(UsageHistoryChart(history: history, snapshot: current, now: now).padding(20).frame(width: 560),
                       name: "history-chart-forecast")
    }

    /// The weekly limit per day with a reset in the afternoon two days ago,
    /// a day the Mac stayed off while Claude was used elsewhere, and a day
    /// without usage: alone at the window's minimum width, and below the
    /// lines. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the weekly limit per day`() throws {
        let calendar: Calendar = Calendar.current
        let now: Date = Date.now
        let today: Date = calendar.startOfDay(for: now)
        let twoDaysAgo: Date = calendar.date(byAdding: .day, value: -2, to: today) ?? today
        var reset: Date = twoDaysAgo.addingTimeInterval(14 * 3_600)
        var weekly: Double = 30
        let history = UsageHistory(defaults: nil)
        var date: Date = today.addingTimeInterval(-7.5 * 86_400)
        while date <= now {
            let daysAgo: Int = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: today).day ?? 0
            let hour: Int = calendar.component(.hour, from: date)
            if reset <= date {
                weekly = 0
                reset.addTimeInterval(7 * 86_400)
            }
            // Used from nine to six, nothing five days ago.
            if daysAgo != 5 && (9..<18).contains(hour) {
                let pace: Double = Double(1 + daysAgo % 3) * 0.3
                weekly = min(100, weekly + pace)
            }
            // Recorded while the Mac is awake, not at all three days ago.
            if daysAgo != 3 && (8..<23).contains(hour) {
                let window = UsageWindowInfo(id: "weekly", usedPercent: weekly, resetsAt: reset)
                history.record(UsageSnapshot(session: nil, weekly: window, scopedWeekly: [], breakdown: [], planName: nil), at: date)
            }
            date.addTimeInterval(1_800)
        }
        try Self.write(WeeklyLimitPerDayChart(samples: history.samples, now: now).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "weekly-limit-per-day")
        try Self.write(UsageHistoryChart(history: history, now: now).padding(20).frame(width: 720), name: "history-chart-per-day")
    }

    /// The weekly limit per week on the afternoon of Tuesday 1 December 2026,
    /// with weeks that reset on Fridays at 10:00: light use on Max 20x with a
    /// week Claude Ring didn't record and the hint at Max 5x, and Pro at its
    /// limit again and again with the hint at Max 5x, each at the window's
    /// minimum width and wider; the first days with only the running week,
    /// no data at all, and the card in the window with a project chosen.
    /// Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the weekly limit per week`() throws {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15)))
        let lastEnd: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 10)))
        // The weeks up to `lastEnd`, oldest first; a negative peak is a week not recorded.
        func weeks(_ peaks: [Double], plan: String, lastEnd: Date) -> [WeeklyPeakStore.Week] {
            var result: [WeeklyPeakStore.Week] = []
            for (index, peak) in peaks.enumerated() where peak >= 0 {
                let end: Date = lastEnd.addingTimeInterval(Double(index - peaks.count + 1) * 7 * 86_400)
                result.append(WeeklyPeakStore.Week(end: end, peak: peak, planName: plan))
            }
            return result
        }
        // The running week so far: its first reading and the latest.
        func running(_ used: Double, lastEnd: Date, now: Date) -> [UsageSample] {
            let reset: Date = lastEnd.addingTimeInterval(7 * 86_400)
            let first = UsageSample(date: lastEnd.addingTimeInterval(3_600), session: nil, weekly: .init(usedPercent: 1, resetsAt: reset))
            let latest = UsageSample(date: now.addingTimeInterval(-600), session: nil, weekly: .init(usedPercent: used, resetsAt: reset))
            return [first, latest]
        }

        let light: [Double] = [14, 9, 18, 21, -1, 12, 16, 23, 11, 19, 17]
        let lightWeeks = WeeklyLimitPerWeek(recorded: weeks(light, plan: "Max 20x", lastEnd: lastEnd),
                                            samples: running(8, lastEnd: lastEnd, now: now), now: now)
        let heavy: [Double] = [64, 100, 88, 97, 100, 72, 100, 83, 91, 100, 79]
        let heavyWeeks = WeeklyLimitPerWeek(recorded: weeks(heavy, plan: "Pro", lastEnd: lastEnd),
                                            samples: running(46, lastEnd: lastEnd, now: now), now: now)
        let cases: [(name: String, perWeek: WeeklyLimitPerWeek, plan: String)] = [
            ("statistics-weekly-limit-light", lightWeeks, "Max 20x"), ("statistics-weekly-limit-heavy", heavyWeeks, "Pro"),
        ]
        for item in cases {
            try Self.write(WeeklyLimitPerWeekSection(perWeek: item.perWeek, thresholds: .standard, planName: item.plan).padding(20)
                .frame(width: StatisticsView.minimumSize.width), name: "\(item.name)-narrow")
            try Self.write(WeeklyLimitPerWeekSection(perWeek: item.perWeek, thresholds: .standard, planName: item.plan).padding(20)
                .frame(width: 720), name: item.name)
        }
        let firstDays = WeeklyLimitPerWeek(recorded: [], samples: running(8, lastEnd: lastEnd, now: now), now: now)
        try Self.write(WeeklyLimitPerWeekSection(perWeek: firstDays, thresholds: .standard, planName: "Max 20x").padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-weekly-limit-first-days")
        let nothing = WeeklyLimitPerWeek(recorded: [], samples: [], now: now)
        try Self.write(WeeklyLimitPerWeekSection(perWeek: nothing, thresholds: .standard, planName: nil).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-weekly-limit-empty")

        // In the window, which follows the clock, below the limits' history.
        let today: Date = .now
        let recentEnd: Date = today.addingTimeInterval(-2 * 86_400)
        var readings: [UsageSample] = []
        for week in weeks(light, plan: "Max 20x", lastEnd: recentEnd) {
            readings.append(UsageSample(date: week.end.addingTimeInterval(-3_600), session: nil,
                                        weekly: .init(usedPercent: week.peak, resetsAt: week.end)))
        }
        let peaks = WeeklyPeakStore(fileURL: nil)
        peaks.recordEndedWeeks(in: readings, planName: "Max 20x", now: today)
        let history = UsageHistory(defaults: nil)
        for sample in running(8, lastEnd: recentEnd, now: today) {
            let weekly = UsageWindowInfo(id: "weekly", usedPercent: sample.weekly?.usedPercent ?? 0, resetsAt: sample.weekly?.resetsAt)
            history.record(UsageSnapshot(session: nil, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil), at: sample.date)
        }
        let settings = AppSettings(defaults: store.defaults)
        let monitor = UsageMonitor(settings: settings, history: history, weeklyPeaks: peaks)
        let current = UsageWindowInfo(id: "weekly", usedPercent: 8, resetsAt: recentEnd.addingTimeInterval(7 * 86_400))
        monitor.showPreview(snapshot: UsageSnapshot(session: nil, weekly: current, scopedWeekly: [], breakdown: [], planName: "Max 20x"))
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())"))
        tokens.showPreview(records: Self.statisticsRecords())
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, initialProject: "-Users-me-claude-ring")
            .padding(20).frame(width: 720), name: "statistics-weekly-limit-project")
    }

    @Test(.enabled(if: directory != nil))
    func `Render the forecast notification setting`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.notifiesBeforeSessionLimit = true
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized })
        await notifier.refreshAuthorization()
        try Self.write(NotificationSettingsView(settings: settings, notifier: notifier).frame(width: 520),
                       name: "settings-notifications-forecast")
    }

    /// The quiet hours switched on in the Mitteilungen tab, then the
    /// popover's line while they hold notifications back, and while a pause
    /// does. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the quiet hours in the settings and the popover`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.quietHoursEnabled = true
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized })
        await notifier.refreshAuthorization()
        try Self.write(NotificationSettingsView(settings: settings, notifier: notifier).frame(width: 520),
                       name: "settings-notifications-quiet-hours")

        // Around the real clock, which the popover goes by.
        let minute: Int = QuietHours.minute(of: .now)
        settings.quietHoursStart = (minute + QuietHours.minutesPerDay - 60) % QuietHours.minutesPerDay
        settings.quietHoursEnd = (minute + 60) % QuietHours.minutesPerDay
        let updater = AppUpdater(settings: settings, defaults: store.defaults)
        let sessions = ClaudeSessionStore(directory: FileManager.default.temporaryDirectory.appending(path: "none-\(UUID())"))
        let session = UsageWindowInfo(id: "session", usedPercent: 45, resetsAt: Date.now.addingTimeInterval(8_040))
        let weekly = UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: Date.now.addingTimeInterval(300_000))
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: "Max 20x"))
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}),
                       name: "popover-quiet-hours")

        settings.quietHoursEnabled = false
        settings.notificationsPausedUntil = Date.now.addingTimeInterval(4 * 3_600)
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}),
                       name: "popover-paused")
    }

    /// The Kosten tab with notifications off: the note that leads to the
    /// Mitteilungen tab above the dimmed groups, which keep their amounts.
    /// Then with notifications on and everything in it switched on.
    @Test(.enabled(if: directory != nil))
    func `Render the cost tab`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.dailyBudget = 100
        settings.expensiveSessionAmount = 50
        settings.notifiesDailyDigest = true
        try Self.write(CostSettingsView(settings: settings).frame(width: 520), name: "settings-costs-notifications-off")

        settings.notificationsEnabled = true
        settings.weeklyBudget = 500
        let budgets: [ProjectBudget] = [ProjectBudget(project: "-Users-me-claude-ring", name: "claude-ring", amount: 200)]
        settings.projectBudgets = budgets
        settings.notifiesWeeklyDigest = true
        settings.notifiesMonthlyDigest = true
        try Self.write(CostSettingsView(settings: settings).frame(width: 520), name: "settings-costs-everything")

        // Switched on, but turned down in System Settings: nothing of it would arrive.
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .denied }, deliver: { _ in })
        await notifier.refreshAuthorization()
        try Self.write(CostSettingsView(settings: settings, notifier: notifier).frame(width: 520), name: "settings-costs-denied")
    }

    /// The daily and the weekly budget and expensive sessions switched on,
    /// each with its amount.
    @Test(.enabled(if: directory != nil))
    func `Render the budgets in the cost settings`() throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.dailyBudget = 100
        settings.weeklyBudget = 500
        settings.expensiveSessionAmount = 50
        try Self.write(CostSettingsView(settings: settings).frame(width: 520), name: "settings-costs-budgets")
    }

    /// Monthly budgets below the weekly one: for a project with a long name
    /// and for one without answers in the 30 days, which keeps the name it
    /// was added with. Then the statistics after a click on a budget's
    /// notification, which show only that project. Built step by step for
    /// the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the project budgets`() throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.weeklyBudget = 500
        let longName: String = "ein-projekt-mit-einem-wirklich-sehr-langen-ordnernamen"
        let budgets: [ProjectBudget] = [
            ProjectBudget(project: "-Users-me-claude-ring", name: "claude-ring", amount: 200),
            ProjectBudget(project: "-Users-me-\(longName)", name: longName, amount: 1_500.5),
            ProjectBudget(project: "-Users-me-altes-projekt", name: "altes-projekt", amount: 50),
        ]
        settings.projectBudgets = budgets
        var records: [TokenUsageRecord] = Self.statisticsRecords()
        let longAnswer = TokenUsageRecord(date: Date.now.addingTimeInterval(-3_600), model: "claude-opus-5-5",
                                          counts: TokenCounts(output: 900_000), cost: 12, sessionID: "long",
                                          projectKey: "-Users-me-\(longName)", cwd: "/Users/me/\(longName)")
        records.append(longAnswer)
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "budgets-\(UUID())"))
        tokens.showPreview(records: records)
        try Self.write(CostSettingsView(settings: settings, tokenUsage: tokens).frame(width: 520),
                       name: "settings-costs-project-budgets")

        let request = StatisticsProjectRequest()
        request.show("-Users-me-claude-ring")
        let monitor = UsageMonitor(settings: settings)
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, projectRequest: request)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-project-from-budget")
    }

    /// The evening summary switched on, with its time and the summaries'
    /// footer.
    @Test(.enabled(if: directory != nil))
    func `Render the daily digest in the cost settings`() throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.notifiesDailyDigest = true
        settings.dailyDigestHour = 21
        try Self.write(CostSettingsView(settings: settings).frame(width: 520), name: "settings-costs-daily-digest")

        // 22:00 in the quiet hours from 22 to 7: the hint below the time.
        settings.quietHoursEnabled = true
        settings.dailyDigestHour = 22
        try Self.write(CostSettingsView(settings: settings).frame(width: 520), name: "settings-costs-daily-digest-quiet-hours")
    }

    /// Long names and waits, a working folder and more sessions than rows.
    @Test(.enabled(if: directory != nil))
    func `Render many Claude Code sessions`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let folder = TemporaryFolder("popover-sessions")
        var records: [(event: String, cwd: String, project: String?, kind: String?, age: TimeInterval)] = [
            ("Elicitation", "/Users/me/claude-ring", nil, "bg", 7_980),
            ("Elicitation", "/Users/me/logiclogistic/.worktrees/verb-be3", "/Users/me/logiclogistic", nil, 190),
            ("UserPromptSubmit", "/Users/me/my-long-project-name-backend", nil, nil, 3_900),
            ("UserPromptSubmit", "/Users/me/shop-app/ios", "/Users/me/shop-app", nil, 600),
        ]
        for index in 1...5 {
            records.append(("Stop", "/Users/me/app-\(index)", nil, nil, 1_200))
        }
        for (index, record) in records.enumerated() {
            let pid = 30 + index
            let project = record.project.map { #""\#($0)""# } ?? "null"
            let kind = record.kind.map { #""\#($0)""# } ?? "null"
            let json = #"{"pid":\#(pid),"event":"\#(record.event)","session":"s","cwd":"\#(record.cwd)","project":\#(project),"kind":\#(kind)}"#
            let url = folder.url.appending(path: "\(pid)-s.json")
            try Data(json.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-record.age)], ofItemAtPath: url.path)
        }
        let sessions = ClaudeSessionStore(directory: folder.url, processProbe: AlwaysAlive())
        sessions.reloadNow()

        let updater = AppUpdater(settings: settings, defaults: store.defaults)
        try Self.write(UsagePopoverView(monitor: UsageMonitor(settings: settings), settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: "popover-sessions")
    }

    /// Cost, model and context per session: one nearly full, one waiting for
    /// hours, one in the background whose long name leaves no room for its
    /// model, one whose transcripts haven't been read yet.
    @Test(.enabled(if: directory != nil))
    func `Render Claude Code sessions with cost and context`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let folder = TemporaryFolder("popover-session-usage")
        let records: [(session: String, event: String, cwd: String, project: String?, kind: String?, age: TimeInterval)] = [
            ("a", "Elicitation", "/Users/me/claude-ring", nil, nil, 190),
            ("b", "UserPromptSubmit", "/Users/me/shop-app/ios", "/Users/me/shop-app", nil, 600),
            ("c", "Stop", "/Users/me/marketing-website", nil, "bg", 3_900),
            ("d", "Stop", "/Users/me/notes", nil, nil, 7_200),
            ("e", "Elicitation", "/Users/me/api-server", nil, nil, 8_000),
        ]
        // Finder stands in for the terminal of the first session, which makes
        // its row a button.
        let finder = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" }
        for (index, record) in records.enumerated() {
            let pid = index == 0 ? finder.map { Int($0.processIdentifier) } ?? 50 : 50 + index
            let project = record.project.map { #""\#($0)""# } ?? "null"
            let kind = record.kind.map { #""\#($0)""# } ?? "null"
            let json = #"{"pid":\#(pid),"event":"\#(record.event)","session":"\#(record.session)","cwd":"\#(record.cwd)","project":\#(project),"kind":\#(kind)}"#
            let url = folder.url.appending(path: "\(pid)-\(record.session).json")
            try Data(json.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-record.age)], ofItemAtPath: url.path)
        }
        let sessions = ClaudeSessionStore(directory: folder.url, processProbe: AlwaysAlive())
        sessions.reloadNow()

        // Transcripts for two of the sessions, for their context menus.
        let projects = folder.url.appending(path: "projects", directoryHint: .isDirectory)
        for path in ["-Users-me-claude-ring/a.jsonl", "-Users-me-api-server/e.jsonl"] {
            let transcript = projects.appending(path: path)
            try FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: transcript)
        }
        let tokens = TokenUsageStore(directory: projects)
        tokens.showPreview(records: [
            // 452,000 of Opus 5.5's 1M tokens, plus a subagent with a context of its own.
            .init(date: .now.addingTimeInterval(-120), model: "claude-opus-5-5",
                  counts: .init(input: 2_000, output: 30_000, cacheWrite5m: 50_000, cacheWrite1h: 0, cacheRead: 400_000), cost: 4.20, sessionID: "a"),
            .init(date: .now.addingTimeInterval(-60), model: "claude-opus-5-5",
                  counts: .init(input: 1_000, output: 8_000, cacheWrite5m: 20_000, cacheWrite1h: 0, cacheRead: 150_000), cost: 1.10,
                  sessionID: "a", isSidechain: true),
            // 172,000 of Sonnet 4.5's 200,000 tokens: compacting soon.
            .init(date: .now.addingTimeInterval(-30), model: "claude-sonnet-4-5",
                  counts: .init(input: 1_000, output: 6_000, cacheWrite5m: 11_000, cacheWrite1h: 0, cacheRead: 160_000), cost: 0.85, sessionID: "b"),
            .init(date: .now.addingTimeInterval(-3_900), model: "claude-haiku-4-5",
                  counts: .init(input: 500, output: 1_200, cacheWrite5m: 1_500, cacheWrite1h: 0, cacheRead: 10_000), cost: 0.02, sessionID: "c"),
            // Waiting for hours: only the number fits next to the status.
            .init(date: .now.addingTimeInterval(-8_000), model: "claude-fable-5-2",
                  counts: .init(input: 3_000, output: 210_000, cacheWrite5m: 900_000, cacheWrite1h: 0, cacheRead: 61_000), cost: 1_234.56, sessionID: "e"),
        ])

        let updater = AppUpdater(settings: settings, defaults: store.defaults)
        try Self.write(UsagePopoverView(monitor: UsageMonitor(settings: settings), settings: settings, sessions: sessions, updater: updater,
                                        openSettings: {}, tokenUsage: tokens), name: "popover-session-usage")
        try Self.write(ClaudeSessionsCard(sessions: sessions.sessions, tokenUsage: tokens, projects: [projects])
            .padding(UsagePopoverView.padding)
            .frame(width: 340)
            .containerShape(.rect(cornerRadius: UsagePopoverView.containerRadius)), name: "sessions-card-usage")
    }

    /// The statistics' most expensive sessions at the window's minimum width,
    /// two of them with a transcript for the context menu, which leaves the
    /// rows as they were.
    @Test(.enabled(if: directory != nil))
    func `Render the sessions of the statistics`() throws {
        let folder = TemporaryFolder("statistics-sessions")
        let statistics = TokenStatistics(records: Self.statisticsRecords())
        for session in statistics.topSessions.prefix(2) {
            let projectKey = try #require(session.projectKey)
            let transcript = folder.url.appending(path: "\(projectKey)/\(session.id).jsonl")
            try FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: transcript)
        }
        try Self.write(SessionsSection(statistics: statistics, projects: [folder.url]).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-sessions")
    }

    /// A session's course as its popover shows it: three and a half hours in
    /// which the main conversation grows to half a million tokens until it
    /// is compacted, grows again after a pause, and subagents answer beside
    /// it for a while; then with the first answer after the compaction under
    /// the pointer, and a long day of 1,500 answers. Built step by step for
    /// the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the course of a session`() throws {
        let start: Date = Calendar.current.startOfDay(for: .now).addingTimeInterval(-86_400 + 13 * 3_600 + 20 * 60)
        let opus: TokenRates = APIPricing.pricing(for: "claude-opus-5-5").pricing.standard
        var records: [TokenUsageRecord] = []
        var context: Int = 24_000
        var time: Double = 0
        for step in 0..<96 {
            var counts: TokenCounts
            let output: Int = 900 + (step * 577) % 4_200
            if step == 58 {
                // After a pause, /compact replaced the conversation with its summary.
                time += 25 * 60
                counts = TokenCounts(input: 6, output: output, cacheWrite5m: 20_000, cacheRead: 18_000)
                context = 38_000
            } else {
                let added: Int = step < 58 ? 6_000 + (step * 1_301) % 5_000 : 3_500 + (step * 977) % 4_000
                counts = TokenCounts(input: 6, output: output, cacheWrite5m: added, cacheRead: context)
                context += added
            }
            let cost: Double = TokenCosts(counts, at: opus).total
            records.append(TokenUsageRecord(date: start.addingTimeInterval(time), model: "claude-opus-5-5", counts: counts, cost: cost,
                                            sessionID: "course", projectKey: "-Users-me-claude-ring", cwd: "/Users/me/claude-ring"))
            if (24..<40).contains(step) && step % 2 == 0 {
                // A subagent with a context of its own, which grows apart.
                let subagentContext: Int = 16_000 + (step - 24) * 5_500
                let subagent: TokenCounts = TokenCounts(input: 4, output: 1_600, cacheWrite5m: 3_000, cacheRead: subagentContext - 3_004)
                let subagentCost: Double = TokenCosts(subagent, at: opus).total
                records.append(TokenUsageRecord(date: start.addingTimeInterval(time + 20), model: "claude-opus-5-5", counts: subagent,
                                                cost: subagentCost, sessionID: "course", projectKey: "-Users-me-claude-ring",
                                                cwd: "/Users/me/claude-ring", isSidechain: true))
            }
            time += Double(45 + (step * 37) % 140)
        }
        let statistics = TokenStatistics(records: records)
        let session = try #require(statistics.topSessions.first)
        let course = SessionCourse(records: records, session: session.id, statistics: statistics)
        try Self.write(SessionCourseView(course: course, session: session), name: "statistics-session-course")
        let compaction = try #require(course.compactions.first)
        try Self.write(SessionCourseView(course: course, session: session, initialSelection: compaction.id),
                       name: "statistics-session-course-hover")

        // A long day of 1,500 answers, compacted twice: too many for a gap between the bars.
        var long: [TokenUsageRecord] = []
        var longContext: Int = 30_000
        for step in 0..<1_500 {
            let date: Date = start.addingTimeInterval(Double(step * 24))
            let output: Int = 1_200 + (step * 211) % 3_000
            let isSubagent: Bool = step % 25 > 21
            if step == 610 || step == 1_180 {
                longContext = 36_000
            }
            let added: Int = isSubagent ? 2_000 : 800 + (step * 389) % 1_400
            let read: Int = isSubagent ? 20_000 + (step % 25) * 9_000 : longContext
            let counts: TokenCounts = TokenCounts(input: 6, output: output, cacheWrite5m: added, cacheRead: read)
            let cost: Double = TokenCosts(counts, at: opus).total
            long.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: counts, cost: cost, sessionID: "long",
                                         projectKey: "-Users-me-shop-app", cwd: "/Users/me/shop-app", isSidechain: isSubagent))
            if !isSubagent {
                longContext += added
            }
        }
        let longStatistics = TokenStatistics(records: long)
        let longSession = try #require(longStatistics.topSessions.first)
        let longCourse = SessionCourse(records: long, session: longSession.id, statistics: longStatistics)
        try Self.write(SessionCourseView(course: longCourse, session: longSession), name: "statistics-session-course-long")
    }

    /// The statistics' most expensive answers at the window's minimum width
    /// and wider: a dearer model, an unknown one at an estimated price, a
    /// long folder name and a conversation whose answers grow with it. The
    /// first two have a transcript for the context menu, which leaves the
    /// rows as they were. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the most expensive answers of the statistics`() throws {
        let today: Date = Calendar.current.startOfDay(for: .now)
        let opus: TokenRates = APIPricing.pricing(for: "claude-opus-5-5").pricing.standard
        let fable: TokenRates = APIPricing.pricing(for: "claude-fable-5-2").pricing.standard
        let sonnet: TokenRates = APIPricing.pricing(for: "claude-sonnet-5-5").pricing.standard
        var records: [TokenUsageRecord] = []
        let shop: [(reads: Int, output: Int)] = [(520_000, 6_000), (410_000, 4_500)]
        for (index, answer) in shop.enumerated() {
            let date: Date = today.addingTimeInterval(Double(-86_400 + 10 * 3_600 + index * 1_500))
            let counts: TokenCounts = TokenCounts(input: 12, output: answer.output, cacheWrite5m: 8_000, cacheRead: answer.reads)
            let cost: Double = TokenCosts(counts, at: fable).total
            records.append(TokenUsageRecord(date: date, model: "claude-fable-5-2", counts: counts, cost: cost,
                                            sessionID: "shop", projectKey: "-Users-me-shop-app", cwd: "/Users/me/shop-app"))
        }
        let unknownDate: Date = today.addingTimeInterval(Double(-3 * 86_400 + 9 * 3_600 + 1_800))
        let unknown: TokenCounts = TokenCounts(input: 20, output: 18_000, cacheWrite5m: 40_000, cacheRead: 950_000)
        let unknownCost: Double = TokenCosts(unknown, at: sonnet).total
        records.append(TokenUsageRecord(date: unknownDate, model: "claude-sonnet-9", counts: unknown, cost: unknownCost, isEstimate: true,
                                        sessionID: "website", projectKey: "-Users-me-website", cwd: "/Users/me/website"))
        let longName: String = "ein-projekt-mit-einem-wirklich-sehr-langen-ordnernamen"
        let longDate: Date = today.addingTimeInterval(Double(-4 * 86_400 + 16 * 3_600 + 1_080))
        let long: TokenCounts = TokenCounts(input: 8, output: 7_000, cacheWrite5m: 10_000, cacheRead: 700_000)
        let longCost: Double = TokenCosts(long, at: opus).total
        records.append(TokenUsageRecord(date: longDate, model: "claude-opus-5-5", counts: long, cost: longCost, sessionID: "long",
                                        projectKey: "-Users-me-\(longName)", cwd: "/Users/me/\(longName)"))
        // A conversation of two hours, read again with every answer.
        for step in 0..<40 {
            let date: Date = today.addingTimeInterval(Double(-2 * 86_400 + 14 * 3_600 + step * 180))
            let output: Int = 2_000 + (step * 397) % 3_000
            let counts: TokenCounts = TokenCounts(input: 6, output: output, cacheWrite5m: 4_000, cacheRead: 40_000 + step * 21_000)
            let cost: Double = TokenCosts(counts, at: opus).total
            records.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: counts, cost: cost,
                                            sessionID: "conversation", projectKey: "-Users-me-claude-ring", cwd: "/Users/me/claude-ring"))
        }
        let answers = ExpensiveAnswers(records: records, statistics: TokenStatistics(records: records))
        let folder = TemporaryFolder("statistics-answers")
        for answer in answers.top.prefix(2) {
            let session = try #require(answer.record.sessionID)
            let projectKey = try #require(answer.record.projectKey)
            let transcript = folder.url.appending(path: "\(projectKey)/\(session).jsonl")
            try FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: transcript)
        }
        try Self.write(ExpensiveAnswersSection(answers: answers, projects: [folder.url]).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-answers-narrow")
        try Self.write(ExpensiveAnswersSection(answers: answers, projects: [folder.url]).padding(20).frame(width: 720),
                       name: "statistics-answers")
    }

    /// The working time alone, two by two at the window's minimum width and
    /// in one row with the busiest day under the pointer, then in the window
    /// below the daily cost.
    @Test(.enabled(if: directory != nil))
    func `Render the working time of the statistics`() throws {
        let records = Self.workingTimeRecords()
        let statistics = TokenStatistics(records: records)
        let workingTime = WorkingTime(records: records, statistics: statistics)
        let projects = ProjectWorkingTime(workingTime: workingTime, statistics: statistics)
        try Self.write(WorkingTimeSection(workingTime: workingTime, projects: projects).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-working-time-narrow")
        let busiest = workingTime.daily.max { $0.seconds < $1.seconds }?.start
        try Self.write(WorkingTimeSection(workingTime: workingTime, projects: projects, initialSelection: busiest).padding(20)
            .frame(width: 720), name: "statistics-working-time")

        let settings = AppSettings(defaults: store.defaults)
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())"))
        tokens.showPreview(records: records)
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: UsageMonitor(settings: settings))
            .padding(20).frame(width: 720), name: "statistics-working-time-window")
    }

    /// The working time by project in four weeks of eight projects, two of
    /// them namesakes and one with a long folder name: at the window's
    /// minimum width with today's course, wider with the busiest day under
    /// the pointer, then one project alone without the list, and the window
    /// with the header's exports, wide and narrow. Built step by step for the
    /// CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the working time per project and a day's course`() throws {
        let records: [TokenUsageRecord] = Self.projectWorkingTimeRecords()
        let statistics = TokenStatistics(records: records)
        let workingTime = WorkingTime(records: records, statistics: statistics)
        let projects = ProjectWorkingTime(workingTime: workingTime, statistics: statistics)
        try Self.write(WorkingTimeSection(workingTime: workingTime, projects: projects).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-working-time-projects-narrow")
        let busiest: Date? = workingTime.daily.max { $0.seconds < $1.seconds }?.start
        try Self.write(WorkingTimeSection(workingTime: workingTime, projects: projects, initialSelection: busiest).padding(20)
            .frame(width: 720), name: "statistics-working-time-projects")

        let projectRecords: [TokenUsageRecord] = ProjectFilter.records(records, of: "-Users-me-claude-ring")
        let projectStatistics = TokenStatistics(records: projectRecords)
        let projectTime = WorkingTime(records: projectRecords, statistics: projectStatistics)
        let oneProject = ProjectWorkingTime(workingTime: projectTime, statistics: projectStatistics)
        try Self.write(WorkingTimeSection(workingTime: projectTime, projects: oneProject, showsProjects: false).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-working-time-one-project-narrow")

        let settings = AppSettings(defaults: store.defaults)
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())"))
        tokens.showPreview(records: records)
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: UsageMonitor(settings: settings))
            .padding(20).frame(width: 720), name: "statistics-working-time-projects-window")
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: UsageMonitor(settings: settings))
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-working-time-projects-window-narrow")
    }

    /// The note about a disturbance at Anthropic, and the settings for it and
    /// for finished Claude Code turns.
    @Test(.enabled(if: directory != nil))
    func `Render the Claude status note and its settings`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let response = try UsageAPIClient.makeDecoder().decode(UsageResponse.self, from: Data(#"""
        { "limits": [
            { "kind": "session", "percent": 13, "resets_at": "\#(Date.now.addingTimeInterval(8040).formatted(.iso8601))" },
            { "kind": "weekly_all", "percent": 64, "resets_at": "\#(Date.now.addingTimeInterval(300_000).formatted(.iso8601))" } ] }
        """#.utf8))
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: UsageSnapshot(
            response: response,
            credentials: .init(accessToken: "t", expiresAt: nil, subscriptionType: "max", rateLimitTier: "default_claude_max_5x")
        ))
        let sessions = ClaudeSessionStore(directory: FileManager.default.temporaryDirectory.appending(path: "none-\(UUID())"))
        let updater = AppUpdater(settings: settings, defaults: defaults)

        // As on 30 November 2026: a long incident about another product.
        let watched = AnthropicStatusStore()
        watched.showPreview(status: AnthropicStatus(indicator: .minor, incidents: [
            .init(id: "3vbyqgnswwxq", name: "Claude for Microsoft 365 add-in missing for some users",
                  phase: .monitoring, impact: .major, startedAt: .now.addingTimeInterval(-6 * 86_400)),
        ]))
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater,
                                        openSettings: {}, anthropicStatus: watched), name: "popover-status")

        let outage = AnthropicStatusStore()
        outage.showPreview(status: AnthropicStatus(indicator: .critical, incidents: [
            .init(id: "b", name: "Elevated errors on Claude Opus 5.5 and Claude Code",
                  phase: .investigating, impact: .critical, startedAt: .now),
            .init(id: "a", name: "Slow responses on claude.ai", phase: .identified, impact: .minor,
                  startedAt: .now.addingTimeInterval(-3_600)),
        ]))
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater,
                                        openSettings: {}, anthropicStatus: outage), name: "popover-status-outage")

        settings.notificationsEnabled = true
        let notifier = UsageNotifier(settings: settings, defaults: defaults, authorizationStatus: { .authorized })
        try Self.write(NotificationSettingsView(settings: settings, notifier: notifier).frame(width: 520),
                       name: "settings-notifications-enabled")
    }

    /// Claude's incidents at the end of the statistics on the afternoon of
    /// 1 December 2026: one going on, two at the same time, a notice without
    /// a duration and one that began before the 30 days, with the parts of
    /// Claude the page names. At the window's minimum width and wider; then
    /// loading, unreachable, without incidents, with an older answer when
    /// the page can't be reached and with a full list of the page; and in
    /// the window with a project chosen. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render Claude's incidents in the statistics`() throws {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "de_DE")
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15)))
        func time(_ day: Int, _ hour: Int, _ minute: Int, month: Int = 11) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
        }
        func incident(_ name: String, _ impact: AnthropicStatus.Indicator, from start: Date, to end: Date?,
                      _ components: [String] = []) -> IncidentHistory.Incident {
            IncidentHistory.Incident(id: name, name: name, impact: impact, start: start, end: end, components: components,
                                     link: AnthropicStatus.pageURL, updatedAt: end ?? start)
        }
        let api: String = "Claude API (api.anthropic.com)"
        var incidents: [IncidentHistory.Incident] = []
        incidents.append(incident("Elevated errors on Claude Opus 5.5 and Claude Code", .critical,
                                  from: now.addingTimeInterval(-50 * 60), to: nil, [api, "Claude Code"]))
        incidents.append(incident("Degraded performance for Claude Fable 5.2", .major, from: try time(27, 11, 34),
                                  to: try time(27, 11, 49), ["claude.ai", api, "Claude Code", "Claude Cowork"]))
        incidents.append(incident("Slow responses on claude.ai", .minor, from: try time(27, 11, 40), to: try time(27, 13, 10),
                                  ["claude.ai"]))
        incidents.append(incident("Elevated errors for multiple models", .operational, from: try time(25, 6, 32),
                                  to: try time(25, 6, 32)))
        incidents.append(incident("Elevated errors affecting the Google Docs connector", .minor, from: try time(18, 2, 13),
                                  to: try time(18, 2, 44), ["claude.ai"]))
        incidents.append(incident("Some users unable to sign in with Apple on claude.ai and the Claude iOS app", .major,
                                  from: try time(17, 19, 55), to: try time(17, 22, 51), ["claude.ai"]))
        incidents.append(incident("Claude Meetings auto-join limited on the Team plan", .minor, from: try time(16, 16, 10),
                                  to: try time(19, 3, 15)))
        incidents.append(incident("Claude for Microsoft 365 add-in missing for some users", .major,
                                  from: try time(28, 1, 10, month: 10), to: try time(3, 21, 45), ["claude.ai"]))

        let loaded = IncidentHistoryStore(now: { now })
        loaded.showPreview(incidents: incidents, fetchedAt: now)
        try Self.write(IncidentsSection(store: loaded).environment(\.calendar, calendar).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-incidents-narrow")
        try Self.write(IncidentsSection(store: loaded).environment(\.calendar, calendar).padding(20).frame(width: 720),
                       name: "statistics-incidents")

        let loading = IncidentHistoryStore(now: { now })
        loading.showPreview(incidents: nil, fetchedAt: now, isLoading: true)
        let unreachable = IncidentHistoryStore(now: { now })
        unreachable.showPreview(incidents: nil, fetchedAt: now, hasFailed: true)
        let calm = IncidentHistoryStore(now: { now })
        calm.showPreview(incidents: [], fetchedAt: now)
        let morning = IncidentHistoryStore(now: { now })
        morning.showPreview(incidents: Array(incidents.suffix(2)), fetchedAt: now.addingTimeInterval(-5 * 3_600), hasFailed: true)
        // Fifty incidents twelve hours apart reach back less than the 30 days.
        var fifty: [IncidentHistory.Incident] = []
        for index in 0..<IncidentHistory.listLimit {
            let end: Date = now.addingTimeInterval(Double(-index * 12 * 3_600))
            fifty.append(incident("Elevated errors on claude.ai (\(index))", index % 3 == 0 ? .major : .minor,
                                  from: end.addingTimeInterval(-1_800), to: end, ["claude.ai"]))
        }
        let full = IncidentHistoryStore(now: { now })
        full.showPreview(incidents: fifty, fetchedAt: now)
        let states = VStack(spacing: 16) {
            IncidentsSection(store: loading)
            IncidentsSection(store: unreachable)
            IncidentsSection(store: calm)
            IncidentsSection(store: morning)
            IncidentsSection(store: full)
        }
        try Self.write(states.environment(\.calendar, calendar).padding(20).frame(width: StatisticsView.minimumSize.width),
                       name: "statistics-incidents-states")

        // Last in the window, also with a project chosen.
        let settings = AppSettings(defaults: store.defaults)
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())"))
        tokens.showPreview(records: Self.statisticsRecords())
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: UsageMonitor(settings: settings),
                                         initialProject: "-Users-me-claude-ring", incidents: loaded)
            .padding(20).frame(width: 720), name: "statistics-incidents-window")
    }

    @Test(.enabled(if: directory != nil))
    func `Render update states in the general settings`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let notifier = UsageNotifier(settings: settings, defaults: defaults)
        let uninstaller = AppUninstaller(
            footprint: AppFootprint(home: FileManager.default.temporaryDirectory, bundleIdentifier: "test", executableName: "test"),
            hookInstaller: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"))),
            launchAtLogin: LaunchAtLogin(),
            notifier: notifier
        )

        let current = AppUpdater(settings: settings, defaults: defaults, currentVersion: AppVersion("1.0.0"))
        current.showPreview(release: nil, lastChecked: .now.addingTimeInterval(-7200))
        try Self.write(GeneralSettingsView(settings: settings, launchAtLogin: LaunchAtLogin(), uninstaller: uninstaller, updater: current)
            .frame(width: 520), name: "settings-general-current")

        let available = AppUpdater(settings: settings, defaults: defaults, currentVersion: AppVersion("1.0.0"))
        available.showPreview(release: Self.previewRelease)
        try Self.write(GeneralSettingsView(settings: settings, launchAtLogin: LaunchAtLogin(), uninstaller: uninstaller, updater: available)
            .frame(width: 520), name: "settings-general-update")
    }

    /// The costs and the countdowns, with the live preview and the note
    /// under the options.
    @Test(.enabled(if: directory != nil))
    func `Render cost and countdown in the menu bar settings`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let folder = TemporaryFolder("menubar-settings")
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 13, resetsAt: .now.addingTimeInterval(8_040)),
            weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: .now.addingTimeInterval(300_000)),
            scopedWeekly: [], breakdown: [], planName: nil
        ))
        let tokens = TokenUsageStore(directory: folder.url.appending(path: "none"))
        tokens.showPreview(records: [
            .init(date: .now, model: "claude-opus-5-5", counts: .init(output: 900_000), cost: 12.4),
        ])
        let sessions = ClaudeSessionStore(directory: folder.url.appending(path: "Sessions"))
        let installer = HookInstaller(paths: .init(home: folder.url))

        let values: [(String, MenuBarValue)] = [
            ("settings-menubar-cost", .costToday), ("settings-menubar-reset", .sessionReset),
            ("settings-menubar-session-cost", .sessionCost), ("settings-menubar-weekly-reset", .weeklyReset),
        ]
        for (name, value) in values {
            settings.menuBarValue = value
            try Self.write(MenuBarSettingsView(settings: settings, monitor: monitor, sessions: sessions, installer: installer, tokenUsage: tokens)
                .frame(width: 520), name: name)
        }
    }

    /// Today's working time as the menu bar's value, with the live preview
    /// and the note under the options: 79 minutes of answers up to now.
    @Test(.enabled(if: directory != nil))
    func `Render today's working time in the menu bar settings`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let folder = TemporaryFolder("menubar-working-time")
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 13, resetsAt: .now.addingTimeInterval(8_040)),
            weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: .now.addingTimeInterval(300_000)),
            scopedWeekly: [], breakdown: [], planName: nil
        ))
        let now: Date = Date.now
        var records: [TokenUsageRecord] = []
        for step in 0...20 {
            let date: Date = now.addingTimeInterval(Double(step - 20) * 237)
            records.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 20_000), cost: 0.4, sessionID: "main"))
        }
        let tokens = TokenUsageStore(directory: folder.url.appending(path: "none"))
        tokens.showPreview(records: records)
        let sessions = ClaudeSessionStore(directory: folder.url.appending(path: "Sessions"))
        let installer = HookInstaller(paths: .init(home: folder.url))

        settings.menuBarValue = .workingTimeToday
        try Self.write(MenuBarSettingsView(settings: settings, monitor: monitor, sessions: sessions, installer: installer, tokenUsage: tokens)
            .frame(width: 520), name: "settings-menubar-working-time")
    }

    /// The global shortcut while it works and while another app has it.
    @Test(.enabled(if: directory != nil))
    func `Render the keyboard shortcut in the general settings`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let folder = TemporaryFolder("hotkey-settings")
        let launchAtLogin = LaunchAtLogin(
            readStatus: { .notRegistered }, register: {}, unregister: {}, isAvailable: true, defaults: nil,
            build: "1.3.0 (31)", notificationCenter: NotificationCenter()
        )
        let uninstaller = AppUninstaller(
            footprint: AppFootprint(home: folder.url, bundleIdentifier: "test", executableName: "test"),
            hookInstaller: HookInstaller(paths: .init(home: folder.url)),
            launchAtLogin: launchAtLogin,
            notifier: UsageNotifier(settings: settings, defaults: defaults)
        )
        let updater = AppUpdater(settings: settings, defaults: defaults, currentVersion: AppVersion("1.3.0"))
        updater.showPreview(release: nil, lastChecked: .now.addingTimeInterval(-600))
        settings.opensWithHotKey = true

        let registrar = StubHotKeyRegistrar()
        let active = GlobalHotKey(registrar: registrar, isReservedBySystem: { _ in false })
        active.update(.controlOptionCommandC)
        try Self.write(GeneralSettingsView(settings: settings, launchAtLogin: launchAtLogin, uninstaller: uninstaller, updater: updater,
                                           hotKey: active).frame(width: 520), name: "settings-general-hotkey")

        registrar.taken = [.controlOptionCommandU]
        let taken = GlobalHotKey(registrar: registrar, isReservedBySystem: { _ in false })
        taken.update(.controlOptionCommandU)
        settings.hotKey = .controlOptionCommandU
        try Self.write(GeneralSettingsView(settings: settings, launchAtLogin: launchAtLogin, uninstaller: uninstaller, updater: updater,
                                           hotKey: taken).frame(width: 520), name: "settings-general-hotkey-taken")
    }

    @Test(.enabled(if: directory != nil))
    func `Render welcome window states`() throws {
        let folder = TemporaryFolder("welcome-snapshots")
        let installer = HookInstaller(paths: .init(home: folder.url))

        let start = WelcomeModel(installer: installer, launchAtLogin: LaunchAtLogin(), needsMove: true)
        start.showPreview(login: .signedOut)
        try Self.write(WelcomeView(model: start, finish: {}, later: {}), name: "welcome-start")

        let missing = WelcomeModel(installer: installer, launchAtLogin: LaunchAtLogin(), needsMove: false)
        missing.showPreview(login: .claudeCodeMissing, iconIsHidden: true)
        missing.setsUpStatusDot = false
        missing.opensAtLogin = false
        try Self.write(WelcomeView(model: missing, finish: {}, later: {}), name: "welcome-missing-hidden")

        let settingsFile = folder.url.appending(path: ".claude/settings.json")
        try FileManager.default.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: settingsFile)
        installer.install()
        let done = WelcomeModel(installer: installer, launchAtLogin: LaunchAtLogin(), needsMove: false)
        done.showPreview(login: .signedIn)
        try Self.write(WelcomeView(model: done, finish: {}, later: {}), name: "welcome-done")
    }

    @Test(.enabled(if: directory != nil))
    func `Render the window after an update`() throws {
        let changelog = Changelog.bundled
        for (name, from, to) in [
            ("whats-new", "1.2.3", "1.2.4"),
            ("whats-new-skipped", "1.1.0", "1.2.4"),
            ("whats-new-1.3.0", "1.2.5", "1.3.0"),
        ] {
            let releases = changelog.releases(after: AppVersion(from), upTo: AppVersion(to)!)
            try Self.write(WhatsNewView(
                version: AppVersion(to)!, previous: AppVersion(from), releases: releases,
                notesHeight: WhatsNewView.notesHeight(for: releases), close: {}
            ), name: name)
        }
    }

    /// One project chosen, wide and at the window's minimum width: the cards
    /// from the transcripts show only its answers and the subtitle names it.
    /// The projects, the subscription and the daily totals' months and weeks
    /// stay out; the limits' history stays. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the statistics of one project`() throws {
        let settings = AppSettings(defaults: store.defaults)
        // A day of five-hour sessions, each filling up to 70 %.
        let history = UsageHistory(defaults: nil)
        let now: Date = .now
        let window: TimeInterval = 5 * 3_600
        var date: Date = now.addingTimeInterval(-24 * 3_600)
        while date <= now {
            let windowsAhead: Double = (now.addingTimeInterval(3_600).timeIntervalSince(date) / window).rounded(.down)
            let reset: Date = now.addingTimeInterval(3_600 - windowsAhead * window)
            let elapsed: TimeInterval = date.timeIntervalSince(reset.addingTimeInterval(-window))
            let session = UsageWindowInfo(id: "session", usedPercent: elapsed / window * 70, resetsAt: reset)
            let weekly = UsageWindowInfo(id: "weekly", usedPercent: 64 - now.timeIntervalSince(date) / 3_600 * 0.8,
                                         resetsAt: now.addingTimeInterval(300_000))
            history.record(UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil), at: date)
            date.addTimeInterval(900)
        }
        let monitor = UsageMonitor(settings: settings, history: history)
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())"))
        tokens.showPreview(records: Self.statisticsRecords())
        let ledger = CostLedger(fileURL: nil)
        let today: Date = Calendar.current.startOfDay(for: now)
        var ledgerRecords: [TokenUsageRecord] = []
        for offset in 0..<60 {
            let day: Date = today.addingTimeInterval(Double(offset) * -86_400 + 43_200)
            ledgerRecords.append(TokenUsageRecord(date: day, model: "claude-opus-5-5", counts: TokenCounts(output: 4_000_000), cost: 30))
        }
        ledger.update(from: ledgerRecords, coveredSince: today.addingTimeInterval(-61 * 86_400))

        let project = "-Users-me-claude-ring"
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger,
                                         initialProject: project)
            .padding(20).frame(width: 720), name: "statistics-project")
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger,
                                         initialProject: project)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-project-narrow")

        // A long folder name: the menu keeps to its width, the subtitle wraps.
        let longName = "ein-projekt-mit-einem-wirklich-sehr-langen-ordnernamen"
        var records: [TokenUsageRecord] = Self.statisticsRecords()
        records.append(TokenUsageRecord(date: today.addingTimeInterval(36_000), model: "claude-opus-5-5",
                                        counts: TokenCounts(output: 900_000), cost: 12, sessionID: "long",
                                        projectKey: "-Users-me-\(longName)", cwd: "/Users/me/\(longName)"))
        tokens.showPreview(records: records)
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger,
                                         initialProject: "-Users-me-\(longName)")
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-project-long-name-narrow")
    }

    /// The cost per git branch in the busy month of the other renders: main
    /// in most projects with feature and fix branches beside it, a long branch
    /// name, and projects outside a repository without one. For all projects
    /// each branch is named with its project, at the window's minimum width
    /// and wider, then in the window after the projects; one project's
    /// branches stand alone. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the branches of the statistics`() throws {
        let longBranch: String = "feature/eine-sehr-lange-beschreibung-fuer-die-kostenstatistik"
        let branches: [String: [String?]] = [
            "-Users-me-claude-ring": ["main", "feature/branch-costs", "main", nil, "fix/menu-bar-flicker", "release/1.3.1", longBranch],
            "-Users-me-Ticketverkauf": ["main", "develop"],
            "-Users-me-shop-app": ["main", "feature/checkout"],
            "-Users-me-logiclogistic": ["main"],
            "-Users-me-website": ["main"],
        ]
        var records: [TokenUsageRecord] = Self.statisticsRecords()
        for index in records.indices {
            let key: String = records[index].projectKey ?? ""
            guard let names: [String?] = branches[key] else { continue }
            records[index].gitBranch = names[index % names.count]
        }
        let statistics = TokenStatistics(records: records)
        let all = BranchCosts(records: records, statistics: statistics, namesProjects: true)
        try Self.write(BranchesSection(branches: all).padding(20).frame(width: StatisticsView.minimumSize.width),
                       name: "statistics-branches-narrow")
        try Self.write(BranchesSection(branches: all).padding(20).frame(width: 720), name: "statistics-branches")

        let projectRecords: [TokenUsageRecord] = ProjectFilter.records(records, of: "-Users-me-claude-ring")
        let project = BranchCosts(records: projectRecords, statistics: TokenStatistics(records: projectRecords), namesProjects: false)
        try Self.write(BranchesSection(branches: project).padding(20).frame(width: StatisticsView.minimumSize.width),
                       name: "statistics-branches-project-narrow")

        let settings = AppSettings(defaults: store.defaults)
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())"))
        tokens.showPreview(records: records)
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: UsageMonitor(settings: settings))
            .padding(20).frame(width: 720), name: "statistics-branches-window")
    }

    /// The picture the header shares: for all projects, for one project,
    /// and with long folder names, which give way in the middle. The card is
    /// always light, so both halves look the same; the PNG as shared is
    /// written beside them. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the statistics as a picture to share`() async throws {
        let directory: String = try #require(Self.directory)
        let records: [TokenUsageRecord] = Self.statisticsRecords() + Self.workingTimeRecords()
        let statistics = TokenStatistics(records: records)
        let workingTime = WorkingTime(records: records, statistics: statistics)
        let all = ShareCardContent(statistics: statistics, workingTime: workingTime, projectName: nil)
        try Self.write(ShareCard(content: all), name: "statistics-share-card")
        let png: Data = try #require(await ShareCard.pngData(all))
        try png.write(to: URL(filePath: directory).appending(path: "statistics-share-card-rendered.png"))

        let projectRecords: [TokenUsageRecord] = ProjectFilter.records(records, of: "-Users-me-claude-ring")
        let projectStatistics = TokenStatistics(records: projectRecords)
        let projectTime = WorkingTime(records: projectRecords, statistics: projectStatistics)
        let project = ShareCardContent(statistics: projectStatistics, workingTime: projectTime, projectName: "claude-ring")
        try Self.write(ShareCard(content: project), name: "statistics-share-card-project")

        let longName = "ein-projekt-mit-einem-wirklich-sehr-langen-ordnernamen"
        var long: ShareCardContent = all
        long.topProject?.name = longName
        try Self.write(ShareCard(content: long), name: "statistics-share-card-long-name")
        var longProject: ShareCardContent = project
        longProject.projectName = longName
        try Self.write(ShareCard(content: longProject), name: "statistics-share-card-project-long-name")
    }

    /// The PDF report of the busy month with branches, every page for all
    /// projects, then the first page of one project, which leaves the
    /// projects out. The pages are always light, so both halves look the
    /// same; the PDF and its pages as drawn from it are written beside them.
    /// Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the statistics as a PDF report`() throws {
        let folder: URL = try URL(filePath: #require(Self.directory))
        var records: [TokenUsageRecord] = Self.statisticsRecords() + Self.workingTimeRecords()
        for index in records.indices where index % 3 != 0 {
            records[index].gitBranch = index % 2 == 0 ? "main" : "feature/pdf-report"
        }
        let statistics = TokenStatistics(records: records)
        let report = StatisticsReport(records: records, statistics: statistics, projectName: nil, planName: "Max 5x", created: .now)
        let pages: [StatisticsReportLayout.Page] = StatisticsReportLayout(report: report).pages
        for (index, page) in pages.enumerated() {
            try Self.write(StatisticsReportPage(report: report, page: page, number: index + 1, count: pages.count),
                           name: "statistics-report-\(index + 1)")
        }

        let pdf: Data = try StatisticsReportPDF.data(report)
        try pdf.write(to: folder.appending(path: "statistics-report.pdf"))
        let document: PDFDocument = try #require(PDFDocument(data: pdf))
        for index in 0..<document.pageCount {
            let page: PDFPage = try #require(document.page(at: index))
            let image: NSImage = page.thumbnail(of: NSSize(width: 1_191, height: 1_684), for: .mediaBox)
            let png: Data = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?
                .representation(using: .png, properties: [:]))
            try png.write(to: folder.appending(path: "statistics-report-pdf-\(index + 1).png"))
        }

        let projectRecords: [TokenUsageRecord] = ProjectFilter.records(records, of: "-Users-me-claude-ring")
        let projectStatistics = TokenStatistics(records: projectRecords)
        let project = StatisticsReport(records: projectRecords, statistics: projectStatistics, projectName: "claude-ring",
                                       planName: nil, created: .now)
        let projectPages: [StatisticsReportLayout.Page] = StatisticsReportLayout(report: project).pages
        let projectFirst: StatisticsReportLayout.Page = try #require(projectPages.first)
        try Self.write(StatisticsReportPage(report: project, page: projectFirst, number: 1, count: projectPages.count),
                       name: "statistics-report-project")
    }

    /// Wide and at the window's minimum width with a day under the pointer,
    /// then without data and while the first scan runs. The daily costs end
    /// with the date of the prices and the link to Anthropic's pricing page.
    @Test(.enabled(if: directory != nil))
    func `Render the statistics window`() throws {
        let settings = AppSettings(defaults: store.defaults)
        // A day of steadily growing session and weekly use, for the history card.
        let history = UsageHistory(defaults: nil)
        let now = Date.now
        var date = now.addingTimeInterval(-24 * 3_600)
        let window: TimeInterval = 5 * 3_600
        while date <= now {
            // Five-hour sessions ending an hour from now, each filling up to 70 %.
            let windowsAhead = ((now.addingTimeInterval(3_600)).timeIntervalSince(date) / window).rounded(.down)
            let reset = now.addingTimeInterval(3_600 - windowsAhead * window)
            let elapsed = date.timeIntervalSince(reset.addingTimeInterval(-window))
            history.record(UsageSnapshot(
                session: UsageWindowInfo(id: "session", usedPercent: elapsed / window * 70, resetsAt: reset),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64 - now.timeIntervalSince(date) / 3_600 * 0.8,
                                        resetsAt: now.addingTimeInterval(300_000)),
                scopedWeekly: [], breakdown: [], planName: nil
            ), at: date)
            date.addTimeInterval(900)
        }
        let monitor = UsageMonitor(settings: settings, history: history)
        // Max 5x suggests its list price of 100 dollars. The windows end the
        // history, so that its card shows their forecasts.
        let response = UsageResponse(
            fiveHour: UsageWindow(utilization: 56, resetsAt: now.addingTimeInterval(3_600)),
            sevenDay: UsageWindow(utilization: 64, resetsAt: now.addingTimeInterval(300_000)),
            limits: []
        )
        monitor.showPreview(snapshot: UsageSnapshot(
            response: response,
            credentials: .init(accessToken: "t", expiresAt: nil, subscriptionType: "max", rateLimitTier: "default_claude_max_5x")
        ))
        let none = FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())")
        let tokens = TokenUsageStore(directory: none)
        tokens.showPreview(records: Self.statisticsRecords())
        // Five months of daily totals for the months and weeks cards.
        // Built step by step: as one expression it took the CI's compiler too long.
        let ledger = CostLedger(fileURL: nil)
        let today: Date = Calendar.current.startOfDay(for: .now)
        var ledgerRecords: [TokenUsageRecord] = []
        for offset in 0..<150 {
            let date: Date = today.addingTimeInterval(Double(offset) * -86_400 + 43_200)
            let tokens: Int = 4_000_000 + offset * 20_000
            let cost: Double = 20 + Double((offset * 7) % 30)
            ledgerRecords.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: tokens), cost: cost))
        }
        ledger.update(from: ledgerRecords, coveredSince: today.addingTimeInterval(-151 * 86_400))
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger).padding(20)
            .frame(width: 720), name: "statistics")
        // The weeks alone at the window's minimum width, with their changes;
        // the oldest of them is known from its third day on.
        let thisWeek: Date = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? today
        let partWeek: Date = Calendar.current.date(byAdding: .day, value: -7 * 7 + 1, to: thisWeek) ?? today
        let recent = CostLedger(fileURL: nil)
        recent.update(from: ledgerRecords, coveredSince: partWeek)
        let recentComparisons: [Date: WeekComparison] = recent.weekComparisons { span in
            ledgerRecords.filter { span.contains($0.date) }.reduce(0) { $0 + $1.cost }
        }
        try Self.write(WeeksSection(weeks: recent.weeks(), comparisons: recentComparisons).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-weeks-narrow")

        settings.monthlyPlanPrice = 200
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: .now))
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, selectedDay: twoDaysAgo)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-narrow")
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, selectedDay: twoDaysAgo,
                                         grouping: .project)
            .padding(20).frame(width: 720), name: "statistics-by-project")

        let empty = TokenUsageStore(directory: none)
        empty.showPreview(records: [])
        try Self.write(StatisticsContent(tokenUsage: empty, settings: settings, monitor: monitor).padding(20).frame(width: 720),
                       name: "statistics-empty")
        try Self.write(StatisticsContent(tokenUsage: TokenUsageStore(directory: none), settings: settings, monitor: monitor)
            .padding(20).frame(width: 720), name: "statistics-loading")
    }

    /// The last 7 days, chosen in the header: wide with the daily totals and
    /// the limits, whose cards keep their spans, then at the window's minimum
    /// width with a day under the pointer and with a project chosen, where the
    /// switch moves below the project menu, and without answers in the 7 days.
    /// Last the picture to share and the report's first page of the 7 days.
    /// Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the statistics for the last 7 days`() throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.statisticsPeriod = .sevenDays
        settings.monthlyPlanPrice = 200
        // A day of the limits, for their history.
        let history = UsageHistory(defaults: nil)
        let now: Date = .now
        for quarter in 0..<96 {
            let date: Date = now.addingTimeInterval(Double(quarter - 96) * 900)
            let session = UsageWindowInfo(id: "session", usedPercent: Double(quarter % 20) * 3.5, resetsAt: now.addingTimeInterval(3_600))
            let weekly = UsageWindowInfo(id: "weekly", usedPercent: 45 + Double(quarter) * 0.2, resetsAt: now.addingTimeInterval(300_000))
            history.record(UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil), at: date)
        }
        let monitor = UsageMonitor(settings: settings, history: history)
        let records: [TokenUsageRecord] = Self.statisticsRecords() + Self.workingTimeRecords()
        let none: URL = FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())")
        let tokens = TokenUsageStore(directory: none)
        tokens.showPreview(records: records)
        let ledger = CostLedger(fileURL: nil)
        let today: Date = Calendar.current.startOfDay(for: now)
        var ledgerRecords: [TokenUsageRecord] = []
        for offset in (0..<60).reversed() {
            let day: Date = today.addingTimeInterval(Double(offset) * -86_400 + 43_200)
            ledgerRecords.append(TokenUsageRecord(date: day, model: "claude-opus-5-5", counts: TokenCounts(output: 4_000_000), cost: 30))
        }
        ledger.update(from: ledgerRecords, coveredSince: today.addingTimeInterval(-61 * 86_400))

        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger)
            .padding(20).frame(width: 720), name: "statistics-7-days")
        let twoDaysAgo: Date? = Calendar.current.date(byAdding: .day, value: -2, to: today)
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, selectedDay: twoDaysAgo)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-7-days-narrow")
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, initialProject: "-Users-me-claude-ring")
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-7-days-project-narrow")

        // Answers only before the 7 days: the switch stays, to show them.
        let older = TokenUsageStore(directory: none)
        let olderRecords: [TokenUsageRecord] = records.filter { $0.date < today.addingTimeInterval(-8 * 86_400) }
        older.showPreview(records: olderRecords)
        try Self.write(StatisticsContent(tokenUsage: older, settings: settings, monitor: monitor)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-7-days-empty-narrow")

        let statistics = TokenStatistics(records: records, dayCount: StatisticsPeriod.sevenDays.dayCount)
        let workingTime = WorkingTime(records: records, statistics: statistics)
        try Self.write(ShareCard(content: ShareCardContent(statistics: statistics, workingTime: workingTime, projectName: nil)),
                       name: "statistics-7-days-share-card")
        let report = StatisticsReport(records: records, statistics: statistics, projectName: nil, planName: "Max 5x", created: now)
        let pages: [StatisticsReportLayout.Page] = StatisticsReportLayout(report: report).pages
        let first: StatisticsReportLayout.Page = try #require(pages.first)
        try Self.write(StatisticsReportPage(report: report, page: first, number: 1, count: pages.count),
                       name: "statistics-7-days-report")
    }

    /// The window with some cards hidden in its menu „Karten“, which sits
    /// beside the project picker: the months, the year overview, the
    /// projects, what-if and the most expensive answers stay out without a
    /// gap, wide and at the window's minimum width. Built step by step for
    /// the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the statistics with some cards hidden`() throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.hiddenStatisticsCards = [.months, .yearOverview, .projects, .whatIf, .expensiveAnswers]
        // A day of the limits, for their history.
        let history = UsageHistory(defaults: nil)
        let now: Date = .now
        for quarter in 0..<96 {
            let date: Date = now.addingTimeInterval(Double(quarter - 96) * 900)
            let session = UsageWindowInfo(id: "session", usedPercent: Double(quarter % 20) * 3.5, resetsAt: now.addingTimeInterval(3_600))
            let weekly = UsageWindowInfo(id: "weekly", usedPercent: 45 + Double(quarter) * 0.2, resetsAt: now.addingTimeInterval(300_000))
            history.record(UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil), at: date)
        }
        let monitor = UsageMonitor(settings: settings, history: history)
        let tokens = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "statistics-\(UUID())"))
        tokens.showPreview(records: Self.statisticsRecords())
        let ledger = CostLedger(fileURL: nil)
        let today: Date = Calendar.current.startOfDay(for: now)
        var ledgerRecords: [TokenUsageRecord] = []
        for offset in (0..<60).reversed() {
            let day: Date = today.addingTimeInterval(Double(offset) * -86_400 + 43_200)
            ledgerRecords.append(TokenUsageRecord(date: day, model: "claude-opus-5-5", counts: TokenCounts(output: 4_000_000), cost: 30))
        }
        ledger.update(from: ledgerRecords, coveredSince: today.addingTimeInterval(-61 * 86_400))

        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger)
            .padding(20).frame(width: 720), name: "statistics-cards-hidden")
        try Self.write(StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-cards-hidden-narrow")
    }

    /// The daily cost by kind of token in the busy month of the other
    /// renders, priced by its tokens like the transcripts, now and then in
    /// fast mode or with US-only inference: wide and at the window's minimum
    /// width with a day of fast mode under the pointer, then for one project,
    /// whose switch offers no projects. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the daily cost by kind of token`() throws {
        let calendar: Calendar = .current
        let today: Date = calendar.startOfDay(for: .now)
        var records: [TokenUsageRecord] = Self.statisticsRecords()
        for index in records.indices {
            let pricing: ModelPricing = APIPricing.pricing(for: records[index].model).pricing
            let listPrice: Double = TokenCosts(records[index], pricing: pricing).total
            let day: Date = calendar.startOfDay(for: records[index].date)
            let daysAgo: Int = calendar.dateComponents([.day], from: day, to: today).day ?? 0
            // Fast mode costs twice the list prices with Opus 5.5, US-only inference 1.1 times them.
            let isFast: Bool = records[index].model == "claude-opus-5-5" && daysAgo % 6 == 2
            let fastFactor: Double = isFast ? 2 : 1
            let regionFactor: Double = daysAgo % 4 == 0 ? APIPricing.usInferenceFactor : 1
            records[index].cost = listPrice * fastFactor * regionFactor
        }
        let twoDaysAgo: Date? = calendar.date(byAdding: .day, value: -2, to: today)
        let statistics = TokenStatistics(records: records)
        let chart = DailyCostChart(statistics: statistics)
        try Self.write(DailyCostSection(statistics: statistics, records: records, chart: chart, initialSelection: twoDaysAgo,
                                        grouping: .kind)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-daily-cost-kind-narrow")
        try Self.write(DailyCostSection(statistics: statistics, records: records, chart: chart, initialSelection: twoDaysAgo,
                                        grouping: .kind)
            .padding(20).frame(width: 720), name: "statistics-daily-cost-kind")

        let projectRecords: [TokenUsageRecord] = ProjectFilter.records(records, of: "-Users-me-claude-ring")
        let projectStatistics = TokenStatistics(records: projectRecords)
        let projectChart = DailyCostChart(statistics: projectStatistics)
        try Self.write(DailyCostSection(statistics: projectStatistics, records: projectRecords, chart: projectChart,
                                        initialSelection: twoDaysAgo, grouping: .kind)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-daily-cost-kind-project-narrow")
    }

    /// The built-in list prices as the popover of "Eingebaute Preise" below
    /// the daily cost shows them, in full and scrolling on a low screen.
    @Test(.enabled(if: directory != nil))
    func `Render the built-in prices`() throws {
        try Self.write(PriceListView(list: PriceList()), name: "statistics-price-list")
        try Self.write(PriceListPopover(maxHeight: 420), name: "statistics-price-list-low-screen")
    }

    /// The months card on the afternoon of 20 November: the running month
    /// shows what it comes to at its pace so far below its name, at the
    /// window's minimum width and wider. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the running month's projection in the statistics`() throws {
        let calendar: Calendar = .current
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15)))
        let today: Date = calendar.startOfDay(for: now)
        var records: [TokenUsageRecord] = []
        for offset in (0..<150).reversed() {
            let date: Date = today.addingTimeInterval(Double(offset) * -86_400 + 43_200)
            let tokens: Int = 4_000_000 + offset * 20_000
            let cost: Double = 20 + Double((offset * 7) % 30)
            records.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: tokens), cost: cost))
        }
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: today.addingTimeInterval(-151 * 86_400), now: now, calendar: calendar)
        let months: [CostLedger.Month] = ledger.months(now: now, calendar: calendar)
        let coveredSince: Date? = ledger.coveredSinceDate(calendar: calendar)
        try Self.write(MonthsSection(months: months, coveredSince: coveredSince, now: now).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-months-projection-narrow")
        try Self.write(MonthsSection(months: months, coveredSince: coveredSince, now: now).padding(20).frame(width: 720),
                       name: "statistics-months-projection")
    }

    /// The months card on the afternoon of 20 November, each month with its
    /// change against the month before: the running one against October up
    /// to the 20th at this time, a quiet August at -100 %, none for the
    /// September after it, for the oldest month, known from its 12th on, and
    /// for the month after that one. At the window's minimum width and wider.
    /// Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the month comparisons in the statistics`() throws {
        let calendar: Calendar = .current
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15)))
        let today: Date = calendar.startOfDay(for: now)
        let thisMonth: Date = try #require(calendar.dateInterval(of: .month, for: now)?.start)
        // The months by how many lie between them and this one, busier or quieter.
        let pace: [Double] = [1.15, 1.0, 0.8, 0, 1.2, 1.0, 0.9, 1.0]
        var records: [TokenUsageRecord] = []
        for offset in (0..<225).reversed() {
            let day: Date = try #require(calendar.date(byAdding: .day, value: -offset, to: today))
            let month: Date = try #require(calendar.dateInterval(of: .month, for: day)?.start)
            let monthsAgo: Int = calendar.dateComponents([.month], from: month, to: thisMonth).month ?? 0
            let factor: Double = monthsAgo < pace.count ? pace[monthsAgo] : 1
            guard factor > 0 else { continue }
            let cost: Double = factor * Double(14 + (offset * 7) % 23)
            let tokens: Int = Int(cost * 150_000)
            let date: Date = day.addingTimeInterval(offset == 0 ? 36_000 : 43_200)
            records.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: tokens), cost: cost))
        }
        let coveredSince: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 11, hour: 12)))
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: coveredSince, now: now, calendar: calendar)
        let months: [CostLedger.Month] = ledger.months(now: now, calendar: calendar)
        let comparisons: [Date: WeekComparison] = ledger.monthComparisons(now: now, calendar: calendar) { span in
            records.filter { span.contains($0.date) }.reduce(0) { $0 + $1.cost }
        }
        let firstDay: Date? = ledger.coveredSinceDate(calendar: calendar)
        try Self.write(MonthsSection(months: months, coveredSince: firstDay, comparisons: comparisons, now: now).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-months-comparison-narrow")
        try Self.write(MonthsSection(months: months, coveredSince: firstDay, comparisons: comparisons, now: now).padding(20)
            .frame(width: 720), name: "statistics-months-comparison")
    }

    /// The year overview on the afternoon of Tuesday 1 December 2026: busy
    /// weekdays, quieter weekends, a day off now and then, one very expensive
    /// day, nothing collected before February and a stretch in May Claude
    /// Ring didn't run. At the window's minimum width, wider with the
    /// expensive day under the pointer, and at its widest with weeks from
    /// Sunday and a day in May under the pointer. Built step by step for the
    /// CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the year overview in the statistics`() throws {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "de_DE")
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15)))
        let today: Date = calendar.startOfDay(for: now)
        var records: [TokenUsageRecord] = []
        for offset in (0..<330).reversed() {
            guard let day: Date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekday: Int = calendar.component(.weekday, from: day)
            let isWeekend: Bool = weekday == 1 || weekday == 7
            if offset % 13 == 5 || (isWeekend && offset % 3 != 0) { continue }
            var cost: Double = (isWeekend ? 4 : 14) + Double((offset * 37) % 45)
            if offset == 45 {
                cost = 420
            }
            let date: Date = day.addingTimeInterval(10 * 3_600)
            records.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: Int(cost * 20_000)), cost: cost))
        }
        let ledger = CostLedger(fileURL: nil)
        let february: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 1)))
        let endOfApril: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 30, hour: 23)))
        let june: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1)))
        ledger.update(from: records, coveredSince: february, now: endOfApril, calendar: calendar)
        ledger.update(from: records, coveredSince: june, now: now, calendar: calendar)
        let days: [String: CostLedger.Day] = ledger.days
        let coveredSince: Date? = ledger.coveredSinceDate(calendar: calendar)

        try Self.write(YearOverviewSection(days: days, coveredSince: coveredSince, now: now)
            .environment(\.calendar, calendar)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-year-narrow")
        let expensive: Date? = calendar.date(byAdding: .day, value: -45, to: today)
        try Self.write(YearOverviewSection(days: days, coveredSince: coveredSince, now: now, initialSelection: expensive)
            .environment(\.calendar, calendar)
            .padding(20).frame(width: 720), name: "statistics-year")
        var sundays: Calendar = calendar
        sundays.firstWeekday = 1
        sundays.minimumDaysInFirstWeek = 1
        let notCollected: Date? = calendar.date(from: DateComponents(year: 2026, month: 5, day: 15))
        try Self.write(YearOverviewSection(days: days, coveredSince: coveredSince, now: now, initialSelection: notCollected)
            .environment(\.calendar, sundays)
            .padding(20).frame(width: 880), name: "statistics-year-sundays")
    }

    /// The year overview on Tuesday 1 December 2026 with the daily totals of
    /// the weekdays since 28 October 2025, before the calendar's first week:
    /// the total names its first day with the year. At the window's minimum
    /// width and wider. Built step by step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the year overview's total over more than a year`() throws {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "de_DE")
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15)))
        let today: Date = calendar.startOfDay(for: now)
        var records: [TokenUsageRecord] = []
        for offset in (0..<400).reversed() {
            guard let day: Date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekday: Int = calendar.component(.weekday, from: day)
            if weekday == 1 || weekday == 7 { continue }
            let cost: Double = 12 + Double((offset * 29) % 41)
            let tokens: Int = Int(cost * 20_000)
            let date: Date = day.addingTimeInterval(11 * 3_600)
            records.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: tokens), cost: cost))
        }
        let coveredSince: Date = try #require(calendar.date(from: DateComponents(year: 2025, month: 10, day: 27, hour: 12)))
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: coveredSince, now: now, calendar: calendar)
        let days: [String: CostLedger.Day] = ledger.days
        let firstDay: Date? = ledger.coveredSinceDate(calendar: calendar)

        try Self.write(YearOverviewSection(days: days, coveredSince: firstDay, now: now)
            .environment(\.calendar, calendar)
            .padding(20).frame(width: StatisticsView.minimumSize.width), name: "statistics-year-total-narrow")
        try Self.write(YearOverviewSection(days: days, coveredSince: firstDay, now: now)
            .environment(\.calendar, calendar)
            .padding(20).frame(width: 720), name: "statistics-year-total")
    }

    /// The weeks card on the afternoon of Wednesday 25 November, each week
    /// with its change against the week before: the running one against the
    /// first three days of it, a quiet week at -100 %, none for the week after
    /// it, for the oldest week, known from its fourth day on, and for the week
    /// after that one. At the window's minimum width and wider. Built step by
    /// step for the CI's compiler.
    @Test(.enabled(if: directory != nil))
    func `Render the week comparisons in the statistics`() throws {
        let calendar: Calendar = .current
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 15)))
        let today: Date = calendar.startOfDay(for: now)
        let thisWeek: Date = try #require(calendar.dateInterval(of: .weekOfYear, for: now)?.start)
        // The weeks by how many lie between them and this one, busier or quieter.
        let pace: [Double] = [1.3, 1.0, 1.4, 1.1, 0, 0.9, 1.2, 1.0]
        var records: [TokenUsageRecord] = []
        for offset in (0..<60).reversed() {
            let day: Date = try #require(calendar.date(byAdding: .day, value: -offset, to: today))
            let week: Date = try #require(calendar.dateInterval(of: .weekOfYear, for: day)?.start)
            let weeksAgo: Int = (calendar.dateComponents([.day], from: week, to: thisWeek).day ?? 0) / 7
            let factor: Double = weeksAgo < pace.count ? pace[weeksAgo] : 1
            guard factor > 0 else { continue }
            let cost: Double = factor * Double(12 + (offset * 7) % 23)
            let tokens: Int = Int(cost * 150_000)
            let date: Date = day.addingTimeInterval(offset == 0 ? 36_000 : 43_200)
            records.append(TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: tokens), cost: cost))
        }
        let firstDay: Date = try #require(calendar.date(byAdding: .day, value: -7 * 7 + 2, to: thisWeek))
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: firstDay, now: now, calendar: calendar)
        let weeks: [CostLedger.Week] = ledger.weeks(now: now, calendar: calendar)
        let comparisons: [Date: WeekComparison] = ledger.weekComparisons(now: now, calendar: calendar) { span in
            records.filter { span.contains($0.date) }.reduce(0) { $0 + $1.cost }
        }
        try Self.write(WeeksSection(weeks: weeks, comparisons: comparisons, now: now).padding(20)
            .frame(width: StatisticsView.minimumSize.width), name: "statistics-weeks-comparison-narrow")
        try Self.write(WeeksSection(weeks: weeks, comparisons: comparisons, now: now).padding(20).frame(width: 720),
                       name: "statistics-weeks-comparison")
    }

    /// 30 days of a busy month: lighter Sundays, a main model with a few
    /// others, eight projects and an unknown model with an estimated price.
    private static func statisticsRecords(now: Date = .now) -> [TokenUsageRecord] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let projects = ["claude-ring", "Ticketverkauf", "shop-app", "logiclogistic", "dotfiles", "website", "notes", "experiments"]
        let models: [(id: String, dollars: Double)] = [
            ("claude-opus-5-5", 42), ("claude-fable-5-2", 18), ("claude-sonnet-5-5", 6), ("claude-haiku-5-5", 0.6),
            ("claude-opus-5", 3), ("claude-sonnet-9", 1.2),
        ]
        var records: [TokenUsageRecord] = []
        for offset in 0..<30 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let isSunday = calendar.component(.weekday, from: day) == 1
            let intensity = (isSunday ? 0.15 : 0.55) + Double((offset * 7) % 11) / 12
            for (index, model) in models.enumerated() where index == 0 || (offset + index) % (index + 1) != 0 {
                let project = projects[[0, 0, 1, 0, 2, 1, 3, 0, 4, 5, 6, 7][(offset * 5 + index) % 12]]
                let cost = model.dollars * intensity
                records.append(TokenUsageRecord(
                    date: day.addingTimeInterval(Double(9 * 3_600 + index * 1_800)), model: model.id,
                    counts: TokenCounts(
                        input: Int(cost * 900), output: Int(cost * 9_000), cacheWrite5m: Int(cost * 35_000),
                        cacheWrite1h: Int(cost * 9_000), cacheRead: Int(cost * 1_400_000)
                    ),
                    cost: cost, isEstimate: model.id == "claude-sonnet-9", sessionID: "\(offset)-\(project)",
                    projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)", isSidechain: index == 3
                ))
            }
        }
        return records
    }

    /// Four weeks of work in bursts of answers a minute or two apart, two to
    /// four bursts on a weekday and a weekend only now and then. A session
    /// comes back after a pause, and now and then a subagent answers beside
    /// the main conversation. Built step by step for the CI's compiler.
    private static func workingTimeRecords(now: Date = .now) -> [TokenUsageRecord] {
        let calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: now)
        let projects: [String] = ["claude-ring", "shop-app"]
        var records: [TokenUsageRecord] = []
        for offset in 0..<30 {
            guard let day: Date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekday: Int = calendar.component(.weekday, from: day)
            let isWeekend: Bool = weekday == 1 || weekday == 7
            if isWeekend && offset % 4 != 0 { continue }
            let bursts: Int = isWeekend ? 1 : 2 + offset % 3
            for burst in 0..<bursts {
                let project: String = projects[burst % 2]
                let session: String = "\(offset)-\(project)"
                let start: Date = day.addingTimeInterval(Double(9 * 3_600 + burst * 6_300))
                let length: Double = Double(25 + (offset * 17 + burst * 31) % 80) * 60
                var time: Double = 0
                var step: Int = 0
                while time <= length {
                    let date: Date = start.addingTimeInterval(time)
                    records.append(TokenUsageRecord(
                        date: date, model: "claude-opus-5-5",
                        counts: TokenCounts(input: 600, output: 3_000, cacheWrite5m: 9_000, cacheRead: 250_000),
                        cost: 0.8, sessionID: session, projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)"
                    ))
                    if step % 9 == 4 {
                        records.append(TokenUsageRecord(
                            date: date.addingTimeInterval(40), model: "claude-haiku-5-5",
                            counts: TokenCounts(input: 300, output: 1_200, cacheRead: 60_000),
                            cost: 0.04, sessionID: session, projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)",
                            isSidechain: true
                        ))
                    }
                    time += Double(50 + (step * 37) % 120)
                    step += 1
                }
            }
        }
        return records
    }

    /// Four weeks of work on eight projects: claude-ring every working day,
    /// beside it shop-app or Ticketverkauf, starting while claude-ring still
    /// runs, in the afternoon one of two folders named "website" or one with
    /// a long name, and on some days dotfiles or notes at the end. A weekend
    /// only now and then. Built step by step for the CI's compiler.
    private static func projectWorkingTimeRecords(now: Date = .now) -> [TokenUsageRecord] {
        let calendar = Calendar.current
        let today: Date = calendar.startOfDay(for: now)
        let starts: [Int] = [8 * 60 + 30, 9 * 60 + 15, 13 * 60 + 30, 16 * 60]
        let afternoon: [String] = [
            "/Users/me/website", "/Users/me/kunden/website", "/Users/me/ein-projekt-mit-einem-wirklich-sehr-langen-ordnernamen",
        ]
        var records: [TokenUsageRecord] = []
        for offset in 0..<30 {
            guard let day: Date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let weekday: Int = calendar.component(.weekday, from: day)
            let isWeekend: Bool = weekday == 1 || weekday == 7
            if isWeekend && offset % 3 != 0 { continue }
            let sessions: Int = isWeekend ? 1 : (offset % 3 == 0 ? 4 : 3)
            let beside: String = offset % 2 == 0 ? "/Users/me/shop-app" : "/Users/me/Ticketverkauf"
            let evening: String = offset % 2 == 0 ? "/Users/me/dotfiles" : "/Users/me/notes"
            let folders: [String] = ["/Users/me/claude-ring", beside, afternoon[offset % 3], evening]
            for index in 0..<sessions {
                let folder: String = folders[index]
                let key: String = folder.replacing("/", with: "-")
                let start: Date = day.addingTimeInterval(Double((starts[index] + (offset % 4) * 20) * 60))
                let length: Double = Double(35 + (offset * 13 + index * 29) % 100) * 60
                var time: Double = 0
                var step: Int = 0
                while time <= length {
                    records.append(TokenUsageRecord(
                        date: start.addingTimeInterval(time), model: "claude-opus-5-5",
                        counts: TokenCounts(input: 600, output: 3_000, cacheWrite5m: 9_000, cacheRead: 250_000),
                        cost: 0.8, sessionID: "\(offset)-\(index)", projectKey: key, cwd: folder
                    ))
                    time += Double(45 + (step * 41) % 140)
                    step += 1
                }
            }
        }
        return records
    }

    private static let previewRelease = AppRelease(
        version: AppVersion("1.1.0")!,
        pageURL: URL(string: "https://github.com/antonsiekmann/Claude-Ring/releases/tag/v1.1.0")!,
        download: .init(url: URL(string: "https://github.com/antonsiekmann/Claude-Ring/releases/download/v1.1.0/ClaudeRing.dmg")!,
                        sha256: String(repeating: "0", count: 64), size: 3_000_000)
    )

    private struct AlwaysAlive: ProcessProbing {
        func isAlive(pid: Int32, recordedAt date: Date) -> Bool { true }
    }

    /// Hosts the view in an offscreen window and writes light and dark
    /// renderings side by side.
    static func write(_ view: some View, name: String) throws {
        let directory = try #require(Self.directory)
        var images: [NSBitmapImageRep] = []
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            // Stands in for the popover's glass, which offscreen rendering lacks.
            let background = appearance == .darkAqua ? Color(white: 0.17) : Color(white: 0.97)
            let host = NSHostingController(rootView: view.background(background))
            host.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: host)
            window.appearance = NSAppearance(named: appearance)
            window.styleMask = [.titled]
            window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
            window.orderFrontRegardless()
            host.view.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))

            let bounds = host.view.bounds
            let rep = try #require(host.view.bitmapImageRepForCachingDisplay(in: bounds))
            host.view.cacheDisplay(in: bounds, to: rep)
            images.append(rep)
            window.orderOut(nil)
        }

        let width = images.map(\.pixelsWide).reduce(0, +)
        let height = images.map(\.pixelsHigh).max() ?? 0
        let sheet = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
        var x = 0
        for image in images {
            image.draw(in: NSRect(x: x, y: height - image.pixelsHigh, width: image.pixelsWide, height: image.pixelsHigh))
            x += image.pixelsWide
        }
        NSGraphicsContext.restoreGraphicsState()
        try sheet.representation(using: .png, properties: [:])!
            .write(to: URL(filePath: directory).appending(path: "\(name).png"))
    }
}
