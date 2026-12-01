import Foundation
import Testing
@testable import ClaudeRing

/// The statistics' most expensive single answers, how many answers there
/// were and what each part of an answer cost.
struct ExpensiveAnswersTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private let german = Locale(identifier: "de_DE")

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    /// An answer in `project`, whose folder is `/Users/me/<project>` unless
    /// `folder` says otherwise; nil for an answer without a project folder.
    private func record(
        _ hoursAgo: Double, cost: Double, model: String = "claude-opus-5-5", session: String? = "session",
        project: String? = "shop", folder: String? = nil, isEstimate: Bool = false
    ) -> TokenUsageRecord {
        let key: String? = project.map { "-Users-me-\($0)" }
        let cwd: String? = folder ?? project.map { "/Users/me/\($0)" }
        return TokenUsageRecord(date: now.addingTimeInterval(-hoursAgo * 3_600), model: model,
                                counts: TokenCounts(input: 10, output: 1_000, cacheRead: 200_000), cost: cost,
                                isEstimate: isEstimate, sessionID: session, projectKey: key, cwd: cwd)
    }

    /// The answers of the 30 days up to today.
    private func ranking(_ records: [TokenUsageRecord]) -> ExpensiveAnswers {
        ExpensiveAnswers(records: records, statistics: TokenStatistics(records: records, now: now, calendar: calendar))
    }

    @Test func `Picks the five most expensive answers of the 30 days, the most expensive first`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 0.3), record(2, cost: 1.2), record(3, cost: 0.8), record(4, cost: 2.5),
            record(5, cost: 0.1), record(6, cost: 0.9), record(7, cost: 1.7),
            // Before the first of the 30 days, and at midnight after today.
            record(30 * 24, cost: 50), record(-15, cost: 60),
        ]

        let answers = ranking(records)

        #expect(answers.top.map(\.record.cost) == [2.5, 1.7, 1.2, 0.9, 0.8])
        #expect(answers.top.map(\.id) == [0, 1, 2, 3, 4])
        #expect(answers.count == 7)
        #expect(abs(answers.cost - 7.5) < 1e-12)
        #expect(abs((answers.averageCost ?? 0) - 7.5 / 7) < 1e-12)
        // The same answers as the statistics, so the same cost.
        let statistics = TokenStatistics(records: records, now: now, calendar: calendar)
        #expect(abs(answers.cost - statistics.cost) < 1e-12)
        #expect(answers.top.allSatisfy { $0.model == "Opus 5.5" && $0.project == "shop" })
    }

    @Test func `Puts the newer of two equally expensive answers first, also at the end of the list`() {
        let records: [TokenUsageRecord] = [
            record(9, cost: 1), record(8, cost: 2), record(7, cost: 3), record(6, cost: 2),
            record(5, cost: 1), record(4, cost: 1),
        ]

        let answers = ranking(records)

        #expect(answers.top.map(\.record.cost) == [3, 2, 2, 1, 1])
        let hoursAgo: [Double] = [7, 6, 8, 4, 5]
        #expect(answers.top.map(\.record.date) == hoursAgo.map { now.addingTimeInterval(-$0 * 3_600) })
        // Whatever order the transcripts were read in.
        #expect(ranking(records.reversed()).top == answers.top)
        #expect(answers.count == 6)
    }

    @Test func `Keeps answers without a session or a project, named as in the projects card`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 4, session: nil),
            record(2, cost: 3, project: nil, folder: "/Users/me/scratch/notes"),
            record(3, cost: 2, project: nil, folder: "/Users/me/scratch"),
            // A worktree of the shop, which is named after its shortest folder.
            record(4, cost: 1, project: "shop", folder: "/Users/me/shop/.claude/worktrees/feature"),
        ]

        let answers = ranking(records)

        #expect(answers.top.map(\.record.cost) == [4, 3, 2, 1])
        #expect(answers.top.map(\.record.sessionID) == [nil, "session", "session", "session"])
        #expect(answers.top.map(\.project) == ["shop", "scratch", "scratch", "shop"])
        let statistics = TokenStatistics(records: records, now: now, calendar: calendar)
        #expect(statistics.projects.map(\.name).sorted() == ["scratch", "shop"])

        let unknown = ranking([record(1, cost: 1, project: nil, folder: nil)])
        #expect(unknown.top.map(\.project) == ["Unbekannter Ordner"])
        #expect(unknown.top.first?.record.projectKey == nil)
    }

    @Test func `Marks answers at estimated prices`() throws {
        let records: [TokenUsageRecord] = [
            record(1, cost: 2, model: "claude-sonnet-9", isEstimate: true), record(2, cost: 1),
        ]

        let answers = ranking(records)

        let estimated = try #require(answers.top.first)
        let listed = try #require(answers.top.last)
        #expect(estimated.record.isEstimate)
        #expect(estimated.model == "Sonnet 9")
        #expect(!listed.record.isEstimate)
        #expect(ExpensiveAnswers.details(of: estimated, locale: german).hasSuffix("\nGeschätzter Preis für ein unbekanntes Modell."))
        #expect(!ExpensiveAnswers.details(of: listed, locale: german).contains("Geschätzt"))
    }

    @Test func `Covers only the chosen project's answers`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 9, project: "web"), record(2, cost: 3), record(3, cost: 8, project: "web"),
            record(4, cost: 2), record(5, cost: 1, project: nil), record(6, cost: 4),
        ]
        let shop = ProjectFilter.records(records, of: "-Users-me-shop")
        let statistics = TokenStatistics(records: shop, now: now, calendar: calendar)

        let answers = ExpensiveAnswers(records: shop, statistics: statistics)

        #expect(answers.top.map(\.record.cost) == [4, 3, 2])
        #expect(answers.top.allSatisfy { $0.project == "shop" })
        #expect(answers.count == 3)
        #expect(answers.averageCost == 3)
        #expect(answers.cost == statistics.cost)
    }

    @Test func `Has no answers and no average without answers in the period`() {
        let answers = ranking([record(31 * 24, cost: 5)])

        #expect(answers.top.isEmpty)
        #expect(answers.count == 0)
        #expect(answers.cost == 0)
        #expect(answers.averageCost == nil)

        let none = ExpensiveAnswers(records: [record(1, cost: 5)], period: now.addingTimeInterval(-86_400)..<now, limit: 0)
        #expect(none.top.isEmpty)
        #expect(none.count == 1)
    }

    // MARK: - Parts of an answer's cost

    /// An answer priced like those in the transcripts.
    private func priced(_ usage: APIUsage, model: String = "claude-opus-5-5") -> TokenUsageRecord {
        let pricing = APIPricing.pricing(for: model).pricing
        return TokenUsageRecord(date: now, model: model, counts: usage.counts, cost: usage.cost(with: pricing),
                                sessionID: "session", projectKey: "-Users-me-shop", cwd: "/Users/me/shop",
                                longRoundCounts: usage.longRoundCounts(above: APIPricing.longPromptThreshold))
    }

    private var opusUsage: APIUsage {
        var usage = APIUsage()
        usage.inputTokens = 1_000
        usage.outputTokens = 8_000
        usage.cacheCreationInputTokens = 30_000
        usage.ephemeral1hInputTokens = 10_000
        usage.cacheReadInputTokens = 600_000
        return usage
    }

    @Test func `Splits an answer's cost by kind of token at its model's list prices`() throws {
        let answer = try #require(ranking([priced(opusUsage)]).top.first)

        // Opus 5.5 in dollars per million: input 4, cache reads 0.20, 5-minute
        // writes 5, 1-hour writes 8, output 20.
        #expect(abs(answer.costs.input - 0.004) < 1e-12)
        #expect(abs(answer.costs.cacheRead - 0.12) < 1e-12)
        #expect(abs(answer.costs.cacheWrite - 0.18) < 1e-12)
        #expect(abs(answer.costs.output - 0.16) < 1e-12)
        #expect(abs(answer.costs.total - answer.record.cost) < 1e-12)
        #expect(answer.surcharges == 0)
    }

    @Test func `Shows what fast mode, US-only inference and web searches added`() throws {
        var fast = opusUsage
        fast.speed = "fast"
        var american = opusUsage
        american.inferenceGeo = "us"
        var searching = opusUsage
        searching.webSearchRequests = 2
        let records: [TokenUsageRecord] = [priced(fast), priced(american), priced(searching)]

        let answers = ExpensiveAnswers(records: records, period: now..<now.addingTimeInterval(1))

        // Fast mode costs twice as much with Opus 5.5, US-only inference 1.1
        // times, and a web search 1 cent; the parts stay at the list prices.
        let costs: [Double] = answers.top.map(\.record.cost)
        #expect(zip(costs, [0.928, 0.5104, 0.484]).allSatisfy { abs($0 - $1) < 1e-12 }, "\(costs)")
        #expect(answers.top.allSatisfy { abs($0.costs.total - 0.464) < 1e-12 })
        let surcharges: [Double] = answers.top.map(\.surcharges)
        #expect(zip(surcharges, [0.464, 0.0464, 0.02]).allSatisfy { abs($0 - $1) < 1e-12 }, "\(surcharges)")
        let withSearches = try #require(answers.top.last)
        #expect(ExpensiveAnswers.details(of: withSearches, locale: german)
            .hasSuffix("\nAufpreise (Fast-Modus, US-Inferenz) und Websuchen · 0,02\u{00A0}$"))
    }

    @Test func `Prices the long rounds of Haiku at its long-prompt rates`() throws {
        // Two sampling rounds, of 51,000 and of 121,000 prompt tokens: only
        // the second is above the threshold of 100,000.
        var usage = APIUsage()
        usage.inputTokens = 2_000
        usage.outputTokens = 2_000
        usage.cacheReadInputTokens = 170_000
        usage.iterations = [
            .init(type: "message", input: 1_000, output: 500, cacheRead: 50_000, cacheCreation: 0),
            .init(type: "message", input: 1_000, output: 1_500, cacheRead: 120_000, cacheCreation: 0),
        ]

        let answer = try #require(ranking([priced(usage, model: "claude-haiku-5-5")]).top.first)

        // Haiku 5.5 in dollars per million, below and above the threshold:
        // input 0.10 and 0.50, cache reads 0.01 and 0.05, output 0.50 and 2.50.
        #expect(abs(answer.costs.input - 0.0006) < 1e-12)
        #expect(abs(answer.costs.cacheRead - 0.0065) < 1e-12)
        #expect(abs(answer.costs.output - 0.004) < 1e-12)
        #expect(answer.costs.cacheWrite == 0)
        #expect(abs(answer.costs.total - answer.record.cost) < 1e-12)
        #expect(answer.surcharges == 0)
    }

    // MARK: - Texts

    @Test func `Writes amounts below a cent as less than a cent`() {
        #expect(ExpensiveAnswers.costText(1.234, locale: german) == "1,23\u{00A0}$")
        #expect(ExpensiveAnswers.costText(0.004, locale: german) == "<\u{00A0}0,01\u{00A0}$")
        #expect(ExpensiveAnswers.costText(0.0051, locale: german) == "0,01\u{00A0}$")
        #expect(ExpensiveAnswers.costText(0, locale: german) == "0,00\u{00A0}$")
        #expect(ExpensiveAnswers.costText(0.004, locale: Locale(identifier: "en_US")) == "<\u{00A0}$0.01")
    }

    @Test func `Writes the tokens of each kind with what they cost`() throws {
        let answer = try #require(ranking([priced(opusUsage)]).top.first)

        let lines: [String] = ExpensiveAnswers.details(of: answer, locale: german).split(separator: "\n").map(String.init)

        let tokens = { (value: Int) in value.formatted(.number.notation(.compactName).locale(self.german)) }
        #expect(lines == [
            "Eingabe \(tokens(1_000)) · <\u{00A0}0,01\u{00A0}$",
            "Cache lesen \(tokens(600_000)) · 0,12\u{00A0}$",
            "Cache schreiben \(tokens(30_000)) · 0,18\u{00A0}$",
            "Ausgabe \(tokens(8_000)) · 0,16\u{00A0}$",
        ])
    }

    @Test func `Writes when the answer came in the calendar's time zone`() throws {
        let answer = try #require(ranking([record(0, cost: 1)]).top.first)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt

        let berlin = ExpensiveAnswers.subtitle(of: answer, calendar: calendar, locale: german)
        let london = ExpensiveAnswers.subtitle(of: answer, calendar: utc, locale: german)

        // Whether a comma follows the weekday differs between macOS versions.
        #expect(berlin.hasPrefix("Mo"))
        #expect(berlin.contains("30. Nov."))
        #expect(berlin.contains("09:00"))
        #expect(london.contains("08:00"))
        #expect(berlin.hasSuffix(" · Opus 5.5"))
    }
}
