import Foundation
import Observation
import OSLog

/// Claude's incidents of the last 30 days from status.claude.com, for the
/// statistics: newest first, how long they lasted together and the longest.
/// An incident counts while it overlaps the 30 days, also one that began
/// before them; the total takes only the time within them.
struct IncidentHistory: Equatable, Sendable {
    /// An incident as the status page lists it.
    struct Incident: Identifiable, Equatable, Sendable {
        let id: String
        /// As Anthropic wrote it, in English.
        let name: String
        /// None, minor, major or critical.
        let impact: AnthropicStatus.Indicator
        let start: Date
        /// Nil while it is still going on.
        let end: Date?
        /// The parts of Claude it affected, such as claude.ai or Claude Code;
        /// empty when the page names none.
        let components: [String]
        /// The incident on the status page.
        let link: URL
        /// When the page last changed it, which tells what a full list may
        /// have left out.
        let updatedAt: Date

        /// From the start to the end, or to `now` while it is going on.
        func duration(until now: Date) -> TimeInterval {
            max(0, (end ?? now).timeIntervalSince(start))
        }
    }

    /// The page lists this many incidents at most, the last changed first.
    static let listLimit = 50

    /// Midnight of the first of the 30 days, as in the rest of the statistics.
    let start: Date
    /// When the page answered: the end of the period, and of the incidents
    /// still going on.
    let now: Date
    /// Newest first.
    let incidents: [Incident]
    /// How long at least one incident was going on within the 30 days.
    let totalDuration: TimeInterval
    /// By its whole duration; nil without incidents.
    let longest: Incident?
    /// Set when the page's list is full and reaches back less than the 30
    /// days: incidents that ended before this time may be missing.
    let completeSince: Date?

    /// - Parameter listed: The page's list, in any order.
    init(incidents listed: [Incident], now: Date, calendar: Calendar = .current, dayCount: Int = TokenStatistics.dayCount) {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: 1 - max(dayCount, 1), to: today) ?? today
        self.start = start
        self.now = now
        // Planned maintenance isn't an incident.
        incidents = listed
            .filter { $0.impact != .maintenance && ($0.end ?? now) >= start }
            .sorted { $0.start != $1.start ? $0.start > $1.start : $0.id < $1.id }
        totalDuration = Self.coveredTime(by: incidents, from: start, to: now)
        // The first of equally long ones, so the newest.
        longest = incidents.max { $0.duration(until: now) < $1.duration(until: now) }
        let oldestChange = listed.map(\.updatedAt).min()
        completeSince = listed.count >= Self.listLimit ? oldestChange.flatMap { $0 > start ? $0 : nil } : nil
    }

    /// The time between `start` and `end` with at least one of the incidents
    /// going on: incidents at the same time count once.
    private static func coveredTime(by incidents: [Incident], from start: Date, to end: Date) -> TimeInterval {
        let spans: [Range<Date>] = incidents
            .compactMap { incident -> Range<Date>? in
                let lower: Date = max(incident.start, start)
                let upper: Date = min(incident.end ?? end, end)
                return lower < upper ? lower..<upper : nil
            }
            .sorted { $0.lowerBound < $1.lowerBound }
        var total: TimeInterval = 0
        var merged: Range<Date>?
        for span in spans {
            if let current = merged, span.lowerBound <= current.upperBound {
                merged = current.lowerBound..<max(current.upperBound, span.upperBound)
            } else {
                if let current = merged {
                    total += current.upperBound.timeIntervalSince(current.lowerBound)
                }
                merged = span
            }
        }
        if let current = merged {
            total += current.upperBound.timeIntervalSince(current.lowerBound)
        }
        return total
    }
}

// MARK: - Reading the page

extension IncidentHistory {
    /// The parts of Statuspage's `incidents.json` that matter here. Dates
    /// stay text, so one odd date costs only its incident.
    private struct List: Decodable {
        struct Event: Decodable {
            struct Component: Decodable {
                let name: String?
            }

            let id: String
            let name: String
            let status: String?
            let impact: String?
            let createdAt: String?
            /// Missing in the documented format, like `components`.
            let startedAt: String?
            let updatedAt: String?
            let resolvedAt: String?
            let shortlink: String?
            let components: [Component]?
        }

        let incidents: [Event]
    }

    /// Reads the page's `incidents.json`, in the page's order. An incident
    /// without a readable start is left out.
    static func incidents(from data: Data) throws -> [Incident] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(List.self, from: data).incidents.compactMap(Self.incident)
    }

    private static func incident(_ event: List.Event) -> Incident? {
        guard let start = AnthropicStatus.date(event.startedAt) ?? AnthropicStatus.date(event.createdAt) else { return nil }
        let updatedAt = AnthropicStatus.date(event.updatedAt)
        // A late update may mark it resolved without saying when.
        let isResolved = ["resolved", "postmortem"].contains(event.status ?? "")
        let end = AnthropicStatus.date(event.resolvedAt) ?? (isResolved ? updatedAt ?? start : nil)
        // Only a web link goes to the browser; else the incident's own page.
        let shortlink = event.shortlink.flatMap(URL.init(string:))
            .flatMap { ["https", "http"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        return Incident(
            id: event.id,
            name: event.name,
            // An impact this app doesn't know yet is some disturbance, like
            // an unknown overall state.
            impact: AnthropicStatus.Indicator(rawValue: event.impact ?? "none") ?? .minor,
            start: start,
            end: end,
            components: (event.components ?? []).compactMap(\.name).filter { !$0.isEmpty },
            link: shortlink ?? AnthropicStatus.pageURL.appending(path: "incidents/\(event.id)"),
            updatedAt: updatedAt ?? end ?? start
        )
    }
}

// MARK: - Texts

extension IncidentHistory {
    /// "2 Std., 35 Min." or "6 Tg., 21 Std.": the two largest units.
    static func durationText(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        Duration.seconds(max(0, seconds)).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2).locale(locale)
        )
    }

    /// Like "Fr. 27. Nov., 11:34–11:49" in the calendar's time zone, the
    /// shared parts once; while it is going on, "– läuft noch" follows the
    /// start.
    static func period(of incident: Incident, calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard let end = incident.end else {
            let start = incident.start.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                    .weekday(.abbreviated).day().month(.abbreviated).hour().minute()
            )
            return String(localized: "\(start) – läuft noch")
        }
        return (incident.start..<max(incident.start, end)).formatted(
            Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        )
    }
}

extension AnthropicStatus.Indicator {
    /// An incident's impact in words, as the statistics show it.
    var impactLabel: String {
        switch self {
        case .operational: String(localized: "Keine Auswirkung")
        case .minor: String(localized: "Geringe Auswirkung")
        case .major: String(localized: "Erhebliche Auswirkung")
        case .critical: String(localized: "Kritische Auswirkung")
        case .maintenance: String(localized: "Wartungsarbeiten")
        }
    }
}

// MARK: - Keeping the list

/// Claude's incidents for the statistics window. Asks the status page only
/// while the window shows: when it opens, and when it comes to the front
/// again an hour after the last answer; never in the background. Sends
/// nothing about the person.
@MainActor
@Observable
final class IncidentHistoryStore {
    /// The page's list and when it came.
    struct Answer: Equatable, Sendable {
        let incidents: [IncidentHistory.Incident]
        let fetchedAt: Date
    }

    /// The latest answer; nil before the first. A failed request keeps it.
    private(set) var answer: Answer?
    private(set) var isLoading = false
    /// Whether the last request failed; the card then offers to try again.
    private(set) var hasFailed = false

    /// An answer this old is asked for again when the window shows.
    nonisolated static let maximumAge: TimeInterval = 60 * 60

    @ObservationIgnored private let isEnabled: @MainActor () -> Bool
    @ObservationIgnored private let fetch: (@Sendable () async throws -> [IncidentHistory.Incident])?
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "status")

    /// - Parameters:
    ///   - isEnabled: Off asks nothing, as with the status checks switched off.
    ///   - fetch: Nil while the app hosts the unit tests, which bring their own.
    init(
        isEnabled: @escaping @MainActor () -> Bool = { true },
        // Someone is looking: without a connection, fail right away.
        fetch: (@Sendable () async throws -> [IncidentHistory.Incident])? = AppEnvironment.isRunningTests
            ? nil : { @Sendable in try await AnthropicStatusClient.onDemand.fetchIncidents() },
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.isEnabled = isEnabled
        self.fetch = fetch
        self.now = now
    }

    /// For the window coming to the front: asks unless the last answer is
    /// younger than an hour. After a failure it waits a minute, as the
    /// window may come to the front again and again.
    func refreshIfStale() {
        guard fetch != nil, isEnabled(), !isLoading else { return }
        let now = now()
        if let fetchedAt = answer?.fetchedAt, now.timeIntervalSince(fetchedAt) < Self.maximumAge { return }
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < AnthropicStatusStore.minimumGap { return }
        // Set right away, so the window coming to the front twice asks once.
        isLoading = true
        Task { await load() }
    }

    /// Asks the page now, as trying again after a failure does.
    func refresh() async {
        guard fetch != nil, isEnabled(), !isLoading else { return }
        isLoading = true
        await load()
    }

    /// Expects `isLoading` set.
    private func load() async {
        defer { isLoading = false }
        guard let fetch else { return }
        lastAttempt = now()
        do {
            let incidents = try await fetch()
            answer = Answer(incidents: incidents, fetchedAt: now())
            hasFailed = false
        } catch {
            hasFailed = true
            logger.info("Incident list failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if DEBUG
    /// Shows a fixed state without network access, for snapshot tests.
    func showPreview(incidents: [IncidentHistory.Incident]?, fetchedAt: Date, isLoading: Bool = false, hasFailed: Bool = false) {
        answer = incidents.map { Answer(incidents: $0, fetchedAt: fetchedAt) }
        self.isLoading = isLoading
        self.hasFailed = hasFailed
        lastAttempt = fetchedAt
    }
    #endif
}
