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
        let summary = WeeklyDigest.Summary(end: .now, peakPercent: 80, tokens: 5_000, cost: 12)

        settings.notificationsPausedUntil = .now.addingTimeInterval(3_600)
        #expect(settings.notificationsArePaused())
        notifier.announceWeeklyDigest(summary)
        #expect(collected.requests.isEmpty)
        // Asked for, so it comes anyway.
        notifier.sendTest()
        #expect(collected.requests.map(\.identifier) == ["test"])

        settings.notificationsPausedUntil = .now.addingTimeInterval(-1)
        #expect(!settings.notificationsArePaused())
        notifier.announceWeeklyDigest(summary)
        #expect(collected.requests.map(\.identifier) == ["test", WeeklyDigest.notificationID])
    }
}
