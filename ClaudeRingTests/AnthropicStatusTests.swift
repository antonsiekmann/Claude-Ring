import Foundation
import Synchronization
import Testing
import UserNotifications
@testable import ClaudeRing

/// Answers of status.claude.com/api/v2/summary.json.
private enum RecordedSummary {
    /// Recorded on 30 November 2026, shortened to three components and one
    /// incident update.
    static let incident = #"""
    {"page":{"id":"tymt9n04zgry","name":"Claude","url":"https://status.claude.com","time_zone":"Etc/UTC","updated_at":"2026-11-30T15:09:20.606Z"},"components":[{"id":"rwppv331jlwc","name":"claude.ai","status":"degraded_performance","created_at":"2023-07-11T17:52:24.275Z","updated_at":"2026-11-27T10:40:12.334Z","position":1,"description":null,"showcase":true,"start_date":"2023-07-11","group_id":null,"page_id":"tymt9n04zgry","group":false,"only_show_if_degraded":false},{"id":"k8w3r06qmzrp","name":"Claude API (api.anthropic.com)","status":"operational","created_at":"2023-07-11T17:53:10.880Z","updated_at":"2026-11-27T10:40:12.367Z","position":3,"description":null,"showcase":true,"start_date":"2023-07-11","group_id":null,"page_id":"tymt9n04zgry","group":false,"only_show_if_degraded":false},{"id":"yyzkbfz2thpt","name":"Claude Code","status":"operational","created_at":"2025-05-22T21:35:29.822Z","updated_at":"2026-11-27T10:40:12.396Z","position":4,"description":null,"showcase":true,"start_date":"2025-02-06","group_id":null,"page_id":"tymt9n04zgry","group":false,"only_show_if_degraded":false}],"incidents":[{"id":"3vbyqgnswwxq","name":"Claude for Microsoft 365 add-in missing for some users","status":"monitoring","created_at":"2026-11-24T00:10:40.018Z","updated_at":"2026-11-27T19:48:22.177Z","monitoring_at":"2026-11-27T19:48:22.149Z","resolved_at":null,"impact":"major","shortlink":"https://stspg.io/ffdq2qfv8frk","started_at":"2026-11-24T00:10:40.012Z","page_id":"tymt9n04zgry","incident_updates":[{"id":"7d8r8dpq7ymm","status":"monitoring","body":"Our upstream provider has applied a mitigation for the issue that caused the Claude add-in to disappear from Excel, Word","incident_id":"3vbyqgnswwxq","created_at":"2026-11-27T19:48:22.149Z","updated_at":"2026-11-27T19:48:22.149Z","display_at":"2026-11-27T19:48:22.149Z","affected_components":[{"code":"rwppv331jlwc","name":"claude.ai","old_status":"degraded_performance","new_status":"degraded_performance"}],"deliver_notifications":true,"custom_tweet":null,"tweet_id":null}],"components":[{"id":"rwppv331jlwc","name":"claude.ai","status":"degraded_performance","created_at":"2023-07-11T17:52:24.275Z","updated_at":"2026-11-27T10:40:12.334Z","position":1,"description":null,"showcase":true,"start_date":"2023-07-11","group_id":null,"page_id":"tymt9n04zgry","group":false,"only_show_if_degraded":false}],"reminder_intervals":"[]"}],"scheduled_maintenances":[],"status":{"indicator":"minor","description":"Partially Degraded Service"}}
    """#

    /// The same page with everything working.
    static let allClear = #"""
    {"page":{"id":"tymt9n04zgry","name":"Claude","url":"https://status.claude.com","time_zone":"Etc/UTC","updated_at":"2026-11-30T15:09:20.606Z"},"components":[{"id":"yyzkbfz2thpt","name":"Claude Code","status":"operational","created_at":"2025-05-22T21:35:29.822Z","updated_at":"2026-11-27T10:40:12.396Z","position":4,"description":null,"showcase":true,"start_date":"2025-02-06","group_id":null,"page_id":"tymt9n04zgry","group":false,"only_show_if_degraded":false}],"incidents":[],"scheduled_maintenances":[],"status":{"indicator":"none","description":"All Systems Operational"}}
    """#

    /// Shaped like Statuspage's documented example: an older incident being
    /// watched, a newer one investigated, a late resolved one, a maintenance
    /// in progress and one announced for later.
    static let busy = #"""
    {"page":{"id":"tymt9n04zgry","name":"Claude","url":"https://status.claude.com","time_zone":"Etc/UTC","updated_at":"2026-11-30T15:09:20.606Z"},"components":[],
     "incidents":[
      {"id":"old","name":"Slow responses on claude.ai","status":"monitoring","created_at":"2026-11-30T08:00:00.000Z","updated_at":"2026-11-30T09:00:00.000Z","monitoring_at":null,"resolved_at":null,"impact":"minor","shortlink":"https://stspg.io/a","started_at":"2026-11-30T08:00:00.000Z","page_id":"tymt9n04zgry","incident_updates":[],"components":[]},
      {"id":"new","name":"Elevated errors on Claude Opus 5.5","status":"investigating","created_at":"2026-11-30T14:00:00Z","updated_at":"2026-11-30T14:05:00Z","monitoring_at":null,"resolved_at":null,"impact":"critical","shortlink":"https://stspg.io/b","started_at":"2026-11-30T14:00:00Z","page_id":"tymt9n04zgry","incident_updates":[],"components":[]},
      {"id":"done","name":"Login issues","status":"resolved","created_at":"2026-11-30T06:00:00.000Z","updated_at":"2026-11-30T07:00:00.000Z","monitoring_at":null,"resolved_at":"2026-11-30T07:00:00.000Z","impact":"major","shortlink":"https://stspg.io/c","started_at":"2026-11-30T06:00:00.000Z","page_id":"tymt9n04zgry","incident_updates":[],"components":[]}],
     "scheduled_maintenances":[
      {"id":"running","name":"Database upgrade","status":"in_progress","created_at":"2026-11-29T10:00:00.000Z","updated_at":"2026-11-30T12:00:00.000Z","monitoring_at":null,"resolved_at":null,"impact":"maintenance","shortlink":"https://stspg.io/d","started_at":"2026-11-30T12:00:00.000Z","page_id":"tymt9n04zgry","incident_updates":[],"components":[],"scheduled_for":"2026-11-30T12:00:00.000Z","scheduled_until":"2026-11-30T16:00:00.000Z"},
      {"id":"later","name":"Network maintenance","status":"scheduled","created_at":"2026-11-29T10:00:00.000Z","updated_at":"2026-11-29T10:00:00.000Z","monitoring_at":null,"resolved_at":null,"impact":"maintenance","shortlink":"https://stspg.io/e","started_at":"2026-12-02T12:00:00.000Z","page_id":"tymt9n04zgry","incident_updates":[],"components":[],"scheduled_for":"2026-12-02T12:00:00.000Z","scheduled_until":"2026-12-02T14:00:00.000Z"}],
     "status":{"indicator":"critical","description":"Major Service Outage"}}
    """#
}

/// Answers requests to the status page in place of the network.
private final class StubStatusServer: URLProtocol, @unchecked Sendable {
    enum Answer {
        case status(Int, body: String)
        case failure(URLError.Code)
    }

    private static let state = Mutex<(answers: [Answer], requests: [URLRequest])>(([], []))

    static func reset(_ answers: [Answer]) {
        state.withLock { $0 = (answers, []) }
    }

    static var requests: [URLRequest] { state.withLock { $0.requests } }

    static func makeClient() -> AnthropicStatusClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubStatusServer.self]
        return AnthropicStatusClient(session: URLSession(configuration: configuration))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let answer = Self.state.withLock { state -> Answer in
            state.requests.append(request)
            return state.answers.count > 1 ? state.answers.removeFirst() : state.answers.first ?? .status(500, body: "")
        }
        switch answer {
        case .status(let code, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }
}

@Suite(.serialized)
struct AnthropicStatusClientTests {
    @Test func `Reads the overall state and the incident from a recorded answer`() async throws {
        StubStatusServer.reset([.status(200, body: RecordedSummary.incident)])

        let status = try await StubStatusServer.makeClient().fetch()

        #expect(status.indicator == .minor)
        #expect(status.isDisturbed)
        #expect(status.headline == "Claude: teilweise Störung")
        let incident = try #require(status.incidents.first)
        #expect(status.incidents.count == 1)
        #expect(incident.id == "3vbyqgnswwxq")
        #expect(incident.name == "Claude for Microsoft 365 add-in missing for some users")
        #expect(incident.phase == .monitoring)
        #expect(incident.phaseLabel == "Behoben, wird beobachtet")
        #expect(incident.impact == .major)
        let startedAt = try #require(incident.startedAt)
        #expect(abs(startedAt.timeIntervalSince1970 - 1_795_479_040.012) < 0.001)
    }

    @Test func `Asks the public summary without anything about the person`() async throws {
        StubStatusServer.reset([.status(200, body: RecordedSummary.allClear)])

        let status = try await StubStatusServer.makeClient().fetch()

        #expect(status == AnthropicStatus(indicator: .operational, incidents: []))
        #expect(!status.isDisturbed)
        let request = try #require(StubStatusServer.requests.first)
        #expect(request.url?.absoluteString == "https://status.claude.com/api/v2/summary.json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    /// For the statistics: the same host, headers and session.
    @Test func `Asks the public incident list without anything about the person`() async throws {
        StubStatusServer.reset([.status(200, body: #"""
        {"page":{"id":"tymt9n04zgry","name":"Claude"},"incidents":[{"id":"x1","name":"Elevated errors on Claude Code",
         "status":"resolved","impact":"major","created_at":"2026-11-30T10:00:00.000Z","resolved_at":"2026-11-30T11:00:00.000Z",
         "shortlink":"https://stspg.io/x1","updated_at":"2026-11-30T11:00:00.000Z"}]}
        """#)])

        let incidents = try await StubStatusServer.makeClient().fetchIncidents()

        #expect(incidents.map(\.id) == ["x1"])
        let duration: TimeInterval = try #require(incidents.first?.duration(until: .now))
        #expect(duration == 3_600)
        let request = try #require(StubStatusServer.requests.first)
        #expect(request.url?.absoluteString == "https://status.claude.com/api/v2/incidents.json")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test func `Fails on an incident list it can't get or read`() async {
        StubStatusServer.reset([
            .status(503, body: "<html>Service Unavailable</html>"),
            .status(200, body: "<html>Maintenance</html>"),
            .failure(.notConnectedToInternet),
        ])
        let client = StubStatusServer.makeClient()

        await #expect(throws: AnthropicStatusError.httpStatus(503)) { try await client.fetchIncidents() }
        await #expect(throws: DecodingError.self) { try await client.fetchIncidents() }
        await #expect(throws: URLError.self) { try await client.fetchIncidents() }
    }

    @Test func `Lists incidents and running maintenance newest first`() async throws {
        StubStatusServer.reset([.status(200, body: RecordedSummary.busy)])

        let status = try await StubStatusServer.makeClient().fetch()

        #expect(status.incidents.map(\.id) == ["new", "running", "old"])
        #expect(status.incidents.map(\.phase) == [.investigating, .maintenance, .monitoring])
        #expect(status.headline == "Claude: größerer Ausfall")
        #expect(status.severity == AnthropicStatus.Indicator.critical.rank)
    }

    @Test func `Fails on errors, odd answers and without a connection`() async {
        StubStatusServer.reset([
            .status(503, body: "<html>Service Unavailable</html>"),
            .status(200, body: "<html>Maintenance</html>"),
            .failure(.notConnectedToInternet),
        ])
        let client = StubStatusServer.makeClient()

        await #expect(throws: AnthropicStatusError.httpStatus(503)) { try await client.fetch() }
        await #expect(throws: DecodingError.self) { try await client.fetch() }
        await #expect(throws: URLError.self) { try await client.fetch() }
    }

    @Test func `Takes an unknown overall state as a disturbance`() throws {
        let status = try AnthropicStatus(summary: Data(#"{"status":{"indicator":"degraded"},"incidents":[]}"#.utf8))

        #expect(status.indicator == .minor)
        #expect(status.isDisturbed)
    }

    @Test func `Gives up quickly and keeps nothing`() {
        let configuration = AnthropicStatusClient.makeSession().configuration

        #expect(configuration.timeoutIntervalForRequest == 10)
        #expect(configuration.timeoutIntervalForResource == 30)
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
    }

    /// Here because it shares the stub's answers with the tests above.
    @MainActor
    @Test func `Shows no note when the status page can't be reached`() async {
        StubStatusServer.reset([.failure(.notConnectedToInternet)])
        let client = StubStatusServer.makeClient()
        let store = AnthropicStatusStore(fetch: { try await client.fetch() })

        store.start()
        await store.refresh()

        #expect(store.status == nil)
        #expect(StubStatusServer.requests.count == 1)
    }
}

struct AnthropicStatusNoteTests {
    private func status(_ indicator: AnthropicStatus.Indicator, _ ids: [String], impact: AnthropicStatus.Indicator? = .minor) -> AnthropicStatus {
        AnthropicStatus(indicator: indicator, incidents: ids.map {
            .init(id: $0, name: "Incident \($0)", phase: .investigating, impact: impact, startedAt: nil)
        })
    }

    @Test func `Shows a note only while something is wrong`() {
        #expect(status(.minor, []).showsNote(dismissed: nil))
        #expect(status(.operational, ["a"]).showsNote(dismissed: nil))
        #expect(!status(.operational, []).showsNote(dismissed: nil))
    }

    @Test func `Keeps a note put away until a new incident or a worse state`() {
        let key = status(.minor, ["a", "b"]).dismissalKey

        #expect(!status(.minor, ["b", "a"]).showsNote(dismissed: key))
        // Better or partly resolved: stays away.
        #expect(!status(.operational, ["a"], impact: .operational).showsNote(dismissed: key))
        #expect(status(.minor, ["a", "c"]).showsNote(dismissed: key))
        #expect(status(.major, ["a", "b"]).showsNote(dismissed: key))
        #expect(status(.minor, ["a"], impact: .critical).showsNote(dismissed: key))
    }

    @Test func `Shows the note again for a key it can't read`() {
        #expect(status(.minor, ["a"]).showsNote(dismissed: "something else"))
    }
}

/// Status answers handed out one after another; the last one repeats.
private final class ScriptedStatus: @unchecked Sendable {
    struct Offline: Error {}

    private let state: Mutex<(answers: [AnthropicStatus?], calls: Int)>

    /// Nil stands for a failed request.
    init(_ answers: [AnthropicStatus?]) {
        state = Mutex((answers, 0))
    }

    var calls: Int { state.withLock { $0.calls } }

    func next() throws -> AnthropicStatus {
        let answer = state.withLock { state -> AnthropicStatus? in
            state.calls += 1
            return state.answers.count > 1 ? state.answers.removeFirst() : state.answers.first ?? nil
        }
        guard let answer else { throw Offline() }
        return answer
    }
}

@MainActor
private final class TestClock {
    var now = Date(timeIntervalSince1970: 1_000_000)

    func advance(by seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

@MainActor
@Suite(.serialized)
struct AnthropicStatusStoreTests {
    private let clock = TestClock()

    private static func incident(_ id: String) -> AnthropicStatus.Incident {
        .init(id: id, name: "Incident \(id)", phase: .investigating, impact: .minor, startedAt: nil)
    }

    private static let disturbed = AnthropicStatus(indicator: .minor, incidents: [incident("a")])

    private func makeStore(_ script: ScriptedStatus) -> AnthropicStatusStore {
        let clock = clock
        return AnthropicStatusStore(fetch: { try script.next() }, now: { clock.now })
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<3_000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func `Shows what the status page reports and nothing while switched off`() async {
        let script = ScriptedStatus([Self.disturbed])
        let store = makeStore(script)

        await store.refresh()
        #expect(store.status == nil)
        #expect(script.calls == 0)

        store.start()
        await store.refresh()
        #expect(store.status == Self.disturbed)

        store.stop()
        #expect(store.status == nil)
        await store.refresh()
        #expect(script.calls == 1)
    }

    @Test func `Keeps a recent answer through failures and lets an old one go`() async {
        let script = ScriptedStatus([Self.disturbed, nil])
        let store = makeStore(script)
        store.start()
        await store.refresh()

        clock.advance(by: 20 * 60)
        await store.refresh()
        #expect(store.status == Self.disturbed)

        clock.advance(by: 11 * 60)
        await store.refresh()
        #expect(store.status == nil)
    }

    @Test func `Checks again for the popover at most once a minute`() async throws {
        let script = ScriptedStatus([Self.disturbed])
        let store = makeStore(script)
        store.refreshIfStale()
        try await Task.sleep(for: .milliseconds(50))
        #expect(script.calls == 0)

        store.start()
        store.refreshIfStale()
        try await waitUntil { script.calls == 1 }
        #expect(script.calls == 1)

        clock.advance(by: 30)
        store.refreshIfStale()
        try await Task.sleep(for: .milliseconds(50))
        #expect(script.calls == 1)

        clock.advance(by: 31)
        store.refreshIfStale()
        try await waitUntil { script.calls == 2 }
        #expect(script.calls == 2)
    }

    @Test func `Announces incidents that appear after the first check`() async {
        let first = AnthropicStatus(indicator: .minor, incidents: [Self.incident("a")])
        let second = AnthropicStatus(indicator: .major, incidents: [Self.incident("c"), Self.incident("b"), Self.incident("a")])
        let script = ScriptedStatus([first, second, second, first, second])
        let store = makeStore(script)
        var announced: [String] = []
        store.onNewIncident = { incident, _ in announced.append(incident.id) }

        store.start()
        await store.refresh()
        #expect(announced.isEmpty)

        await store.refresh()
        #expect(announced == ["b", "c"])
        await store.refresh()
        await store.refresh()
        #expect(announced == ["b", "c"])

        // Switched off and on again: what is going on then is no news.
        store.stop()
        store.start()
        await store.refresh()
        #expect(announced == ["b", "c"])
    }

    @Test func `Announces incidents that are over`() async {
        let both = AnthropicStatus(indicator: .major, incidents: [Self.incident("b"), Self.incident("a")])
        let onlyB = AnthropicStatus(indicator: .minor, incidents: [Self.incident("b")])
        let calm = AnthropicStatus(indicator: .operational, incidents: [])
        let script = ScriptedStatus([both, onlyB, onlyB, calm])
        let store = makeStore(script)
        var resolved: [String] = []
        store.onResolvedIncident = { resolved.append($0.id) }

        store.start()
        await store.refresh()
        #expect(resolved.isEmpty)
        await store.refresh()
        #expect(resolved == ["a"])
        await store.refresh()
        #expect(resolved == ["a"])
        await store.refresh()
        #expect(resolved == ["a", "b"])
    }

    @Test func `Forgets what was going on when switched off`() async {
        let script = ScriptedStatus([Self.disturbed, AnthropicStatus(indicator: .operational, incidents: [])])
        let store = makeStore(script)
        var resolved: [String] = []
        store.onResolvedIncident = { resolved.append($0.id) }

        store.start()
        await store.refresh()
        store.stop()
        store.start()
        await store.refresh()

        #expect(resolved.isEmpty)
    }

    @Test func `Checks on its own until stopped`() async throws {
        let script = ScriptedStatus([Self.disturbed])
        let store = makeStore(script)
        store.pollInterval = .milliseconds(20)

        store.start()
        try await waitUntil { script.calls >= 2 }
        store.stop()
        let calls = script.calls
        try await Task.sleep(for: .milliseconds(100))

        #expect(calls >= 2)
        #expect(script.calls == calls)
        #expect(store.status == nil)
    }
}

/// Collects what the notifier hands to macOS.
@MainActor
private final class DeliveredIncidents {
    private(set) var requests: [UNNotificationRequest] = []

    func append(_ request: UNNotificationRequest) {
        requests.append(request)
    }
}

@MainActor
struct IncidentNotificationTests {
    private let store = TestDefaults()
    private let delivered = DeliveredIncidents()

    private static let status = AnthropicStatus(indicator: .major, incidents: [
        .init(id: "x1", name: "Elevated errors on Claude Code", phase: .investigating, impact: .major, startedAt: nil),
    ])

    private func makeNotifier(_ settings: AppSettings) async -> UsageNotifier {
        let delivered = delivered
        let notifier = UsageNotifier(
            settings: settings, defaults: store.defaults,
            authorizationStatus: { .authorized },
            deliver: { delivered.append($0) }
        )
        await notifier.refreshAuthorization()
        return notifier
    }

    @Test func `Announces a new incident only when asked to`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let notifier = await makeNotifier(settings)
        let incident = try #require(Self.status.incidents.first)

        notifier.announceIncident(incident, in: Self.status)
        #expect(delivered.requests.isEmpty)

        settings.notifiesAboutIncidents = true
        settings.checksAnthropicStatus = false
        notifier.announceIncident(incident, in: Self.status)
        #expect(delivered.requests.isEmpty)

        settings.checksAnthropicStatus = true
        notifier.announceIncident(incident, in: Self.status)
        let request = try #require(delivered.requests.first)
        #expect(request.identifier == "incident-x1")
        #expect(request.content.title == "Claude: teilweiser Ausfall")
        #expect(request.content.body == "Elevated errors on Claude Code")
    }

    @Test func `Replaces the announcement once the incident is over`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.checksAnthropicStatus = true
        let notifier = await makeNotifier(settings)
        let incident = try #require(Self.status.incidents.first)
        let maintenance = AnthropicStatus.Incident(id: "m1", name: "Scheduled maintenance", phase: .maintenance, impact: .maintenance,
                                                   startedAt: nil)

        notifier.announceResolved(incident)
        #expect(delivered.requests.isEmpty)

        settings.notifiesAboutIncidents = true
        notifier.announceResolved(incident)
        notifier.announceResolved(maintenance)

        #expect(delivered.requests.map(\.identifier) == ["incident-x1", "incident-m1"])
        #expect(delivered.requests.map(\.content.title) == ["Störung bei Claude behoben", "Wartung bei Claude beendet"])
        #expect(delivered.requests.first?.content.body == "Elevated errors on Claude Code")
    }
}
