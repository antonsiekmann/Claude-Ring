import Foundation
import Testing
@testable import ClaudeRing

/// What the same tokens would have cost if every answer had used one model.
struct ModelComparisonTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    private var period: Range<Date> {
        now.addingTimeInterval(-86_400)..<now.addingTimeInterval(86_400)
    }

    private func record(
        _ date: Date? = nil, model: String = "claude-opus-5-5", counts: TokenCounts, cost: Double
    ) -> TokenUsageRecord {
        TokenUsageRecord(date: date ?? now, model: model, counts: counts, cost: cost)
    }

    @Test func `Prices the same tokens at the list prices of each model`() {
        let million = 1_000_000
        let counts = TokenCounts(input: million, output: million, cacheWrite5m: million, cacheWrite1h: million, cacheRead: million)
        let comparison = ModelComparison(records: [record(counts: counts, cost: 50)], period: period)

        #expect(comparison.alternatives.map(\.id) == ModelComparison.models)
        #expect(comparison.alternatives.map(\.name) == ["Fable 5.2", "Opus 5.5", "Sonnet 5.5", "Haiku 5.5"])
        // Dollars per million for input, output, 5-minute and 1-hour cache writes and cache reads:
        // Fable 5.2 8 + 40 + 10 + 16 + 0.20, Opus 5.5 4 + 20 + 5 + 8 + 0.20, Sonnet 5.5 2 + 10 + 2.50 + 4 + 0.10,
        // and Haiku 5.5 at its long-prompt rates, as the prompt has 4 million tokens: 0.50 + 2.50 + 0.625 + 1 + 0.05.
        let expected: [Double] = [74.2, 37.2, 18.6, 4.675]
        let costs: [Double] = comparison.alternatives.map(\.cost)
        #expect(zip(costs, expected).allSatisfy { abs($0 - $1) < 1e-9 }, "\(costs)")
    }

    @Test func `Prices long prompts at the higher rates of Haiku`() throws {
        // 100,000 prompt tokens still cost the normal rates, one more the higher ones.
        let atThreshold = record(counts: TokenCounts(input: 1_000, output: 2_000, cacheRead: 99_000), cost: 1)
        let above = record(counts: TokenCounts(input: 1_000, output: 2_000, cacheRead: 99_001), cost: 1)
        let models = ["claude-haiku-5-5", "claude-sonnet-5-5"]
        let comparison = ModelComparison(records: [atThreshold, above], period: period, models: models)

        let haiku = try #require(comparison.alternatives.first)
        let sonnet = try #require(comparison.alternatives.last)
        // Haiku 5.5: (1,000 × 0.10 + 2,000 × 0.50 + 99,000 × 0.01) + (1,000 × 0.50 + 2,000 × 2.50 + 99,001 × 0.05)
        // dollars per million.
        #expect(abs(haiku.cost - 0.01254005) < 1e-12)
        // Sonnet 5.5 has one price for every length: 2,000 × 2 + 4,000 × 10 + 198,001 × 0.10.
        #expect(abs(sonnet.cost - 0.0638001) < 1e-12)
    }

    @Test func `Prices an answer of several rounds by each round's prompt`() throws {
        // Two sampling rounds of 60,000 prompt tokens each: the summed 120,000
        // must not count as a long prompt. Priced like the actual Haiku answer.
        var answer = record(model: "claude-haiku-5-5", counts: TokenCounts(input: 2_000, output: 2_000, cacheRead: 118_000),
                            cost: 0.00238)
        answer.longRoundCounts = TokenCounts()
        let comparison = ModelComparison(records: [answer], period: period, models: ["claude-haiku-5-5"])

        let haiku = try #require(comparison.alternatives.first)
        // 2,000 × 0.10 + 2,000 × 0.50 + 118,000 × 0.01 dollars per million.
        #expect(abs(haiku.cost - 0.00238) < 1e-12)
        #expect(abs(haiku.difference) < 1e-12)
    }

    @Test func `Compares every model with the actual cost`() {
        // A million output tokens in short prompts, for which the models used charged 42.50 dollars.
        let records: [TokenUsageRecord] = [
            record(counts: TokenCounts(output: 600_000), cost: 30),
            record(model: "claude-sonnet-5-5", counts: TokenCounts(output: 400_000), cost: 12.5),
        ]
        let comparison = ModelComparison(records: records, period: period)

        // Output costs 40, 20, 10 and 0.50 dollars per million with Fable, Opus, Sonnet and Haiku.
        #expect(comparison.actualCost == 42.5)
        #expect(comparison.alternatives.map(\.cost) == [40, 20, 10, 0.5])
        #expect(comparison.alternatives.map(\.difference) == [-2.5, -22.5, -32.5, -42])
        #expect(comparison.highestCost == 42.5)

        let cheaper = ModelComparison(records: [record(counts: TokenCounts(output: 1_000_000), cost: 25)], period: period)
        #expect(cheaper.alternatives.map(\.difference) == [15, -5, -15, -24.5])
        #expect(cheaper.highestCost == 40)
    }

    @Test func `Covers the same answers as the statistics`() throws {
        let start: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let end: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let output = TokenCounts(output: 1_000_000)
        let records: [TokenUsageRecord] = [
            record(start.addingTimeInterval(-1), counts: output, cost: 100),
            record(start, counts: output, cost: 20),
            record(end.addingTimeInterval(-1), counts: output, cost: 5),
            record(end, counts: output, cost: 100),
        ]
        let statistics = TokenStatistics(records: records, now: now, calendar: calendar)

        let comparison = ModelComparison(records: records, statistics: statistics)

        #expect(comparison.actualCost == statistics.cost)
        #expect(comparison.actualCost == 25)
        // Two million output tokens at Opus 5.5's 20 dollars per million.
        #expect(comparison.alternatives.map(\.cost)[1] == 40)
    }

    @Test func `Matches the actual cost of a model at standard speed and leaves fast mode out`() throws {
        let opus = APIPricing.pricing(for: "claude-opus-5-5").pricing
        var usage = APIUsage()
        usage.inputTokens = 1_234
        usage.outputTokens = 5_678
        usage.cacheCreationInputTokens = 9_000
        usage.ephemeral1hInputTokens = 3_000
        usage.cacheReadInputTokens = 120_000
        var fastUsage = usage
        fastUsage.speed = "fast"
        let standard = record(counts: usage.counts, cost: usage.cost(with: opus))
        let fast = record(counts: fastUsage.counts, cost: fastUsage.cost(with: opus))

        let same = ModelComparison(records: [standard], period: period, models: ["claude-opus-5-5"])
        let sameOpus = try #require(same.alternatives.first)
        #expect(abs(sameOpus.difference) < 1e-12)

        // Fast mode costs Opus 5.5 twice its normal rates, which the comparison leaves out.
        let withFast = ModelComparison(records: [standard, fast], period: period, models: ["claude-opus-5-5"])
        let fastOpus = try #require(withFast.alternatives.first)
        #expect(abs(fastOpus.difference + standard.cost) < 1e-12)
    }

    @Test func `Shows nothing but zero without answers`() {
        let comparison = ModelComparison(records: [], period: period)

        #expect(comparison.actualCost == 0)
        #expect(comparison.alternatives.map(\.cost) == [0, 0, 0, 0])
        #expect(comparison.highestCost == 0)
    }

    @Test(arguments: [
        (3.0, "97\u{A0}% weniger als tatsächlich"),
        (194.0, "94\u{A0}% mehr als tatsächlich"),
        (250.0, "2,5-mal so viel wie tatsächlich"),
        (296.0, "3-mal so viel wie tatsächlich"),
        (1_900.0, "19-mal so viel wie tatsächlich"),
        (100.4, "Genauso viel wie tatsächlich"),
    ])
    func `Says how an amount compares with the actual cost`(cost: Double, text: String) {
        #expect(ModelComparison.relation(of: cost, toActual: 100, locale: Locale(identifier: "de_DE")) == text)
    }

    @Test func `Compares nothing without an actual cost`() {
        #expect(ModelComparison.relation(of: 5, toActual: 0) == nil)
    }

    @Test func `Writes a difference with its sign and a minus as wide as the plus`() {
        let german = Locale(identifier: "de_DE")
        let american = Locale(identifier: "en_US")

        #expect(ModelComparison.signedCost(240, locale: german) == "+240,00\u{A0}$")
        #expect(ModelComparison.signedCost(-812.5, locale: german) == "\u{2212}812,50\u{A0}$")
        #expect(ModelComparison.signedCost(-1_402.42, locale: american) == "\u{2212}$1,402.42")
        // A tiny remainder of rounding has no sign.
        #expect(ModelComparison.signedCost(-0.001, locale: german) == "0,00\u{A0}$")
    }
}
