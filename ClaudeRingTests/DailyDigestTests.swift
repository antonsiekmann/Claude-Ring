import Foundation
import Synchronization
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

/// Days in Berlin, where the digest's day starts at local midnight.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// A time in 2026; 1 December is a Tuesday.
    static func date(month: Int = 12, day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
}

/// The weekly limit resets on Friday morning; its window began the Friday before.
private let weeklyReset: Date = Berlin.date(day: 4, hour: 9)

private func answer(_ date: Date, cost: Double = 1, tokens: Int = 10_000) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: tokens), cost: cost,
                     sessionID: "main", projectKey: "-Users-me-shop")
}

private func weekly(_ date: Date, _ percent: Double, resetsAt: Date = weeklyReset) -> UsageSample {
    UsageSample(date: date, session: nil, weekly: UsageSample.Reading(usedPercent: percent, resetsAt: resetsAt))
}

/// Two answers on Tuesday morning, two minutes apart.
/// A reading of a week that wasn't used yet: the API names no reset time.
private func unusedWeek(_ date: Date) -> UsageSample {
    UsageSample(date: date, session: nil, weekly: UsageSample.Reading(usedPercent: 0, resetsAt: nil))
}

private let tuesday: [TokenUsageRecord] = [
    answer(Berlin.date(day: 1, hour: 10)),
    answer(Berlin.date(day: 1, hour: 10, minute: 2)),
]

struct DailyDigestTests {
    private let store = TestDefaults()
    private let midnight: Date = Berlin.date(day: 1, hour: 0)
    private let evening: Date = Berlin.date(day: 1, hour: 20)

    private func due(_ records: [TokenUsageRecord], at date: Date, hour: Int = 20) -> DailyDigest.Summary? {
        DailyDigest.due(hour: hour, records: records, samples: [], now: date, calendar: Berlin.calendar, defaults: store.defaults)
    }

    @Test func `Comes once a day from the chosen hour on`() {
        #expect(due(tuesday, at: Berlin.date(day: 1, hour: 19, minute: 59)) == nil)

        let summary: DailyDigest.Summary? = due(tuesday, at: evening)

        #expect(summary?.day == midnight)
        #expect(due(tuesday, at: Berlin.date(day: 1, hour: 20, minute: 2)) == nil)
        #expect(due(tuesday, at: Berlin.date(day: 1, hour: 23, minute: 58)) == nil)
    }

    @Test func `Follows the hour from the settings`() {
        #expect(due(tuesday, at: evening, hour: 22) == nil)
        #expect(due(tuesday, at: Berlin.date(day: 1, hour: 22), hour: 22) != nil)
    }

    /// The Mac slept through the hour: the first scan after it brings the day.
    @Test func `Comes again the next day, also later in the evening`() {
        _ = due(tuesday, at: evening)
        let wednesday: [TokenUsageRecord] = tuesday + [answer(Berlin.date(day: 2, hour: 9), cost: 3)]

        #expect(due(wednesday, at: Berlin.date(day: 2, hour: 19)) == nil)
        let next: DailyDigest.Summary? = due(wednesday, at: Berlin.date(day: 2, hour: 22, minute: 15))

        #expect(next?.day == Berlin.date(day: 2, hour: 0))
        #expect(next?.cost == 3)
    }

    /// Answers later that evening would bring a summary of a few minutes in
    /// the middle of the work.
    @Test func `Skips a day without answers, also when they come later that evening`() {
        let monday: [TokenUsageRecord] = [answer(Berlin.date(month: 11, day: 30, hour: 15))]
        #expect(due(monday, at: Berlin.date(day: 1, hour: 20, minute: 5)) == nil)

        let late: [TokenUsageRecord] = monday + [answer(Berlin.date(day: 1, hour: 21)), answer(Berlin.date(day: 1, hour: 21, minute: 3))]
        #expect(due(late, at: Berlin.date(day: 1, hour: 21, minute: 10)) == nil)

        let wednesday: [TokenUsageRecord] = late + [answer(Berlin.date(day: 2, hour: 11))]
        #expect(due(wednesday, at: Berlin.date(day: 2, hour: 20)) != nil)
    }

    /// Quiet hours from 22:00 held the day's digest past midnight.
    @Test func `Brings the day before the next morning when it was held past midnight`() throws {
        let summary = try #require(due(tuesday, at: Berlin.date(day: 2, hour: 7), hour: 22))

        #expect(summary.day == midnight)
        #expect(summary.cost == 2)
        #expect(summary.isYesterday)
        #expect(DailyDigest.text(for: summary).title == "Dein gestriger Tag mit Claude Code")
        #expect(due(tuesday, at: Berlin.date(day: 2, hour: 7, minute: 2), hour: 22) == nil)

        // In the evening it's the new day's turn.
        let wednesday: [TokenUsageRecord] = tuesday + [answer(Berlin.date(day: 2, hour: 9), cost: 3)]
        let evening: DailyDigest.Summary? = due(wednesday, at: Berlin.date(day: 2, hour: 22), hour: 22)
        #expect(evening?.cost == 3)
        #expect(evening?.isYesterday == false)
    }

    @Test func `Brings the day before only until noon`() {
        #expect(due(tuesday, at: Berlin.date(day: 2, hour: 12), hour: 22) == nil)
        #expect(due(tuesday, at: Berlin.date(day: 2, hour: 11, minute: 59), hour: 22)?.day == midnight)
    }

    @Test func `Doesn't bring a day again the next morning that came in the evening`() {
        #expect(due(tuesday, at: Berlin.date(day: 1, hour: 22), hour: 22) != nil)
        #expect(due(tuesday, at: Berlin.date(day: 2, hour: 7), hour: 22) == nil)
    }

    /// Like a day without answers in the evening; the morning's own answers
    /// wait for their evening.
    @Test func `Only marks a day before without answers`() {
        let early: [TokenUsageRecord] = [answer(Berlin.date(day: 2, hour: 6)), answer(Berlin.date(day: 2, hour: 6, minute: 3))]

        #expect(due(early, at: Berlin.date(day: 2, hour: 7), hour: 22) == nil)
        #expect(store.defaults.string(forKey: DailyDigest.reportedKey) == "2026-12-01")
        #expect(due(early, at: Berlin.date(day: 2, hour: 22), hour: 22)?.day == Berlin.date(day: 2, hour: 0))
    }

    /// Up to midnight, with the day's bar as "Wochenlimit pro Tag" shows it
    /// in the morning: what came after midnight is today's.
    @Test func `Sums up the whole day before`() throws {
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(day: 1, hour: 23, minute: 50)),
            answer(Berlin.date(day: 1, hour: 23, minute: 54)),
            answer(Berlin.date(day: 1, hour: 23, minute: 58)),
            answer(Berlin.date(day: 2, hour: 0, minute: 1), cost: 4),
        ]
        // The day's first reading still at 40 %: its 6 points came after it,
        // not on the evening before.
        let samples: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 30, hour: 23), 40),
            weekly(Berlin.date(day: 1, hour: 8), 40),
            weekly(Berlin.date(day: 1, hour: 19), 46),
            weekly(Berlin.date(day: 2, hour: 6, minute: 30), 47),
        ]
        let morning: Date = Berlin.date(day: 2, hour: 7)

        let summary = try #require(DailyDigest.due(hour: 22, records: records, samples: samples, now: morning,
                                                   calendar: Berlin.calendar, defaults: store.defaults))

        #expect(summary.day == midnight)
        #expect(summary.cost == 3)
        #expect(summary.tokens == 30_000)
        // Ten minutes up to midnight; the one after it belongs to today.
        #expect(summary.workingTime == 600)
        #expect(summary.weeklyPoints == 6)
    }

    /// From 22:00 the night's quiet hours keep the digest until the morning;
    /// quiet hours that end the same evening only delay it.
    @Test func `Knows when quiet hours hold the digest overnight`() {
        let night: QuietHours = .standard
        #expect(DailyDigest.isHeldOvernight(hour: 22, by: night, calendar: Berlin.calendar))
        #expect(DailyDigest.isHeldOvernight(hour: 23, by: night, calendar: Berlin.calendar))
        #expect(!DailyDigest.isHeldOvernight(hour: 21, by: night, calendar: Berlin.calendar))
        #expect(!DailyDigest.isHeldOvernight(hour: 22, by: nil, calendar: Berlin.calendar))

        let evening = QuietHours(start: 18 * 60, end: 21 * 60)
        #expect(!DailyDigest.isHeldOvernight(hour: 20, by: evening, calendar: Berlin.calendar))
        let untilMidnight = QuietHours(start: 22 * 60, end: 0)
        #expect(DailyDigest.isHeldOvernight(hour: 22, by: untilMidnight, calendar: Berlin.calendar))
    }

    @Test func `Sums up the day so far, with its working time and the weekly limit`() throws {
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(month: 11, day: 30, hour: 23, minute: 58), cost: 5),
            answer(Berlin.date(day: 1, hour: 0, minute: 1), cost: 2, tokens: 1_000),
            answer(Berlin.date(day: 1, hour: 10), cost: 1.5),
            answer(Berlin.date(day: 1, hour: 10, minute: 4), cost: 1.5),
        ]
        let samples: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 30, hour: 23), 40), weekly(Berlin.date(day: 1, hour: 8), 40),
            weekly(Berlin.date(day: 1, hour: 19), 46),
        ]

        let summary = try #require(DailyDigest.summary(records: records, samples: samples, now: evening, calendar: Berlin.calendar))

        #expect(summary.day == midnight)
        #expect(summary.cost == 5)
        #expect(summary.tokens == 21_000)
        // A minute of the gap across midnight, four in the morning.
        #expect(summary.workingTime == 300)
        #expect(summary.weeklyPoints == 6)
    }

    @Test func `Counts what the weekly limit grew since midnight`() {
        let samples: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 26, hour: 10), 90, resetsAt: Berlin.date(month: 11, day: 27, hour: 9)),
            weekly(Berlin.date(month: 11, day: 30, hour: 18), 31),
            weekly(Berlin.date(month: 11, day: 30, hour: 23, minute: 50), 40),
            weekly(Berlin.date(day: 1, hour: 8), 40),
            weekly(Berlin.date(day: 1, hour: 12), 46.5),
            weekly(Berlin.date(day: 1, hour: 19, minute: 55), 52.25),
        ]

        let points: Double? = DailyDigest.weeklyPoints(in: samples, now: evening, calendar: Berlin.calendar)

        #expect(points == 12.25)
    }

    /// The old week's last two points and the new week's nine, like the day's bar.
    @Test func `Counts from zero for a weekly window that began today`() {
        let previousReset: Date = Berlin.date(day: 1, hour: 7)
        let newReset: Date = Berlin.date(day: 8, hour: 7)
        let samples: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 30, hour: 22), 95, resetsAt: previousReset),
            weekly(Berlin.date(day: 1, hour: 0, minute: 30), 95, resetsAt: previousReset),
            weekly(Berlin.date(day: 1, hour: 6, minute: 30), 97, resetsAt: previousReset),
            weekly(Berlin.date(day: 1, hour: 9), 3, resetsAt: newReset),
            weekly(Berlin.date(day: 1, hour: 19), 9, resetsAt: newReset),
        ]

        let points: Double? = DailyDigest.weeklyPoints(in: samples, now: evening, calendar: Berlin.calendar)

        #expect(points == 11)
    }

    /// The week reset yesterday evening after work; the new week read without
    /// a reset time until it was used.
    @Test func `Counts a week that began yesterday from its unused readings`() {
        let previousReset: Date = Berlin.date(month: 11, day: 30, hour: 18)
        let newReset: Date = Berlin.date(day: 7, hour: 18)
        let samples: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 30, hour: 17), 80, resetsAt: previousReset),
            unusedWeek(Berlin.date(month: 11, day: 30, hour: 18, minute: 5)),
            unusedWeek(Berlin.date(month: 11, day: 30, hour: 23)),
            unusedWeek(Berlin.date(day: 1, hour: 8, minute: 55)),
            weekly(Berlin.date(day: 1, hour: 9, minute: 30), 2, resetsAt: newReset),
            weekly(Berlin.date(day: 1, hour: 19), 9, resetsAt: newReset),
        ]

        let points: Double? = DailyDigest.weeklyPoints(in: samples, now: evening, calendar: Berlin.calendar)

        #expect(points == 9)
    }

    /// A dip of up to a point is noise, as in the day's bar.
    @Test func `Doesn't count small dips again when the usage climbs back`() {
        let samples: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 30, hour: 23), 40),
            weekly(Berlin.date(day: 1, hour: 8), 40),
            weekly(Berlin.date(day: 1, hour: 9), 45),
            weekly(Berlin.date(day: 1, hour: 10), 44.5),
            weekly(Berlin.date(day: 1, hour: 11), 45),
            weekly(Berlin.date(day: 1, hour: 12), 44),
            weekly(Berlin.date(day: 1, hour: 13), 45),
            weekly(Berlin.date(day: 1, hour: 14), 46),
        ]

        let points: Double? = DailyDigest.weeklyPoints(in: samples, now: evening, calendar: Berlin.calendar)

        #expect(points == 6)
    }

    @Test func `Knows nothing of the weekly limit without the history from before the day`() {
        // The app ran for the first time this morning; the window began on Friday.
        let todayOnly: [UsageSample] = [weekly(Berlin.date(day: 1, hour: 9), 40), weekly(Berlin.date(day: 1, hour: 19), 48)]
        // Nothing read today.
        let yesterdayOnly: [UsageSample] = [weekly(Berlin.date(month: 11, day: 30, hour: 23), 40)]
        // A plan without a weekly limit.
        let session = UsageSample.Reading(usedPercent: 20, resetsAt: Berlin.date(day: 1, hour: 22))
        let sessionOnly: [UsageSample] = [UsageSample(date: Berlin.date(day: 1, hour: 19), session: session, weekly: nil)]

        #expect(DailyDigest.weeklyPoints(in: todayOnly, now: evening, calendar: Berlin.calendar) == nil)
        #expect(DailyDigest.weeklyPoints(in: yesterdayOnly, now: evening, calendar: Berlin.calendar) == nil)
        #expect(DailyDigest.weeklyPoints(in: sessionOnly, now: evening, calendar: Berlin.calendar) == nil)
        #expect(DailyDigest.weeklyPoints(in: [], now: evening, calendar: Berlin.calendar) == nil)
        #expect(DailyDigest.summary(records: tuesday, samples: todayOnly, now: evening, calendar: Berlin.calendar)?.weeklyPoints == nil)
    }

    /// The Mac was off over the weekend: what grew before Tuesday's first
    /// reading may have been used on another device on Saturday.
    @Test func `Leaves out what grew over days without readings`() {
        let saturday: UsageSample = weekly(Berlin.date(month: 11, day: 28, hour: 18), 40)
        let grown: [UsageSample] = [saturday, weekly(Berlin.date(day: 1, hour: 9), 45), weekly(Berlin.date(day: 1, hour: 19), 52)]
        let unchanged: [UsageSample] = [saturday, weekly(Berlin.date(day: 1, hour: 9), 40), weekly(Berlin.date(day: 1, hour: 19), 47)]

        #expect(DailyDigest.weeklyPoints(in: grown, now: evening, calendar: Berlin.calendar) == 7)
        #expect(DailyDigest.weeklyPoints(in: unchanged, now: evening, calendar: Berlin.calendar) == 7)
    }

    /// The screen was locked from 17:55 on Monday to 08:05 on Tuesday, while
    /// 20 points were used on the phone in the evening.
    @Test func `Leaves out what grew over a night without readings`() {
        let overnight: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 30, hour: 9), 30),
            weekly(Berlin.date(month: 11, day: 30, hour: 17, minute: 55), 40),
            weekly(Berlin.date(day: 1, hour: 8, minute: 5), 60),
        ]
        let idle: [UsageSample] = overnight + [weekly(Berlin.date(day: 1, hour: 19, minute: 55), 60)]
        let busy: [UsageSample] = overnight + [weekly(Berlin.date(day: 1, hour: 19), 66)]

        let idlePoints: Double? = DailyDigest.weeklyPoints(in: idle, now: evening, calendar: Berlin.calendar)
        let busyPoints: Double? = DailyDigest.weeklyPoints(in: busy, now: evening, calendar: Berlin.calendar)

        #expect(idlePoints == 0)
        #expect(busyPoints == 6)
        let tokens: Int = 20_000
        let summary = DailyDigest.Summary(day: midnight, cost: 0.4, tokens: tokens, workingTime: 45, weeklyPoints: idlePoints)
        #expect(DailyDigest.text(for: summary).body.hasSuffix(" · unter 1 % des Wochenlimits genutzt"))
    }

    /// Usage only grows within a window: a drop doesn't count against the day,
    /// and what follows counts from there.
    @Test func `Counts on from a lower reading, as after a change of plan`() {
        let samples: [UsageSample] = [
            weekly(Berlin.date(month: 11, day: 30, hour: 23), 40),
            weekly(Berlin.date(day: 1, hour: 8), 40),
            weekly(Berlin.date(day: 1, hour: 10), 44),
            weekly(Berlin.date(day: 1, hour: 11), 22),
            weekly(Berlin.date(day: 1, hour: 15), 25),
        ]

        let points: Double? = DailyDigest.weeklyPoints(in: samples, now: evening, calendar: Berlin.calendar)

        #expect(points == 7)
    }

    @Test func `Writes the day in one line`() {
        let tokens: Int = 3_400_000
        let summary = DailyDigest.Summary(day: midnight, cost: 12.5, tokens: tokens, workingTime: 11_520, weeklyPoints: 8.4)

        let text = DailyDigest.text(for: summary)

        let cost: String = 12.5.formatted(.currency(code: "USD"))
        let compact: String = tokens.formatted(.number.notation(.compactName))
        let work: String = WorkingTime.text(11_520)
        #expect(text.title == "Dein Tag mit Claude Code")
        #expect(text.body == "\(cost) zu API-Preisen, \(compact) Tokens · \(work) Arbeitszeit · 8 % des Wochenlimits genutzt")
    }

    @Test func `Leaves out what it doesn't know or what is too little to tell`() {
        let tokens: Int = 20_000
        let unknown = DailyDigest.Summary(day: midnight, cost: 0.4, tokens: tokens, workingTime: 45, weeklyPoints: nil)
        let little = DailyDigest.Summary(day: midnight, cost: 0.4, tokens: tokens, workingTime: 45, weeklyPoints: 0.3)

        let cost: String = 0.4.formatted(.currency(code: "USD"))
        let compact: String = tokens.formatted(.number.notation(.compactName))
        let start: String = "\(cost) zu API-Preisen, \(compact) Tokens"
        #expect(DailyDigest.text(for: unknown).body == start)
        #expect(DailyDigest.text(for: little).body == start + " · unter 1 % des Wochenlimits genutzt")
    }

    @Test func `Names the hours like the clock does`() {
        #expect(DailyDigest.hourText(20, calendar: Berlin.calendar, locale: Locale(identifier: "de_DE")) == "20:00")
        let english: String = DailyDigest.hourText(20, calendar: Berlin.calendar, locale: Locale(identifier: "en_US"))
        #expect(english.hasPrefix("8:00"))
        #expect(english.hasSuffix("PM"))
        #expect(DailyDigest.hours.contains(DailyDigest.defaultHour))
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

/// The daily digest goes through the notifier once a day, and only while it
/// can go out, so a pause doesn't use the day up.
@MainActor
struct DailyDigestNotifierTests {
    private let store = TestDefaults()
    private let collected = Collected()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    private func makeSettings(isOn: Bool = true) -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.notifiesDailyDigest = isOn
        return settings
    }

    private func makeNotifier(_ settings: AppSettings, permission: Permission? = nil) async -> UsageNotifier {
        let collected = collected
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults,
                                     authorizationStatus: { permission?.status ?? .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()
        return notifier
    }

    private func check(_ notifier: UsageNotifier, at date: Date) {
        notifier.checkDailyDigest(records: tuesday, samples: [], now: date, calendar: Berlin.calendar)
    }

    private var identifiers: [String] { collected.requests.map(\.identifier) }

    @Test func `Sends the day once, only when switched on`() async throws {
        let settings = makeSettings(isOn: false)
        let notifier = await makeNotifier(settings)

        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 1))
        #expect(collected.requests.isEmpty)

        settings.notifiesDailyDigest = true
        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 3))
        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 5))

        let request = try #require(collected.requests.first)
        #expect(identifiers == [DailyDigest.notificationID])
        #expect(request.content.title == "Dein Tag mit Claude Code")
        #expect(request.content.body.contains("zu API-Preisen"))
    }

    @Test func `Keeps the day for after a pause`() async {
        let settings = makeSettings()
        let notifier = await makeNotifier(settings)

        settings.notificationsPausedUntil = Berlin.date(day: 1, hour: 21)
        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 1))
        #expect(collected.requests.isEmpty)

        // The pause is over. (Sending checks it against the real clock, so it's lifted here.)
        settings.notificationsPausedUntil = nil
        check(notifier, at: Berlin.date(day: 1, hour: 21, minute: 1))
        check(notifier, at: Berlin.date(day: 1, hour: 21, minute: 3))

        #expect(identifiers == [DailyDigest.notificationID])
    }

    @Test func `Keeps the day while notifications are off or not allowed`() async {
        let settings = makeSettings()
        settings.notificationsEnabled = false
        let permission = Permission(.denied)
        let notifier = await makeNotifier(settings, permission: permission)

        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 1))
        settings.notificationsEnabled = true
        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 3))
        #expect(collected.requests.isEmpty)

        permission.status = .authorized
        await notifier.refreshAuthorization()
        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 5))

        #expect(identifiers == [DailyDigest.notificationID])
    }

    @Test func `Doesn't send the same day again after a relaunch`() async {
        let notifier = await makeNotifier(makeSettings())
        check(notifier, at: Berlin.date(day: 1, hour: 20, minute: 1))

        let relaunched = await makeNotifier(AppSettings(defaults: store.defaults))
        check(relaunched, at: Berlin.date(day: 1, hour: 22))

        #expect(identifiers == [DailyDigest.notificationID])
    }

    /// Every two minutes, like the scans of the transcripts.
    private func scan(_ notifier: UsageNotifier, from start: Date, to end: Date) {
        var now: Date = start
        while now <= end {
            check(notifier, at: now)
            now = now.addingTimeInterval(120)
        }
    }

    /// 22:00 lies in the quiet hours from 22 to 7, which hold every
    /// evening's digest past midnight.
    @Test func `Sends the day the quiet hours held past midnight the next morning`() async throws {
        let settings = makeSettings()
        settings.dailyDigestHour = 22
        settings.quietHoursEnabled = true
        let notifier = await makeNotifier(settings)

        scan(notifier, from: Berlin.date(day: 1, hour: 18), to: Berlin.date(day: 2, hour: 6, minute: 58))
        #expect(collected.requests.isEmpty)

        scan(notifier, from: Berlin.date(day: 2, hour: 7), to: Berlin.date(day: 2, hour: 12))
        let request = try #require(collected.requests.first)
        #expect(identifiers == [DailyDigest.notificationID])
        #expect(request.content.title == "Dein gestriger Tag mit Claude Code")
        #expect(request.content.body.contains("zu API-Preisen"))
    }

    /// "Bis morgen früh" in the evening: the day comes when the pause ends.
    @Test func `Sends the day before after a pause that lasted past midnight`() async {
        let settings = makeSettings()
        settings.notificationsPausedUntil = Berlin.date(day: 2, hour: 8)
        let notifier = await makeNotifier(settings)

        scan(notifier, from: Berlin.date(day: 1, hour: 19), to: Berlin.date(day: 2, hour: 7, minute: 58))
        #expect(collected.requests.isEmpty)

        scan(notifier, from: Berlin.date(day: 2, hour: 8), to: Berlin.date(day: 2, hour: 10))
        #expect(collected.requests.map(\.content.title) == ["Dein gestriger Tag mit Claude Code"])
    }

    @Test func `Sends the day before when the Mac slept through the evening`() async {
        let notifier = await makeNotifier(makeSettings())

        check(notifier, at: Berlin.date(day: 1, hour: 18))
        check(notifier, at: Berlin.date(day: 2, hour: 9))
        check(notifier, at: Berlin.date(day: 2, hour: 9, minute: 2))

        #expect(collected.requests.map(\.content.title) == ["Dein gestriger Tag mit Claude Code"])
    }

    @Test func `Opens the statistics when clicked, like the other digests`() {
        #expect(UsageNotifier.statisticsNotificationIDs.contains(DailyDigest.notificationID))
        #expect(UsageNotifier.statisticsNotificationIDs.contains(WeeklyDigest.notificationID))
    }
}

@MainActor
struct DailyDigestSettingsTests {
    private let store = TestDefaults()

    @Test func `Keeps the daily digest and its hour across launches`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(!settings.notifiesDailyDigest)
        #expect(settings.dailyDigestHour == 20)

        settings.notifiesDailyDigest = true
        settings.dailyDigestHour = 22
        let relaunched = AppSettings(defaults: store.defaults)

        #expect(relaunched.notifiesDailyDigest)
        #expect(relaunched.dailyDigestHour == 22)
    }

    @Test func `Falls back to 20:00 for an hour the settings don't offer`() {
        store.defaults.set(3, forKey: "dailyDigestHour")

        #expect(AppSettings(defaults: store.defaults).dailyDigestHour == DailyDigest.defaultHour)
    }

    @Test func `Reads the transcripts for the daily digest only with notifications on`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.showsTokenUsage = false
        settings.notifiesDailyDigest = true
        settings.notificationsEnabled = false
        #expect(!settings.readsTokenUsage)

        settings.notificationsEnabled = true
        #expect(settings.readsTokenUsage)
        settings.notifiesDailyDigest = false
        #expect(!settings.readsTokenUsage)
    }
}
