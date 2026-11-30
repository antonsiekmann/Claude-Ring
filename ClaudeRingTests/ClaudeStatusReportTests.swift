import Foundation
import Testing
@testable import ClaudeRing

/// What the status action answers, and where it takes the status from.
struct ClaudeStatusReportTests {
    private struct Offline: Error {}

    /// 2026-11-30, 00:53:20 UTC.
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private static let calm = AnthropicStatus(indicator: .operational, incidents: [])

    /// Three incidents, the newest first, as the status page's answer is sorted.
    private static var busy: AnthropicStatus {
        let newest = AnthropicStatus.Incident(
            id: "new", name: "Elevated errors on Claude Opus 5.5", phase: .investigating, impact: .critical, startedAt: nil
        )
        let maintenance = AnthropicStatus.Incident(
            id: "running", name: "Database upgrade", phase: .maintenance, impact: .maintenance, startedAt: nil
        )
        let older = AnthropicStatus.Incident(
            id: "old", name: "Slow responses on claude.ai", phase: .monitoring, impact: .minor, startedAt: nil
        )
        return AnthropicStatus(indicator: .critical, incidents: [newest, maintenance, older])
    }

    // MARK: Answer

    @Test func `Says that all is well while nothing is wrong`() {
        let report = ClaudeStatusReport(status: Self.calm, updatedAt: now, now: now)

        #expect(report.summary == "Bei Claude läuft alles normal.")
        #expect(report.state == "Normal")
        #expect(report.headline == "Claude: alles normal")
        #expect(report.incidentNames.isEmpty)
        #expect(report.updatedAt == now)
    }

    @Test func `Names the headline and the newest incident like the popover's note`() {
        let report = ClaudeStatusReport(status: Self.busy, updatedAt: now, now: now)

        let expected = "Claude: größerer Ausfall. Elevated errors on Claude Opus 5.5. Wird untersucht. Dazu 2 weitere Vorfälle."
        #expect(report.summary == expected)
        #expect(report.state == "Größerer Ausfall")
        #expect(report.headline == "Claude: größerer Ausfall")
        #expect(report.incidentNames == ["Elevated errors on Claude Opus 5.5", "Database upgrade", "Slow responses on claude.ai"])
    }

    @Test func `Names the overall state in words`() {
        let incident = AnthropicStatus.Incident(id: "a", name: "Incident", phase: .other, impact: nil, startedAt: nil)
        func state(_ indicator: AnthropicStatus.Indicator) -> String {
            let status = AnthropicStatus(indicator: indicator, incidents: [incident])
            return ClaudeStatusReport(status: status, updatedAt: now, now: now).state
        }

        #expect(state(.operational) == "Normal")
        #expect(state(.maintenance) == "Wartungsarbeiten")
        #expect(state(.minor) == "Teilweise Störung")
        #expect(state(.major) == "Teilweiser Ausfall")
        #expect(state(.critical) == "Größerer Ausfall")
    }

    @Test func `Reports an open incident while the overall state is fine`() {
        let incident = AnthropicStatus.Incident(
            id: "m365", name: "Claude for Microsoft 365 add-in missing for some users", phase: .monitoring, impact: nil, startedAt: nil
        )
        let status = AnthropicStatus(indicator: .operational, incidents: [incident])

        let report = ClaudeStatusReport(status: status, updatedAt: now, now: now)

        let expected = "Claude: Störung gemeldet. Claude for Microsoft 365 add-in missing for some users. Behoben, wird beobachtet."
        #expect(report.summary == expected)
        #expect(report.state == "Normal")
        #expect(report.headline == "Claude: Störung gemeldet")
    }

    @Test func `Ends every part as a sentence once`() {
        let first = AnthropicStatus.Incident(id: "a", name: "Degraded performance. ", phase: .other, impact: .minor, startedAt: nil)
        let second = AnthropicStatus.Incident(id: "b", name: "Login issues", phase: .identified, impact: .minor, startedAt: nil)
        let twoIncidents = AnthropicStatus(indicator: .minor, incidents: [first, second])
        let noIncident = AnthropicStatus(indicator: .major, incidents: [])

        let report = ClaudeStatusReport(status: twoIncidents, updatedAt: now, now: now)
        let headlineOnly = ClaudeStatusReport(status: noIncident, updatedAt: now, now: now)

        // No phase for one this app doesn't know, and one more in the singular.
        #expect(report.summary == "Claude: teilweise Störung. Degraded performance. Dazu ein weiterer Vorfall.")
        #expect(headlineOnly.summary == "Claude: teilweiser Ausfall.")
    }

    @Test func `Says when an older answer is from`() {
        let fetched = now.addingTimeInterval(-10 * 60)

        let report = ClaudeStatusReport(status: Self.calm, updatedAt: fetched, now: now)
        let recent = ClaudeStatusReport(status: Self.calm, updatedAt: now.addingTimeInterval(-59), now: now)

        #expect(report.summary == "Bei Claude läuft alles normal. Stand \(fetched.formatted(date: .omitted, time: .shortened)).")
        #expect(recent.summary == "Bei Claude läuft alles normal.")
    }

    // MARK: Source

    @Test func `Takes the app's answer from the last minute without asking the page`() async throws {
        let storedAt = now.addingTimeInterval(-59)

        let report = try await ClaudeStatusReport.current(stored: Self.busy, storedAt: storedAt, now: now) {
            Issue.record("Asked the status page")
            return Self.calm
        }

        #expect(report == ClaudeStatusReport(status: Self.busy, updatedAt: storedAt, now: now))
        #expect(!report.summary.contains("Stand"))
    }

    @Test func `Asks the page while the app has no recent answer`() async throws {
        // Switched off or before the first answer, a minute old, or from
        // a clock that was set back since. The page answers differently
        // than the app did.
        let none = try await ClaudeStatusReport.current(stored: nil, storedAt: nil, now: now) { Self.busy }
        let old = try await ClaudeStatusReport.current(stored: Self.calm, storedAt: now.addingTimeInterval(-60), now: now) { Self.busy }
        let ahead = try await ClaudeStatusReport.current(stored: Self.calm, storedAt: now.addingTimeInterval(120), now: now) { Self.busy }

        let fetched = ClaudeStatusReport(status: Self.busy, updatedAt: now, now: now)
        #expect(none == fetched)
        #expect(old == fetched)
        #expect(ahead == fetched)
    }

    @Test func `Keeps to the app's answer from the last half hour when the page can't be reached`() async throws {
        let storedAt = now.addingTimeInterval(-30 * 60)

        let report = try await ClaudeStatusReport.current(stored: Self.busy, storedAt: storedAt, now: now) {
            throw Offline()
        }

        #expect(report.updatedAt == storedAt)
        #expect(report.headline == "Claude: größerer Ausfall")
        #expect(report.summary.hasSuffix("Dazu 2 weitere Vorfälle. Stand \(storedAt.formatted(date: .omitted, time: .shortened))."))
    }

    @Test func `Fails clearly when neither the page nor a recent answer is there`() async {
        let tooOld = now.addingTimeInterval(-30 * 60 - 1)

        await #expect(throws: ClaudeRingIntentError.statusPageUnreachable) {
            try await ClaudeStatusReport.current(stored: nil, storedAt: nil, now: now) { throw Offline() }
        }
        await #expect(throws: ClaudeRingIntentError.statusPageUnreachable) {
            try await ClaudeStatusReport.current(stored: Self.calm, storedAt: tooOld, now: now) { throw Offline() }
        }
        let message = String(localized: ClaudeRingIntentError.statusPageUnreachable.localizedStringResource)
        #expect(message == "Die Statusseite von Anthropic ist gerade nicht erreichbar.")
    }

    /// The time the action compares: when the page last answered the app.
    @MainActor
    @Test func `Knows when the app's answer is from`() async {
        let answeredAt = now
        let store = AnthropicStatusStore(fetch: { ClaudeStatusReportTests.calm }, now: { answeredAt })

        #expect(store.lastSuccess == nil)
        store.start()
        await store.refresh()
        #expect(store.status == Self.calm)
        #expect(store.lastSuccess == answeredAt)

        store.stop()
        #expect(store.lastSuccess == nil)
    }

    @Test func `Asks right away when someone waits for the answer`() {
        let onDemand = AnthropicStatusClient.makeSession(waitsForConnectivity: false).configuration
        let regular = AnthropicStatusClient.makeSession().configuration

        #expect(!onDemand.waitsForConnectivity)
        #expect(regular.waitsForConnectivity)
        #expect(onDemand.urlCache == nil)
        #expect(onDemand.httpCookieStorage == nil)
        #expect(onDemand.timeoutIntervalForRequest == 10)
    }

    // MARK: Shortcuts

    @Test func `Hands the status to Shortcuts`() {
        let report = ClaudeStatusReport(status: Self.busy, updatedAt: now, now: now)

        let entity = ClaudeStatusEntity(report)

        #expect(entity.state == "Größerer Ausfall")
        #expect(entity.headline == report.headline)
        #expect(entity.incidentNames == report.incidentNames)
        #expect(entity.updatedAt == now)
        #expect(entity.summary == report.summary)
    }
}
