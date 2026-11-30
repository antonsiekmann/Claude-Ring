import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

/// A fixed point in time on a whole second, twenty seconds into a minute, so
/// times a few minutes away keep their minute when formatted.
private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func snapshot(session: Double, sessionReset: Date?) -> UsageSnapshot {
    UsageSnapshot(
        session: UsageWindowInfo(id: "session", usedPercent: session, resetsAt: sessionReset),
        weekly: nil, scopedWeekly: [], breakdown: [], planName: nil
    )
}

struct UsageForecastTests {
    private let reset = now.addingTimeInterval(3 * 3_600)

    /// Session readings, minutes relative to now.
    private func session(_ readings: [(minutes: Double, used: Double)], resetsAt: Date? = nil) -> [UsageSample] {
        readings.map {
            UsageSample(date: now.addingTimeInterval($0.minutes * 60),
                        session: .init(usedPercent: $0.used, resetsAt: resetsAt ?? reset), weekly: nil)
        }
    }

    private func window(_ used: Double, resetsAt: Date?, id: String = "session") -> UsageWindowInfo {
        UsageWindowInfo(id: id, usedPercent: used, resetsAt: resetsAt)
    }

    private func expectRunsOut(_ forecast: UsageForecast?, at expected: Date, sourceLocation: SourceLocation = #_sourceLocation) {
        guard case .runsOut(let date)? = forecast else {
            Issue.record("Expected a time, got \(String(describing: forecast))", sourceLocation: sourceLocation)
            return
        }
        #expect(abs(date.timeIntervalSince(expected)) < 1, sourceLocation: sourceLocation)
    }

    @Test func `Tells when the session runs out at the pace so far`() {
        let samples = session([(-60, 10), (-30, 25), (0, 40)])

        let forecast = UsageForecast(window: window(40, resetsAt: reset), samples: samples, now: now)

        expectRunsOut(forecast, at: now.addingTimeInterval(2 * 3_600))
    }

    @Test func `Says the session lasts until the reset at a slower pace`() {
        let samples = session([(-60, 10), (0, 20)])

        #expect(UsageForecast(window: window(20, resetsAt: reset), samples: samples, now: now) == .lastsUntilReset)
    }

    @Test func `Needs two samples at least ten minutes apart`() {
        let current = window(40, resetsAt: reset)

        #expect(UsageForecast(window: current, samples: session([(0, 40)]), now: now) == nil)
        #expect(UsageForecast(window: current, samples: session([(-9, 30), (0, 40)]), now: now) == nil)
        expectRunsOut(UsageForecast(window: current, samples: session([(-10, 30), (0, 40)]), now: now),
                      at: now.addingTimeInterval(60 * 60))
    }

    @Test func `Needs usage that grows`() {
        #expect(UsageForecast(window: window(20, resetsAt: reset), samples: session([(-30, 20), (0, 20)]), now: now) == nil)
    }

    @Test func `Leaves out the samples of other windows`() {
        let current = session([(-60, 10), (-30, 25), (0, 40)])
        // The window before, which ended an hour ago, and a reading of another window in between.
        let others = session([(-180, 70), (-150, 90)], resetsAt: now.addingTimeInterval(-3_600))
            + session([(-100, 95)], resetsAt: now.addingTimeInterval(-1_800))

        let forecast = UsageForecast(window: window(40, resetsAt: reset), samples: (others + current).sorted { $0.date < $1.date }, now: now)

        expectRunsOut(forecast, at: now.addingTimeInterval(2 * 3_600))
    }

    @Test func `Starts over after the usage dropped within the window`() {
        let samples = session([(-60, 50), (-45, 60), (-30, 5), (-15, 10), (0, 15)])

        // From 5 % half an hour ago: 20 points an hour, 85 to go in three hours.
        #expect(UsageForecast(window: window(15, resetsAt: reset), samples: samples, now: now) == .lastsUntilReset)
    }

    @Test func `Weighs a pause by its length, not by its number of samples`() throws {
        let busy = (0...30).map { UsageForecast.Point(date: now.addingTimeInterval(Double($0) * 60), used: Double($0)) }
        let pauseAsStartAndEnd = busy + [.init(date: now.addingTimeInterval(120 * 60), used: 30)]
        let pauseEveryMinute = busy + (31...120).map { UsageForecast.Point(date: now.addingTimeInterval(Double($0) * 60), used: 30) }

        let sparse = try #require(UsageForecast.slope(of: pauseAsStartAndEnd))
        let dense = try #require(UsageForecast.slope(of: pauseEveryMinute))

        #expect(abs(sparse - dense) < 1e-9)
        // A point a minute while busy, but three quarters of the time paused.
        #expect(sparse * 60 < 0.2)
    }

    @Test func `Forecasts the weekly limit by the pace of the week`() {
        let weeklyReset = now.addingTimeInterval(2 * 86_400)
        func weekly(perDay pace: Double) -> [UsageSample] {
            stride(from: -72.0, through: 0, by: 6).map { hours in
                UsageSample(date: now.addingTimeInterval(hours * 3_600), session: nil,
                            weekly: .init(usedPercent: 80 + pace * hours / 24, resetsAt: weeklyReset))
            }
        }
        let current = window(80, resetsAt: weeklyReset, id: "weekly")

        expectRunsOut(UsageForecast(window: current, samples: weekly(perDay: 20), now: now), at: now.addingTimeInterval(86_400))
        #expect(UsageForecast(window: current, samples: weekly(perDay: 8), now: now) == .lastsUntilReset)
    }

    /// Weekly readings, hours relative to now.
    private func weekly(_ readings: [(hours: Double, used: Double)], resetsAt: Date) -> [UsageSample] {
        readings.map {
            UsageSample(date: now.addingTimeInterval($0.hours * 3_600), session: nil,
                        weekly: .init(usedPercent: $0.used, resetsAt: resetsAt))
        }
    }

    @Test func `Counts a short stretch of the week from its start`() {
        // The week started two days ago, while the Mac slept.
        let reset = now.addingTimeInterval(5 * 86_400)

        // Half an hour of work after the weekend: the week easily lasts.
        #expect(UsageForecast(window: window(1, resetsAt: reset, id: "weekly"),
                              samples: weekly([(-0.5, 0), (0, 1)], resetsAt: reset), now: now) == .lastsUntilReset)

        // Right after an update: 40 % in two days runs out in about three more, not tomorrow.
        let forecast = UsageForecast(window: window(41, resetsAt: reset, id: "weekly"),
                                     samples: weekly([(-0.5, 40), (0, 41)], resetsAt: reset), now: now)
        guard case .runsOut(let date)? = forecast else {
            Issue.record("Expected a time, got \(String(describing: forecast))")
            return
        }
        #expect(date > now.addingTimeInterval(2 * 86_400) && date < now.addingTimeInterval(4 * 86_400))
    }

    @Test func `Gives no weekly forecast on the first day of a week`() {
        // The week started two hours ago, and a busy start would run it out tonight.
        let reset = now.addingTimeInterval(7 * 86_400 - 2 * 3_600)

        #expect(UsageForecast(window: window(4, resetsAt: reset, id: "weekly"),
                              samples: weekly([(-1.5, 0), (0, 4)], resetsAt: reset), now: now) == nil)
    }

    @Test func `Gives no forecast without a reset ahead, for a used-up window or another limit`() {
        let samples = session([(-60, 10), (-30, 25), (0, 40)])

        #expect(UsageForecast(window: window(40, resetsAt: nil), samples: samples, now: now) == nil)
        #expect(UsageForecast(window: window(40, resetsAt: now.addingTimeInterval(-1)), samples: samples, now: now) == nil)
        #expect(UsageForecast(window: window(100, resetsAt: reset), samples: samples, now: now) == nil)
        #expect(UsageForecast(window: window(40, resetsAt: reset, id: "weekly_scoped_opus"), samples: samples, now: now) == nil)
    }

    @Test func `Gives no forecast once the expected time has passed`() {
        let soon = now.addingTimeInterval(3_600)
        // Hours old: at that pace the limit would have come an hour ago.
        let samples = session([(-240, 10), (-180, 40)], resetsAt: soon)

        #expect(UsageForecast(window: window(40, resetsAt: soon), samples: samples, now: now) == nil)
    }

    // MARK: Pace

    @Test func `Gives the pace and the latest reading the forecast starts from`() throws {
        let samples = session([(-60, 10), (-30, 25), (0, 40)])

        let pace = try #require(UsageForecast.pace(window: window(40, resetsAt: reset), samples: samples, now: now))

        #expect(pace.latest == UsageForecast.Point(date: now, used: 40))
        // 15 points every half hour.
        #expect(abs(pace.slope * 3_600 - 30) < 1e-9)
        #expect(pace.resetsAt == reset)
        #expect(abs(pace.limitTime.timeIntervalSince(now.addingTimeInterval(2 * 3_600))) < 1)
    }

    @Test func `Expects the usage at the pace, up to the limit`() {
        let latest = UsageForecast.Point(date: now, used: 40)
        let pace = UsageForecast.Pace(latest: latest, slope: 30.0 / 3_600, resetsAt: reset)

        #expect(abs(pace.used(at: now.addingTimeInterval(3_600)) - 70) < 1e-9)
        #expect(pace.used(at: now.addingTimeInterval(3 * 3_600)) == 100)
    }

    @Test func `Decides from the pace as from the samples`() throws {
        let runningOut = session([(-60, 10), (-30, 25), (0, 40)])
        let lasting = session([(-60, 10), (0, 20)])
        let standingStill = session([(-30, 20), (0, 20)])

        let fast = try #require(UsageForecast.pace(window: window(40, resetsAt: reset), samples: runningOut, now: now))
        let slow = try #require(UsageForecast.pace(window: window(20, resetsAt: reset), samples: lasting, now: now))

        let expected = UsageForecast(window: window(40, resetsAt: reset), samples: runningOut, now: now)
        #expect(expected != nil)
        #expect(UsageForecast(pace: fast, now: now) == expected)
        #expect(UsageForecast(pace: slow, now: now) == .lastsUntilReset)
        #expect(UsageForecast.pace(window: window(20, resetsAt: reset), samples: standingStill, now: now) == nil)
    }

    @Test func `Keeps the pace when the expected time has passed, and leaves that to the forecast`() throws {
        let soon = now.addingTimeInterval(3_600)
        let samples = session([(-240, 10), (-180, 40)], resetsAt: soon)

        let pace = try #require(UsageForecast.pace(window: window(40, resetsAt: soon), samples: samples, now: now))

        #expect(pace.latest == UsageForecast.Point(date: now.addingTimeInterval(-180 * 60), used: 40))
        #expect(UsageForecast(pace: pace, now: now) == nil)
    }
}

// MARK: - Notification

@MainActor
struct ForecastAlertTests {
    private let store = TestDefaults()
    private let reset = now.addingTimeInterval(3 * 3_600)

    /// A session at 70 % that grew for half an hour at a pace that reaches
    /// the limit `minutes` after `date`.
    private func history(reachingLimitIn minutes: Double, at date: Date = now, resetsAt: Date) -> UsageHistory {
        let history = UsageHistory(defaults: nil)
        let pace = 30 / minutes
        history.record(snapshot(session: 70 - pace * 30, sessionReset: resetsAt), at: date.addingTimeInterval(-30 * 60))
        history.record(snapshot(session: 70, sessionReset: resetsAt), at: date)
        return history
    }

    @Test func `Announces the session limit half an hour ahead, once per window`() {
        let alert = ForecastAlert(history: history(reachingLimitIn: 25, resetsAt: reset))
        let limit = now.addingTimeInterval(25 * 60)

        let first = alert.alert(for: snapshot(session: 70, sessionReset: reset), isEnabled: true, defaults: store.defaults, now: now)
        let again = alert.alert(for: snapshot(session: 72, sessionReset: reset), isEnabled: true, defaults: store.defaults,
                                now: now.addingTimeInterval(60))

        #expect(first == ForecastAlert.Alert(
            id: "session-forecast",
            title: "Sitzungslimit voraussichtlich um \(limit.formatted(date: .omitted, time: .shortened)) erreicht",
            body: "Noch 30 % übrig. Reset \(reset.formatted(date: .omitted, time: .shortened))"
        ))
        #expect(again == nil)

        // The next window gets one of its own.
        let later = reset.addingTimeInterval(3_600)
        let nextReset = reset.addingTimeInterval(5 * 3_600)
        let next = ForecastAlert(history: history(reachingLimitIn: 20, at: later, resetsAt: nextReset))
        #expect(next.alert(for: snapshot(session: 70, sessionReset: nextReset), isEnabled: true, defaults: store.defaults, now: later) != nil)
    }

    @Test func `Waits until the limit is half an hour away`() {
        let alert = ForecastAlert(history: history(reachingLimitIn: 45, resetsAt: reset))

        #expect(alert.alert(for: snapshot(session: 70, sessionReset: reset), isEnabled: true, defaults: store.defaults, now: now) == nil)
    }

    @Test func `Stays quiet when switched off, without history, or when the session lasts`() {
        let current = snapshot(session: 70, sessionReset: reset)
        let soon = ForecastAlert(history: history(reachingLimitIn: 25, resetsAt: reset))

        #expect(soon.alert(for: current, isEnabled: false, defaults: store.defaults, now: now) == nil)
        #expect(ForecastAlert(history: nil).alert(for: current, isEnabled: true, defaults: store.defaults, now: now) == nil)
        let lasting = ForecastAlert(history: history(reachingLimitIn: 4 * 60, resetsAt: reset))
        #expect(lasting.alert(for: current, isEnabled: true, defaults: store.defaults, now: now) == nil)
        // None of that used up the one notification of this window.
        #expect(soon.alert(for: current, isEnabled: true, defaults: store.defaults, now: now) != nil)
    }
}

/// Collects what the notifier hands to macOS.
@MainActor
private final class CollectedNotifications {
    private(set) var requests: [UNNotificationRequest] = []

    func append(_ request: UNNotificationRequest) {
        requests.append(request)
    }
}

@MainActor
struct ForecastNotificationTests {
    private let store = TestDefaults()

    @Test func `Sends the forecast through the notifier only when switched on`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = CollectedNotifications()
        let notifier = UsageNotifier(
            settings: settings, defaults: store.defaults,
            authorizationStatus: { .authorized }, deliver: { collected.append($0) }
        )
        await notifier.refreshAuthorization()
        // The notifier reads the clock: half an hour of 1.2 points a minute up to 70 %.
        let reset = Date.now.addingTimeInterval(3 * 3_600)
        let history = UsageHistory(defaults: nil)
        history.record(snapshot(session: 34, sessionReset: reset), at: .now.addingTimeInterval(-30 * 60))
        history.record(snapshot(session: 70, sessionReset: reset), at: .now)
        notifier.forecastAlert = ForecastAlert(history: history)

        notifier.evaluate(snapshot(session: 70, sessionReset: reset))
        #expect(collected.requests.isEmpty)

        settings.notifiesBeforeSessionLimit = true
        notifier.evaluate(snapshot(session: 70, sessionReset: reset))
        notifier.evaluate(snapshot(session: 70, sessionReset: reset))

        #expect(collected.requests.map(\.identifier) == ["session-forecast"])
        #expect(collected.requests.first?.content.title.hasPrefix("Sitzungslimit voraussichtlich um ") == true)
    }
}
