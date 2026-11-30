import AppIntents
import Foundation

// Actions for Shortcuts, Spotlight and Siri. They run in the app's process
// and answer from the data the running app already has: no extra request to
// Anthropic, and the transcripts only as far as the app reads them anyway.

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

/// What Claude Code's tokens would have cost at API list prices.
struct ClaudeCodeCostIntent: AppIntent {
    static let title: LocalizedStringResource = "API-Kosten von Claude Code"
    static let description: IntentDescription? = "Was die Tokens von Claude Code auf diesem Mac zu API-Listenpreisen gekostet hätten, für heute, 7 oder 30 Tage. Mit dem Abo zahlst du diesen Betrag nicht."
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Zeitraum", default: .today)
    var period: CostPeriod

    static var parameterSummary: some ParameterSummary {
        Summary("API-Kosten von Claude Code für \(\.$period)")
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
        let report = CostReport(totals: tokenUsage.totals(since: period.start(now: .now)), period: period)
        return .result(value: ClaudeCodeCostEntity(report), dialog: "\(report.summary)")
    }
}

extension CostPeriod: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Zeitraum"
    static let caseDisplayRepresentations: [CostPeriod: DisplayRepresentation] = [
        .today: "Heute",
        .sevenDays: "7 Tage",
        .thirtyDays: "30 Tage",
    ]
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

enum ClaudeRingIntentError: Error, CustomLocalizedStringResourceConvertible {
    /// Nothing fetched yet, with the reason if a request failed.
    case noUsageData(reason: String?)
    case tokenUsageOff

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noUsageData(let reason?): "Claude Ring hat noch keine Nutzungsdaten. \(reason)"
        case .noUsageData(nil): "Claude Ring hat noch keine Nutzungsdaten."
        case .tokenUsageOff: "Claude Ring liest den Token-Verbrauch gerade nicht. Einschalten unter Einstellungen ▸ Popover."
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
    }
}

/// The running app's data for the actions above.
enum IntentDependencies {
    @MainActor
    static func register(monitor: UsageMonitor, tokenUsage: TokenUsageStore, settings: AppSettings) {
        AppDependencyManager.shared.add(dependency: monitor)
        AppDependencyManager.shared.add(dependency: tokenUsage)
        AppDependencyManager.shared.add(dependency: settings)
    }
}
