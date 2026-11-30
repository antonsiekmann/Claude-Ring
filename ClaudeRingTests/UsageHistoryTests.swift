import Foundation
import Testing
@testable import ClaudeRing

/// A fixed point in time on a whole second, like the samples store it.
private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func snapshot(session: Double?, sessionReset: Date?, weekly: Double? = nil, weeklyReset: Date? = nil) -> UsageSnapshot {
    UsageSnapshot(
        session: session.map { UsageWindowInfo(id: "session", usedPercent: $0, resetsAt: sessionReset) },
        weekly: weekly.map { UsageWindowInfo(id: "weekly", usedPercent: $0, resetsAt: weeklyReset) },
        scopedWeekly: [], breakdown: [], planName: nil
    )
}

private func sample(_ date: Date, weekly: Double, weeklyReset: Date?) -> UsageSample {
    UsageSample(date: date, session: nil, weekly: .init(usedPercent: weekly, resetsAt: weeklyReset))
}

@MainActor
struct UsageHistoryTests {
    private let store = TestDefaults()

    @Test func `Records the session and weekly readings of a request`() {
        let history = UsageHistory(defaults: nil)

        history.record(snapshot(session: 13, sessionReset: start.addingTimeInterval(3_600.3),
                                weekly: 40, weeklyReset: start.addingTimeInterval(86_400)),
                       at: start.addingTimeInterval(0.4))

        #expect(history.samples == [UsageSample(
            date: start,
            session: .init(usedPercent: 13, resetsAt: start.addingTimeInterval(3_600)),
            weekly: .init(usedPercent: 40, resetsAt: start.addingTimeInterval(86_400))
        )])
    }

    @Test func `Ignores a request without session and weekly limits`() {
        let history = UsageHistory(defaults: nil)

        history.record(snapshot(session: nil, sessionReset: nil), at: start)

        #expect(history.samples.isEmpty)
    }

    @Test func `Keeps only the start and the end of a pause`() {
        let history = UsageHistory(defaults: nil)
        let reset = start.addingTimeInterval(4 * 3_600)

        for (minute, used) in [(0, 2.0), (5, 6), (10, 9), (15, 9), (20, 9), (25, 9)] {
            history.record(snapshot(session: used, sessionReset: reset), at: start.addingTimeInterval(Double(minute) * 60))
        }

        #expect(history.samples.map(\.date) == [0, 5, 10, 25].map { start.addingTimeInterval($0 * 60) })
        #expect(history.samples.map { $0.session?.usedPercent } == [2, 6, 9, 9])
    }

    @Test func `Takes the same percentage in a new window as a change`() {
        let history = UsageHistory(defaults: nil)
        let first = start.addingTimeInterval(600)
        let second = start.addingTimeInterval(5 * 3_600 + 600)

        for (minute, reset) in [(0, first), (5, first), (10, second)] {
            history.record(snapshot(session: 0, sessionReset: reset), at: start.addingTimeInterval(Double(minute) * 60))
        }

        #expect(history.samples.count == 3)
    }

    @Test func `Ignores a reset time that moves by a second`() {
        let history = UsageHistory(defaults: nil)
        let reset = start.addingTimeInterval(3_600)

        for minute in 0..<4 {
            history.record(snapshot(session: 20, sessionReset: reset.addingTimeInterval(Double(minute % 2))),
                           at: start.addingTimeInterval(Double(minute) * 60))
        }

        #expect(history.samples.count == 2)
    }

    @Test func `Thins out older samples and forgets what is older than eight days`() {
        let reset = start.addingTimeInterval(86_400)
        var samples = [sample(start.addingTimeInterval(-9 * 86_400), weekly: 1, weeklyReset: start.addingTimeInterval(-2 * 86_400))]
        // Three days ago, every ten minutes for three hours.
        samples += (0..<18).map { sample(start.addingTimeInterval(-3 * 86_400 + Double($0) * 600), weekly: 20 + Double($0), weeklyReset: reset) }
        // The last eight hours, every minute.
        samples += (0...480).map { sample(start.addingTimeInterval(-8 * 3_600 + Double($0) * 60), weekly: 40 + Double($0) / 10, weeklyReset: reset) }

        let kept = UsageHistory.thinned(samples, now: start)

        #expect(kept.allSatisfy { start.timeIntervalSince($0.date) <= UsageHistory.retention })
        #expect(kept.filter { start.timeIntervalSince($0.date) < 6 * 3_600 }.count == 360)
        for (previous, next) in zip(kept, kept.dropFirst()) {
            let age = start.timeIntervalSince(next.date)
            #expect(next.date.timeIntervalSince(previous.date) >= UsageHistory.spacing(forAge: age))
        }
        #expect(kept.filter { start.timeIntervalSince($0.date) > 86_400 }.count == 3)
    }

    @Test func `Keeps the first sample of a new window when thinning`() {
        let old = start.addingTimeInterval(-2 * 86_400)
        let samples = [
            sample(old, weekly: 90, weeklyReset: old.addingTimeInterval(120)),
            sample(old.addingTimeInterval(300), weekly: 1, weeklyReset: old.addingTimeInterval(7 * 86_400)),
            sample(old.addingTimeInterval(600), weekly: 2, weeklyReset: old.addingTimeInterval(7 * 86_400)),
        ]

        #expect(UsageHistory.thinned(samples, now: start).map(\.weekly?.usedPercent) == [90, 1])
    }

    @Test func `Keeps pauses and the peak before a reset when thinning`() {
        let old = start.addingTimeInterval(-2 * 86_400)
        let week = old.addingTimeInterval(86_400)
        let next = old.addingTimeInterval(8 * 86_400)
        let readings: [(minutes: Double, used: Double, reset: Date)] = [
            (0, 10, week), (10, 15, week), (20, 20, week),
            // A pause of four and a half hours.
            (30, 25, week), (300, 25, week),
            (310, 30, week), (320, 40, week),
            // The week starts over.
            (325, 1, next),
        ]
        let samples = readings.map { sample(old.addingTimeInterval($0.minutes * 60), weekly: $0.used, weeklyReset: $0.reset) }

        #expect(UsageHistory.thinned(samples, now: start).map(\.weekly?.usedPercent) == [10, 25, 25, 40, 1])
    }

    @Test func `Starts over from a clock that was set back`() {
        let history = UsageHistory(defaults: nil)
        let reset = start.addingTimeInterval(3_600)
        history.record(snapshot(session: 10, sessionReset: reset), at: start)
        history.record(snapshot(session: 20, sessionReset: reset), at: start.addingTimeInterval(600))

        history.record(snapshot(session: 15, sessionReset: reset), at: start.addingTimeInterval(300))

        #expect(history.samples.map(\.session?.usedPercent) == [10, 15])
    }

    @Test func `Restores the history from the user defaults`() {
        let history = UsageHistory(defaults: store.defaults)
        let reset = start.addingTimeInterval(3_600)
        history.record(snapshot(session: 10, sessionReset: reset, weekly: 30, weeklyReset: nil), at: start)
        history.record(snapshot(session: 12, sessionReset: reset, weekly: 31, weeklyReset: nil), at: start.addingTimeInterval(300))

        #expect(UsageHistory(defaults: store.defaults).samples == history.samples)
        #expect(UsageHistory(defaults: TestDefaults().defaults).samples.isEmpty)
    }

    @Test func `Forgets everything for another account`() {
        let history = UsageHistory(defaults: store.defaults)
        history.record(snapshot(session: 10, sessionReset: start.addingTimeInterval(3_600)), at: start)

        history.removeAll()

        #expect(history.samples.isEmpty)
        #expect(UsageHistory(defaults: store.defaults).samples.isEmpty)
    }

    /// Requests every five minutes for eight days, with work from nine to six.
    @Test func `Stays small for a week of requests`() throws {
        let history = UsageHistory(defaults: store.defaults)
        let calendar = Calendar(identifier: .gregorian)
        let weekStart = start.addingTimeInterval(-8 * 86_400)
        var session = 0.0
        var sessionReset: Date?
        var weekly = 0.0
        var weeklyReset = weekStart.addingTimeInterval(7 * 86_400)
        var date = weekStart
        while date <= start {
            let hour = calendar.component(.hour, from: date)
            if let reset = sessionReset, reset <= date {
                session = 0
                sessionReset = nil
            }
            if weeklyReset <= date {
                weekly = 0
                weeklyReset.addTimeInterval(7 * 86_400)
            }
            if (9..<18).contains(hour) {
                if sessionReset == nil { sessionReset = date.addingTimeInterval(5 * 3_600) }
                session = min(100, session + 1.5)
                weekly = min(100, weekly + 0.1)
            }
            history.record(snapshot(session: session, sessionReset: sessionReset, weekly: weekly, weeklyReset: weeklyReset), at: date)
            date.addTimeInterval(300)
        }

        let stored = try #require(store.defaults.data(forKey: "usageHistory"))
        #expect(history.samples.count < 400)
        #expect(stored.count < 32_000, "Stored \(stored.count) bytes for \(history.samples.count) samples")
    }
}

// MARK: - Recording

/// Answers every usage request alike, without shared state, so it can't
/// disturb the serialized suite that scripts `StubUsageServer`.
private final class SteadyUsageServer: URLProtocol, @unchecked Sendable {
    static let body = #"""
    { "limits": [ { "kind": "session", "percent": 13, "resets_at": "2099-01-01T00:00:00Z" },
                  { "kind": "weekly_all", "percent": 41, "resets_at": "2099-01-03T00:00:00Z" } ] }
    """#

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Throttles every usage request.
private final class ThrottlingUsageServer: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private struct ValidKeychain: KeychainReading {
    func readSecret() async throws -> Data {
        let expiry = Int(Date.now.addingTimeInterval(3_600).timeIntervalSince1970 * 1000)
        return Data(#"{ "claudeAiOauth": { "accessToken": "t", "expiresAt": \#(expiry), "subscriptionType": "max" } }"#.utf8)
    }
}

private struct SignedIn: LoginChecking {
    func hasLogin() async -> Bool { true }
}

private struct NoProfile: AccountProfileReading {
    func profile() async throws -> ClaudeAccountProfile? { nil }
}

@MainActor
struct UsageHistoryRecordingTests {
    private let store = TestDefaults()

    private func makeMonitor(server: URLProtocol.Type, history: UsageHistory) -> UsageMonitor {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [server]
        return UsageMonitor(
            settings: AppSettings(defaults: store.defaults),
            credentials: CredentialProvider(keychain: ValidKeychain(), fallbackFileURL: URL(filePath: "/nonexistent/credentials.json"),
                                            minimumReloadInterval: .zero),
            apiClient: UsageAPIClient(session: URLSession(configuration: configuration)),
            cache: nil,
            history: history,
            loginChecker: SignedIn(),
            profileReader: NoProfile()
        )
    }

    @Test func `Records each successful request, and nothing for a failed one`() async {
        let history = UsageHistory(defaults: nil)

        _ = await makeMonitor(server: SteadyUsageServer.self, history: history).refreshAndScheduleNext()
        _ = await makeMonitor(server: ThrottlingUsageServer.self, history: history).refreshAndScheduleNext()

        #expect(history.samples.count == 1)
        #expect(history.samples.first?.session?.usedPercent == 13)
        #expect(history.samples.first?.weekly?.usedPercent == 41)
    }
}

// MARK: - Chart

struct UsageTimelineTests {
    @Test func `Draws each window as a line of its own and marks the resets in the span`() {
        let firstReset = start.addingTimeInterval(-3 * 3_600)
        let secondReset = start.addingTimeInterval(2 * 3_600)
        let samples = [
            // Before the span; its window resets inside.
            UsageSample(date: start.addingTimeInterval(-27 * 3_600), session: .init(usedPercent: 50, resetsAt: start.addingTimeInterval(-23 * 3_600)), weekly: nil),
            UsageSample(date: start.addingTimeInterval(-5 * 3_600), session: .init(usedPercent: 10, resetsAt: firstReset), weekly: nil),
            UsageSample(date: start.addingTimeInterval(-4 * 3_600), session: .init(usedPercent: 60, resetsAt: firstReset), weekly: nil),
            UsageSample(date: start.addingTimeInterval(-2.5 * 3_600), session: .init(usedPercent: 0, resetsAt: nil), weekly: nil),
            UsageSample(date: start.addingTimeInterval(-2 * 3_600), session: .init(usedPercent: 5, resetsAt: secondReset), weekly: nil),
            UsageSample(date: start, session: .init(usedPercent: 25, resetsAt: secondReset), weekly: nil),
        ]

        let timeline = UsageTimeline(samples: samples, windowID: "session", from: start.addingTimeInterval(-24 * 3_600), to: start)

        #expect(timeline.points.map(\.used) == [10, 60, 0, 5, 25])
        #expect(timeline.points.map(\.segment) == [0, 0, 1, 2, 2])
        #expect(timeline.resets == [start.addingTimeInterval(-23 * 3_600), firstReset])
        #expect(timeline.latest?.used == 25)
    }

    @Test func `Shows nothing for a window the history doesn't keep`() {
        let samples = [UsageSample(date: start, session: .init(usedPercent: 5, resetsAt: nil), weekly: nil)]

        let timeline = UsageTimeline(samples: samples, windowID: "weekly", from: start.addingTimeInterval(-86_400), to: start)

        #expect(timeline.points.isEmpty)
        #expect(timeline.resets.isEmpty)
    }

    // MARK: Forecast

    /// Session readings of the window that resets at `reset`, minutes
    /// relative to the end of the span.
    private func session(_ readings: [(minutes: Double, used: Double)], resetsAt reset: Date) -> [UsageSample] {
        readings.map {
            UsageSample(date: start.addingTimeInterval($0.minutes * 60),
                        session: .init(usedPercent: $0.used, resetsAt: reset), weekly: nil)
        }
    }

    @Test func `Continues the line to the limit at the expected time`() throws {
        let reset = start.addingTimeInterval(3 * 3_600)
        let samples = session([(-60, 10), (-30, 25), (0, 40)], resetsAt: reset)
        let current = UsageWindowInfo(id: "session", usedPercent: 40, resetsAt: reset)

        let timeline = UsageTimeline(samples: samples, windowID: "session", from: start.addingTimeInterval(-86_400), to: start,
                                     current: current)

        // 30 points an hour reach 100 % in two hours, before the reset.
        let forecast = try #require(timeline.forecast)
        #expect(forecast.start == UsageForecast.Point(date: start, used: 40))
        #expect(forecast.end.used == 100)
        #expect(abs(forecast.end.date.timeIntervalSince(start.addingTimeInterval(2 * 3_600))) < 1)
        #expect(UsageForecast(window: current, samples: samples, now: start) == .runsOut(at: forecast.end.date))
        #expect(timeline.domainEnd == forecast.end.date)
    }

    @Test func `Continues the line to the usage expected at the reset when the window lasts`() throws {
        let reset = start.addingTimeInterval(3 * 3_600)
        let samples = session([(-60, 10), (0, 20)], resetsAt: reset)
        let current = UsageWindowInfo(id: "session", usedPercent: 20, resetsAt: reset)

        let timeline = UsageTimeline(samples: samples, windowID: "session", from: start.addingTimeInterval(-86_400), to: start,
                                     current: current)

        // 10 points an hour for the three hours to the reset.
        let forecast = try #require(timeline.forecast)
        #expect(forecast.start == UsageForecast.Point(date: start, used: 20))
        #expect(forecast.end.date == reset)
        #expect(abs(forecast.end.used - 50) < 1e-6)
        #expect(timeline.domainEnd == reset)
    }

    @Test func `Reaches beyond the weekly span no further than the reset`() throws {
        let reset = start.addingTimeInterval(3 * 86_400)
        // Two days at 10 points a day.
        var samples: [UsageSample] = []
        for hours in stride(from: -48.0, through: 0, by: 6) {
            let used: Double = 30 + 10 * hours / 24
            let reading = UsageSample.Reading(usedPercent: used, resetsAt: reset)
            samples.append(UsageSample(date: start.addingTimeInterval(hours * 3_600), session: nil, weekly: reading))
        }
        let current = UsageWindowInfo(id: "weekly", usedPercent: 30, resetsAt: reset)

        let timeline = UsageTimeline(samples: samples, windowID: "weekly", from: start.addingTimeInterval(-7 * 86_400), to: start,
                                     current: current)

        // Three more days at that pace end at 60 %.
        let forecast = try #require(timeline.forecast)
        #expect(forecast.start == UsageForecast.Point(date: start, used: 30))
        #expect(forecast.end.date == reset)
        #expect(abs(forecast.end.used - 60) < 1e-6)
        #expect(timeline.domainEnd == reset)
    }

    @Test func `Draws no forecast without the current window or a forecast for it`() {
        let reset = start.addingTimeInterval(3 * 3_600)
        let growing = session([(-60, 10), (-30, 25), (0, 40)], resetsAt: reset)
        let flat = session([(-30, 20), (0, 20)], resetsAt: reset)
        let from = start.addingTimeInterval(-86_400)
        let running = UsageWindowInfo(id: "session", usedPercent: 40, resetsAt: reset)
        let standing = UsageWindowInfo(id: "session", usedPercent: 20, resetsAt: reset)

        let withoutWindow = UsageTimeline(samples: growing, windowID: "session", from: from, to: start)
        // The session's forecast doesn't belong in the weekly chart.
        let otherChart = UsageTimeline(samples: growing, windowID: "weekly", from: from, to: start, current: running)
        let standingStill = UsageTimeline(samples: flat, windowID: "session", from: from, to: start, current: standing)

        #expect(withoutWindow.forecast == nil)
        #expect(withoutWindow.domainEnd == start)
        #expect(otherChart.forecast == nil)
        #expect(standingStill.forecast == nil)
        #expect(standingStill.domainEnd == start)
    }
}
