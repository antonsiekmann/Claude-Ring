import Foundation
import Testing
@testable import ClaudeRing

/// What the Shortcuts actions answer, from the data the app has.
struct UsageReportTests {
    /// 2026-11-30, 00:53:20 UTC.
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func snapshot(session: UsageWindowInfo?, weekly: UsageWindowInfo?) -> UsageSnapshot {
        UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil)
    }

    @Test func `Sums up session and week in a few sentences`() {
        let weeklyReset = now.addingTimeInterval(300_000)
        let fetched = now.addingTimeInterval(-120)
        let report = UsageReport(
            snapshot: snapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 13.4, resetsAt: now.addingTimeInterval(8_040)),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: weeklyReset)
            ),
            updatedAt: fetched, showsUsed: false, now: now
        )

        let expected = [
            "Sitzung: 87 % übrig.",
            "Reset in 2 Stunden und 14 Minuten.",
            "Woche: 36 % übrig.",
            "Reset \(weeklyReset.formatted(.dateTime.weekday(.wide).hour().minute())).",
            "Stand \(fetched.formatted(date: .omitted, time: .shortened)).",
        ]
        #expect(report.summary == expected.joined(separator: " "))
    }

    @Test func `Gives every value on its own`() {
        let sessionReset = now.addingTimeInterval(8_040)
        let report = UsageReport(
            snapshot: snapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 12.5, resetsAt: sessionReset),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: nil)
            ),
            updatedAt: now, showsUsed: false, now: now
        )

        // Rounded each on its own, like the popover shows them.
        #expect(report.sessionUsedPercent == 13)
        #expect(report.sessionRemainingPercent == 88)
        #expect(report.sessionResetsAt == sessionReset)
        #expect(report.weeklyUsedPercent == 64)
        #expect(report.weeklyRemainingPercent == 36)
        #expect(report.weeklyResetsAt == nil)
        #expect(report.updatedAt == now)
    }

    @Test func `Speaks of the used share like the menu bar set to it`() {
        let report = UsageReport(
            snapshot: snapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 96, resetsAt: now.addingTimeInterval(30)),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 40, resetsAt: nil)
            ),
            updatedAt: nil, showsUsed: true, now: now
        )

        #expect(report.summary == "Sitzung: 96 % genutzt. Reset gleich. Woche: 40 % genutzt.")
    }

    @Test func `Names the day of data from before today`() {
        let fetched = now.addingTimeInterval(-2 * 86_400)
        let report = UsageReport(
            snapshot: snapshot(session: nil, weekly: UsageWindowInfo(id: "weekly", usedPercent: 10, resetsAt: nil)),
            updatedAt: fetched, showsUsed: false, now: now
        )

        let day = fetched.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        #expect(report.summary.hasSuffix("Stand \(day)."))
    }

    @Test func `Leaves out what the data lacks`() {
        let report = UsageReport(
            snapshot: snapshot(session: nil, weekly: UsageWindowInfo(id: "weekly", usedPercent: 10, resetsAt: nil)),
            updatedAt: nil, showsUsed: false, now: now
        )

        #expect(report.summary == "Woche: 90 % übrig.")
        #expect(report.sessionUsedPercent == nil)
        #expect(report.sessionRemainingPercent == nil)
    }
}

struct CostReportTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    @Test func `Sums up the cost and tokens of a period`() {
        let records = [
            TokenUsageRecord(date: now, model: "claude-opus-5-5", counts: TokenCounts(input: 200_000, output: 1_000_000, cacheRead: 2_000_000), cost: 10.5),
            TokenUsageRecord(date: now, model: "claude-fable-5-2", counts: TokenCounts(output: 100_000), cost: 1.84),
        ]

        let today = CostReport(totals: TokenUsageTotals(records: records), period: .today)
        let month = CostReport(totals: TokenUsageTotals(records: records), period: .thirtyDays)

        #expect(today.cost == 12.34)
        #expect(today.tokens == 3_300_000)
        #expect(today.summary == "Claude Code heute: 12,34\u{00A0}$ zu API-Listenpreisen, 3,3\u{00A0}Mio. Tokens.")
        #expect(month.summary.hasPrefix("Claude Code in den letzten 30 Tagen: 12,34\u{00A0}$"))
    }

    @Test func `Reports nothing used as zero`() {
        let report = CostReport(totals: TokenUsageTotals(records: []), period: .sevenDays)

        #expect(report.cost == 0)
        #expect(report.tokens == 0)
        #expect(report.summary == "Claude Code in den letzten 7 Tagen: 0,00\u{00A0}$ zu API-Listenpreisen, 0 Tokens.")
    }

    @Test func `Covers the same spans as the token card`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        #expect(CostPeriod.today.start(now: now, calendar: calendar) == now.addingTimeInterval(-(53 * 60 + 20)))
        #expect(CostPeriod.sevenDays.start(now: now) == now.addingTimeInterval(-7 * 86_400))
        #expect(CostPeriod.thirtyDays.start(now: now) == now.addingTimeInterval(-30 * 86_400))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let monthStart = utc.dateInterval(of: .month, for: now)?.start
        #expect(CostPeriod.thisMonth.start(now: now, calendar: utc) == monthStart)
        #expect(CostReport(totals: TokenUsageTotals(records: []), period: .thisMonth).summary.hasPrefix("Claude Code diesen Monat: "))
    }

    @Test func `Names the one project the cost is of`() {
        let record = TokenUsageRecord(date: now, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000_000), cost: 12.34)
        let totals = TokenUsageTotals(records: [record])

        let today = CostReport(totals: totals, period: .today, project: "claude-ring")

        #expect(today.summary == "Claude Code im Projekt „claude-ring“ heute: 12,34\u{00A0}$ zu API-Listenpreisen, 1\u{00A0}Mio. Tokens.")
        #expect(today.cost == 12.34)
        #expect(today.tokens == 1_000_000)
        let week: String = CostReport(totals: totals, period: .sevenDays, project: "claude-ring").summary
        let month: String = CostReport(totals: totals, period: .thisMonth, project: "claude-ring").summary
        let thirtyDays: String = CostReport(totals: totals, period: .thirtyDays, project: "claude-ring").summary
        #expect(week.hasPrefix("Claude Code im Projekt „claude-ring“ in den letzten 7 Tagen: 12,34\u{00A0}$"))
        #expect(month.hasPrefix("Claude Code im Projekt „claude-ring“ diesen Monat: 12,34\u{00A0}$"))
        #expect(thirtyDays.hasPrefix("Claude Code im Projekt „claude-ring“ in den letzten 30 Tagen: 12,34\u{00A0}$"))
        // Without a project, the answer stays as it was.
        #expect(CostReport(totals: totals, period: .today, project: nil) == CostReport(totals: totals, period: .today))
    }
}

/// The cost action's totals for one project.
@MainActor
struct ProjectCostTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func record(_ minutesAgo: Double, cost: Double, project: String?) -> TokenUsageRecord {
        TokenUsageRecord(date: now.addingTimeInterval(-minutesAgo * 60), model: "claude-opus-5-5", counts: TokenCounts(output: 1_000),
                         cost: cost, projectKey: project)
    }

    @Test func `Sums up only the chosen project's answers of the period`() {
        let records: [TokenUsageRecord] = [
            record(90, cost: 8, project: "-Users-me-app"),
            record(50, cost: 2, project: "-Users-me-app"),
            record(40, cost: 3, project: "-Users-me-web"),
            record(30, cost: 4, project: nil),
            record(10, cost: 1.5, project: "-Users-me-app"),
        ]
        let store = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        store.showPreview(records: records)
        let start: Date = now.addingTimeInterval(-60 * 60)

        let app: TokenUsageTotals = store.totals(since: start, project: "-Users-me-app")

        // The answer from before the start doesn't count.
        #expect(app.cost == 3.5)
        #expect(app.counts.total == 2_000)
        #expect(store.totals(since: start, project: "-Users-me-web").cost == 3)
        #expect(store.totals(since: start, project: "-Users-me-gone").cost == 0)
        // Without a project, all answers count, also those without one.
        #expect(store.totals(since: start, project: nil) == store.totals(since: start))
        #expect(store.totals(since: start).cost == 10.5)
    }
}

/// What the working time action answers.
struct WorkingTimeReportTests {
    @Test func `Says how long Claude Code worked in the period`() {
        let seconds: TimeInterval = 3 * 3_600 + 12 * 60 + 10

        let today = WorkingTimeReport(seconds: seconds, period: .today)

        #expect(today.summary == "Claude Code hat heute 3 Std., 12 Min. gearbeitet.")
        #expect(today.minutes == 192)
        #expect(today.hours == 3.2)
        let week: String = WorkingTimeReport(seconds: seconds, period: .sevenDays).summary
        let month: String = WorkingTimeReport(seconds: seconds, period: .thisMonth).summary
        let thirtyDays: String = WorkingTimeReport(seconds: seconds, period: .thirtyDays).summary
        #expect(week == "Claude Code hat in den letzten 7 Tagen 3 Std., 12 Min. gearbeitet.")
        #expect(month == "Claude Code hat diesen Monat 3 Std., 12 Min. gearbeitet.")
        #expect(thirtyDays == "Claude Code hat in den letzten 30 Tagen 3 Std., 12 Min. gearbeitet.")
    }

    @Test func `Writes whole hours from ten hours on, like the statistics`() {
        let report = WorkingTimeReport(seconds: 86 * 3_600 + 40 * 60, period: .thirtyDays)

        #expect(report.summary == "Claude Code hat in den letzten 30 Tagen 87 Std. gearbeitet.")
        #expect(report.minutes == 5_200)
        #expect(report.hours == 86.67)
    }

    /// Rounded to whole minutes, like the text, so the values and the text agree.
    @Test func `Says so when Claude Code didn't work, instead of zero minutes`() {
        let none = WorkingTimeReport(seconds: 0, period: .today)
        let moment = WorkingTimeReport(seconds: 29, period: .today)
        let minute = WorkingTimeReport(seconds: 31, period: .today)

        #expect(none.summary == "Claude Code hat heute noch nicht gearbeitet.")
        #expect(moment.summary == none.summary)
        #expect(moment.minutes == 0)
        #expect(moment.hours == 0)
        #expect(minute.summary == "Claude Code hat heute 1 Min. gearbeitet.")
        #expect(minute.minutes == 1)
        #expect(minute.hours == 0.02)
        let week: String = WorkingTimeReport(seconds: 0, period: .sevenDays).summary
        let month: String = WorkingTimeReport(seconds: 0, period: .thisMonth).summary
        let thirtyDays: String = WorkingTimeReport(seconds: 0, period: .thirtyDays).summary
        #expect(week == "Claude Code hat in den letzten 7 Tagen nicht gearbeitet.")
        #expect(month == "Claude Code hat diesen Monat noch nicht gearbeitet.")
        #expect(thirtyDays == "Claude Code hat in den letzten 30 Tagen nicht gearbeitet.")
    }
}

/// Days in Berlin, where the daily digest's day starts at local midnight.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// A time on 1 December 2026, a Tuesday, or on the day before.
    static func date(month: Int = 12, day: Int = 1, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
}

/// What the daily digest action answers.
struct DailyDigestReportTests {
    private func answer(_ date: Date, cost: Double) -> TokenUsageRecord {
        TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 10_000), cost: cost,
                         sessionID: "main", projectKey: "-Users-me-shop")
    }

    @Test func `Reads the daily digest's notification in one line`() {
        let tokens: Int = 3_400_000
        let summary = DailyDigest.Summary(day: Berlin.date(hour: 0), cost: 12.5, tokens: tokens, workingTime: 11_520, weeklyPoints: 8.4)

        let report = DailyDigestReport(summary: summary)

        let cost: String = 12.5.formatted(.currency(code: "USD"))
        let compact: String = tokens.formatted(.number.notation(.compactName))
        let work: String = WorkingTime.text(11_520)
        let body: String = "\(cost) zu API-Preisen, \(compact) Tokens · \(work) Arbeitszeit · 8 % des Wochenlimits genutzt"
        #expect(report.summary == "Dein Tag mit Claude Code: \(body).")
    }

    @Test func `Sums up today's answers so far`() {
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(month: 11, day: 30, hour: 22), cost: 5),
            answer(Berlin.date(hour: 9), cost: 1.25),
            answer(Berlin.date(hour: 9, minute: 4), cost: 1.25),
        ]
        let now: Date = Berlin.date(hour: 15)

        let summary = DailyDigest.summary(records: records, samples: [], now: now, calendar: Berlin.calendar)
        let report = DailyDigestReport(summary: summary)

        // Without the history, nothing about the weekly limit.
        let cost: String = 2.5.formatted(.currency(code: "USD"))
        let compact: String = 20_000.formatted(.number.notation(.compactName))
        let work: String = WorkingTime.text(240)
        #expect(report.summary == "Dein Tag mit Claude Code: \(cost) zu API-Preisen, \(compact) Tokens · \(work) Arbeitszeit.")
    }

    @Test func `Says so when Claude Code did nothing today`() {
        let yesterday: [TokenUsageRecord] = [answer(Berlin.date(month: 11, day: 30, hour: 23, minute: 58), cost: 5)]

        let summary = DailyDigest.summary(records: yesterday, samples: [], now: Berlin.date(hour: 15), calendar: Berlin.calendar)

        #expect(summary == nil)
        #expect(DailyDigestReport(summary: summary).summary == "Claude Code hat heute auf diesem Mac noch nichts getan.")
    }
}

/// What the pause action answers, also when the quiet hours still hold
/// notifications back once the pause is over.
@MainActor
struct PauseAnswerTests {
    private let store = TestDefaults()

    private func makeSettings(quietHours: Bool) -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.quietHoursEnabled = quietHours
        return settings
    }

    /// Like the action: sets the pause, then answers.
    private func answer(_ duration: PauseDuration, at now: Date, settings: AppSettings) -> String {
        let until: Date? = duration.end(now: now, calendar: Berlin.calendar)
        settings.notificationsPausedUntil = until
        return PauseNotificationsIntent.answer(pausedUntil: until, settings: settings, now: now, calendar: Berlin.calendar)
    }

    private func pauseEnd(_ end: Date, now: Date) -> String {
        StatusItemController.pauseEndText(end, now: now, calendar: Berlin.calendar)
    }

    /// The end of the night's quiet hours, 7:00, as the popover shows it.
    private var morning: String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = Berlin.calendar.timeZone
        return Berlin.date(day: 2, hour: 7).formatted(style)
    }

    @Test func `Says until when the pause lasts`() {
        let afternoon: Date = Berlin.date(hour: 14)
        let quiet = makeSettings(quietHours: true)
        let untilThree: String = pauseEnd(Berlin.date(hour: 15), now: afternoon)

        #expect(answer(.oneHour, at: afternoon, settings: quiet) == "Mitteilungen von Claude Ring pausiert bis \(untilThree).")
        #expect(answer(.resume, at: afternoon, settings: quiet) == "Mitteilungen von Claude Ring laufen wieder.")

        // At night without quiet hours.
        let night: Date = Berlin.date(hour: 23)
        let open = makeSettings(quietHours: false)
        let untilMidnight: String = pauseEnd(Berlin.date(day: 2, hour: 0), now: night)
        #expect(answer(.oneHour, at: night, settings: open) == "Mitteilungen von Claude Ring pausiert bis \(untilMidnight).")
    }

    /// At 23:00, in the quiet hours from 22 to 7.
    @Test func `Names the quiet hours that still hold notifications after the pause`() {
        let settings = makeSettings(quietHours: true)
        let night: Date = Berlin.date(hour: 23)
        let untilMidnight: String = pauseEnd(Berlin.date(day: 2, hour: 0), now: night)

        #expect(answer(.oneHour, at: night, settings: settings)
            == "Mitteilungen von Claude Ring pausiert bis \(untilMidnight), danach Ruhezeit bis \(morning).")
        #expect(answer(.resume, at: night, settings: settings) == "Pause beendet, aber bis \(morning) gilt noch die Ruhezeit.")

        // A pause until 8:00 outlasts them.
        let untilEight: String = pauseEnd(Berlin.date(day: 2, hour: 8), now: night)
        #expect(answer(.untilTomorrow, at: night, settings: settings) == "Mitteilungen von Claude Ring pausiert bis \(untilEight).")
    }

    /// From 21:30, an hour reaches into the quiet hours from 22:00.
    @Test func `Names the quiet hours a pause runs into`() {
        let settings = makeSettings(quietHours: true)
        let evening: Date = Berlin.date(hour: 21, minute: 30)
        let untilHalfPastTen: String = pauseEnd(Berlin.date(hour: 22, minute: 30), now: evening)

        #expect(answer(.oneHour, at: evening, settings: settings)
            == "Mitteilungen von Claude Ring pausiert bis \(untilHalfPastTen), danach Ruhezeit bis \(morning).")
    }
}

/// The projects the cost action offers, and how it finds them again by key.
@MainActor
struct ClaudeCodeProjectQueryTests {
    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)
    private let folder = TemporaryFolder("ClaudeRingProjectQuery")

    /// An answer in `project`, whose folder is `/Users/me/<project>` unless
    /// `folder` says otherwise; nil for an answer without a project folder.
    private func record(_ hoursAgo: Double, cost: Double, project: String?, folder: String? = nil) -> TokenUsageRecord {
        let key: String? = project.map { "-Users-me-\($0)" }
        let cwd: String? = folder ?? project.map { "/Users/me/\($0)" }
        return TokenUsageRecord(date: now.addingTimeInterval(-hoursAgo * 3_600), model: "claude-opus-5-5", counts: TokenCounts(output: 10),
                                cost: cost, sessionID: "\(project ?? "none")-\(hoursAgo)", projectKey: key, cwd: cwd)
    }

    /// The projects of a store holding `records`, as after a scan.
    private func projects(_ records: [TokenUsageRecord]) -> [ClaudeCodeProjectEntity] {
        let store = TokenUsageStore(directory: folder.url.appending(path: "projects"))
        store.showPreview(records: records)
        return ClaudeCodeProjectQuery.projects(in: store, now: now, calendar: Berlin.calendar)
    }

    /// Writes an answer of `project` to its transcripts in `projects`, as
    /// Claude Code logs it.
    private func writeAnswer(_ id: String, project: String, at date: Date, in projects: URL) throws {
        let timestamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
        let line = #"{"type":"assistant","sessionId":"\#(id)","cwd":"/Users/me/\#(project)","message":{"model":"claude-opus-5-5","id":"\#(id)","role":"assistant","usage":{"input_tokens":10,"output_tokens":20}},"requestId":"req_1","timestamp":"\#(timestamp)"}"#
        let url = projects.appending(path: "-Users-me-\(project)/\(id).jsonl")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((line + "\n").utf8).write(to: url)
    }

    @Test func `Suggests the 30 days' projects, the most expensive first`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 2, project: "web"),
            record(2, cost: 5, project: "app"),
            record(3, cost: 9, project: nil),
            record(4, cost: 2, project: "api"),
            // Before the first of the 30 days.
            record(31 * 24, cost: 40, project: "old"),
        ]

        let suggested = projects(records)

        // Equal costs go by name, as in the statistics window's menu.
        #expect(suggested.map(\.id) == ["-Users-me-app", "-Users-me-api", "-Users-me-web"])
        #expect(suggested.map(\.name) == ["app", "api", "web"])
        #expect(suggested.map(\.title) == ["app", "api", "web"])
        #expect(projects([]).isEmpty)
    }

    /// "Diesen Monat" on the 31st and "30 Tage" later in the day start on
    /// the 31st calendar day back; no period reaches the 32nd.
    @Test func `Suggests the projects of the 31st day back too`() {
        let records: [TokenUsageRecord] = [
            record(30 * 24 + 2, cost: 3, project: "month"),
            record(31 * 24 + 10, cost: 40, project: "old"),
        ]

        #expect(projects(records).map(\.id) == ["-Users-me-month"])
    }

    @Test func `Finds projects by their key, also two of the same name`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 3, project: "work-api", folder: "/Volumes/Work/api"),
            record(2, cost: 2, project: "home-api", folder: "/Volumes/Home/api"),
            record(3, cost: 1, project: "web"),
        ]
        let suggested = projects(records)

        let found = ClaudeCodeProjectQuery.entities(for: ["-Users-me-home-api", "-Users-me-work-api"], among: suggested)

        #expect(found.map(\.id) == ["-Users-me-home-api", "-Users-me-work-api"])
        #expect(found.map(\.name) == ["api", "api"])
        #expect(found.map(\.title) == ["api (/Volumes/Home)", "api (/Volumes/Work)"])
    }

    /// A shortcut that names a project from long ago still gets that
    /// project's cost, nothing, rather than all projects' cost.
    @Test func `Names a project without answers in the 30 days by its key`() {
        let suggested = projects([record(1, cost: 3, project: "web")])

        let found = ClaudeCodeProjectQuery.entities(for: ["-Users-me-old", "", "-Users-me-web"], among: suggested)

        #expect(found.map(\.id) == ["-Users-me-old", "-Users-me-web"])
        #expect(found.map(\.name) == ["-Users-me-old", "web"])
        #expect(found.map(\.title) == ["-Users-me-old", "web"])
    }

    /// Summed up in one pass over the store's answers, the projects come in
    /// the order and with the names that statistics of the same days give.
    @Test func `Offers the projects of statistics over the same days`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 3, project: "work-api", folder: "/Volumes/Work/api"),
            record(2, cost: 2, project: "home-api", folder: "/Volumes/Home/api"),
            record(3, cost: 2, project: "web", folder: "/Users/me/web/src"),
            record(4, cost: 2, project: "web"),
            record(5, cost: 4, project: "app"),
            record(6, cost: 9, project: nil),
            record(30 * 24 + 2, cost: 1, project: "month"),
            record(31 * 24 + 10, cost: 40, project: "old"),
        ]
        let statistics = TokenStatistics(records: records, now: now, calendar: Berlin.calendar, dayCount: TokenStatistics.dayCount + 1)
        let expected: [ProjectFilter.Option] = ProjectFilter.options(in: statistics)

        let suggested = projects(records)

        #expect(suggested.map(\.id) == expected.map(\.id))
        #expect(suggested.map(\.name) == expected.map(\.name))
        #expect(suggested.map(\.title) == expected.map(\.title))
        // Equal costs go by name; the shorter folder names a project.
        #expect(suggested.map(\.title) == ["app", "web", "api (/Volumes/Work)", "api (/Volumes/Home)", "month"])
    }

    /// Running a shortcut resolves its project right before the action reads
    /// what is new itself: a scan of the last minute names the projects.
    @Test func `Names the projects from a recent scan without reading again`() async throws {
        let projectsFolder = folder.url.appending(path: "projects")
        let written = Date.now
        try writeAnswer("s1", project: "web", at: written.addingTimeInterval(-60), in: projectsFolder)
        let store = TokenUsageStore(directory: projectsFolder)
        await store.scan()
        let scanned = try #require(store.lastScan)
        try writeAnswer("s2", project: "app", at: written.addingTimeInterval(-30), in: projectsFolder)

        let recent = await ClaudeCodeProjectQuery.projects(readingIfStale: store, now: scanned.addingTimeInterval(30))
        #expect(recent.map(\.name) == ["web"])

        let stale = await ClaudeCodeProjectQuery.projects(readingIfStale: store, now: scanned.addingTimeInterval(90))
        #expect(stale.map(\.name).sorted() == ["app", "web"])
    }
}

/// The values Shortcuts shows one by one.
struct IntentEntityTests {
    @Test func `Hands every usage value to Shortcuts`() {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let report = UsageReport(
            snapshot: UsageSnapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 13, resetsAt: now.addingTimeInterval(600)),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: nil),
                scopedWeekly: [], breakdown: [], planName: nil
            ),
            updatedAt: now, showsUsed: false, now: now
        )

        let entity = ClaudeUsageEntity(report)

        #expect(entity.sessionUsedPercent == 13)
        #expect(entity.sessionRemainingPercent == 87)
        #expect(entity.sessionResetsAt == now.addingTimeInterval(600))
        #expect(entity.weeklyUsedPercent == 64)
        #expect(entity.weeklyRemainingPercent == 36)
        #expect(entity.weeklyResetsAt == nil)
        #expect(entity.updatedAt == now)
        #expect(entity.summary == report.summary)
    }

    @Test func `Hands cost and tokens to Shortcuts`() {
        let report = CostReport(
            totals: TokenUsageTotals(records: [
                TokenUsageRecord(date: .now, model: "claude-opus-5-5", counts: TokenCounts(output: 5_000), cost: 0.1),
            ]),
            period: .today
        )

        let entity = ClaudeCodeCostEntity(report)

        #expect(entity.cost == 0.1)
        #expect(entity.tokens == 5_000)
        #expect(entity.summary == report.summary)
    }

    @Test func `Hands the working time to Shortcuts`() {
        let report = WorkingTimeReport(seconds: 3 * 3_600 + 12 * 60 + 10, period: .today)

        let entity = ClaudeCodeWorkingTimeEntity(report)

        #expect(entity.minutes == 192)
        #expect(entity.hours == 3.2)
        #expect(entity.summary == report.summary)
    }
}
