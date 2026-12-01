import Foundation
import Observation
import OSLog

/// What Anthropic's public status page (status.claude.com) reports: the
/// overall state and the incidents still going on.
struct AnthropicStatus: Equatable, Sendable {
    /// The overall state, as the page's `status.indicator`; also an
    /// incident's impact.
    enum Indicator: String, Sendable {
        /// "none" on the page, named apart from `Optional.none`.
        case operational = "none"
        case maintenance, minor, major, critical

        /// For comparing how bad things are; maintenance is the mildest.
        var rank: Int {
            switch self {
            case .operational: 0
            case .maintenance: 1
            case .minor: 2
            case .major: 3
            case .critical: 4
            }
        }
    }

    /// An unresolved incident or a maintenance in progress.
    struct Incident: Identifiable, Equatable, Sendable {
        enum Phase: Sendable {
            case investigating, identified, monitoring, maintenance, verifying, other
        }

        let id: String
        /// As Anthropic wrote it, in English.
        let name: String
        let phase: Phase
        let impact: Indicator?
        let startedAt: Date?

        /// Nil for a phase this app doesn't know.
        var phaseLabel: String? {
            switch phase {
            case .investigating: String(localized: "Wird untersucht")
            case .identified: String(localized: "Ursache gefunden")
            case .monitoring: String(localized: "Behoben, wird beobachtet")
            case .maintenance: String(localized: "Wartung läuft")
            case .verifying: String(localized: "Wird überprüft")
            case .other: nil
            }
        }
    }

    static let pageURL = URL(string: "https://status.claude.com")!

    let indicator: Indicator
    /// Newest first.
    let incidents: [Incident]

    /// Whether the popover shows a note.
    var isDisturbed: Bool {
        indicator != .operational || !incidents.isEmpty
    }

    /// The overall state in words, like the status page's headline.
    var headline: String {
        switch indicator {
        case .critical: String(localized: "Claude: größerer Ausfall")
        case .major: String(localized: "Claude: teilweiser Ausfall")
        case .minor: String(localized: "Claude: teilweise Störung")
        case .maintenance: String(localized: "Claude: Wartungsarbeiten")
        case .operational: String(localized: "Claude: Störung gemeldet")
        }
    }

    /// The worst of the overall state and the incidents' impact.
    var severity: Int {
        ([indicator] + incidents.compactMap(\.impact)).map(\.rank).max() ?? 0
    }

    /// What a note put away covers: how bad things were and which incidents
    /// there were, as text for the settings.
    var dismissalKey: String {
        "\(severity)|" + incidents.map(\.id).sorted().joined(separator: ",")
    }

    /// Whether the popover shows a note, given the one put away last. It
    /// comes back for a new incident or when things get worse, not when they
    /// get better, so a long incident on another product stays out of the way.
    func showsNote(dismissed key: String?) -> Bool {
        guard isDisturbed else { return false }
        guard let key else { return true }
        let parts = key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let severity = Int(parts[0]) else { return true }
        let dismissed = Set(parts[1].split(separator: ",").map(String.init))
        return self.severity > severity || incidents.contains { !dismissed.contains($0.id) }
    }
}

extension AnthropicStatus {
    /// The parts of Statuspage's `summary.json` that matter here. Dates stay
    /// text, so one odd date doesn't cost the whole answer.
    private struct Summary: Decodable {
        struct Overall: Decodable {
            let indicator: String
        }

        struct Event: Decodable {
            let id: String
            let name: String
            let status: String?
            let impact: String?
            let createdAt: String?
            let startedAt: String?
            let resolvedAt: String?
        }

        let status: Overall
        let incidents: [Event]?
        let scheduledMaintenances: [Event]?
    }

    /// Reads the page's `summary.json`.
    init(summary data: Data) throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let summary = try decoder.decode(Summary.self, from: data)

        // The summary lists unresolved incidents only, but a late update may
        // leave one behind that says otherwise.
        let incidents = (summary.incidents ?? []).filter {
            $0.resolvedAt == nil && !["resolved", "postmortem", "completed"].contains($0.status ?? "")
        }
        // Planned maintenance counts once it runs; announced ones don't.
        let maintenances = (summary.scheduledMaintenances ?? []).filter {
            ["in_progress", "verifying"].contains($0.status ?? "")
        }
        self.init(
            // An overall state this app doesn't know yet is some disturbance.
            indicator: Indicator(rawValue: summary.status.indicator) ?? .minor,
            incidents: (incidents + maintenances)
                .map { event in
                    Incident(
                        id: event.id,
                        name: event.name,
                        phase: Self.phase(event.status),
                        impact: event.impact.flatMap(Indicator.init),
                        startedAt: Self.date(event.startedAt ?? event.createdAt)
                    )
                }
                .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        )
    }

    private static func phase(_ status: String?) -> Incident.Phase {
        switch status {
        case "investigating": .investigating
        case "identified": .identified
        case "monitoring": .monitoring
        case "in_progress": .maintenance
        case "verifying": .verifying
        default: .other
        }
    }

    /// Reads the page's dates, with or without fractional seconds and in any
    /// time zone; also those of the incident list.
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? (try? Date.ISO8601FormatStyle().parse(text))
    }
}

enum AnthropicStatusError: Error, Equatable {
    case httpStatus(Int)
}

/// Fetches the public summary of Anthropic's status page, and for the
/// statistics its latest incidents. Needs no account and sends nothing about
/// the person.
struct AnthropicStatusClient: Sendable {
    /// status.anthropic.com redirects here.
    static let summaryURL = URL(string: "https://status.claude.com/api/v2/summary.json")!
    /// The 50 incidents changed last, resolved ones included.
    static let incidentsURL = summaryURL.deletingLastPathComponent().appending(path: "incidents.json")
    static let shared = AnthropicStatusClient()
    /// For a request someone waits for, such as the Shortcuts action: fails
    /// right away without a connection instead of waiting for one.
    static let onDemand = AnthropicStatusClient(session: AnthropicStatusClient.makeSession(waitsForConnectivity: false))

    private let session: URLSession

    init(session: URLSession = AnthropicStatusClient.makeSession()) {
        self.session = session
    }

    /// Ephemeral, without cache or cookies, and quick to give up: the status
    /// is extra information, and the next check comes in ten minutes. After
    /// waking up, a regular check waits a little for the network.
    static func makeSession(waitsForConnectivity: Bool = true) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.waitsForConnectivity = waitsForConnectivity
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }

    func fetch() async throws -> AnthropicStatus {
        try AnthropicStatus(summary: await data(from: Self.summaryURL))
    }

    /// The incidents the page lists, in its order.
    func fetchIncidents() async throws -> [IncidentHistory.Incident] {
        try IncidentHistory.incidents(from: await data(from: Self.incidentsURL))
    }

    private func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AnthropicStatusError.httpStatus(0) }
        guard http.statusCode == 200 else { throw AnthropicStatusError.httpStatus(http.statusCode) }
        return data
    }
}

/// Keeps the status of Claude for the popover: checks every ten minutes
/// while the Mac is in use and when the popover opens, at most once a minute.
/// Failures stay silent; the popover then just shows no note.
@MainActor
@Observable
final class AnthropicStatusStore {
    /// The latest answer; nil before the first, while switched off and once
    /// the last answer is too old to trust.
    private(set) var status: AnthropicStatus?

    /// Called for every incident that appeared since the check before, not
    /// for those already there at the first check after starting.
    @ObservationIgnored var onNewIncident: ((AnthropicStatus.Incident, AnthropicStatus) -> Void)?
    /// Called for every incident that was going on at the check before and
    /// is over now: resolved, or a maintenance that ended.
    @ObservationIgnored var onResolvedIncident: ((AnthropicStatus.Incident) -> Void)?
    /// How often to check; nil leaves the checks to the tests. Internal for tests.
    @ObservationIgnored var pollInterval: Duration? = AppEnvironment.isRunningTests ? nil : .seconds(600)

    @ObservationIgnored private let fetch: @Sendable () async throws -> AnthropicStatus
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let activity = SystemActivityObserver()
    @ObservationIgnored private var isRunning = false
    /// Answers to requests from before the last stop don't count.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isFetching = false
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var lastAttempt: Date?
    /// When the page last answered: the time of `status` while there is one.
    @ObservationIgnored private(set) var lastSuccess: Date?
    /// Nil until the first answer after starting.
    @ObservationIgnored private var knownIncidents: Set<String>?
    /// The incidents of the last answer, to notice those that ended. Failed
    /// checks in between leave them as they were.
    @ObservationIgnored private var ongoingIncidents: [AnthropicStatus.Incident] = []
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "status")

    /// Opening the popover checks again when the last check is older.
    /// Nonisolated for the Shortcuts action, which follows the same rules.
    nonisolated static let minimumGap: TimeInterval = 60
    /// An answer this old goes once newer checks fail, so no outdated note stays.
    nonisolated static let maximumAge: TimeInterval = 30 * 60

    init(
        fetch: @escaping @Sendable () async throws -> AnthropicStatus = { try await AnthropicStatusClient.shared.fetch() },
        now: @escaping @MainActor () -> Date = { .now }
    ) {
        self.fetch = fetch
        self.now = now
    }

    /// Checks now and then every ten minutes, pausing while nobody can see
    /// the screen. Safe to call more than once.
    func start() {
        guard !isRunning else { return }
        isRunning = true
        guard let pollInterval else { return }
        activity.onChange = { [weak self] isPaused in
            guard let self else { return }
            if isPaused {
                pollingTask?.cancel()
                pollingTask = nil
            } else {
                // Give the network a moment after waking up.
                startPolling(after: max(.seconds(5), durationUntilDue(pollInterval)))
            }
        }
        activity.start()
        startPolling(after: .zero)
    }

    /// Stops checking and forgets the status, so no note stays behind.
    func stop() {
        isRunning = false
        generation += 1
        activity.onChange = nil
        activity.stop()
        pollingTask?.cancel()
        pollingTask = nil
        status = nil
        lastAttempt = nil
        lastSuccess = nil
        knownIncidents = nil
        ongoingIncidents = []
    }

    /// For the popover: checks again unless that happened within the last minute.
    func refreshIfStale() {
        guard isRunning else { return }
        if let lastAttempt, now().timeIntervalSince(lastAttempt) < Self.minimumGap { return }
        Task { await refresh() }
    }

    /// Asks the status page once. Internal for tests.
    func refresh() async {
        guard isRunning, !isFetching else { return }
        isFetching = true
        defer { isFetching = false }
        let generation = generation
        lastAttempt = now()
        do {
            let fetched = try await fetch()
            guard generation == self.generation else { return }
            lastSuccess = now()
            announceNewIncidents(in: fetched)
            announceResolvedIncidents(in: fetched)
            if status != fetched {
                status = fetched
            }
        } catch {
            guard generation == self.generation else { return }
            if let lastSuccess, now().timeIntervalSince(lastSuccess) > Self.maximumAge {
                status = nil
            }
            logger.info("Status check failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func announceNewIncidents(in fetched: AnthropicStatus) {
        let ids = Set(fetched.incidents.map(\.id))
        defer { knownIncidents = (knownIncidents ?? []).union(ids) }
        // The first answer only tells what is already going on.
        guard let knownIncidents else { return }
        for incident in fetched.incidents.reversed() where !knownIncidents.contains(incident.id) {
            onNewIncident?(incident, fetched)
        }
    }

    /// The page lists only what is still going on, so what it left out
    /// since the last answer is over.
    private func announceResolvedIncidents(in fetched: AnthropicStatus) {
        let current = Set(fetched.incidents.map(\.id))
        for incident in ongoingIncidents where !current.contains(incident.id) {
            onResolvedIncident?(incident)
        }
        ongoingIncidents = fetched.incidents
    }

    private func startPolling(after delay: Duration) {
        pollingTask?.cancel()
        guard let pollInterval, !activity.isPaused else { return }
        pollingTask = Task { [weak self] in
            if delay > .zero {
                do { try await Task.sleep(for: delay) } catch { return }
            }
            while !Task.isCancelled {
                guard let self else { return }
                await refresh()
                do {
                    try await Task.sleep(for: pollInterval, tolerance: pollInterval / 10)
                } catch {
                    return
                }
            }
        }
    }

    private func durationUntilDue(_ interval: Duration) -> Duration {
        guard let lastAttempt else { return .zero }
        return .seconds(max(0, lastAttempt.addingTimeInterval(interval.timeInterval).timeIntervalSince(now())))
    }

    #if DEBUG
    /// Shows a fixed status without network access, for snapshot tests.
    func showPreview(status: AnthropicStatus?) {
        self.status = status
    }
    #endif
}
