import Foundation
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
        let summary = WeeklyDigest.Summary(end: .now, peakPercent: 80, tokens: 5_000, cost: 12)

        notifier.dailyCostChanged(500)
        notifier.announceWeeklyDigest(summary)
        #expect(collected.requests.isEmpty)

        settings.dailyBudget = 100
        settings.notifiesWeeklyDigest = true
        notifier.dailyCostChanged(500)
        notifier.announceWeeklyDigest(summary)

        #expect(collected.requests.map(\.identifier) == [BudgetAlert.notificationID, WeeklyDigest.notificationID])
    }
}
