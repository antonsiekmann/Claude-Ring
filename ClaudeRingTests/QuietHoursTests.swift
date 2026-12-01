import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

/// Times on the clock in Berlin, which changes to summer time on 29 March
/// 2026 and back on 25 October. 30 November 2026 is a Monday.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(month: Int = 11, day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
}

/// A moment in UTC, for the hour that comes twice when winter time begins.
private func utc(month: Int, day: Int, hour: Int, minute: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

struct QuietHoursTests {
    @Test func `Holds from the evening until the next morning`() {
        let quiet: QuietHours = .standard
        let night = DateInterval(start: Berlin.date(day: 30, hour: 22), end: Berlin.date(month: 12, day: 1, hour: 7))

        #expect(quiet.period(containing: Berlin.date(day: 30, hour: 22), calendar: Berlin.calendar) == night)
        #expect(quiet.period(containing: Berlin.date(day: 30, hour: 23, minute: 30), calendar: Berlin.calendar) == night)
        // After midnight it's the same night, begun the evening before.
        #expect(quiet.period(containing: Berlin.date(month: 12, day: 1, hour: 3), calendar: Berlin.calendar) == night)
        #expect(quiet.period(containing: Berlin.date(month: 12, day: 1, hour: 6, minute: 59), calendar: Berlin.calendar) == night)

        #expect(quiet.period(containing: Berlin.date(day: 30, hour: 21, minute: 59), calendar: Berlin.calendar) == nil)
        #expect(quiet.period(containing: Berlin.date(month: 12, day: 1, hour: 7), calendar: Berlin.calendar) == nil)
        #expect(quiet.period(containing: Berlin.date(day: 30, hour: 12), calendar: Berlin.calendar) == nil)
    }

    @Test func `Holds within a day when the end comes after the start, and up to midnight`() {
        let lunch = QuietHours(start: 12 * 60 + 30, end: 14 * 60)
        let span = DateInterval(start: Berlin.date(day: 30, hour: 12, minute: 30), end: Berlin.date(day: 30, hour: 14))
        #expect(lunch.period(containing: Berlin.date(day: 30, hour: 13), calendar: Berlin.calendar) == span)
        #expect(lunch.period(containing: Berlin.date(day: 30, hour: 12, minute: 29), calendar: Berlin.calendar) == nil)
        #expect(lunch.period(containing: Berlin.date(day: 30, hour: 14), calendar: Berlin.calendar) == nil)

        let evening = QuietHours(start: 22 * 60, end: 0)
        let untilMidnight = DateInterval(start: Berlin.date(day: 30, hour: 22), end: Berlin.date(month: 12, day: 1, hour: 0))
        #expect(evening.period(containing: Berlin.date(day: 30, hour: 23, minute: 59), calendar: Berlin.calendar) == untilMidnight)
        #expect(evening.period(containing: Berlin.date(month: 12, day: 1, hour: 0), calendar: Berlin.calendar) == nil)
    }

    @Test func `Holds nothing when start and end are the same`() {
        let none = QuietHours(start: 8 * 60, end: 8 * 60)

        #expect(none.period(containing: Berlin.date(day: 30, hour: 8), calendar: Berlin.calendar) == nil)
        #expect(none.period(containing: Berlin.date(day: 30, hour: 20), calendar: Berlin.calendar) == nil)
    }

    /// The clocks go from 2:00 to 3:00 on 29 March.
    @Test func `Keeps the times on the clock in the night summer time begins`() throws {
        let night = try #require(QuietHours.standard.period(containing: Berlin.date(month: 3, day: 29, hour: 4),
                                                            calendar: Berlin.calendar))
        #expect(night.start == Berlin.date(month: 3, day: 28, hour: 22))
        #expect(night.end == Berlin.date(month: 3, day: 29, hour: 7))
        #expect(night.duration == 8 * 3_600)

        // An end the clocks skip comes with the next time they show.
        let short = QuietHours(start: 60, end: 2 * 60 + 30)
        let skipped = try #require(short.period(containing: Berlin.date(month: 3, day: 29, hour: 1, minute: 45),
                                                calendar: Berlin.calendar))
        #expect(skipped.end == Berlin.date(month: 3, day: 29, hour: 3))
        #expect(skipped.duration == 3_600)
        #expect(short.period(containing: Berlin.date(month: 3, day: 29, hour: 3), calendar: Berlin.calendar) == nil)
    }

    /// The clocks go from 3:00 back to 2:00 on 25 October.
    @Test func `Keeps the times on the clock in the night winter time begins`() throws {
        let night = try #require(QuietHours.standard.period(containing: Berlin.date(month: 10, day: 25, hour: 4),
                                                            calendar: Berlin.calendar))
        #expect(night.start == Berlin.date(month: 10, day: 24, hour: 22))
        #expect(night.end == Berlin.date(month: 10, day: 25, hour: 7))
        #expect(night.duration == 10 * 3_600)

        // An end in the hour that comes twice ends them the first time;
        // they don't start over when the clocks show it again.
        let short = QuietHours(start: 60, end: 2 * 60 + 30)
        let firstHalfPastTwo: Date = utc(month: 10, day: 25, hour: 0, minute: 30)
        let halfPastOne: Date = utc(month: 10, day: 24, hour: 23, minute: 30)
        let period = try #require(short.period(containing: halfPastOne, calendar: Berlin.calendar))
        #expect(period.end == firstHalfPastTwo)
        let secondQuarterPastTwo: Date = utc(month: 10, day: 25, hour: 1, minute: 15)
        #expect(short.period(containing: secondQuarterPastTwo, calendar: Berlin.calendar) == nil)
    }

    @Test func `Shows a time in the pickers on a day without a change of clocks`() {
        let date = QuietHours.pickerDate(minute: 22 * 60 + 15, calendar: Berlin.calendar)

        #expect(QuietHours.minute(of: date, calendar: Berlin.calendar) == 22 * 60 + 15)
        #expect(QuietHours.minute(of: Berlin.date(day: 30, hour: 7), calendar: Berlin.calendar) == 7 * 60)
    }
}

@MainActor
struct QuietHoursSettingsTests {
    private let store = TestDefaults()

    @Test func `Starts with the quiet hours off from 22 to 7 and remembers changes`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(!settings.quietHoursEnabled)
        #expect(settings.quietHoursStart == 22 * 60)
        #expect(settings.quietHoursEnd == 7 * 60)
        #expect(settings.quietHours == nil)

        settings.quietHoursEnabled = true
        settings.quietHoursStart = 23 * 60 + 30
        settings.quietHoursEnd = 6 * 60

        let reloaded = AppSettings(defaults: store.defaults)
        #expect(reloaded.quietHoursEnabled)
        #expect(reloaded.quietHours == QuietHours(start: 23 * 60 + 30, end: 6 * 60))
    }

    @Test func `Falls back to 22 to 7 for times outside the day`() {
        store.defaults.set(24 * 60, forKey: "quietHoursStart")
        store.defaults.set(-1, forKey: "quietHoursEnd")

        let settings = AppSettings(defaults: store.defaults)

        #expect(settings.quietHoursStart == 22 * 60)
        #expect(settings.quietHoursEnd == 7 * 60)
    }

    @Test func `Holds notifications in the quiet hours like during a pause`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.quietHoursEnabled = true

        #expect(!settings.notificationsArePaused(at: Berlin.date(day: 30, hour: 21), calendar: Berlin.calendar))
        #expect(settings.notificationsArePaused(at: Berlin.date(day: 30, hour: 23), calendar: Berlin.calendar))
        #expect(settings.notificationHold(at: Berlin.date(day: 30, hour: 23), calendar: Berlin.calendar)
            == .quietHours(until: Berlin.date(month: 12, day: 1, hour: 7)))

        settings.quietHoursEnabled = false
        #expect(!settings.notificationsArePaused(at: Berlin.date(day: 30, hour: 23), calendar: Berlin.calendar))
        #expect(settings.notificationHold(at: Berlin.date(day: 30, hour: 23), calendar: Berlin.calendar) == nil)
    }

    /// From the evening into the night and from the night into the morning.
    @Test func `Names what lasts longer when a pause and the quiet hours overlap`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.quietHoursEnabled = true
        let morning: Date = Berlin.date(month: 12, day: 1, hour: 7)

        // A pause from 21:00 runs into the quiet hours, which then hold on.
        settings.notificationsPausedUntil = Berlin.date(day: 30, hour: 23)
        #expect(settings.notificationHold(at: Berlin.date(day: 30, hour: 21), calendar: Berlin.calendar)
            == .paused(until: Berlin.date(day: 30, hour: 23)))
        #expect(settings.notificationHold(at: Berlin.date(day: 30, hour: 22, minute: 30), calendar: Berlin.calendar)
            == .quietHours(until: morning))
        #expect(settings.notificationsArePaused(at: Berlin.date(day: 30, hour: 23, minute: 30), calendar: Berlin.calendar))

        // A pause until 8:00 outlasts quiet hours until 7:00.
        let eight: Date = Berlin.date(month: 12, day: 1, hour: 8)
        settings.notificationsPausedUntil = eight
        #expect(settings.notificationHold(at: Berlin.date(month: 12, day: 1, hour: 3), calendar: Berlin.calendar)
            == .paused(until: eight))
        #expect(settings.notificationsArePaused(at: Berlin.date(month: 12, day: 1, hour: 7, minute: 30), calendar: Berlin.calendar))
        #expect(!settings.notificationsArePaused(at: eight, calendar: Berlin.calendar))

        // With notifications off there is nothing to show.
        settings.notificationsEnabled = false
        #expect(settings.notificationHold(at: Berlin.date(month: 12, day: 1, hour: 3), calendar: Berlin.calendar) == nil)
    }

    @Test func `Says until when the quiet hours hold notifications`() {
        let text = StatusItemController.quietHoursText(until: Berlin.date(month: 12, day: 1, hour: 7), calendar: Berlin.calendar)

        #expect(text == "Ruhezeit bis 7:00")
    }
}

/// Notifications that come once per period wait for the end of the quiet
/// hours; those that only count at the moment are dropped, as in a pause.
@MainActor
struct QuietHoursNotifierTests {
    private let store = TestDefaults()
    private let collected = Collected()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    private func makeNotifier(_ settings: AppSettings) async -> UsageNotifier {
        let collected = collected
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, waitingDelay: .zero,
                                     authorizationStatus: { .authorized },
                                     deliver: { collected.requests.append($0) })
        notifier.turnEnding = { _ in .finished }
        notifier.isInFront = { _ in false }
        notifier.withdrawDelivered = { _ in }
        notifier.doneDelay = .zero
        await notifier.refreshAuthorization()
        return notifier
    }

    private func quietSettings() -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.quietHoursEnabled = true
        return settings
    }

    /// The weekly limit resets on Thursday at 9:00.
    private var week: WeeklyBudgetAlert.Week {
        WeeklyBudgetAlert.week(weeklyReset: Berlin.date(month: 12, day: 3, hour: 9), now: Berlin.date(day: 30, hour: 23))
    }

    @Test func `Sends a weekly budget that came due at night once the quiet hours end`() async {
        let settings = quietSettings()
        settings.weeklyBudget = 500
        let notifier = await makeNotifier(settings)

        notifier.weeklyCostChanged(600, in: week, now: Berlin.date(day: 30, hour: 23), calendar: Berlin.calendar)
        notifier.weeklyCostChanged(650, in: week, now: Berlin.date(month: 12, day: 1, hour: 6, minute: 59), calendar: Berlin.calendar)
        #expect(collected.requests.isEmpty)

        notifier.weeklyCostChanged(700, in: week, now: Berlin.date(month: 12, day: 1, hour: 7), calendar: Berlin.calendar)
        notifier.weeklyCostChanged(720, in: week, now: Berlin.date(month: 12, day: 1, hour: 7, minute: 5), calendar: Berlin.calendar)
        #expect(collected.requests.map(\.identifier) == [WeeklyBudgetAlert.notificationID])
    }

    @Test func `Waits for a pause that lasts beyond the quiet hours`() async {
        let settings = quietSettings()
        settings.weeklyBudget = 500
        settings.notificationsPausedUntil = Berlin.date(month: 12, day: 1, hour: 8)
        let notifier = await makeNotifier(settings)

        notifier.weeklyCostChanged(600, in: week, now: Berlin.date(day: 30, hour: 23), calendar: Berlin.calendar)
        notifier.weeklyCostChanged(650, in: week, now: Berlin.date(month: 12, day: 1, hour: 7, minute: 30), calendar: Berlin.calendar)
        #expect(collected.requests.isEmpty)

        notifier.weeklyCostChanged(700, in: week, now: Berlin.date(month: 12, day: 1, hour: 8), calendar: Berlin.calendar)
        #expect(collected.requests.map(\.identifier) == [WeeklyBudgetAlert.notificationID])
    }

    /// The day's budget is about that day: in the morning it's a new one.
    @Test func `Leaves the night's daily budget behind when the morning starts a new day`() async {
        let settings = quietSettings()
        settings.dailyBudget = 100
        let notifier = await makeNotifier(settings)

        notifier.dailyCostChanged(150, now: Berlin.date(day: 30, hour: 23), calendar: Berlin.calendar)
        notifier.dailyCostChanged(20, now: Berlin.date(month: 12, day: 1, hour: 7), calendar: Berlin.calendar)
        #expect(collected.requests.isEmpty)

        notifier.dailyCostChanged(120, now: Berlin.date(month: 12, day: 1, hour: 10), calendar: Berlin.calendar)
        #expect(collected.requests.map(\.identifier) == [BudgetAlert.notificationID])
    }

    private func session(_ id: String, _ activity: ClaudeActivity, since: Date) -> ClaudeSession {
        ClaudeSession(id: id, pid: 4_242, projectName: "claude-ring", workingFolderName: nil,
                      isBackground: false, activity: activity, since: since)
    }

    /// A session that finished a turn of five minutes and one that waits
    /// for an answer.
    private func finishAndWait(_ notifier: UsageNotifier, done: String, waiting: String) {
        let begin: Date = Date.now.addingTimeInterval(1)
        notifier.sessionsChanged([session(done, .working, since: begin)])
        let finished = session(done, .idle, since: begin.addingTimeInterval(300))
        notifier.sessionsChanged([finished])
        notifier.sessionsChanged([finished, session(waiting, .waiting, since: .now)])
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<3_000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func `Drops „Claude Code wartet“ and „fertig“ during the quiet hours`() async throws {
        let settings = quietSettings()
        // Around the real clock, which these notifications go by.
        let minute: Int = QuietHours.minute(of: .now)
        settings.quietHoursStart = (minute + QuietHours.minutesPerDay - 60) % QuietHours.minutesPerDay
        settings.quietHoursEnd = (minute + 60) % QuietHours.minutesPerDay
        let quiet = await makeNotifier(settings)
        finishAndWait(quiet, done: "1-a", waiting: "2-b")

        // The same without quiet hours, to show both would have come.
        let other = AppSettings(defaults: store.defaults)
        other.quietHoursEnabled = false
        let open = await makeNotifier(other)
        finishAndWait(open, done: "3-c", waiting: "4-d")

        try await waitUntil { collected.requests.count >= 2 }
        // Time for the quiet notifier's to come, too, if they did.
        try await Task.sleep(for: .milliseconds(200))
        #expect(Set(collected.requests.map(\.identifier)) == ["done-3-c", "waiting-4-d"])
        #expect(collected.requests.count == 2)
    }
}
