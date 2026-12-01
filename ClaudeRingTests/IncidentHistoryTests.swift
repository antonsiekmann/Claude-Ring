import Foundation
import Synchronization
import Testing
@testable import ClaudeRing

/// Statuspage's incident list (`/api/v2/incidents.json`) in the format of its
/// API documentation, the last changed first, as of 1 December 2026, 14:00
/// UTC: the documented fields, some with the documentation's time zone
/// offsets, and on newer incidents the start and the affected components the
/// page adds today. One incident is still going on, two overlap on
/// 27 November, one began before the 30 days and one ended before them.
private enum IncidentsFixture {
    static let list = #"""
    {
      "page": {
        "id": "tymt9n04zgry",
        "name": "Claude",
        "url": "https://status.claude.com",
        "time_zone": "Etc/UTC",
        "updated_at": "2026-12-01T12:31:00.000Z"
      },
      "incidents": [
        {
          "created_at": "2026-12-01T12:30:00.000Z",
          "id": "running",
          "impact": "critical",
          "incident_updates": [
            {
              "body": "We are investigating elevated errors on the Claude API and in Claude Code.",
              "created_at": "2026-12-01T12:30:00.000Z",
              "display_at": "2026-12-01T12:30:00.000Z",
              "id": "u-running-1",
              "incident_id": "running",
              "status": "investigating",
              "updated_at": "2026-12-01T12:30:00.000Z"
            }
          ],
          "monitoring_at": null,
          "name": "Elevated errors on the Claude API and Claude Code",
          "page_id": "tymt9n04zgry",
          "resolved_at": null,
          "shortlink": "https://stspg.io/running",
          "started_at": "2026-12-01T12:30:00.000Z",
          "status": "investigating",
          "updated_at": "2026-12-01T12:31:00.000Z",
          "components": [
            {"id": "k8w3r06qmzrp", "name": "Claude API (api.anthropic.com)", "status": "partial_outage"},
            {"id": "yyzkbfz2thpt", "name": "Claude Code", "status": "partial_outage"}
          ]
        },
        {
          "created_at": "2026-11-27T11:00:00.000Z",
          "id": "slow",
          "impact": "minor",
          "incident_updates": [
            {
              "body": "This incident has been resolved.",
              "created_at": "2026-11-27T13:30:00.000Z",
              "display_at": "2026-11-27T13:30:00.000Z",
              "id": "u-slow-2",
              "incident_id": "slow",
              "status": "resolved",
              "updated_at": "2026-11-27T13:30:00.000Z"
            }
          ],
          "monitoring_at": "2026-11-27T13:00:00.000Z",
          "name": "Slow responses on claude.ai",
          "page_id": "tymt9n04zgry",
          "resolved_at": "2026-11-27T13:30:00.000Z",
          "shortlink": "https://stspg.io/slow",
          "started_at": "2026-11-27T11:00:00.000Z",
          "status": "postmortem",
          "updated_at": "2026-11-29T09:00:00.000Z",
          "components": [
            {"id": "rwppv331jlwc", "name": "claude.ai", "status": "operational"}
          ]
        },
        {
          "created_at": "2026-11-27T04:00:00.000-06:00",
          "id": "errors",
          "impact": "major",
          "incident_updates": [
            {
              "body": "Our master database has ham sandwiches flying out of the rack.",
              "created_at": "2026-11-27T04:00:00.000-06:00",
              "display_at": "2026-11-27T04:00:00.000-06:00",
              "id": "u-errors-1",
              "incident_id": "errors",
              "status": "identified",
              "updated_at": "2026-11-27T04:00:00.000-06:00"
            }
          ],
          "monitoring_at": "2026-11-27T05:30:00.000-06:00",
          "name": "Elevated errors on claude.ai",
          "page_id": "tymt9n04zgry",
          "resolved_at": "2026-11-27T06:00:00.000-06:00",
          "shortlink": "http://stspg.io/Q0E",
          "status": "resolved",
          "updated_at": "2026-11-27T06:00:00.000-06:00"
        },
        {
          "created_at": "2026-11-25T05:32:26.193Z",
          "id": "notice",
          "impact": "none",
          "incident_updates": [],
          "monitoring_at": null,
          "name": "Elevated errors for multiple models",
          "page_id": "tymt9n04zgry",
          "resolved_at": "2026-11-25T05:32:26.264Z",
          "shortlink": "https://stspg.io/notice",
          "started_at": "2026-11-25T05:32:26.188Z",
          "status": "resolved",
          "updated_at": "2026-11-25T05:32:26.276Z",
          "components": []
        },
        {
          "created_at": "2026-11-15T09:00:00+01:00",
          "id": "late",
          "impact": "major",
          "incident_updates": [],
          "monitoring_at": null,
          "name": "Some users unable to sign in",
          "page_id": "tymt9n04zgry",
          "resolved_at": null,
          "shortlink": "https://stspg.io/late",
          "status": "resolved",
          "updated_at": "2026-11-15T10:30:00+01:00"
        },
        {
          "created_at": "2026-10-30T20:00:00.000Z",
          "id": "before",
          "impact": "major",
          "incident_updates": [],
          "monitoring_at": "2026-11-02T12:00:00.000Z",
          "name": "Claude for Microsoft 365 add-in missing for some users",
          "page_id": "tymt9n04zgry",
          "resolved_at": "2026-11-03T08:00:00.000Z",
          "shortlink": "https://stspg.io/before",
          "started_at": "2026-10-30T20:00:00.000Z",
          "status": "resolved",
          "updated_at": "2026-11-03T08:00:00.000Z",
          "components": [
            {"id": "rwppv331jlwc", "name": "claude.ai", "status": "operational"}
          ]
        },
        {
          "created_at": "2026-10-20T10:00:00.000Z",
          "id": "old",
          "impact": "minor",
          "incident_updates": [],
          "monitoring_at": null,
          "name": "Degraded performance on claude.ai",
          "page_id": "tymt9n04zgry",
          "resolved_at": "2026-10-20T11:00:00.000Z",
          "shortlink": "https://stspg.io/old",
          "status": "resolved",
          "updated_at": "2026-10-20T11:00:00.000Z"
        }
      ]
    }
    """#

    static func incidents() throws -> [IncidentHistory.Incident] {
        try IncidentHistory.incidents(from: Data(list.utf8))
    }
}

/// A whole-second instant, written like the status page writes it.
private func instant(_ text: String) throws -> Date {
    try Date.ISO8601FormatStyle().parse(text)
}

/// Reading the status page's incident list.
struct IncidentListTests {
    @Test func `Reads the incidents in the page's order`() throws {
        let incidents: [IncidentHistory.Incident] = try IncidentsFixture.incidents()
        let start: Date = try instant("2026-12-01T12:30:00Z")

        #expect(incidents.map(\.id) == ["running", "slow", "errors", "notice", "late", "before", "old"])
        #expect(incidents.map(\.impact) == [.critical, .minor, .major, .operational, .major, .major, .minor])
        let running = try #require(incidents.first)
        #expect(running.name == "Elevated errors on the Claude API and Claude Code")
        #expect(running.start == start)
        #expect(running.end == nil)
        #expect(running.components == ["Claude API (api.anthropic.com)", "Claude Code"])
        #expect(running.link.absoluteString == "https://stspg.io/running")
    }

    @Test func `Reads times in any time zone and in the documented format`() throws {
        let incidents: [IncidentHistory.Incident] = try IncidentsFixture.incidents()
        let errorsStart: Date = try instant("2026-11-27T10:00:00Z")
        let errorsEnd: Date = try instant("2026-11-27T12:00:00Z")
        let lateStart: Date = try instant("2026-11-15T08:00:00Z")
        let lateEnd: Date = try instant("2026-11-15T09:30:00Z")
        let noticeSecond: Date = try instant("2026-11-25T05:32:26Z")

        // For Chicago, as in the documentation: no start or components of its own.
        let errors = try #require(incidents.first { $0.id == "errors" })
        #expect(errors.start == errorsStart)
        #expect(errors.end == errorsEnd)
        #expect(errors.components.isEmpty)
        #expect(errors.link.absoluteString == "http://stspg.io/Q0E")
        // For Berlin, and resolved without a time: its last change ends it.
        let late = try #require(incidents.first { $0.id == "late" })
        #expect(late.start == lateStart)
        #expect(late.end == lateEnd)
        // In milliseconds, posted when it was already over.
        let notice = try #require(incidents.first { $0.id == "notice" })
        #expect(abs(notice.start.timeIntervalSince(noticeSecond) - 0.188) < 0.001)
        #expect(notice.duration(until: .now) < 1)
    }

    @Test func `Takes an unknown impact as minor and a missing one as none`() throws {
        let json: String = #"""
        {"incidents": [
          {"id": "a", "name": "A", "status": "resolved", "impact": "severe", "created_at": "2026-11-30T10:00:00Z",
           "resolved_at": "2026-11-30T11:00:00Z"},
          {"id": "b", "name": "B", "status": "resolved", "created_at": "2026-11-30T08:00:00Z",
           "resolved_at": "2026-11-30T09:00:00Z"}]}
        """#

        let incidents: [IncidentHistory.Incident] = try IncidentHistory.incidents(from: Data(json.utf8))

        #expect(incidents.map(\.impact) == [.minor, .operational])
    }

    @Test func `Leaves out an incident without a readable start`() throws {
        let json: String = #"""
        {"incidents": [
          {"id": "a", "name": "A", "status": "investigating", "impact": "minor", "created_at": "yesterday"},
          {"id": "b", "name": "B", "status": "investigating", "impact": "minor"},
          {"id": "c", "name": "C", "status": "investigating", "impact": "minor", "created_at": "2026-11-30T08:00:00Z"}]}
        """#

        let incidents: [IncidentHistory.Incident] = try IncidentHistory.incidents(from: Data(json.utf8))

        #expect(incidents.map(\.id) == ["c"])
    }

    /// Only a web link goes to the browser.
    @Test func `Links to the incident's page without a web link of its own`() throws {
        let json: String = #"""
        {"incidents": [
          {"id": "a", "name": "A", "impact": "minor", "created_at": "2026-11-30T10:00:00Z", "shortlink": "file:///etc/hosts"},
          {"id": "b", "name": "B", "impact": "minor", "created_at": "2026-11-30T09:00:00Z"}]}
        """#

        let incidents: [IncidentHistory.Incident] = try IncidentHistory.incidents(from: Data(json.utf8))

        #expect(incidents.map(\.link.absoluteString) == [
            "https://status.claude.com/incidents/a", "https://status.claude.com/incidents/b",
        ])
    }

    @Test func `Fails on an answer that isn't an incident list`() {
        #expect(throws: DecodingError.self) { try IncidentHistory.incidents(from: Data("<html>Maintenance</html>".utf8)) }
        #expect(throws: DecodingError.self) { try IncidentHistory.incidents(from: Data(#"{"status": {"indicator": "none"}}"#.utf8)) }
    }
}

/// The incidents of the statistics' 30 days, from the first midnight in
/// the calendar's time zone, and their figures.
struct IncidentHistoryTests {
    private let berlin: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private let german = Locale(identifier: "de_DE")

    /// 1 December 2026, 15:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_133_600)

    /// An incident between two instants, or still going on without an end.
    private func incident(
        _ id: String, from start: String, to end: String?, impact: AnthropicStatus.Indicator = .minor
    ) throws -> IncidentHistory.Incident {
        let startDate: Date = try instant(start)
        let endDate: Date? = try end.map { try instant($0) }
        let link: URL = try #require(URL(string: "https://stspg.io/\(id)"))
        return IncidentHistory.Incident(id: id, name: "Incident \(id)", impact: impact, start: startDate, end: endDate,
                                        components: [], link: link, updatedAt: endDate ?? startDate)
    }

    @Test func `Lists the incidents of the 30 days newest first`() throws {
        let start: Date = try instant("2026-11-01T23:00:00Z")

        let history = IncidentHistory(incidents: try IncidentsFixture.incidents(), now: now, calendar: berlin)

        #expect(history.start == start)
        #expect(history.now == now)
        #expect(history.incidents.map(\.id) == ["running", "slow", "errors", "notice", "late", "before"])
        #expect(history.completeSince == nil)
    }

    @Test func `Sums up the documented list`() throws {
        let incidents: [IncidentHistory.Incident] = try IncidentsFixture.incidents()

        let inBerlin = IncidentHistory(incidents: incidents, now: now, calendar: berlin)
        let inUTC = IncidentHistory(incidents: incidents, now: now, calendar: utc)

        // 1.5 hours still going on, 3.5 for the two on 27 November, 1.5 for
        // the one resolved without a time, and 33 of the one that began
        // before the 30 days; the notice took a fraction of a second.
        #expect(abs(inBerlin.totalDuration - 39.5 * 3_600) < 1)
        // In UTC the 30 days begin an hour later.
        #expect(abs(inUTC.totalDuration - 38.5 * 3_600) < 1)
        #expect(inBerlin.longest?.id == "before")
        let longest: TimeInterval = try #require(inBerlin.longest?.duration(until: now))
        #expect(longest == 84 * 3_600)
    }

    @Test func `Counts incidents at the same time once`() throws {
        var incidents: [IncidentHistory.Incident] = []
        // Overlapping,
        incidents.append(try incident("a", from: "2026-11-20T10:00:00Z", to: "2026-11-20T12:00:00Z"))
        incidents.append(try incident("b", from: "2026-11-20T11:00:00Z", to: "2026-11-20T13:30:00Z"))
        // one within another,
        incidents.append(try incident("c", from: "2026-11-20T15:00:00Z", to: "2026-11-20T17:00:00Z"))
        incidents.append(try incident("d", from: "2026-11-20T15:30:00Z", to: "2026-11-20T16:00:00Z"))
        // and one right after another.
        incidents.append(try incident("e", from: "2026-11-20T18:00:00Z", to: "2026-11-20T19:00:00Z"))
        incidents.append(try incident("f", from: "2026-11-20T19:00:00Z", to: "2026-11-20T20:00:00Z"))

        let history = IncidentHistory(incidents: incidents, now: now, calendar: berlin)

        #expect(history.incidents.map(\.id) == ["f", "e", "d", "c", "b", "a"])
        #expect(history.totalDuration == 7.5 * 3_600)
        #expect(history.longest?.id == "b")
    }

    @Test func `Counts an incident still going on until now`() throws {
        let open: IncidentHistory.Incident = try incident("open", from: "2026-12-01T12:30:00Z", to: nil)
        let earlier: IncidentHistory.Incident = try incident("earlier", from: "2026-12-01T12:00:00Z", to: "2026-12-01T12:45:00Z")

        let history = IncidentHistory(incidents: [earlier, open], now: now, calendar: berlin)

        #expect(history.incidents.map(\.id) == ["open", "earlier"])
        #expect(history.totalDuration == 2 * 3_600)
        #expect(history.longest?.id == "open")
        #expect(open.duration(until: now) == 90 * 60)
    }

    @Test func `Counts only the time within the 30 days of an incident that began before`() throws {
        let resolved: IncidentHistory.Incident = try incident("resolved", from: "2026-10-30T20:00:00Z", to: "2026-11-03T08:00:00Z")
        let ended: IncidentHistory.Incident = try incident("ended", from: "2026-10-20T10:00:00Z", to: "2026-10-20T11:00:00Z")
        let open: IncidentHistory.Incident = try incident("open", from: "2026-10-25T00:00:00Z", to: nil)

        let history = IncidentHistory(incidents: [resolved, ended], now: now, calendar: berlin)
        // From midnight in Berlin on 2 November.
        #expect(history.incidents.map(\.id) == ["resolved"])
        #expect(history.totalDuration == 33 * 3_600)
        // Its own duration stays the whole one.
        let longest: TimeInterval = try #require(history.longest?.duration(until: now))
        #expect(longest == 84 * 3_600)

        let stillOpen = IncidentHistory(incidents: [resolved, open], now: now, calendar: berlin)
        #expect(stillOpen.incidents.map(\.id) == ["resolved", "open"])
        #expect(stillOpen.totalDuration == now.timeIntervalSince(stillOpen.start))
        #expect(stillOpen.longest?.id == "open")
    }

    @Test func `Takes the 30 days in the calendar's time zone`() throws {
        // Over at 00:30 on 2 November in Berlin, before midnight in UTC.
        let late: IncidentHistory.Incident = try incident("late", from: "2026-11-01T22:30:00Z", to: "2026-11-01T23:30:00Z")
        let berlinStart: Date = try instant("2026-11-01T23:00:00Z")
        let utcStart: Date = try instant("2026-11-02T00:00:00Z")

        let inBerlin = IncidentHistory(incidents: [late], now: now, calendar: berlin)
        let inUTC = IncidentHistory(incidents: [late], now: now, calendar: utc)

        #expect(inBerlin.start == berlinStart)
        #expect(inBerlin.incidents.map(\.id) == ["late"])
        #expect(inBerlin.totalDuration == 30 * 60)
        #expect(inUTC.start == utcStart)
        #expect(inUTC.incidents.isEmpty)
        #expect(inUTC.totalDuration == 0)
        #expect(inUTC.longest == nil)
    }

    @Test func `Leaves planned maintenance out`() throws {
        let maintenance: IncidentHistory.Incident = try incident("maintenance", from: "2026-11-30T08:00:00Z",
                                                                 to: "2026-11-30T10:00:00Z", impact: .maintenance)
        let outage: IncidentHistory.Incident = try incident("outage", from: "2026-11-29T08:00:00Z", to: "2026-11-29T09:00:00Z",
                                                            impact: .major)

        let history = IncidentHistory(incidents: [maintenance, outage], now: now, calendar: berlin)

        #expect(history.incidents.map(\.id) == ["outage"])
        #expect(history.totalDuration == 3_600)
    }

    /// The page lists its 50 incidents changed last.
    @Test func `Tells from when a full list misses nothing`() throws {
        // An hour long every twelve hours, the last changed first.
        var incidents: [IncidentHistory.Incident] = []
        for index in 0..<IncidentHistory.listLimit {
            let end: Date = now.addingTimeInterval(Double(-index * 12 * 3_600))
            let link: URL = try #require(URL(string: "https://stspg.io/\(index)"))
            incidents.append(IncidentHistory.Incident(id: "\(index)", name: "Incident \(index)", impact: .minor,
                                                      start: end.addingTimeInterval(-3_600), end: end, components: [],
                                                      link: link, updatedAt: end))
        }
        let oldest: IncidentHistory.Incident = try #require(incidents.last)

        let full = IncidentHistory(incidents: incidents, now: now, calendar: berlin)
        let shorter = IncidentHistory(incidents: Array(incidents.dropLast()), now: now, calendar: berlin)
        var reaching: [IncidentHistory.Incident] = incidents
        reaching[reaching.count - 1] = try incident("old", from: "2026-10-20T10:00:00Z", to: "2026-10-20T11:00:00Z")
        let reachingBack = IncidentHistory(incidents: reaching, now: now, calendar: berlin)

        // 24.5 days back, within the 30 days: older incidents may be missing.
        #expect(full.completeSince == oldest.updatedAt)
        #expect(full.incidents.count == IncidentHistory.listLimit)
        #expect(shorter.completeSince == nil)
        #expect(reachingBack.completeSince == nil)
    }

    @Test func `Shows times in the calendar's time zone`() throws {
        let incidents: [IncidentHistory.Incident] = try IncidentsFixture.incidents()
        let errors = try #require(incidents.first { $0.id == "errors" })
        let running = try #require(incidents.first { $0.id == "running" })

        let inBerlin = IncidentHistory.period(of: errors, calendar: berlin, locale: german)
        let inUTC = IncidentHistory.period(of: errors, calendar: utc, locale: german)
        let open = IncidentHistory.period(of: running, calendar: berlin, locale: german)

        // Whether a comma follows the weekday differs between macOS versions.
        #expect(inBerlin.hasPrefix("Fr"))
        #expect(inBerlin.contains("27. Nov."))
        #expect(inBerlin.contains("11:00") && inBerlin.contains("13:00"))
        #expect(inUTC.contains("10:00") && inUTC.contains("12:00"))
        #expect(open.contains("13:30"))
        #expect(open.hasSuffix(" – läuft noch"))
    }

    @Test func `Writes durations with days, hours and minutes`() {
        #expect(IncidentHistory.durationText(0, locale: german) == "0 Min.")
        #expect(IncidentHistory.durationText(9_300, locale: german) == "2 Std., 35 Min.")
        #expect(IncidentHistory.durationText(84 * 3_600, locale: german) == "3 Tg., 12 Std.")
        #expect(IncidentHistory.durationText(84 * 3_600, locale: Locale(identifier: "en_US")) == "3 days, 12 hr")
    }

    @Test func `Names the impact in words`() {
        #expect(AnthropicStatus.Indicator.operational.impactLabel == "Keine Auswirkung")
        #expect(AnthropicStatus.Indicator.minor.impactLabel == "Geringe Auswirkung")
        #expect(AnthropicStatus.Indicator.major.impactLabel == "Erhebliche Auswirkung")
        #expect(AnthropicStatus.Indicator.critical.impactLabel == "Kritische Auswirkung")
    }
}

/// Incident lists handed out one after another; nil stands for a failed
/// request, and the last answer repeats.
private final class ScriptedIncidents: Sendable {
    struct Offline: Error {}

    private let state: Mutex<(answers: [[IncidentHistory.Incident]?], calls: Int)>

    init(_ answers: [[IncidentHistory.Incident]?]) {
        state = Mutex((answers, 0))
    }

    var calls: Int { state.withLock { $0.calls } }

    func next() throws -> [IncidentHistory.Incident] {
        let answer = state.withLock { state -> [IncidentHistory.Incident]? in
            state.calls += 1
            return state.answers.count > 1 ? state.answers.removeFirst() : state.answers.first ?? nil
        }
        guard let answer else { throw Offline() }
        return answer
    }
}

@MainActor
private final class IncidentClock {
    /// 1 December 2026, 15:00 in Berlin.
    var now = Date(timeIntervalSince1970: 1_796_133_600)

    func advance(by seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

/// Asking the status page for the statistics window: when it shows, then
/// only an hour after the last answer, never in the background.
@MainActor
struct IncidentHistoryStoreTests {
    private let clock = IncidentClock()
    private let store = TestDefaults()

    private static let list: [IncidentHistory.Incident] = [
        IncidentHistory.Incident(id: "a", name: "Elevated errors on Claude Code", impact: .major,
                                 start: Date(timeIntervalSince1970: 1_796_126_400), end: nil, components: ["Claude Code"],
                                 link: AnthropicStatus.pageURL, updatedAt: Date(timeIntervalSince1970: 1_796_126_400)),
    ]

    private func makeStore(_ script: ScriptedIncidents, isEnabled: @escaping @MainActor () -> Bool = { true }) -> IncidentHistoryStore {
        let clock = clock
        return IncidentHistoryStore(isEnabled: isEnabled, fetch: { try script.next() }, now: { clock.now })
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<3_000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func `Asks when the window shows and again an hour after the answer`() async throws {
        let script = ScriptedIncidents([Self.list])
        let incidents = makeStore(script)
        let fetchedAt: Date = clock.now

        // Coming to the front twice while the request runs asks once.
        incidents.refreshIfStale()
        incidents.refreshIfStale()
        try await waitUntil { incidents.answer != nil }
        #expect(script.calls == 1)
        #expect(incidents.answer?.fetchedAt == fetchedAt)
        #expect(incidents.answer?.incidents.map(\.id) == ["a"])
        #expect(!incidents.isLoading)

        clock.advance(by: 59 * 60)
        incidents.refreshIfStale()
        try await Task.sleep(for: .milliseconds(50))
        #expect(script.calls == 1)

        clock.advance(by: 60)
        incidents.refreshIfStale()
        try await waitUntil { script.calls == 2 && !incidents.isLoading }
        #expect(script.calls == 2)
        #expect(incidents.answer?.fetchedAt == clock.now)
    }

    @Test func `Offers to try again after a failure`() async throws {
        let script = ScriptedIncidents([nil, Self.list])
        let incidents = makeStore(script)

        await incidents.refresh()
        #expect(incidents.hasFailed)
        #expect(incidents.answer == nil)

        // The window coming to the front right away asks nothing more; trying again does.
        incidents.refreshIfStale()
        #expect(!incidents.isLoading)
        await incidents.refresh()
        #expect(script.calls == 2)
        #expect(!incidents.hasFailed)
        #expect(incidents.answer?.incidents.map(\.id) == ["a"])
    }

    @Test func `Asks again a minute after a failure when the window shows`() async throws {
        let script = ScriptedIncidents([nil, Self.list])
        let incidents = makeStore(script)
        await incidents.refresh()

        clock.advance(by: 30)
        incidents.refreshIfStale()
        #expect(!incidents.isLoading)

        clock.advance(by: 31)
        incidents.refreshIfStale()
        try await waitUntil { incidents.answer != nil }
        #expect(script.calls == 2)
        #expect(!incidents.hasFailed)
    }

    @Test func `Keeps the last answer when asking again fails`() async {
        let script = ScriptedIncidents([Self.list, nil])
        let incidents = makeStore(script)
        let fetchedAt: Date = clock.now
        await incidents.refresh()

        clock.advance(by: 2 * 3_600)
        await incidents.refresh()

        #expect(incidents.hasFailed)
        #expect(incidents.answer?.incidents.map(\.id) == ["a"])
        #expect(incidents.answer?.fetchedAt == fetchedAt)
    }

    @Test func `Asks nothing while the status checks are off`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.checksAnthropicStatus = false
        let script = ScriptedIncidents([Self.list])
        let incidents = makeStore(script, isEnabled: { settings.checksAnthropicStatus })

        incidents.refreshIfStale()
        await incidents.refresh()
        #expect(script.calls == 0)
        #expect(!incidents.isLoading)

        settings.checksAnthropicStatus = true
        await incidents.refresh()
        #expect(script.calls == 1)
    }

    @Test func `Leaves the status page alone while the app hosts the tests`() async {
        let incidents = IncidentHistoryStore()

        incidents.refreshIfStale()
        await incidents.refresh()

        #expect(!incidents.isLoading)
        #expect(incidents.answer == nil)
        #expect(!incidents.hasFailed)
    }
}
