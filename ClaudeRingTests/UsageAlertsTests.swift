import Foundation
import Synchronization
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

private func context(_ percent: Int, window: Int = 1_000_000) -> SessionUsage.Context {
    SessionUsage.Context(tokens: window / 100 * percent, window: window, model: "claude-opus-5-5", date: .now)
}

struct ContextAlertTests {
    @Test func `Tells once when a session passes 90 percent`() {
        var alert = ContextAlert()
        #expect(alert.due(["a": context(50)]).isEmpty)

        #expect(alert.due(["a": context(91)]) == [.init(sessionID: "a", percent: 91)])
        #expect(alert.due(["a": context(95)]).isEmpty)
    }

    @Test func `Tells again after the session was compacted`() {
        var alert = ContextAlert()
        _ = alert.due(["a": context(10)])
        _ = alert.due(["a": context(92)])

        #expect(alert.due(["a": context(30)]).isEmpty)
        #expect(alert.due(["a": context(93)]) == [.init(sessionID: "a", percent: 93)])
    }

    @Test func `Takes note of sessions that were already full at launch`() {
        var alert = ContextAlert()

        #expect(alert.due(["a": context(96)]).isEmpty)
        #expect(alert.due(["a": context(97), "b": context(91)]) == [.init(sessionID: "b", percent: 91)])
    }

    @Test func `Forgets sessions that ended`() {
        var alert = ContextAlert()
        _ = alert.due([:])
        _ = alert.due(["a": context(92)])
        _ = alert.due([:])

        #expect(alert.due(["a": context(92)]) == [.init(sessionID: "a", percent: 92)])
    }
}

struct BudgetAlertTests {
    private let store = TestDefaults()
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    @Test func `Tells once a day when the budget is passed`() {
        let morning = Date(timeIntervalSince1970: 1_796_025_600) // 30 Nov 2026, 09:00 in Berlin
        let alert = BudgetAlert.alert(todayCost: 120, budget: 100, now: morning, calendar: calendar, defaults: store.defaults)

        #expect(alert != nil)
        #expect(alert?.title.contains("120") == true)
        #expect(BudgetAlert.alert(todayCost: 150, budget: 100, now: morning.addingTimeInterval(3_600), calendar: calendar, defaults: store.defaults) == nil)
        // The next day counts anew.
        #expect(BudgetAlert.alert(todayCost: 101, budget: 100, now: morning.addingTimeInterval(86_400), calendar: calendar, defaults: store.defaults) != nil)
    }

    @Test func `Says nothing below the budget or without one`() {
        let now = Date(timeIntervalSince1970: 1_796_025_600)
        #expect(BudgetAlert.alert(todayCost: 99, budget: 100, now: now, calendar: calendar, defaults: store.defaults) == nil)
        #expect(BudgetAlert.alert(todayCost: 500, budget: nil, now: now, calendar: calendar, defaults: store.defaults) == nil)
        #expect(BudgetAlert.alert(todayCost: 500, budget: 0, now: now, calendar: calendar, defaults: store.defaults) == nil)
    }
}

/// The weekly limit resets on Thursday, 3 December 2026, 08:00 UTC.
private let weeklyReset = Date(timeIntervalSince1970: 1_796_284_800)
/// Monday of that week, 30 November 2026, 08:00 UTC.
private let monday = Date(timeIntervalSince1970: 1_796_025_600)

struct WeeklyBudgetAlertTests {
    private let store = TestDefaults()

    /// Asks like the app after a scan: the week from the reset known then.
    private func alert(cost: Double, budget: Double? = 500, reset: Date?, at now: Date) -> BudgetAlert.Alert? {
        let week: WeeklyBudgetAlert.Week = WeeklyBudgetAlert.week(weeklyReset: reset, now: now)
        return WeeklyBudgetAlert.alert(cost: cost, budget: budget, week: week, now: now, defaults: store.defaults)
    }

    @Test func `Counts the week like the token card`() {
        let week: WeeklyBudgetAlert.Week = WeeklyBudgetAlert.week(weeklyReset: weeklyReset, now: monday)
        let lastSevenDays: WeeklyBudgetAlert.Week = WeeklyBudgetAlert.week(weeklyReset: nil, now: monday)
        // A reset in the past is an outdated reading.
        let outdated: WeeklyBudgetAlert.Week = WeeklyBudgetAlert.week(weeklyReset: monday.addingTimeInterval(-60), now: monday)

        #expect(week == .init(start: weeklyReset.addingTimeInterval(-7 * 86_400), isLimitWindow: true))
        #expect(lastSevenDays == .init(start: monday.addingTimeInterval(-7 * 86_400), isLimitWindow: false))
        #expect(outdated == lastSevenDays)
    }

    @Test @MainActor func `Adds up the same cost as the token card's week row`() {
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        let beforeWindow = TokenUsageRecord(date: weeklyReset.addingTimeInterval(-7.5 * 86_400), model: "claude-opus-5-5",
                                            counts: .init(output: 1_000), cost: 40)
        let inWindow = TokenUsageRecord(date: weeklyReset.addingTimeInterval(-6.5 * 86_400), model: "claude-opus-5-5",
                                        counts: .init(output: 1_000), cost: 30)
        let lastHour = TokenUsageRecord(date: monday.addingTimeInterval(-1_800), model: "claude-opus-5-5",
                                        counts: .init(output: 1_000), cost: 20)
        tokens.showPreview(records: [beforeWindow, inWindow, lastHour])
        let weekly = UsageWindowInfo(id: "weekly", usedPercent: 50, resetsAt: weeklyReset)
        let known = UsageSnapshot(session: nil, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil)

        let snapshots: [UsageSnapshot?] = [known, nil]
        for snapshot in snapshots {
            let windows: [TokenUsageWindow] = tokens.windows(for: snapshot, now: monday)
            let row: TokenUsageWindow? = windows.first { $0.id == .week || $0.id == .sevenDays }
            let week: WeeklyBudgetAlert.Week = WeeklyBudgetAlert.week(weeklyReset: snapshot?.weekly?.resetsAt, now: monday)
            let expectedID: TokenUsageWindow.ID = week.isLimitWindow ? .week : .sevenDays
            #expect(row?.id == expectedID)
            #expect(row?.totals.cost == tokens.totals(since: week.start).cost)
        }
        let limitWeek: WeeklyBudgetAlert.Week = WeeklyBudgetAlert.week(weeklyReset: weeklyReset, now: monday)
        #expect(tokens.totals(since: limitWeek.start).cost == 50)
    }

    @Test func `Tells once a week when the budget is passed`() {
        let first = alert(cost: 620, reset: weeklyReset, at: monday)

        #expect(first?.title.hasPrefix("Diese Woche schon") == true)
        #expect(first?.title.contains("620") == true)
        #expect(first?.body.contains("Wochenbudget") == true)
        #expect(first?.body.contains("500") == true)
        // Later that week, with more spent.
        let wednesday = monday.addingTimeInterval(2 * 86_400)
        #expect(alert(cost: 900, reset: weeklyReset, at: wednesday) == nil)
        #expect(alert(cost: 1_200, reset: weeklyReset, at: weeklyReset.addingTimeInterval(-60)) == nil)
    }

    @Test func `Tells again in the next week`() {
        #expect(alert(cost: 600, reset: weeklyReset, at: monday) != nil)

        // The next window, its reset a few seconds off as the API reports it.
        let nextReset = weeklyReset.addingTimeInterval(7 * 86_400 + 2)
        let friday = weeklyReset.addingTimeInterval(86_400)
        #expect(alert(cost: 120, reset: nextReset, at: friday) == nil)
        #expect(alert(cost: 510, reset: nextReset, at: friday.addingTimeInterval(3_600)) != nil)
        #expect(alert(cost: 700, reset: nextReset, at: friday.addingTimeInterval(7_200)) == nil)
    }

    @Test func `Says nothing below the budget or without one`() {
        #expect(alert(cost: 499, reset: weeklyReset, at: monday) == nil)
        #expect(alert(cost: 5_000, budget: nil, reset: weeklyReset, at: monday) == nil)
        #expect(alert(cost: 5_000, budget: 0, reset: weeklyReset, at: monday) == nil)
    }

    @Test func `Counts the last 7 days without a known weekly reset, once in 7 days`() {
        let first = alert(cost: 700, reset: nil, at: monday)

        #expect(first?.title.hasPrefix("In den letzten 7 Tagen schon") == true)
        #expect(first?.title.contains("700") == true)
        let sixDaysLater = monday.addingTimeInterval(6 * 86_400)
        #expect(alert(cost: 800, reset: nil, at: sixDaysLater) == nil)
        let eightDaysLater = monday.addingTimeInterval(8 * 86_400)
        #expect(alert(cost: 800, reset: nil, at: eightDaysLater) != nil)
    }

    @Test func `Doesn't tell a week again when its reset becomes known`() {
        // Right after launch, before the first reading of the limits.
        #expect(alert(cost: 700, reset: nil, at: monday) != nil)

        #expect(alert(cost: 720, reset: weeklyReset, at: monday.addingTimeInterval(120)) == nil)
        // Just after the reset, an outdated reading counts the last 7 days,
        // which still hold the notification.
        #expect(alert(cost: 900, reset: weeklyReset, at: weeklyReset.addingTimeInterval(60)) == nil)
    }

    @Test func `Tells anew after an early reset`() {
        #expect(alert(cost: 600, reset: weeklyReset, at: monday) != nil)

        // Anthropic started the weekly limit over on Tuesday instead of Thursday.
        let tuesday = monday.addingTimeInterval(86_400)
        let earlyReset = tuesday.addingTimeInterval(7 * 86_400)
        #expect(alert(cost: 550, reset: earlyReset, at: tuesday.addingTimeInterval(3 * 3_600)) != nil)
    }
}

struct WeeklyBudgetWindowTests {
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    private let day: TimeInterval = 86_400

    @Test func `Counts the limit's window while its reset lies ahead`() {
        let reset: Date = now.addingTimeInterval(3 * day)
        let week: WeeklyBudgetAlert.Week? = WeeklyBudgetAlert.checkedWeek(weeklyReset: reset, lastReset: reset, now: now)

        #expect(week == WeeklyBudgetAlert.Week(start: now.addingTimeInterval(-4 * day), isLimitWindow: true))
    }

    @Test func `Counts from the reset seen last until the next reading`() {
        // The reset passed an hour ago, and the screen is still locked.
        let reset: Date = now.addingTimeInterval(-3_600)
        let justAfter: WeeklyBudgetAlert.Week? = WeeklyBudgetAlert.checkedWeek(weeklyReset: nil, lastReset: reset, now: now)
        #expect(justAfter == WeeklyBudgetAlert.Week(start: reset, isLimitWindow: true))

        // Quit across two resets: the week that began 7 days after the one seen last.
        let longAgo: Date = now.addingTimeInterval(-10 * day)
        let later: WeeklyBudgetAlert.Week? = WeeklyBudgetAlert.checkedWeek(weeklyReset: nil, lastReset: longAgo, now: now)
        #expect(later == WeeklyBudgetAlert.Week(start: longAgo.addingTimeInterval(7 * day), isLimitWindow: true))
    }

    /// Started over early with the new week still unused, which reads
    /// without a reset time, or another account that wasn't read yet: the
    /// reset seen last still lies ahead, and its week would be the one before.
    @Test func `Waits while the reset seen last lies ahead of a reading without one`() {
        let ahead: Date = now.addingTimeInterval(2 * day)

        #expect(WeeklyBudgetAlert.checkedWeek(weeklyReset: nil, lastReset: ahead, now: now) == nil)
        // Once that reset passed, its week counts again.
        let afterwards: Date = ahead.addingTimeInterval(3_600)
        #expect(WeeklyBudgetAlert.checkedWeek(weeklyReset: nil, lastReset: ahead, now: afterwards)
            == WeeklyBudgetAlert.Week(start: ahead, isLimitWindow: true))
    }

    @Test func `Counts the last 7 days when no weekly reset was ever seen`() {
        let week: WeeklyBudgetAlert.Week? = WeeklyBudgetAlert.checkedWeek(weeklyReset: nil, lastReset: nil, now: now)

        #expect(week == WeeklyBudgetAlert.Week(start: now.addingTimeInterval(-7 * day), isLimitWindow: false))
    }

    @Test func `Doesn't use up the new week with the cost of the week before`() {
        let store = TestDefaults()
        let reset: Date = now
        let counts = TokenCounts(output: 1_000)
        let before = TokenUsageRecord(date: reset.addingTimeInterval(-2 * day), model: "claude-opus-5-5", counts: counts, cost: 465)
        let after = TokenUsageRecord(date: reset.addingTimeInterval(1_800), model: "claude-opus-5-5", counts: counts, cost: 40)
        let records: [TokenUsageRecord] = [before, after]

        // An hour after the reset, before the next reading: the last 7 days had 505 dollars, the new week 40.
        let early: Date = reset.addingTimeInterval(3_600)
        let newWeek: WeeklyBudgetAlert.Week? = WeeklyBudgetAlert.checkedWeek(weeklyReset: nil, lastReset: reset, now: early)
        let start: Date = newWeek?.start ?? .distantPast
        let soFar: Double = TokenUsageTotals(records: records.filter { $0.date >= start }).cost
        #expect(soFar == 40)
        #expect(newWeek?.isLimitWindow == true)
        if let newWeek {
            #expect(WeeklyBudgetAlert.alert(cost: soFar, budget: 500, week: newWeek, now: early, defaults: store.defaults) == nil)
        }

        // On Wednesday the week passes the budget and is told.
        let wednesday: Date = reset.addingTimeInterval(5 * day)
        let nextReset: Date = reset.addingTimeInterval(7 * day)
        let read: WeeklyBudgetAlert.Week? = WeeklyBudgetAlert.checkedWeek(weeklyReset: nextReset, lastReset: nextReset, now: wednesday)
        #expect(read?.start == reset)
        if let read {
            #expect(WeeklyBudgetAlert.alert(cost: 650, budget: 500, week: read, now: wednesday, defaults: store.defaults) != nil)
        }
    }
}

@MainActor
struct DailyBudgetPauseTests {
    private let store = TestDefaults()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    @Test func `Keeps the day's budget notification during a pause`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.dailyBudget = 100
        let collected = Collected()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()

        settings.notificationsPausedUntil = .now.addingTimeInterval(3_600)
        notifier.dailyCostChanged(150)
        #expect(collected.requests.isEmpty)

        settings.notificationsPausedUntil = nil
        notifier.dailyCostChanged(160)
        #expect(collected.requests.map(\.identifier) == [BudgetAlert.notificationID])
    }
}

struct WeeklyDigestTests {
    private let store = TestDefaults()

    @Test func `Reports a week once after its reset`() {
        let end = Date.now.addingTimeInterval(-3_600)
        #expect(WeeklyDigest.endedWeek(newReset: end, defaults: store.defaults) == nil)
        // The same window again, a few seconds off.
        #expect(WeeklyDigest.endedWeek(newReset: end.addingTimeInterval(3), defaults: store.defaults) == nil)

        let next = end.addingTimeInterval(7 * 86_400)
        #expect(WeeklyDigest.endedWeek(newReset: next, defaults: store.defaults) == end.addingTimeInterval(3))
        #expect(WeeklyDigest.endedWeek(newReset: next, defaults: store.defaults) == nil)
        #expect(WeeklyDigest.endedWeek(newReset: nil, defaults: store.defaults) == nil)
    }

    /// A pause, the quiet hours or missing permission at the reset: the week
    /// waits for its summary instead of counting as reported.
    @Test func `Keeps a week that ended until its summary can go out`() {
        let afterReset: Date = weeklyReset.addingTimeInterval(600)
        let next: Date = weeklyReset.addingTimeInterval(7 * 86_400)
        WeeklyDigest.endedWeek(newReset: weeklyReset, now: monday, defaults: store.defaults)

        #expect(WeeklyDigest.endedWeek(newReset: next, now: afterReset, defaults: store.defaults) == weeklyReset)
        #expect(store.defaults.object(forKey: WeeklyDigest.reportedKey) == nil)
        // Later readings of the new week neither bring the old one back nor lose it.
        #expect(WeeklyDigest.endedWeek(newReset: next.addingTimeInterval(2), now: afterReset, defaults: store.defaults) == nil)
        // The weekly budget counts from the new reset all the same.
        #expect(store.defaults.object(forKey: WeeklyDigest.lastResetKey) as? Date == next.addingTimeInterval(2))

        let nextMorning: Date = weeklyReset.addingTimeInterval(23 * 3_600)
        #expect(WeeklyDigest.due(now: nextMorning, defaults: store.defaults) == weeklyReset)
        #expect(WeeklyDigest.due(now: nextMorning.addingTimeInterval(120), defaults: store.defaults) == nil)
    }

    /// Like 1.3.0, a week comes at the next launch, unless that is a week
    /// later and the next week's summary takes its place.
    @Test func `Leaves out a week that ended more than a week ago`() {
        let next: Date = weeklyReset.addingTimeInterval(7 * 86_400)
        WeeklyDigest.endedWeek(newReset: weeklyReset, now: monday, defaults: store.defaults)
        WeeklyDigest.endedWeek(newReset: next, now: weeklyReset.addingTimeInterval(600), defaults: store.defaults)

        let tooLate: Date = weeklyReset.addingTimeInterval(WeeklyDigest.maximumDelay + 60)
        #expect(WeeklyDigest.due(now: tooLate, defaults: store.defaults) == nil)
        #expect(WeeklyDigest.maximumDelay == 7 * 86_400)
        let lastChance: Date = weeklyReset.addingTimeInterval(WeeklyDigest.maximumDelay)
        #expect(WeeklyDigest.due(now: lastChance, defaults: store.defaults) == weeklyReset)
    }

    @Test func `Sums up the week from the history and the transcripts`() {
        let end = Date(timeIntervalSince1970: 1_796_000_000)
        let reading = { (percent: Double, reset: Date) in
            UsageSample(date: end.addingTimeInterval(-3_600), session: nil, weekly: .init(usedPercent: percent, resetsAt: reset))
        }
        let samples = [
            reading(40, end), reading(87.4, end.addingTimeInterval(60)), reading(99, end.addingTimeInterval(7 * 86_400)),
        ]
        let records = [
            TokenUsageRecord(date: end.addingTimeInterval(-86_400), model: "claude-opus-5-5", counts: .init(output: 1_000_000), cost: 20),
            TokenUsageRecord(date: end.addingTimeInterval(-8 * 86_400), model: "claude-opus-5-5", counts: .init(output: 1_000), cost: 99),
            TokenUsageRecord(date: end.addingTimeInterval(60), model: "claude-opus-5-5", counts: .init(output: 1_000), cost: 99),
        ]

        let summary = WeeklyDigest.summary(end: end, samples: samples, records: records)

        #expect(summary == .init(end: end, peakPercent: 87, tokens: 1_000_000, cost: 20))
        let text = WeeklyDigest.text(for: summary)
        #expect(text.title == "Deine Woche mit Claude Code")
        #expect(text.body.contains("87"))
    }
}

/// Notifications for context, budget and the weekly digest go through the
/// notifier only when they are switched on.
@MainActor
struct UsageAlertNotifierTests {
    private let store = TestDefaults()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    private func session(_ id: String, project: String) -> ClaudeSession {
        ClaudeSession(id: "1-\(id)", pid: 1, projectName: project, workingFolderName: nil, isBackground: false,
                      activity: .working, since: .now, sessionID: id)
    }

    private func usage(_ percent: Int) -> SessionUsage {
        SessionUsage(context: context(percent))
    }

    @Test func `Sends the nearly full context once, with the project`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = Collected()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()
        let sessions = [session("a", project: "claude-ring")]

        notifier.contextChanged(sessions: sessions, usage: ["a": usage(40)])
        notifier.contextChanged(sessions: sessions, usage: ["a": usage(92)])
        notifier.contextChanged(sessions: sessions, usage: ["a": usage(94)])

        #expect(collected.requests.map(\.content.title) == ["Kontext fast voll"])
        #expect(collected.requests.first?.content.body.contains("claude-ring") == true)

        settings.notifiesWhenContextFull = false
        notifier.contextChanged(sessions: sessions, usage: ["a": usage(20)])
        notifier.contextChanged(sessions: sessions, usage: ["a": usage(95)])
        #expect(collected.requests.count == 1)
    }

    @Test func `Sends the budget and the digest only when switched on`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = Collected()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()
        // The weekly limit started over an hour ago.
        let end: Date = Date.now.addingTimeInterval(-3_600)
        WeeklyDigest.endedWeek(newReset: end, defaults: store.defaults)
        WeeklyDigest.endedWeek(newReset: end.addingTimeInterval(7 * 86_400), defaults: store.defaults)

        notifier.dailyCostChanged(500)
        notifier.checkWeeklyDigest(samples: [], records: [])
        #expect(collected.requests.isEmpty)

        settings.dailyBudget = 100
        settings.notifiesWeeklyDigest = true
        notifier.dailyCostChanged(500)
        notifier.checkWeeklyDigest(samples: [], records: [])

        #expect(collected.requests.map(\.identifier) == [BudgetAlert.notificationID, WeeklyDigest.notificationID])
    }
}

/// The weekly digest goes through the notifier once per week, and only
/// while it can go out, so a pause or the quiet hours don't use it up.
@MainActor
struct WeeklyDigestNotifierTests {
    private let store = TestDefaults()
    private let collected = Collected()
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    private func makeSettings() -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.notifiesWeeklyDigest = true
        return settings
    }

    private func makeNotifier(_ settings: AppSettings) async -> UsageNotifier {
        let collected = collected
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()
        return notifier
    }

    /// What the app does with the readings around a reset at `end`.
    private func readReset(_ end: Date, nextAt now: Date) {
        WeeklyDigest.endedWeek(newReset: end, now: end.addingTimeInterval(-86_400), defaults: store.defaults)
        WeeklyDigest.endedWeek(newReset: end.addingTimeInterval(7 * 86_400), now: now, defaults: store.defaults)
    }

    /// Two answers in the week that ended.
    private func records(before end: Date) -> [TokenUsageRecord] {
        let counts = TokenCounts(output: 10_000)
        let first = TokenUsageRecord(date: end.addingTimeInterval(-86_400), model: "claude-opus-5-5", counts: counts, cost: 20)
        let second = TokenUsageRecord(date: end.addingTimeInterval(-3_600), model: "claude-opus-5-5", counts: counts, cost: 22.5)
        return [first, second]
    }

    @Test func `Sends the week that ended during a pause once it is over`() async throws {
        let settings = makeSettings()
        settings.notificationsPausedUntil = weeklyReset.addingTimeInterval(3_600)
        let notifier = await makeNotifier(settings)
        let answers: [TokenUsageRecord] = records(before: weeklyReset)
        let afterReset: Date = weeklyReset.addingTimeInterval(300)

        readReset(weeklyReset, nextAt: afterReset)
        notifier.checkWeeklyDigest(samples: [], records: answers, now: afterReset, calendar: calendar)
        #expect(collected.requests.isEmpty)

        // The scans after the pause.
        let afterPause: Date = weeklyReset.addingTimeInterval(3_720)
        notifier.checkWeeklyDigest(samples: [], records: answers, now: afterPause, calendar: calendar)
        notifier.checkWeeklyDigest(samples: [], records: answers, now: afterPause.addingTimeInterval(120), calendar: calendar)

        let request = try #require(collected.requests.first)
        let cost: String = 42.5.formatted(.currency(code: "USD"))
        #expect(collected.requests.map(\.identifier) == [WeeklyDigest.notificationID])
        #expect(request.content.title == "Deine Woche mit Claude Code")
        #expect(request.content.body.contains(cost))
    }

    /// The week ended at 23:00, in the quiet hours from 22 to 7.
    @Test func `Sends the week that ended at night once the quiet hours end`() async {
        let settings = makeSettings()
        settings.quietHoursEnabled = true
        let notifier = await makeNotifier(settings)
        let lateEvening = DateComponents(year: 2026, month: 12, day: 3, hour: 23)
        let end: Date = calendar.date(from: lateEvening) ?? weeklyReset
        let midnight: Date = end.addingTimeInterval(3_600)

        readReset(end, nextAt: midnight)
        notifier.checkWeeklyDigest(samples: [], records: [], now: midnight, calendar: calendar)
        notifier.checkWeeklyDigest(samples: [], records: [], now: end.addingTimeInterval(7 * 3_600 + 3_540), calendar: calendar)
        #expect(collected.requests.isEmpty)

        // 7:00 the next morning.
        notifier.checkWeeklyDigest(samples: [], records: [], now: end.addingTimeInterval(8 * 3_600), calendar: calendar)
        #expect(collected.requests.map(\.identifier) == [WeeklyDigest.notificationID])
    }

    @Test func `Doesn't send the same week again after a relaunch`() async {
        let notifier = await makeNotifier(makeSettings())
        let afterReset: Date = weeklyReset.addingTimeInterval(300)
        readReset(weeklyReset, nextAt: afterReset)
        notifier.checkWeeklyDigest(samples: [], records: [], now: afterReset, calendar: calendar)

        let relaunched = await makeNotifier(AppSettings(defaults: store.defaults))
        relaunched.checkWeeklyDigest(samples: [], records: [], now: afterReset.addingTimeInterval(3_600), calendar: calendar)

        #expect(collected.requests.map(\.identifier) == [WeeklyDigest.notificationID])
    }
}

/// Stands in for the answer of macOS about the permission, which can change.
private final class Permission: @unchecked Sendable {
    private let lock: Mutex<UNAuthorizationStatus>

    init(_ status: UNAuthorizationStatus) {
        lock = Mutex(status)
    }

    var status: UNAuthorizationStatus {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}

/// The weekly budget goes through the notifier once per week, and only while
/// it can go out, so nothing uses it up before.
@MainActor
struct WeeklyBudgetNotifierTests {
    private let store = TestDefaults()
    private let collected = Collected()
    private let week: WeeklyBudgetAlert.Week = WeeklyBudgetAlert.week(weeklyReset: weeklyReset, now: monday)

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    private func makeNotifier(_ settings: AppSettings, permission: Permission? = nil) async -> UsageNotifier {
        let collected = collected
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults,
                                     authorizationStatus: { permission?.status ?? .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()
        return notifier
    }

    @Test func `Sends the weekly budget only when switched on`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let notifier = await makeNotifier(settings)

        notifier.weeklyCostChanged(900, in: week, now: monday)
        #expect(collected.requests.isEmpty)

        settings.weeklyBudget = 500
        notifier.weeklyCostChanged(900, in: week, now: monday.addingTimeInterval(120))
        notifier.weeklyCostChanged(950, in: week, now: monday.addingTimeInterval(240))

        #expect(collected.requests.map(\.identifier) == [WeeklyBudgetAlert.notificationID])
        #expect(collected.requests.first?.content.title.hasPrefix("Diese Woche schon") == true)
    }

    @Test func `Opens the statistics when clicked, like the daily budget`() {
        #expect(UsageNotifier.statisticsNotificationIDs.contains(WeeklyBudgetAlert.notificationID))
        #expect(UsageNotifier.statisticsNotificationIDs.contains(BudgetAlert.notificationID))
    }

    @Test func `Keeps the week for after a pause`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.weeklyBudget = 500
        let notifier = await makeNotifier(settings)

        settings.notificationsPausedUntil = monday.addingTimeInterval(3_600)
        notifier.weeklyCostChanged(600, in: week, now: monday)
        #expect(collected.requests.isEmpty)

        // The pause is over. (Sending checks it against the real clock, so it's lifted here.)
        settings.notificationsPausedUntil = nil
        notifier.weeklyCostChanged(650, in: week, now: monday.addingTimeInterval(7_200))
        notifier.weeklyCostChanged(700, in: week, now: monday.addingTimeInterval(7_320))

        #expect(collected.requests.map(\.identifier) == [WeeklyBudgetAlert.notificationID])
    }

    @Test func `Keeps the week while notifications are off or not allowed`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.weeklyBudget = 500
        let permission = Permission(.denied)
        let notifier = await makeNotifier(settings, permission: permission)

        notifier.weeklyCostChanged(600, in: week, now: monday)
        settings.notificationsEnabled = true
        notifier.weeklyCostChanged(600, in: week, now: monday.addingTimeInterval(120))
        #expect(collected.requests.isEmpty)

        permission.status = .authorized
        await notifier.refreshAuthorization()
        notifier.weeklyCostChanged(600, in: week, now: monday.addingTimeInterval(240))

        #expect(collected.requests.map(\.identifier) == [WeeklyBudgetAlert.notificationID])
    }

    @Test func `Doesn't send the same week again after a relaunch`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.weeklyBudget = 500
        let notifier = await makeNotifier(settings)
        notifier.weeklyCostChanged(600, in: week, now: monday)

        let relaunched = await makeNotifier(AppSettings(defaults: store.defaults))
        relaunched.weeklyCostChanged(800, in: week, now: monday.addingTimeInterval(86_400))

        #expect(collected.requests.map(\.identifier) == [WeeklyBudgetAlert.notificationID])
    }
}

@MainActor
struct WeeklyBudgetSettingsTests {
    private let store = TestDefaults()

    @Test func `Keeps the weekly budget across launches`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.weeklyBudget == nil)

        settings.weeklyBudget = 750.5
        #expect(AppSettings(defaults: store.defaults).weeklyBudget == 750.5)

        settings.weeklyBudget = nil
        #expect(AppSettings(defaults: store.defaults).weeklyBudget == nil)
    }

    @Test func `Reads the transcripts for the weekly budget only with notifications on`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.showsTokenUsage = false
        settings.weeklyBudget = 500
        settings.notificationsEnabled = false
        #expect(!settings.readsTokenUsage)

        settings.notificationsEnabled = true
        #expect(settings.readsTokenUsage)
        settings.weeklyBudget = nil
        #expect(!settings.readsTokenUsage)
    }
}

/// Permission given in System Settings counts once people come back, also
/// to the popover alone, which takes the keyboard without activating the app.
@MainActor
struct NotificationPermissionComebackTests {
    private let store = TestDefaults()

    @Test func `Reads the permission again when the popover opens`() async throws {
        let permission = Permission(.denied)
        let notifier = UsageNotifier(settings: AppSettings(defaults: store.defaults), defaults: store.defaults,
                                     authorizationStatus: { permission.status }, deliver: { _ in })
        await notifier.refreshAuthorization()
        let center = NotificationCenter()
        notifier.observeComebacks(in: center)
        #expect(notifier.authorization == .denied)

        permission.status = .authorized
        center.post(name: AppActivation.popoverWillShowNotification, object: nil)
        for _ in 0..<3_000 where notifier.authorization != .authorized {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(notifier.authorization == .authorized)
    }
}
