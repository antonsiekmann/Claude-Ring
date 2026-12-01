import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

struct StatisticsExtrasTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        return calendar
    }

    /// 30 Nov 2026 is a Monday; 09:00 in Berlin.
    private let mondayMorning = Date(timeIntervalSince1970: 1_796_025_600)

    private func record(_ date: Date, cost: Double, project: String = "-Users-me-app", cwd: String = "/Users/me/app",
                        model: String = "claude-opus-5-5") -> TokenUsageRecord {
        TokenUsageRecord(date: date, model: model, counts: .init(input: 100, output: 1_000, cacheRead: 9_000), cost: cost,
                         projectKey: project, cwd: cwd)
    }

    @Test func `Adds up the cost by weekday and hour`() {
        let records = [
            record(mondayMorning, cost: 2),
            record(mondayMorning.addingTimeInterval(1_200), cost: 3),
            record(mondayMorning.addingTimeInterval(-86_400 + 3 * 3_600), cost: 5), // Sunday, 12:00
        ]

        let statistics = TokenStatistics(records: records, now: mondayMorning.addingTimeInterval(3_600), calendar: calendar)

        #expect(statistics.hourly == [
            .init(weekday: 1, hour: 12, cost: 5),
            .init(weekday: 2, hour: 9, cost: 5),
        ])
    }

    @Test func `Sums the period up in a few lines`() {
        let records = [
            record(mondayMorning, cost: 70),
            record(mondayMorning, cost: 30, project: "-Users-me-web", cwd: "/Users/me/web", model: "claude-sonnet-5-5"),
        ]
        let statistics = TokenStatistics(records: records, now: mondayMorning.addingTimeInterval(3_600), calendar: calendar)

        let summary = statistics.summary(planName: "Ultra")

        #expect(summary.hasPrefix("Claude Code, letzte 30 Tage: "))
        #expect(summary.contains("app (70"))
        #expect(summary.contains("Opus 5.5 (70"))
        #expect(summary.contains("Plan: Ultra"))
    }

    @Test func `Counts the sessions that used up the limit`() {
        let now = mondayMorning
        let sample = { (hoursAgo: Double, percent: Double, reset: Date) in
            UsageSample(date: now.addingTimeInterval(-hoursAgo * 3_600), session: .init(usedPercent: percent, resetsAt: reset),
                        weekly: nil)
        }
        // Reset times of one window a few seconds apart, around the middle
        // between two five-minute marks.
        let first = now.addingTimeInterval(-26 * 3_600 + 149)
        let second = now.addingTimeInterval(-16 * 3_600)
        let samples = [
            sample(30, 60, first), sample(27.5, 100, first.addingTimeInterval(2)), sample(27, 100, first.addingTimeInterval(-1)),
            sample(20, 40, second), sample(17, 80, second),                       // not quite
            sample(200, 100, now.addingTimeInterval(-196 * 3_600)),               // more than 7 days ago
        ]

        #expect(UsageHistory.sessionLimitHits(in: samples, now: now) == 1)
        #expect(UsageHistory.sessionLimitHits(in: samples.filter { $0.session?.usedPercent ?? 0 < 100 }, now: now) == 0)
        // Without readings it can't say "never".
        #expect(UsageHistory.sessionLimitHits(in: [], now: now) == nil)
    }

    @Test func `Pauses for some hours or until tomorrow morning`() {
        #expect(StatusItemController.pauseEnd(hours: 1, now: mondayMorning, calendar: calendar) == mondayMorning.addingTimeInterval(3_600))
        // Tuesday 08:00 in Berlin.
        #expect(StatusItemController.pauseEnd(hours: 0, now: mondayMorning, calendar: calendar)
            == Date(timeIntervalSince1970: 1_796_108_400))
    }

    @Test func `Pauses at night until the coming morning, on the clock`() {
        // Monday 00:30 in Berlin: until 08:00 the same day, not the next.
        let night = mondayMorning.addingTimeInterval(-8.5 * 3_600)
        #expect(StatusItemController.pauseEnd(hours: 0, now: night, calendar: calendar) == mondayMorning.addingTimeInterval(-3_600))

        // The evening before summer time starts (29 Mar 2026): still 08:00 on the clock.
        let beforeSummerTime = Date(timeIntervalSince1970: 1_774_731_600) // Sat 28 Mar, 22:00 in Berlin
        let end = StatusItemController.pauseEnd(hours: 0, now: beforeSummerTime, calendar: calendar)
        #expect(calendar.component(.hour, from: end) == 8)
        #expect(calendar.component(.day, from: end) == 29)
    }
}

@MainActor
struct NotificationPauseTests {
    private let store = TestDefaults()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    @Test func `Sends nothing while paused`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = Collected()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()

        settings.notifiesWeeklyDigest = true
        // The weekly limit started over an hour ago.
        let end: Date = Date.now.addingTimeInterval(-3_600)
        WeeklyDigest.endedWeek(newReset: end, defaults: store.defaults)
        WeeklyDigest.endedWeek(newReset: end.addingTimeInterval(7 * 86_400), defaults: store.defaults)

        settings.notificationsPausedUntil = .now.addingTimeInterval(3_600)
        #expect(settings.notificationsArePaused())
        notifier.checkWeeklyDigest(samples: [], records: [])
        #expect(collected.requests.isEmpty)
        // Asked for, so it comes anyway.
        notifier.sendTest()
        #expect(collected.requests.map(\.identifier) == ["test"])

        settings.notificationsPausedUntil = .now.addingTimeInterval(-1)
        #expect(!settings.notificationsArePaused())
        notifier.checkWeeklyDigest(samples: [], records: [])
        #expect(collected.requests.map(\.identifier) == ["test", WeeklyDigest.notificationID])
    }
}

struct SessionStatisticsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    @Test func `Sums up the sessions with their subagents`() {
        let records = [
            TokenUsageRecord(date: now.addingTimeInterval(-7_200), model: "claude-opus-5-5", counts: .init(output: 1_000), cost: 6,
                             sessionID: "a", projectKey: "-Users-me-app", cwd: "/Users/me/app"),
            TokenUsageRecord(date: now.addingTimeInterval(-3_600), model: "claude-haiku-5-5", counts: .init(output: 500), cost: 2,
                             sessionID: "a", projectKey: "-Users-me-app", cwd: "/Users/me/app", isSidechain: true),
            TokenUsageRecord(date: now.addingTimeInterval(-1_800), model: "claude-sonnet-5-5", counts: .init(output: 100), cost: 4,
                             sessionID: "b", projectKey: "-Users-me-web", cwd: "/Users/me/web"),
            // Without a session it counts for the period only.
            TokenUsageRecord(date: now.addingTimeInterval(-600), model: "claude-sonnet-5-5", counts: .init(output: 100), cost: 1),
        ]

        let statistics = TokenStatistics(records: records, now: now, calendar: calendar)

        #expect(statistics.sessionCount == 2)
        #expect(statistics.subagentCost == 2)
        #expect(statistics.topSessions == [
            .init(id: "a", project: "app", projectKey: "-Users-me-app", start: now.addingTimeInterval(-7_200),
                  end: now.addingTimeInterval(-3_600), model: "Opus 5.5", tokens: 1_500, cost: 8),
            .init(id: "b", project: "web", projectKey: "-Users-me-web", start: now.addingTimeInterval(-1_800),
                  end: now.addingTimeInterval(-1_800), model: "Sonnet 5.5", tokens: 100, cost: 4),
        ])
    }

    /// The key finds the session's transcript for the context menu.
    @Test func `Knows the folder of each session's transcripts`() {
        let records = [
            TokenUsageRecord(date: now.addingTimeInterval(-600), model: "claude-opus-5-5", counts: .init(output: 100), cost: 2,
                             sessionID: "a", projectKey: "-Users-me-app", cwd: "/Users/me/app"),
            // Read from a file outside the projects folder: no key.
            TokenUsageRecord(date: now.addingTimeInterval(-300), model: "claude-opus-5-5", counts: .init(output: 100), cost: 1,
                             sessionID: "b"),
        ]

        let statistics = TokenStatistics(records: records, now: now, calendar: calendar)

        #expect(statistics.topSessions.map(\.projectKey) == ["-Users-me-app", nil])
    }

    @Test func `Keeps the five most expensive sessions`() {
        let records = (0..<8).map {
            TokenUsageRecord(date: now.addingTimeInterval(-Double($0) * 60), model: "claude-opus-5-5", counts: .init(output: 10),
                             cost: Double($0), sessionID: "s\($0)")
        }

        let statistics = TokenStatistics(records: records, now: now, calendar: calendar)

        #expect(statistics.sessionCount == 8)
        #expect(statistics.topSessions.map(\.id) == ["s7", "s6", "s5", "s4", "s3"])
    }
}

@MainActor
struct WeeklyForecastAlertTests {
    private let store = TestDefaults()
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    private func weekly(_ used: Double, resetsAt: Date) -> UsageSnapshot {
        UsageSnapshot(session: nil, weekly: UsageWindowInfo(id: "weekly", usedPercent: used, resetsAt: resetsAt),
                      scopedWeekly: [], breakdown: [], planName: nil)
    }

    /// A week at 80 % that grew for a day at a pace that reaches the limit
    /// `hours` after `date`. A day of readings, so the forecast goes by them.
    private func history(reachingLimitIn hours: Double, resetsAt: Date, at date: Date? = nil) -> UsageHistory {
        let date = date ?? now
        let history = UsageHistory(defaults: nil)
        let pace = 20 / hours
        history.record(weekly(80 - pace * 24, resetsAt: resetsAt), at: date.addingTimeInterval(-24 * 3_600))
        history.record(weekly(80, resetsAt: resetsAt), at: date)
        return history
    }

    @Test func `Announces the weekly limit up to a day ahead, once per week`() {
        let reset = now.addingTimeInterval(3 * 86_400)
        let alert = WeeklyForecastAlert(history: history(reachingLimitIn: 8, resetsAt: reset))
        let limit = now.addingTimeInterval(8 * 3_600)

        let first = alert.alert(for: weekly(80, resetsAt: reset), isEnabled: true, defaults: store.defaults, now: now, calendar: calendar)

        #expect(first?.id == "weekly-forecast")
        #expect(first?.title == "Wochenlimit voraussichtlich heute um \(limit.formatted(date: .omitted, time: .shortened)) erreicht")
        #expect(first?.body.hasPrefix("Noch 20 % übrig. Reset ") == true)
        #expect(alert.alert(for: weekly(81, resetsAt: reset), isEnabled: true, defaults: store.defaults,
                            now: now.addingTimeInterval(60), calendar: calendar) == nil)
    }

    @Test func `Says tomorrow for a limit after midnight`() {
        let reset = now.addingTimeInterval(3 * 86_400)
        // 05:00 the next morning in Berlin.
        let alert = WeeklyForecastAlert(history: history(reachingLimitIn: 20, resetsAt: reset))

        let first = alert.alert(for: weekly(80, resetsAt: reset), isEnabled: true, defaults: store.defaults, now: now, calendar: calendar)

        #expect(first?.title.hasPrefix("Wochenlimit voraussichtlich morgen um ") == true)
    }

    @Test func `Stays quiet too early, when switched off, or when the week lasts`() {
        let reset = now.addingTimeInterval(4 * 86_400)
        let current = weekly(80, resetsAt: reset)
        let soon = WeeklyForecastAlert(history: history(reachingLimitIn: 8, resetsAt: reset))

        let far = WeeklyForecastAlert(history: history(reachingLimitIn: 30, resetsAt: reset))
        #expect(far.alert(for: current, isEnabled: true, defaults: store.defaults, now: now, calendar: calendar) == nil)
        #expect(soon.alert(for: current, isEnabled: false, defaults: store.defaults, now: now, calendar: calendar) == nil)
        #expect(WeeklyForecastAlert(history: nil).alert(for: current, isEnabled: true, defaults: store.defaults, now: now) == nil)
        let earlyReset = now.addingTimeInterval(6 * 3_600)
        let lasting = WeeklyForecastAlert(history: history(reachingLimitIn: 8, resetsAt: earlyReset))
        #expect(lasting.alert(for: weekly(80, resetsAt: earlyReset), isEnabled: true, defaults: store.defaults, now: now,
                              calendar: calendar) == nil)
        // None of that used up the one notification of this week.
        #expect(soon.alert(for: current, isEnabled: true, defaults: store.defaults, now: now, calendar: calendar) != nil)
    }

    @Test func `The notifier sends it when switched on`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = Collected()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()
        let reset = Date.now.addingTimeInterval(3 * 86_400)
        notifier.weeklyForecastAlert = WeeklyForecastAlert(history: history(reachingLimitIn: 8, resetsAt: reset, at: .now))

        notifier.evaluate(weekly(80, resetsAt: reset))
        #expect(!collected.requests.map(\.identifier).contains(WeeklyForecastAlert.notificationID))

        settings.notifiesBeforeWeeklyLimit = true
        notifier.evaluate(weekly(80, resetsAt: reset))
        #expect(collected.requests.map(\.identifier).contains(WeeklyForecastAlert.notificationID))
    }
}

struct PaceMarkTests {
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    @Test func `Puts the mark where an even pace would stand`() throws {
        let weekly = UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: now.addingTimeInterval(3 * 86_400))
        let opus = UsageWindowInfo(id: "weekly_scoped_opus", usedPercent: 10, resetsAt: now.addingTimeInterval(7 * 86_400))
        let session = UsageWindowInfo(id: "session", usedPercent: 13, resetsAt: now.addingTimeInterval(2.5 * 3_600))

        #expect(abs(try #require(weekly.timeLeftShare(at: now)) - 3.0 / 7) < 1e-9)
        #expect(opus.timeLeftShare(at: now) == 1)
        #expect(session.timeLeftShare(at: now) == 0.5)
    }

    @Test func `Leaves the mark out without a reset ahead in the window`() {
        #expect(UsageWindowInfo(id: "weekly", usedPercent: 10, resetsAt: nil).timeLeftShare(at: now) == nil)
        #expect(UsageWindowInfo(id: "weekly", usedPercent: 10, resetsAt: now.addingTimeInterval(-60)).timeLeftShare(at: now) == nil)
        #expect(UsageWindowInfo(id: "session", usedPercent: 10, resetsAt: now.addingTimeInterval(6 * 3_600)).timeLeftShare(at: now) == nil)
        #expect(UsageWindowInfo(id: "other", usedPercent: 10, resetsAt: now.addingTimeInterval(60)).timeLeftShare(at: now) == nil)
    }
}

struct PauseDurationTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    @Test func `Offers the pauses of the menu and a way back`() {
        #expect(PauseDuration.oneHour.end(now: now, calendar: calendar) == now.addingTimeInterval(3_600))
        #expect(PauseDuration.fourHours.end(now: now, calendar: calendar) == now.addingTimeInterval(4 * 3_600))
        // Tuesday 08:00 in Berlin.
        #expect(PauseDuration.untilTomorrow.end(now: now, calendar: calendar) == Date(timeIntervalSince1970: 1_796_108_400))
        #expect(PauseDuration.resume.end(now: now, calendar: calendar) == nil)
    }
}

struct UsageHistoryCSVTests {
    @Test func `Writes one line per reading with both limits`() {
        let utc = TimeZone(identifier: "UTC")!
        let start = Date(timeIntervalSince1970: 1_796_025_600) // 08:00 UTC
        let samples = [
            UsageSample(date: start.addingTimeInterval(600), session: .init(usedPercent: 12.5, resetsAt: start.addingTimeInterval(4 * 3_600)),
                        weekly: nil),
            UsageSample(date: start, session: .init(usedPercent: 10, resetsAt: start.addingTimeInterval(4 * 3_600)),
                        weekly: .init(usedPercent: 64, resetsAt: start.addingTimeInterval(3 * 86_400))),
        ]

        let csv = UsageHistoryCSV.make(samples, timeZone: utc)

        #expect(csv == """
            time,session_used_percent,session_resets_at,weekly_used_percent,weekly_resets_at\r
            2026-11-30T08:00:00Z,10,2026-11-30T12:00:00Z,64,2026-12-03T08:00:00Z\r
            2026-11-30T08:10:00Z,12.5,2026-11-30T12:00:00Z,,\r

            """)
    }
}

@MainActor
struct TurnCostTests {
    private let folder = TemporaryFolder("turn-cost")

    @Test func `Adds up one session's answers within the turn`() {
        let start = Date(timeIntervalSince1970: 1_796_025_600)
        let store = TokenUsageStore(directory: folder.url)
        store.showPreview(records: [
            TokenUsageRecord(date: start.addingTimeInterval(-60), model: "claude-opus-5-5", counts: .init(output: 10), cost: 9,
                             sessionID: "a"),
            TokenUsageRecord(date: start.addingTimeInterval(30), model: "claude-opus-5-5", counts: .init(output: 10), cost: 1.5,
                             sessionID: "a"),
            TokenUsageRecord(date: start.addingTimeInterval(60), model: "claude-haiku-5-5", counts: .init(output: 10), cost: 0.5,
                             sessionID: "a", isSidechain: true),
            TokenUsageRecord(date: start.addingTimeInterval(90), model: "claude-opus-5-5", counts: .init(output: 10), cost: 7,
                             sessionID: "b"),
            TokenUsageRecord(date: start.addingTimeInterval(400), model: "claude-opus-5-5", counts: .init(output: 10), cost: 5,
                             sessionID: "a"),
        ])

        #expect(store.cost(ofSession: "a", in: DateInterval(start: start, duration: 300)) == 2)
        #expect(store.cost(ofSession: "c", in: DateInterval(start: start, duration: 300)) == 0)
    }
}

struct DailyByProjectTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    private func record(_ hoursAgo: Double, cost: Double, project: String) -> TokenUsageRecord {
        TokenUsageRecord(date: now.addingTimeInterval(-hoursAgo * 3_600), model: "claude-opus-5-5", counts: .init(output: 10),
                         cost: cost, projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)")
    }

    @Test func `Sums each day by project and charts the projects`() {
        let records = [
            record(1, cost: 5, project: "app"), record(2, cost: 1, project: "web"),
            record(30, cost: 2, project: "app"), record(31, cost: 0.5, project: "notes"),
        ]
        let statistics = TokenStatistics(records: records, now: now, calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let yesterday = today.addingTimeInterval(-86_400)

        #expect(statistics.dailyByProject.map(\.model) == ["-Users-me-app", "-Users-me-notes", "-Users-me-app", "-Users-me-web"])
        #expect(statistics.dailyByProject.map(\.day) == [yesterday, yesterday, today, today])

        let chart = DailyCostChart.byProject(statistics, namedProjects: 2)
        #expect(chart.series.map(\.name) == ["app", "web", "Andere"])
        #expect(chart.seriesIndex(of: "-Users-me-notes") == 2)
        #expect(chart.bars.filter { $0.day == today }.map(\.cost) == [5, 1])
    }
}

@MainActor
struct NotificationPauseActionTests {
    private let store = TestDefaults()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    @Test func `Offers pausing under every notification`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = Collected()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()

        notifier.sendTest()
        #expect(collected.requests.first?.content.categoryIdentifier == UsageNotifier.categoryID)

        let now = Date(timeIntervalSince1970: 1_796_025_600)
        notifier.pauseForAnHour(now: now)
        #expect(settings.notificationsPausedUntil == now.addingTimeInterval(3_600))

        // A longer pause from the menu stays.
        settings.notificationsPausedUntil = now.addingTimeInterval(10 * 3_600)
        notifier.pauseForAnHour(now: now)
        #expect(settings.notificationsPausedUntil == now.addingTimeInterval(10 * 3_600))
    }
}
