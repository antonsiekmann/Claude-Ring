import AppKit
import Foundation
import Observation
import Synchronization
import Testing
@testable import ClaudeRing

private let german = Locale(identifier: "de_DE")

private func snapshot(sessionUsed: Double?, weeklyUsed: Double?) throws -> UsageSnapshot {
    var limits: [String] = []
    if let sessionUsed { limits.append(#"{ "kind": "session", "percent": \#(sessionUsed) }"#) }
    if let weeklyUsed { limits.append(#"{ "kind": "weekly_all", "percent": \#(weeklyUsed) }"#) }
    let json = #"{ "limits": [\#(limits.joined(separator: ","))] }"#
    let response = try UsageAPIClient.makeDecoder().decode(UsageResponse.self, from: Data(json.utf8))
    let credentials = ClaudeCredentials.OAuth(accessToken: "t", expiresAt: nil, subscriptionType: nil, rateLimitTier: nil)
    return UsageSnapshot(response: response, credentials: credentials)
}

private func preferences(
    style: MenuBarStyle = .ring,
    limit: MenuBarLimit = .session,
    value: MenuBarValue = .remaining,
    colorsRing: Bool = true,
    showsStatusDot: Bool = true
) -> MenuBarDisplay.Preferences {
    .init(style: style, limit: limit, value: value, colorsRing: colorsRing, showsStatusDot: showsStatusDot)
}

/// 2026-11-30, 00:53:20 UTC.
private let now = Date(timeIntervalSince1970: 1_796_000_000)

private func snapshot(sessionUsed: Double, sessionResetsIn: TimeInterval?, weeklyUsed: Double = 64) -> UsageSnapshot {
    UsageSnapshot(
        session: UsageWindowInfo(id: "session", usedPercent: sessionUsed, resetsAt: sessionResetsIn.map { now.addingTimeInterval($0) }),
        weekly: UsageWindowInfo(id: "weekly", usedPercent: weeklyUsed, resetsAt: now.addingTimeInterval(300_000)),
        scopedWeekly: [], breakdown: [], planName: nil
    )
}

/// A session with 20 % used that resets in an hour, and the week as given.
private func snapshot(weeklyUsed: Double, weeklyResetsIn: TimeInterval?) -> UsageSnapshot {
    let sessionResetsAt: Date = now.addingTimeInterval(3_600)
    let weeklyResetsAt: Date? = weeklyResetsIn.map { now.addingTimeInterval($0) }
    let session = UsageWindowInfo(id: "session", usedPercent: 20, resetsAt: sessionResetsAt)
    let weekly = UsageWindowInfo(id: "weekly", usedPercent: weeklyUsed, resetsAt: weeklyResetsAt)
    return UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil)
}

/// Days and hours as the menu bar writes them. German narrow units differ
/// between ICU versions ("3d", "3 T"), so tests in German compare with this.
private func daysAndHours(_ seconds: TimeInterval, locale: Locale = german) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours], width: .narrow, maximumUnitCount: 2).locale(locale))
}

struct MenuBarDisplayTests {
    @Test func `Shows the remaining session share next to the ring`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(), activity: .working, locale: german
        )

        #expect(display.text == "87\u{00A0}%")
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
        #expect(display.activity == .working)
        #expect(!display.isTemplate)
    }

    @Test func `Shows the used share but keeps the level of the remaining share`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 96, weeklyUsed: 10), hasError: false,
            preferences: preferences(value: .used), activity: nil, locale: german
        )

        #expect(display.text == "96\u{00A0}%")
        #expect(display.graphic == .ring(.init(fraction: 0.96, level: .critical)))
    }

    @Test func `Can follow the weekly limit instead`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 85), hasError: false,
            preferences: preferences(limit: .weekly), activity: nil, locale: german
        )

        #expect(display.text == "15\u{00A0}%")
        #expect(display.graphic == .ring(.init(fraction: 0.15, level: .warning)))
    }

    @Test func `Shows both windows as bars`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(style: .bars), activity: nil, locale: german
        )

        #expect(display.graphic == .bars(
            top: .init(fraction: 0.87, level: .normal),
            bottom: .init(fraction: 0.36, level: .normal)
        ))
    }

    @Test func `Shows only numbers without any color`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(style: .numbers), activity: nil, locale: german
        )

        #expect(display.text == "87 · 36")
        #expect(display.graphic == .none)
        #expect(!display.colorsGauge)
        #expect(display.isTemplate)
    }

    @Test func `Marks loading, missing and stale data`() throws {
        let loading = MenuBarDisplay.make(snapshot: nil, hasError: false, preferences: preferences(), activity: nil)
        let failed = MenuBarDisplay.make(snapshot: nil, hasError: true, preferences: preferences(), activity: nil)
        let stale = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: nil), hasError: true,
            preferences: preferences(), activity: nil, locale: german
        )

        #expect(loading.text == "…")
        #expect(loading.graphic == .ring(.init(fraction: 0, level: nil)))
        #expect(failed.text == "–")
        #expect(stale.text == "87\u{00A0}% !")
    }

    @Test func `Uses a template image only when nothing is colored`() throws {
        let data = try snapshot(sessionUsed: 13, weeklyUsed: nil)
        let monochrome = MenuBarDisplay.make(snapshot: data, hasError: false, preferences: preferences(colorsRing: false), activity: nil)
        let withDot = MenuBarDisplay.make(snapshot: data, hasError: false, preferences: preferences(colorsRing: false), activity: .idle)
        let dotHidden = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(colorsRing: false, showsStatusDot: false), activity: .idle
        )

        #expect(monochrome.isTemplate)
        #expect(!withDot.isTemplate)
        #expect(dotHidden.activity == nil)
        #expect(dotHidden.isTemplate)
    }

    @Test func `Describes everything for VoiceOver`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(), activity: .waiting
        )

        #expect(display.accessibilityLabel.contains("Sitzung 87 Prozent übrig"))
        #expect(display.accessibilityLabel.contains("Woche 36 Prozent übrig"))
        #expect(display.accessibilityLabel.contains("wartet auf deine Antwort"))
    }

    @Test func `Shows today's cost next to the ring, which keeps showing what is left`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(value: .costToday), activity: nil, costToday: 12.4, locale: german
        )

        #expect(display.text == "12\u{00A0}$")
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
        #expect(display.accessibilityLabel.contains("Sitzung 87 Prozent übrig"))
        #expect(display.accessibilityLabel.contains("API-Kosten heute 12\u{00A0}$"))
    }

    @Test(arguments: [
        (0.0, "0"), (0.004, "0"), (0.42, "0,42"), (3.494, "3,49"), (9.996, "10"), (264.5, "264"), (1_234.56, "1.235"),
    ])
    func `Shows whole dollars from ten on and cents below`(cost: Double, amount: String) {
        #expect(MenuBarDisplay.compactCost(cost, locale: german) == "\(amount)\u{00A0}$")
    }

    @Test func `Waits for the transcripts and still marks stale usage data`() throws {
        let data = try snapshot(sessionUsed: 13, weeklyUsed: 64)
        let reading = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(value: .costToday), activity: nil, costToday: nil, locale: german
        )
        let failing = MenuBarDisplay.make(
            snapshot: nil, hasError: true, preferences: preferences(value: .costToday), activity: nil, costToday: 3.5, locale: german
        )

        #expect(reading.text == "…")
        #expect(failing.text == "3,50\u{00A0}$ !")
        #expect(failing.graphic == .ring(.init(fraction: 0, level: nil)))
    }

    @Test func `Counts down to the session reset to the minute`() {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 40, sessionResetsIn: 83 * 60 + 42), hasError: false,
            preferences: preferences(value: .sessionReset), activity: nil, now: now, locale: german
        )

        // Rounded like the popover's "Reset in 1 Std., 24 Min.".
        #expect(display.text == "1:24")
        #expect(display.graphic == .ring(.init(fraction: 0.6, level: .normal)))
        #expect(display.accessibilityLabel.contains("Reset der Sitzung in 1 Stunde und 24 Minuten"))
    }

    @Test func `Follows the session's reset also when the ring shows the week`() {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 40, sessionResetsIn: 42 * 60, weeklyUsed: 85), hasError: true,
            preferences: preferences(limit: .weekly, value: .sessionReset), activity: nil, now: now, locale: german
        )

        #expect(display.text == "0:42 !")
        #expect(display.graphic == .ring(.init(fraction: 0.15, level: .warning)))
    }

    @Test func `Shows what is left while no session runs`() {
        let idle = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 0, sessionResetsIn: nil), hasError: false,
            preferences: preferences(value: .sessionReset), activity: nil, now: now, locale: german
        )
        let ended = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 90, sessionResetsIn: -5), hasError: false,
            preferences: preferences(value: .sessionReset), activity: nil, now: now, locale: german
        )

        #expect(idle.text == "100\u{00A0}%")
        #expect(ended.text == "10\u{00A0}%")
        #expect(!idle.accessibilityLabel.contains("Reset"))
    }

    @Test func `Shows only the cost or the countdown in the numbers style`() {
        let data = snapshot(sessionUsed: 13, sessionResetsIn: 3_600)
        let cost = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(style: .numbers, value: .costToday),
            activity: .idle, costToday: 48.2, now: now, locale: german
        )
        let countdown = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(style: .numbers, value: .sessionReset),
            activity: nil, now: now, locale: german
        )

        #expect(cost.text == "48\u{00A0}$")
        #expect(cost.graphic == .none)
        #expect(countdown.text == "1:00")
    }

    @Test func `Wakes up each minute for the countdown and at midnight for the cost`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let running = snapshot(sessionUsed: 40, sessionResetsIn: 3_600)

        // 00:53:20 UTC: the next minute starts at 00:54, the next day 23 h later.
        #expect(MenuBarDisplay.nextChange(value: .sessionReset, snapshot: running, after: now, calendar: calendar)
            == now.addingTimeInterval(40))
        #expect(MenuBarDisplay.nextChange(value: .costToday, snapshot: running, after: now, calendar: calendar)
            == now.addingTimeInterval(86_400 - 53 * 60 - 20))
        #expect(MenuBarDisplay.nextChange(value: .remaining, snapshot: running, after: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.nextChange(value: .used, snapshot: running, after: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.nextChange(
            value: .sessionReset, snapshot: snapshot(sessionUsed: 0, sessionResetsIn: nil), after: now, calendar: calendar
        ) == nil)
    }

    // MARK: Weekly reset

    @Test func `Counts down to the weekly reset in hours and minutes under a day`() {
        let weeklyReset: MenuBarDisplay.Preferences = preferences(value: .weeklyReset)
        let soon: UsageSnapshot = snapshot(weeklyUsed: 85, weeklyResetsIn: 5 * 3_600 + 2 * 60 + 40)
        let lastMinutes: UsageSnapshot = snapshot(weeklyUsed: 85, weeklyResetsIn: 86_340)
        let display = MenuBarDisplay.make(
            snapshot: soon, hasError: false, preferences: weeklyReset, activity: nil, now: now, locale: german
        )
        let stale = MenuBarDisplay.make(
            snapshot: soon, hasError: true, preferences: weeklyReset, activity: nil, now: now, locale: german
        )
        let almostADay = MenuBarDisplay.make(
            snapshot: lastMinutes, hasError: false, preferences: weeklyReset, activity: nil, now: now, locale: german
        )

        #expect(display.text == "5:03")
        #expect(stale.text == "5:03 !")
        #expect(almostADay.text == "23:59")
        #expect(display.accessibilityLabel.contains("noch 5 Stunden und 3 Minuten bis zum Reset der Woche"))
    }

    @Test func `Follows the week's reset also when the ring shows the session`() {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(weeklyUsed: 85, weeklyResetsIn: 42 * 60), hasError: false,
            preferences: preferences(value: .weeklyReset), activity: nil, now: now, locale: german
        )

        #expect(display.text == "0:42")
        #expect(display.graphic == .ring(.init(fraction: 0.8, level: .normal)))
    }

    @Test func `Counts down to the weekly reset in days and hours from a day on`() {
        let weeklyReset: MenuBarDisplay.Preferences = preferences(value: .weeklyReset)
        // 3 days, 4 hours and 10 minutes.
        let data: UsageSnapshot = snapshot(weeklyUsed: 40, weeklyResetsIn: 274_200)
        let display = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: weeklyReset, activity: nil, now: now, locale: german
        )
        let english = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: weeklyReset, activity: nil, now: now, locale: Locale(identifier: "en_US")
        )

        #expect(display.text == daysAndHours(3 * 86_400 + 4 * 3_600))
        #expect(!display.text.contains(":"))
        #expect(english.text == "3d 4h")
        #expect(display.accessibilityLabel.contains("noch 3 Tage und 4 Stunden bis zum Reset der Woche"))
    }

    @Test(arguments: [
        (276_000.0, 277_200.0), // 3 d 4 h 40 min shows 3 d 5 h
        (258_000, 259_200), // 2 d 23 h 40 min shows 3 d
        (88_140, 86_400), // 1 d 0 h 29 min shows 1 d
        (86_390, 86_400), // 23:59:50 shows 1 d rather than 24:00
    ])
    func `Rounds the weekly countdown to the hour from a day on`(left: TimeInterval, shown: TimeInterval) {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(weeklyUsed: 40, weeklyResetsIn: left), hasError: false,
            preferences: preferences(value: .weeklyReset), activity: nil, now: now, locale: german
        )

        #expect(display.text == daysAndHours(shown))
    }

    @Test func `Shows what is left without a weekly reset ahead`() {
        let unknown = MenuBarDisplay.make(
            snapshot: snapshot(weeklyUsed: 0, weeklyResetsIn: nil), hasError: false,
            preferences: preferences(limit: .weekly, value: .weeklyReset), activity: nil, now: now, locale: german
        )
        let passed = MenuBarDisplay.make(
            snapshot: snapshot(weeklyUsed: 30, weeklyResetsIn: -5), hasError: false,
            preferences: preferences(value: .weeklyReset), activity: nil, now: now, locale: german
        )

        #expect(unknown.text == "100\u{00A0}%")
        #expect(passed.text == "80\u{00A0}%")
        #expect(!unknown.accessibilityLabel.contains("Reset der Woche"))
    }

    @Test func `Wakes up each minute for the weekly reset under a day and not for the session's cost`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let soon: UsageSnapshot = snapshot(weeklyUsed: 40, weeklyResetsIn: 5 * 3_600)
        let unknown: UsageSnapshot = snapshot(weeklyUsed: 0, weeklyResetsIn: nil)

        // 00:53:20 UTC: the next minute starts at 00:54.
        #expect(MenuBarDisplay.nextChange(value: .weeklyReset, snapshot: soon, after: now, calendar: calendar)
            == now.addingTimeInterval(40))
        #expect(MenuBarDisplay.nextChange(value: .weeklyReset, snapshot: unknown, after: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.nextChange(value: .sessionCost, snapshot: soon, after: now, calendar: calendar) == nil)
    }

    /// From a day on the text shows whole hours, rounded, so it changes half
    /// an hour before each whole hour to the reset, and where it switches to
    /// hours and minutes.
    @Test(arguments: [
        (300_000.0, 3_040.0), // 83 h 20 min: 82.5 h are left at 01:43:20, shown from 01:44
        (87_000, 640), // 24 h 10 min: under 23:59:30 after 01:03:50, shown from 01:04
    ])
    func `Wakes up when the weekly countdown changes from a day on`(left: TimeInterval, wake: TimeInterval) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let data: UsageSnapshot = snapshot(weeklyUsed: 40, weeklyResetsIn: left)
        let weeklyReset: MenuBarDisplay.Preferences = preferences(value: .weeklyReset)

        #expect(MenuBarDisplay.nextChange(value: .weeklyReset, snapshot: data, after: now, calendar: calendar)
            == now.addingTimeInterval(wake))

        // The menu bar computes from the start of each minute: the minute
        // before still shows the same, the woken one no longer does.
        let shown = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: weeklyReset, activity: nil, now: now, locale: german
        )
        let minuteBefore = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: weeklyReset, activity: nil,
            now: now.addingTimeInterval(wake - 60), locale: german
        )
        let woken = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: weeklyReset, activity: nil,
            now: now.addingTimeInterval(wake), locale: german
        )
        #expect(minuteBefore.text == shown.text)
        #expect(woken.text != shown.text)
    }

    // MARK: Session cost

    @Test func `Shows the session's cost next to the ring, which keeps showing what is left`() {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 3_600), hasError: false,
            preferences: preferences(value: .sessionCost), activity: nil, sessionCost: 4.2, now: now, locale: german
        )

        #expect(display.text == "4,20\u{00A0}$")
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
        #expect(display.accessibilityLabel.contains("API-Kosten der Sitzung 4,20\u{00A0}$"))
    }

    @Test func `Waits for the transcripts during a session and shows what is left without one`() {
        let showsCost: MenuBarDisplay.Preferences = preferences(value: .sessionCost)
        let running: UsageSnapshot = snapshot(sessionUsed: 13, sessionResetsIn: 3_600)
        let idle: UsageSnapshot = snapshot(sessionUsed: 0, sessionResetsIn: nil)
        let reading = MenuBarDisplay.make(
            snapshot: running, hasError: false, preferences: showsCost, activity: nil, sessionCost: nil, now: now, locale: german
        )
        let stale = MenuBarDisplay.make(
            snapshot: running, hasError: true, preferences: showsCost, activity: nil, sessionCost: 52.6, now: now, locale: german
        )
        let noSession = MenuBarDisplay.make(
            snapshot: idle, hasError: false, preferences: showsCost, activity: nil, sessionCost: nil, now: now, locale: german
        )
        let loading = MenuBarDisplay.make(
            snapshot: nil, hasError: false, preferences: showsCost, activity: nil, now: now, locale: german
        )

        #expect(reading.text == "…")
        #expect(stale.text == "53\u{00A0}$ !")
        #expect(noSession.text == "100\u{00A0}%")
        #expect(!noSession.accessibilityLabel.contains("API-Kosten"))
        #expect(loading.text == "…")
    }

    // MARK: Working time

    @Test func `Shows today's working time next to the ring, which keeps showing what is left`() {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 3_600), hasError: false,
            preferences: preferences(value: .workingTimeToday), activity: nil, workingTimeToday: 4_760, now: now, locale: german
        )

        // 1 h 19 min 20 s.
        #expect(display.text == "1:19")
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
        #expect(display.accessibilityLabel.contains("Arbeitszeit heute 1 Stunde und 19 Minuten"))
    }

    /// Rounded to the minute like the token card's tooltip; sessions side
    /// by side can add up to more than a day.
    @Test(arguments: [
        (0.0, "0:00"), (29.0, "0:00"), (4_769.0, "1:19"), (4_771.0, "1:20"), (36_300.0, "10:05"), (93_600.0, "26:00"),
    ])
    func `Writes the working time in hours and minutes`(seconds: TimeInterval, text: String) {
        #expect(MenuBarDisplay.compactWorkingTime(seconds, locale: german) == text)
    }

    @Test func `Waits for the transcripts with the working time and still marks stale usage data`() {
        let showsTime: MenuBarDisplay.Preferences = preferences(value: .workingTimeToday)
        let running: UsageSnapshot = snapshot(sessionUsed: 13, sessionResetsIn: 3_600)
        let reading = MenuBarDisplay.make(
            snapshot: running, hasError: false, preferences: showsTime, activity: nil, workingTimeToday: nil, now: now, locale: german
        )
        let stale = MenuBarDisplay.make(
            snapshot: running, hasError: true, preferences: showsTime, activity: nil, workingTimeToday: 4_740, now: now, locale: german
        )
        let noUsageData = MenuBarDisplay.make(
            snapshot: nil, hasError: false, preferences: showsTime, activity: nil, workingTimeToday: 600, now: now, locale: german
        )

        #expect(reading.text == "…")
        #expect(!reading.accessibilityLabel.contains("Arbeitszeit"))
        #expect(stale.text == "1:19 !")
        #expect(noUsageData.text == "0:10")
        #expect(noUsageData.graphic == .ring(.init(fraction: 0, level: nil)))
    }

    @Test func `Shows only the working time in the numbers style and wakes up at midnight for it`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let data: UsageSnapshot = snapshot(sessionUsed: 13, sessionResetsIn: 3_600)
        let numbers = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(style: .numbers, value: .workingTimeToday),
            activity: nil, workingTimeToday: 4_740, now: now, locale: german
        )
        let midnight: Date = now.addingTimeInterval(86_400 - 53 * 60 - 20)

        #expect(numbers.text == "1:19")
        #expect(numbers.graphic == .none)
        // 00:53:20 UTC: the next day begins 23 h later and a bit.
        #expect(MenuBarDisplay.nextChange(value: .workingTimeToday, snapshot: data, after: now, calendar: calendar) == midnight)
    }
}

@MainActor
struct MenuBarAppStateTests {
    private let store = TestDefaults()

    private func record(hoursAgo: Double, cost: Double) -> TokenUsageRecord {
        TokenUsageRecord(date: now.addingTimeInterval(-hoursAgo * 3_600), model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: cost)
    }

    @Test func `Adds up today's cost from midnight once the transcripts are read`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        #expect(MenuBarDisplay.costToday(in: tokens, now: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.costToday(in: nil, now: now, calendar: calendar) == nil)

        // The day began 53 minutes ago.
        tokens.showPreview(records: [record(hoursAgo: 0.5, cost: 2.5), record(hoursAgo: 0.8, cost: 1), record(hoursAgo: 2, cost: 40)])

        #expect(MenuBarDisplay.costToday(in: tokens, now: now, calendar: calendar) == 3.5)
    }

    @Test func `Takes everything from the settings and reads the cost only when shown`() {
        let settings = AppSettings(defaults: store.defaults)
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 3_600))
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        tokens.showPreview(records: [record(hoursAgo: 0, cost: 7)])

        let percent = MenuBarDisplay.make(monitor: monitor, settings: settings, activity: nil, tokenUsage: tokens, now: now)
        settings.menuBarValue = .costToday
        settings.menuBarStyle = .bars
        let cost = MenuBarDisplay.make(monitor: monitor, settings: settings, activity: nil, tokenUsage: tokens, now: now)

        #expect(percent.text.hasPrefix("87"))
        #expect(cost.text.contains("7,00"))
        #expect(cost.graphic == .bars(top: .init(fraction: 0.87, level: .normal), bottom: .init(fraction: 0.36, level: .normal)))
    }

    @Test func `Reads the transcripts for the popover or for today's cost`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.readsTokenUsage)
        settings.showsTokenUsage = false
        #expect(!settings.readsTokenUsage)
        settings.menuBarValue = .costToday
        #expect(settings.readsTokenUsage)
    }

    @Test func `Reads the transcripts for the session's cost but not for the week's countdown`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.showsTokenUsage = false
        settings.menuBarValue = .sessionCost
        #expect(settings.readsTokenUsage)
        settings.menuBarValue = .weeklyReset
        #expect(!settings.readsTokenUsage)
        #expect(AppSettings(defaults: store.defaults).menuBarValue == .weeklyReset)
    }

    @Test func `Adds up the session's cost since it began, like the token card`() {
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        // Resets in an hour, so the session began four hours ago.
        let running: UsageSnapshot = snapshot(sessionUsed: 40, sessionResetsIn: 3_600)
        let idle: UsageSnapshot = snapshot(sessionUsed: 0, sessionResetsIn: nil)
        #expect(MenuBarDisplay.sessionCost(in: tokens, snapshot: running, now: now) == nil)

        tokens.showPreview(records: [record(hoursAgo: 0.5, cost: 2.5), record(hoursAgo: 3.9, cost: 1), record(hoursAgo: 4.1, cost: 40)])
        let card: [TokenUsageWindow] = tokens.windows(for: running, now: now)

        #expect(MenuBarDisplay.sessionCost(in: tokens, snapshot: running, now: now) == 3.5)
        #expect(card.first { $0.id == .session }?.totals.cost == 3.5)
        #expect(MenuBarDisplay.sessionCost(in: tokens, snapshot: idle, now: now) == nil)
        #expect(MenuBarDisplay.sessionCost(in: nil, snapshot: running, now: now) == nil)
    }

    @Test func `Takes the session's cost from the transcripts when shown`() {
        let settings = AppSettings(defaults: store.defaults)
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 3_600))
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        tokens.showPreview(records: [record(hoursAgo: 1, cost: 7), record(hoursAgo: 6, cost: 30)])

        settings.menuBarValue = .sessionCost
        let display = MenuBarDisplay.make(monitor: monitor, settings: settings, activity: nil, tokenUsage: tokens, now: now)

        #expect(display.text.contains("7,00"))
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
    }

    private func answer(at date: Date) -> TokenUsageRecord {
        TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: 0.1, sessionID: "main")
    }

    /// The day began 53 min 20 s ago.
    @Test func `Measures today's working time from midnight once the transcripts are read`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight: Date = now.addingTimeInterval(-3_200)
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        #expect(MenuBarDisplay.workingTimeToday(in: tokens, now: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.workingTimeToday(in: nil, now: now, calendar: calendar) == nil)

        var records: [TokenUsageRecord] = []
        // From 23:58: two of the four minutes to the next answer are today's.
        for minute in [-2.0, 2, 6, 10] {
            records.append(answer(at: midnight.addingTimeInterval(minute * 60)))
        }
        // After a pause, 12 minutes up to 00:52.
        for minute in [40.0, 44, 48, 52] {
            records.append(answer(at: midnight.addingTimeInterval(minute * 60)))
        }
        // Read later in the minute the menu bar counts from, 20 s after
        // `now`, still today's: 1 min 40 s more.
        records.append(answer(at: midnight.addingTimeInterval(53 * 60 + 40)))
        tokens.showPreview(records: records)

        let expected: TimeInterval = 23 * 60 + 40
        #expect(MenuBarDisplay.workingTimeToday(in: tokens, now: now, calendar: calendar) == expected)
    }

    @Test func `Takes today's working time from the transcripts when shown and reads them for it`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let settings = AppSettings(defaults: store.defaults)
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 3_600))
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        // An answer every four minutes for the last 20 minutes.
        var records: [TokenUsageRecord] = []
        for step in 0...5 {
            records.append(answer(at: now.addingTimeInterval(Double(step - 5) * 240)))
        }
        tokens.showPreview(records: records)
        settings.showsTokenUsage = false
        #expect(!settings.readsTokenUsage)

        settings.menuBarValue = .workingTimeToday
        let display = MenuBarDisplay.make(
            monitor: monitor, settings: settings, activity: nil, tokenUsage: tokens, now: now, calendar: calendar
        )

        #expect(settings.readsTokenUsage)
        #expect(display.text == "0:20")
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
        #expect(AppSettings(defaults: store.defaults).menuBarValue == .workingTimeToday)
    }
}

@MainActor
struct MenuBarClockTests {
    @Test func `Shows the current minute, like a timeline that ticks each minute`() {
        let clock = MenuBarClock(currentDate: { now.addingTimeInterval(20.7) })
        // 00:53:40.7 belongs to the minute that began at 00:53:00.
        #expect(clock.now == now.addingTimeInterval(-20))
    }

    @Test func `Tells the menu bar when it wakes up`() async {
        let clock = MenuBarClock()
        let woke = Mutex(false)
        withObservationTracking { _ = clock.now } onChange: { woke.withLock { $0 = true } }
        clock.wake(at: .distantPast)
        // During a full, parallel test run the wake-up can take a while.
        for _ in 0..<3_000 where !woke.withLock({ $0 }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(woke.withLock { $0 })
    }

    @Test func `Keeps only the latest wake-up`() async {
        let clock = MenuBarClock()
        await confirmation(expectedCount: 0) { woke in
            withObservationTracking { _ = clock.now } onChange: { woke() }
            clock.wake(at: .distantPast)
            clock.wake(at: nil)
            try? await Task.sleep(for: .milliseconds(300))
        }
    }
}

struct UsageLevelTests {
    @Test(arguments: [
        (0.0, UsageLevel.normal), (79.4, .normal), (79.5, .warning), (94, .warning), (95, .critical), (100, .critical),
    ])
    func `Switches at the same thresholds as the notifications`(used: Double, expected: UsageLevel) {
        #expect(UsageLevel(usedPercent: used, thresholds: .standard) == expected)
    }

    @Test func `Follows thresholds set in the settings`() {
        let early = UsageThresholds(warning: 60, critical: 85)
        #expect(UsageLevel(usedPercent: 65, thresholds: early) == .warning)
        #expect(UsageLevel(usedPercent: 65, thresholds: .standard) == .normal)
    }
}

struct ClaudeActivityTests {
    @Test func `Prefers waiting over working over idle`() {
        #expect(ClaudeActivity.aggregate([.idle, .working, .waiting]) == .waiting)
        #expect(ClaudeActivity.aggregate([.idle, .working]) == .working)
        #expect(ClaudeActivity.aggregate([.idle]) == .idle)
        #expect(ClaudeActivity.aggregate([]) == nil)
    }
}

@MainActor
struct MenuBarIconRendererTests {
    private func display(_ style: MenuBarStyle, activity: ClaudeActivity?) throws -> MenuBarDisplay {
        MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(style: style), activity: activity, locale: german
        )
    }

    @Test func `Fits the menu bar height`() throws {
        let image = MenuBarIconRenderer.image(for: try display(.ring, activity: .working))
        #expect(image.size.height == 18)
    }

    @Test func `Puts the dot inside the ring without taking space`() throws {
        let ring = MenuBarIconRenderer.image(for: try display(.ring, activity: nil))
        let ringWithDot = MenuBarIconRenderer.image(for: try display(.ring, activity: .idle))

        #expect(ringWithDot.size.width == ring.size.width)
    }

    /// Renders the image at 4x and returns the color at a point in image coordinates.
    private func color(of image: NSImage, at point: NSPoint) throws -> NSColor {
        let scale: CGFloat = 4
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * scale), pixelsHigh: Int(image.size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            image.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        }
        NSGraphicsContext.restoreGraphicsState()
        let x = Int(point.x * scale), y = rep.pixelsHigh - 1 - Int(point.y * scale)
        return try #require(rep.colorAt(x: x, y: y))
    }

    @Test(arguments: [MenuBarStyle.ring, .bars, .numbers])
    func `Draws the dot exactly where the pulse layer goes`(style: MenuBarStyle) throws {
        let display = try display(style, activity: .working)
        let rect = try #require(MenuBarIconRenderer.dotRect(for: display))
        let center = NSPoint(x: rect.midX, y: rect.midY)

        let drawn = try color(of: MenuBarIconRenderer.image(for: display), at: center)
        let left = try color(
            of: MenuBarIconRenderer.image(for: display, drawsDot: false), at: center
        )

        // Working is coral, neither the red of a nearly used-up limit (far less
        // green) nor the warning orange (no blue).
        #expect(drawn.redComponent > drawn.greenComponent + 0.2 && drawn.greenComponent > 0.38
            && drawn.blueComponent > 0.25 && drawn.alphaComponent > 0.9)
        #expect(left.alphaComponent < 0.1)
    }

    @Test func `Has no dot position without a session`() throws {
        #expect(MenuBarIconRenderer.dotRect(for: try display(.ring, activity: nil)) == nil)
    }

    @Test func `Stays narrow with a cost or a countdown`() throws {
        let data = try snapshot(sessionUsed: 13, weeklyUsed: 64)
        let percent = MenuBarIconRenderer.image(for: try display(.ring, activity: .working))
        let countdown = MenuBarIconRenderer.image(for: MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 4 * 3_600), hasError: false,
            preferences: preferences(value: .sessionReset), activity: .working, now: now, locale: german
        ))
        let cost = MenuBarIconRenderer.image(for: MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(value: .costToday), activity: .working,
            costToday: 1_234.56, locale: german
        ))

        #expect(countdown.size.width <= percent.size.width)
        #expect(cost.size.width < 70)
    }

    @Test func `Stays narrow with the working time`() {
        let data: UsageSnapshot = snapshot(sessionUsed: 13, sessionResetsIn: 4 * 3_600)
        let image = MenuBarIconRenderer.image(for: MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(value: .workingTimeToday), activity: .working,
            workingTimeToday: 26 * 3_600, now: now, locale: german
        ))

        #expect(image.size.width < 70)
    }

    @Test func `Puts the dot next to bars and numbers`() throws {
        for style in [MenuBarStyle.bars, .numbers] {
            let plain = MenuBarIconRenderer.image(for: try display(style, activity: nil))
            let withDot = MenuBarIconRenderer.image(for: try display(style, activity: .working))
            #expect(withDot.size.width > plain.size.width)
        }
    }
}

/// Renders the menu bar item in several states to PNG files for a visual
/// check. Runs only when `SNAPSHOT_DIR` is set, e.g. via
/// `TEST_RUNNER_SNAPSHOT_DIR=/tmp/shots xcodebuild test …`.
@MainActor
struct MenuBarSnapshotTests {
    nonisolated static let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]

    @Test(.enabled(if: directory != nil))
    func `Render menu bar states`() throws {
        let directory = try #require(Self.directory)
        let cases: [(String, MenuBarStyle, Double, Double, ClaudeActivity?, Bool)] = [
            ("ring-normal-working", .ring, 13, 64, .working, true),
            ("ring-warning-waiting", .ring, 85, 64, .waiting, true),
            ("ring-critical-idle", .ring, 95, 64, .idle, true),
            ("ring-mono-nodot", .ring, 13, 64, nil, false),
            ("ring-normal-waiting", .ring, 13, 64, .waiting, true),
            ("bars-working", .bars, 40, 85, .working, true),
            ("numbers-idle", .numbers, 13, 64, .idle, true),
        ]
        var rows: [NSImage] = []
        for (name, style, sessionUsed, weeklyUsed, activity, colors) in cases {
            let display = MenuBarDisplay.make(
                snapshot: try snapshot(sessionUsed: sessionUsed, weeklyUsed: weeklyUsed), hasError: false,
                preferences: preferences(style: style, colorsRing: colors), activity: activity, locale: german
            )
            let image = MenuBarIconRenderer.image(for: display)
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                rows.append(Self.render(image, appearance: appearance))
            }
            _ = name
        }
        try Self.writeSheet(rows, columns: 2, to: URL(filePath: directory).appending(path: "menubar.png"))
    }

    @Test(.enabled(if: directory != nil))
    func `Render cost and countdown in the menu bar`() throws {
        let directory = try #require(Self.directory)
        let running = snapshot(sessionUsed: 40, sessionResetsIn: 83 * 60 + 42, weeklyUsed: 85)
        let cases: [(MenuBarStyle, MenuBarValue, Double?, Bool, ClaudeActivity?)] = [
            (.ring, .costToday, 12.4, false, .working),
            (.ring, .costToday, 3.49, false, nil),
            (.ring, .costToday, nil, false, .idle),
            (.ring, .costToday, 264.5, true, .waiting),
            (.ring, .sessionReset, nil, false, .working),
            (.ring, .sessionReset, nil, true, nil),
            (.bars, .costToday, 1_234.56, false, .idle),
            (.numbers, .sessionReset, nil, false, .working),
            (.ring, .sessionCost, 4.2, false, .working),
            (.ring, .sessionCost, 52.6, true, nil),
            (.ring, .weeklyReset, nil, false, .idle),
            (.bars, .weeklyReset, nil, true, .working),
            (.numbers, .weeklyReset, nil, false, nil),
        ]
        var rows: [NSImage] = []
        for (style, value, cost, hasError, activity) in cases {
            let display = MenuBarDisplay.make(
                snapshot: running, hasError: hasError, preferences: preferences(style: style, value: value),
                activity: activity, costToday: cost, sessionCost: cost, now: now, locale: german
            )
            let image = MenuBarIconRenderer.image(for: display)
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                rows.append(Self.render(image, appearance: appearance))
            }
        }
        try Self.writeSheet(rows, columns: 2, to: URL(filePath: directory).appending(path: "menubar-values.png"))
    }

    @Test(.enabled(if: directory != nil))
    func `Render today's working time in the menu bar`() throws {
        let directory = try #require(Self.directory)
        let running: UsageSnapshot = snapshot(sessionUsed: 40, sessionResetsIn: 83 * 60 + 42, weeklyUsed: 85)
        let cases: [(MenuBarStyle, TimeInterval?, Bool, ClaudeActivity?)] = [
            (.ring, 4_740, false, .working),
            (.ring, nil, false, nil),
            (.ring, 37_500, true, .waiting),
            (.bars, 600, false, .idle),
            (.numbers, 4_740, false, .working),
        ]
        var rows: [NSImage] = []
        for (style, seconds, hasError, activity) in cases {
            let display = MenuBarDisplay.make(
                snapshot: running, hasError: hasError, preferences: preferences(style: style, value: .workingTimeToday),
                activity: activity, workingTimeToday: seconds, now: now, locale: german
            )
            let image = MenuBarIconRenderer.image(for: display)
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                rows.append(Self.render(image, appearance: appearance))
            }
        }
        try Self.writeSheet(rows, columns: 2, to: URL(filePath: directory).appending(path: "menubar-working-time.png"))
    }

    /// Draws the image at 4x on a menu-bar-like background.
    static func render(_ image: NSImage, appearance: NSAppearance.Name) -> NSImage {
        let scale: CGFloat = 4
        let size = NSSize(width: 120, height: 24)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            (appearance == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(origin: .zero, size: size).fill()
            let origin = NSPoint(x: 8, y: (size.height - image.size.height) / 2)
            if image.isTemplate {
                // The menu bar tints template images with the label color.
                let tinted = NSImage(size: image.size, flipped: false) { rect in
                    image.draw(in: rect)
                    NSColor.labelColor.set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            } else {
                image.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: size)
        result.addRepresentation(rep)
        return result
    }

    static func writeSheet(_ images: [NSImage], columns: Int, to url: URL) throws {
        let tile = images.first?.size ?? .zero
        let rows = (images.count + columns - 1) / columns
        let scale: CGFloat = 4
        let sheet = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(tile.width * scale) * columns, pixelsHigh: Int(tile.height * scale) * rows,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        sheet.size = NSSize(width: tile.width * CGFloat(columns), height: tile.height * CGFloat(rows))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
        for (index, image) in images.enumerated() {
            let x = CGFloat(index % columns) * tile.width
            let y = sheet.size.height - CGFloat(index / columns + 1) * tile.height
            image.draw(in: NSRect(x: x, y: y, width: tile.width, height: tile.height))
        }
        NSGraphicsContext.restoreGraphicsState()
        try sheet.representation(using: .png, properties: [:])!.write(to: url)
    }
}
