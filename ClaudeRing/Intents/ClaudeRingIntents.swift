import AppIntents
import Foundation

// Actions for Shortcuts, Spotlight and Siri. They run in the app's process
// and answer from the data the running app already has: no extra request to
// Anthropic, and the transcripts only as far as the app reads them anyway.
// Only the status action asks the public status page itself when the app
// has no answer from the last minute.

/// The session and weekly limit, as a sentence and as separate values.
struct ClaudeUsageIntent: AppIntent {
    static let title: LocalizedStringResource = "Claude-Nutzung abfragen"
    static let description: IntentDescription? = "Wie viel von der aktuellen Sitzung und vom Wochenlimit genutzt ist und wann sie zurückgesetzt werden, vom letzten Abruf von Claude Ring."
    static let supportedModes: IntentModes = .background

    @Dependency private var monitor: UsageMonitor
    @Dependency private var settings: AppSettings

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ClaudeUsageEntity> & ProvidesDialog {
        // Launched just for this action without stored data, the first
        // request may still be on its way.
        var waited = Duration.zero
        while monitor.snapshot == nil, monitor.problem == nil, waited < .seconds(5) {
            try await Task.sleep(for: .milliseconds(250))
            waited += .milliseconds(250)
        }
        guard let snapshot = monitor.snapshot else {
            throw ClaudeRingIntentError.noUsageData(reason: monitor.problem?.message)
        }
        let report = UsageReport(snapshot: snapshot, updatedAt: monitor.lastUpdated, showsUsed: settings.menuBarValue == .used)
        return .result(value: ClaudeUsageEntity(report), dialog: "\(report.summary)")
    }
}

/// What Claude Code's tokens would have cost at API list prices, of all
/// projects or of one.
struct ClaudeCodeCostIntent: AppIntent {
    static let title: LocalizedStringResource = "API-Kosten von Claude Code"
    static let description: IntentDescription? = "Was die Tokens von Claude Code auf diesem Mac zu API-Listenpreisen gekostet hätten, für heute, 7 Tage, diesen Monat oder 30 Tage, auf Wunsch nur für ein Projekt. Mit dem Abo zahlst du diesen Betrag nicht."
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Zeitraum", default: .today)
    var period: CostPeriod

    /// Nil for all projects, as before there was a choice.
    @Parameter(title: "Projekt")
    var project: ClaudeCodeProjectEntity?

    static var parameterSummary: some ParameterSummary {
        // Without a project the summary stays as it was, and the project
        // waits among the action's further options.
        When(\.$project, .hasAnyValue) {
            Summary("API-Kosten von Claude Code für \(\.$period) im Projekt \(\.$project)")
        } otherwise: {
            Summary("API-Kosten von Claude Code für \(\.$period)") {
                \.$project
            }
        }
    }

    @Dependency private var tokenUsage: TokenUsageStore
    @Dependency private var settings: AppSettings

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ClaudeCodeCostEntity> & ProvidesDialog {
        // Switched off, the app doesn't read the transcripts at all.
        guard settings.readsTokenUsage else { throw ClaudeRingIntentError.tokenUsageOff }
        // Reads only what Claude Code wrote since the last scan, or waits for
        // the first one right after launch.
        await tokenUsage.scan()
        let totals = tokenUsage.totals(since: period.start(now: .now), project: project?.id)
        // The title tells namesakes apart, like the statistics window.
        let report = CostReport(totals: totals, period: period, project: project?.title)
        return .result(value: ClaudeCodeCostEntity(report), dialog: "\(report.summary)")
    }
}

/// How long Claude Code worked, measured like the statistics' working time.
struct ClaudeCodeWorkingTimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Arbeitszeit von Claude Code"
    static let description: IntentDescription? = "Wie lange Claude Code auf diesem Mac gearbeitet hat, für heute, 7 Tage, diesen Monat oder 30 Tage, gemessen wie in der Statistik: die Zeit zwischen den Antworten einer Sitzung, ohne Pausen über 5 Minuten."
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Zeitraum", default: .today)
    var period: CostPeriod

    static var parameterSummary: some ParameterSummary {
        Summary("Arbeitszeit von Claude Code für \(\.$period)")
    }

    @Dependency private var tokenUsage: TokenUsageStore
    @Dependency private var settings: AppSettings

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ClaudeCodeWorkingTimeEntity> & ProvidesDialog {
        guard settings.readsTokenUsage else { throw ClaudeRingIntentError.tokenUsageOff }
        await tokenUsage.scan()
        let now = Date.now
        let report = WorkingTimeReport(seconds: tokenUsage.workingTime(since: period.start(now: now), now: now), period: period)
        return .result(value: ClaudeCodeWorkingTimeEntity(report), dialog: "\(report.summary)")
    }
}

/// Today's summary, like the daily digest's notification in the evening, at
/// any time of the day.
struct ClaudeCodeDailyDigestIntent: AppIntent {
    static let title: LocalizedStringResource = "Tagesrückblick von Claude Code"
    static let description: IntentDescription? = "Was Claude Code heute auf diesem Mac getan hat, wie im Tagesrückblick am Abend: Kosten zu API-Preisen, Tokens, Arbeitszeit und, soweit der Verlauf es kennt, wie viel vom Wochenlimit heute genutzt wurde."
    static let supportedModes: IntentModes = .background

    @Dependency private var tokenUsage: TokenUsageStore
    @Dependency private var monitor: UsageMonitor
    @Dependency private var settings: AppSettings

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard settings.readsTokenUsage else { throw ClaudeRingIntentError.tokenUsageOff }
        await tokenUsage.scan()
        let summary = DailyDigest.summary(records: tokenUsage.records, samples: monitor.history?.samples ?? [],
                                          now: .now, calendar: .current)
        let report = DailyDigestReport(summary: summary)
        return .result(value: report.summary, dialog: "\(report.summary)")
    }
}

/// Whether Anthropic's status page reports a problem with Claude, like the
/// popover's note.
struct ClaudeStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Claude-Status abfragen"
    static let description: IntentDescription? = "Ob die Statusseite von Anthropic eine Störung bei Claude meldet, mit dem neuesten Vorfall. Ist die letzte Abfrage von Claude Ring älter als eine Minute, fragt die Aktion status.claude.com selbst ab, ohne Daten über dich."
    static let supportedModes: IntentModes = .background

    @Dependency private var anthropicStatus: AnthropicStatusStore

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ClaudeStatusEntity> & ProvidesDialog {
        // The page carries nothing personal, so the action also asks it
        // while the app's own check is switched off.
        let report = try await ClaudeStatusReport.current(
            stored: anthropicStatus.status, storedAt: anthropicStatus.lastSuccess, now: .now
        ) {
            try await AnthropicStatusClient.onDemand.fetch()
        }
        return .result(value: ClaudeStatusEntity(report), dialog: "\(report.summary)")
    }
}

/// Pauses Claude Ring's notifications like the status item's menu, for a
/// meeting or a focus block; "Fortsetzen" ends a pause.
struct PauseNotificationsIntent: AppIntent {
    static let title: LocalizedStringResource = "Mitteilungen von Claude Ring pausieren"
    static let description: IntentDescription? = "Keine Mitteilungen von Claude Ring für die gewählte Dauer, etwa während eines Termins. Budgets, teure Sitzungen, Rückblicke und Updates kommen nach der Pause, wenn sie dann noch gelten; die übrigen Mitteilungen entfallen."
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Dauer", default: .oneHour)
    var duration: PauseDuration

    static var parameterSummary: some ParameterSummary {
        Summary("Mitteilungen von Claude Ring pausieren: \(\.$duration)")
    }

    @Dependency private var settings: AppSettings

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date.now
        let until = duration.end(now: now, calendar: .current)
        settings.notificationsPausedUntil = until
        return .result(dialog: "\(Self.answer(pausedUntil: until, settings: settings, now: now))")
    }

    /// What the action says once the pause is set: until when it lasts, or
    /// that it ended, and the quiet hours where they still hold
    /// notifications back after it. Internal for tests: `perform()` needs
    /// the AppIntents runtime.
    @MainActor
    static func answer(pausedUntil: Date?, settings: AppSettings, now: Date, calendar: Calendar = .current) -> String {
        var quietEnd: String?
        // Asked for the moment the pause ends, when only the quiet hours can hold.
        if case .quietHours(let end)? = settings.notificationHold(at: pausedUntil ?? now, calendar: calendar) {
            var style = Date.FormatStyle(date: .omitted, time: .shortened)
            style.timeZone = calendar.timeZone
            quietEnd = end.formatted(style)
        }
        guard let pausedUntil else {
            if let quietEnd {
                return String(localized: "Pause beendet, aber bis \(quietEnd) gilt noch die Ruhezeit.")
            }
            return String(localized: "Mitteilungen von Claude Ring laufen wieder.")
        }
        let pauseEnd = StatusItemController.pauseEndText(pausedUntil, now: now, calendar: calendar)
        if let quietEnd {
            return String(localized: "Mitteilungen von Claude Ring pausiert bis \(pauseEnd), danach Ruhezeit bis \(quietEnd).")
        }
        return String(localized: "Mitteilungen von Claude Ring pausiert bis \(pauseEnd).")
    }
}

/// How long notifications pause; the same choices as in the status item's menu.
enum PauseDuration: String, AppEnum {
    case oneHour, fourHours, untilTomorrow, resume

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dauer"
    static let caseDisplayRepresentations: [PauseDuration: DisplayRepresentation] = [
        .oneHour: "1 Stunde",
        .fourHours: "4 Stunden",
        .untilTomorrow: "Bis morgen früh",
        .resume: "Fortsetzen",
    ]

    /// When the pause ends; nil resumes at once.
    func end(now: Date, calendar: Calendar) -> Date? {
        switch self {
        case .oneHour: StatusItemController.pauseEnd(hours: 1, now: now, calendar: calendar)
        case .fourHours: StatusItemController.pauseEnd(hours: 4, now: now, calendar: calendar)
        case .untilTomorrow: StatusItemController.pauseEnd(hours: 0, now: now, calendar: calendar)
        case .resume: nil
        }
    }
}

/// Opens the statistics window.
struct OpenStatisticsIntent: AppIntent {
    static let title: LocalizedStringResource = "Statistik von Claude Ring öffnen"
    static let description: IntentDescription? = "Öffnet das Statistikfenster mit Kosten, Projekten, Modellen und Sitzungen der letzten 7 oder 30 Tage."
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Dependency private var windows: AppWindows

    @MainActor
    func perform() async throws -> some IntentResult {
        windows.openStatistics()
        return .result()
    }
}

/// Opens the app's windows for the actions above; set by the app delegate.
@MainActor
final class AppWindows {
    var openStatistics: () -> Void = {}
}

extension CostPeriod: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Zeitraum"
    static let caseDisplayRepresentations: [CostPeriod: DisplayRepresentation] = [
        .today: "Heute",
        .sevenDays: "7 Tage",
        .thisMonth: "Diesen Monat",
        .thirtyDays: "30 Tage",
    ]
}

/// A project of Claude Code on this Mac, to ask for its cost alone.
struct ClaudeCodeProjectEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Projekt"
    static let defaultQuery = ClaudeCodeProjectQuery()

    /// The key of the project's transcripts folder, as two projects can
    /// share a name.
    let id: String
    /// The project's name, as in the projects card.
    let name: String
    /// The name, and where two projects share it, the folder each lies in,
    /// as in the statistics window's menu.
    let title: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

/// The projects to choose: those of the statistics' 30 days, the most
/// expensive first, like the statistics window's menu.
struct ClaudeCodeProjectQuery: EntityQuery {
    @Dependency private var tokenUsage: TokenUsageStore
    @Dependency private var settings: AppSettings

    /// How old a scan may be to name the projects without reading again:
    /// running a shortcut resolves its project right before the action
    /// reads what is new itself.
    private static let recentScan: TimeInterval = 60

    @MainActor
    func entities(for identifiers: [String]) async throws -> [ClaudeCodeProjectEntity] {
        Self.entities(for: identifiers, among: try await projects())
    }

    @MainActor
    func suggestedEntities() async throws -> [ClaudeCodeProjectEntity] {
        try await projects()
    }

    @MainActor
    private func projects() async throws -> [ClaudeCodeProjectEntity] {
        guard settings.readsTokenUsage else { throw ClaudeRingIntentError.tokenUsageOff }
        return await Self.projects(readingIfStale: tokenUsage)
    }

    /// The projects after reading what is new, unless the last scan is
    /// recent; right after launch, once the first scan is done.
    @MainActor
    static func projects(readingIfStale store: TokenUsageStore, now: Date = .now) async -> [ClaudeCodeProjectEntity] {
        let isRecent = store.lastScan.map { now.timeIntervalSince($0) < recentScan } ?? false
        if !isRecent {
            await store.scan()
        }
        return projects(in: store, now: now)
    }

    /// The projects with answers in the days the action's periods reach,
    /// the most expensive first; answers without a project count for none.
    /// A calendar day more than the statistics' 30: "Diesen Monat" on the
    /// 31st and "30 Tage" later in the day start on the 31st day back.
    /// Summed up from the store in one pass, without the rest of the
    /// statistics, which take long on the main actor with many answers.
    @MainActor
    static func projects(in store: TokenUsageStore, now: Date, calendar: Calendar = .current) -> [ClaudeCodeProjectEntity] {
        let options = ProjectFilter.options(in: store, dayCount: TokenStatistics.dayCount + 1, now: now, calendar: calendar)
        return options.map { option in
            ClaudeCodeProjectEntity(id: option.id, name: option.name, title: option.title)
        }
    }

    /// The projects with these keys, in their order. One without answers in
    /// the 30 days is named by its key: a shortcut that asks for it still
    /// gets its cost, nothing, rather than that of all projects.
    static func entities(for identifiers: [String], among projects: [ClaudeCodeProjectEntity]) -> [ClaudeCodeProjectEntity] {
        identifiers.compactMap { id in
            if let project = projects.first(where: { $0.id == id }) {
                return project
            }
            guard !id.isEmpty else { return nil }
            let name = TokenStatistics.projectName(key: id, folder: nil)
            return ClaudeCodeProjectEntity(id: id, name: name, title: name)
        }
    }
}

/// The usage values one by one, for further steps in a shortcut.
struct ClaudeUsageEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Claude-Nutzung"

    @Property(title: "Sitzung genutzt (%)")
    var sessionUsedPercent: Int?
    @Property(title: "Sitzung übrig (%)")
    var sessionRemainingPercent: Int?
    @Property(title: "Reset der Sitzung")
    var sessionResetsAt: Date?
    @Property(title: "Woche genutzt (%)")
    var weeklyUsedPercent: Int?
    @Property(title: "Woche übrig (%)")
    var weeklyRemainingPercent: Int?
    @Property(title: "Reset der Woche")
    var weeklyResetsAt: Date?
    @Property(title: "Stand")
    var updatedAt: Date?
    @Property(title: "Zusammenfassung")
    var summary: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(summary)")
    }

    init() {
        summary = ""
    }

    init(_ report: UsageReport) {
        sessionUsedPercent = report.sessionUsedPercent
        sessionRemainingPercent = report.sessionRemainingPercent
        sessionResetsAt = report.sessionResetsAt
        weeklyUsedPercent = report.weeklyUsedPercent
        weeklyRemainingPercent = report.weeklyRemainingPercent
        weeklyResetsAt = report.weeklyResetsAt
        updatedAt = report.updatedAt
        summary = report.summary
    }
}

/// The cost of a period with its tokens, for further steps in a shortcut.
struct ClaudeCodeCostEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "API-Kosten"

    @Property(title: "Kosten (US-Dollar)")
    var cost: Double
    @Property(title: "Tokens")
    var tokens: Int
    @Property(title: "Zusammenfassung")
    var summary: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(summary)")
    }

    init() {
        cost = 0
        tokens = 0
        summary = ""
    }

    init(_ report: CostReport) {
        cost = report.cost
        tokens = report.tokens
        summary = report.summary
    }
}

/// The working time of a period, for further steps in a shortcut.
struct ClaudeCodeWorkingTimeEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Arbeitszeit"

    @Property(title: "Minuten")
    var minutes: Int
    @Property(title: "Stunden")
    var hours: Double
    @Property(title: "Zusammenfassung")
    var summary: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(summary)")
    }

    init() {
        minutes = 0
        hours = 0
        summary = ""
    }

    init(_ report: WorkingTimeReport) {
        minutes = report.minutes
        hours = report.hours
        summary = report.summary
    }
}

/// Claude's status in parts, for further steps in a shortcut.
struct ClaudeStatusEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Claude-Status"

    @Property(title: "Zustand")
    var state: String
    @Property(title: "Überschrift")
    var headline: String
    @Property(title: "Vorfälle")
    var incidentNames: [String]
    @Property(title: "Stand")
    var updatedAt: Date
    @Property(title: "Zusammenfassung")
    var summary: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(summary)")
    }

    init() {
        state = ""
        headline = ""
        incidentNames = []
        updatedAt = .now
        summary = ""
    }

    init(_ report: ClaudeStatusReport) {
        state = report.state
        headline = report.headline
        incidentNames = report.incidentNames
        updatedAt = report.updatedAt
        summary = report.summary
    }
}

enum ClaudeRingIntentError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    /// Nothing fetched yet, with the reason if a request failed.
    case noUsageData(reason: String?)
    case tokenUsageOff
    /// No answer from status.claude.com and none recent enough in the app.
    case statusPageUnreachable

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noUsageData(let reason?): "Claude Ring hat noch keine Nutzungsdaten. \(reason)"
        case .noUsageData(nil): "Claude Ring hat noch keine Nutzungsdaten."
        case .tokenUsageOff: "Claude Ring liest den Token-Verbrauch gerade nicht. Einschalten unter Einstellungen ▸ Popover."
        case .statusPageUnreachable: "Die Statusseite von Anthropic ist gerade nicht erreichbar."
        }
    }
}

/// Phrases for Spotlight and Siri; the English ones are in AppShortcuts.xcstrings.
struct ClaudeRingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ClaudeUsageIntent(),
            phrases: [
                "\(.applicationName) Nutzung abfragen",
                "Claude-Nutzung mit \(.applicationName) abfragen",
                "Wie viel ist in \(.applicationName) übrig",
            ],
            shortTitle: "Claude-Nutzung",
            systemImageName: "gauge.with.dots.needle.50percent"
        )
        AppShortcut(
            intent: ClaudeCodeCostIntent(),
            phrases: [
                "\(.applicationName) API-Kosten",
                "API-Kosten von Claude Code mit \(.applicationName)",
                "\(.applicationName) Kosten \(\.$period)",
            ],
            shortTitle: "API-Kosten",
            systemImageName: "dollarsign.circle"
        )
        AppShortcut(
            intent: ClaudeCodeWorkingTimeIntent(),
            phrases: [
                "\(.applicationName) Arbeitszeit",
                "Arbeitszeit von Claude Code mit \(.applicationName)",
                "\(.applicationName) Arbeitszeit \(\.$period)",
            ],
            shortTitle: "Arbeitszeit",
            systemImageName: "clock"
        )
        AppShortcut(
            intent: ClaudeCodeDailyDigestIntent(),
            phrases: [
                "\(.applicationName) Tagesrückblick",
                "Tagesrückblick von Claude Code mit \(.applicationName)",
            ],
            shortTitle: "Tagesrückblick",
            systemImageName: "calendar.day.timeline.left"
        )
        AppShortcut(
            intent: ClaudeStatusIntent(),
            phrases: [
                "\(.applicationName) Status abfragen",
                "Claude-Status mit \(.applicationName) abfragen",
                "Gibt es eine Störung laut \(.applicationName)",
            ],
            shortTitle: "Claude-Status",
            systemImageName: "waveform.path.ecg"
        )
        AppShortcut(
            intent: OpenStatisticsIntent(),
            phrases: [
                "\(.applicationName) Statistik öffnen",
                "Statistik von \(.applicationName)",
            ],
            shortTitle: "Statistik",
            systemImageName: "chart.bar.xaxis"
        )
        AppShortcut(
            intent: PauseNotificationsIntent(),
            phrases: [
                "\(.applicationName) Mitteilungen pausieren",
                "Mitteilungen von \(.applicationName) pausieren",
            ],
            shortTitle: "Mitteilungen pausieren",
            systemImageName: "bell.slash"
        )
    }
}

/// The running app's data for the actions above.
enum IntentDependencies {
    @MainActor
    static func register(monitor: UsageMonitor, tokenUsage: TokenUsageStore, anthropicStatus: AnthropicStatusStore,
                         settings: AppSettings, windows: AppWindows) {
        AppDependencyManager.shared.add(dependency: monitor)
        AppDependencyManager.shared.add(dependency: tokenUsage)
        AppDependencyManager.shared.add(dependency: anthropicStatus)
        AppDependencyManager.shared.add(dependency: settings)
        AppDependencyManager.shared.add(dependency: windows)
    }
}
