import Foundation
import Testing
@testable import ClaudeRing

/// Dates in Berlin, where the days of the statistics start at local midnight.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(month: Int = 11, day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    /// 30 November 2026, 15:00.
    static let now = date(day: 30, hour: 15)
}

private func record(
    _ date: Date, _ model: String = "claude-opus-5-5", cost: Double = 1, counts: TokenCounts = TokenCounts(input: 100, output: 10),
    project: String? = "-Users-me-shop", cwd: String? = "/Users/me/shop", isEstimate: Bool = false
) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: model, counts: counts, cost: cost, isEstimate: isEstimate, projectKey: project, cwd: cwd)
}

private func statistics(_ records: [TokenUsageRecord]) -> TokenStatistics {
    TokenStatistics(records: records, now: Berlin.now, calendar: Berlin.calendar)
}

// MARK: - Days, projects and models

struct TokenStatisticsTests {
    @Test func `Covers today and the 29 days before, each from local midnight`() {
        let stats = statistics([])

        #expect(stats.days.count == 30)
        #expect(stats.days.first == Berlin.date(month: 11, day: 1, hour: 0))
        #expect(stats.days.last == Berlin.date(day: 30, hour: 0))
        #expect(stats.end == Berlin.date(month: 12, day: 1, hour: 0))
        #expect(stats.isEmpty)
        #expect(stats.cost == 0)
        #expect(stats.cache.readShare == nil)

        // Summer time ended on 25 October, a day of 25 hours.
        let acrossClockChange = TokenStatistics(records: [], now: Berlin.date(day: 10), calendar: Berlin.calendar)
        #expect(acrossClockChange.days.count == 30)
        #expect(acrossClockChange.days.first == Berlin.date(month: 10, day: 12, hour: 0))
        #expect(acrossClockChange.days.allSatisfy { Berlin.calendar.dateComponents([.hour, .minute], from: $0) == DateComponents(hour: 0, minute: 0) })
    }

    @Test func `Sums the cost per day and model, the most expensive model first`() {
        let stats = statistics([
            record(Berlin.date(day: 29, hour: 9), "claude-opus-5-5", cost: 2),
            record(Berlin.date(day: 29, hour: 23, minute: 59), "claude-opus-5-5", cost: 3),
            record(Berlin.date(day: 29, hour: 10), "claude-fable-5-2", cost: 7),
            record(Berlin.date(day: 30, hour: 0), "claude-opus-5-5", cost: 1.5),
            record(Berlin.date(day: 30, hour: 14), "claude-haiku-5-5", cost: 0.25),
        ])

        #expect(stats.daily.map(\.model) == ["claude-fable-5-2", "claude-opus-5-5", "claude-opus-5-5", "claude-haiku-5-5"])
        #expect(stats.daily.map(\.cost) == [7, 5, 1.5, 0.25])
        #expect(stats.daily.map(\.day) == [Berlin.date(day: 29, hour: 0), Berlin.date(day: 29, hour: 0),
                                           Berlin.date(day: 30, hour: 0), Berlin.date(day: 30, hour: 0)])
        #expect(stats.daily[1].counts == TokenCounts(input: 200, output: 20))
        #expect(stats.todayCost == 1.75)
        #expect(stats.cost == 13.75)
        #expect(stats.counts.input == 500)
    }

    @Test func `Leaves out answers before the first day and after today`() {
        let stats = statistics([
            record(Berlin.date(month: 10, day: 31, hour: 23, minute: 59), cost: 100),
            record(Berlin.date(month: 11, day: 1, hour: 0), cost: 1),
            record(Berlin.date(month: 12, day: 1, hour: 0), cost: 100),
        ])

        #expect(stats.cost == 1)
        #expect(stats.daily.count == 1)
        #expect(stats.models.map(\.cost) == [1])
    }

    @Test func `Names a project after the shortest working folder seen`() {
        let stats = statistics([
            record(Berlin.date(day: 28), cost: 1, project: "-Users-me-shop", cwd: "/Users/me/shop/.worktrees/fix-login"),
            record(Berlin.date(day: 28), cost: 1, project: "-Users-me-shop", cwd: "/Users/me/shop"),
            record(Berlin.date(day: 28), cost: 1, project: "-Users-me-shop", cwd: "/Users/me/shop/ios"),
            record(Berlin.date(day: 28), cost: 4, project: "-Users-me-ring", cwd: nil),
            record(Berlin.date(day: 28), cost: 0.5, project: nil, cwd: nil),
        ])

        #expect(stats.projects.map(\.name) == ["-Users-me-ring", "shop", "Unbekannter Ordner"])
        #expect(stats.projects[1].path == "/Users/me/shop")
        #expect(stats.projects[1].counts.input == 300)
        #expect(TokenStatistics.projectName(key: "k", folder: "/Users/me/app/") == "app")
    }

    @Test func `Gives every project and model its share of the cost`() {
        let stats = statistics([
            record(Berlin.date(day: 20), "claude-opus-5-5", cost: 6, project: "a", cwd: "/a"),
            record(Berlin.date(day: 21), "claude-sonnet-5-5", cost: 3, project: "b", cwd: "/b"),
            record(Berlin.date(day: 22), "claude-future-1", cost: 1, project: "a", cwd: "/a", isEstimate: true),
        ])

        #expect(stats.models.map(\.name) == ["Opus 5.5", "Sonnet 5.5", "Future 1"])
        #expect(stats.models.map(\.share) == [0.6, 0.3, 0.1])
        #expect(stats.models.map(\.includesEstimates) == [false, false, true])
        #expect(stats.projects.map(\.name) == ["a", "b"])
        #expect(stats.projects.map(\.share) == [0.7, 0.3])
        #expect(stats.projects[0].includesEstimates)
    }

    @Test func `Sums up the entries after the top ones in one row`() throws {
        let entries = (1...8).map { index in
            UsageShare(id: "p\(index)", name: "P\(index)", counts: TokenCounts(input: index), cost: Double(10 - index), share: 0.1)
        }

        let folded = UsageShare.top(entries, limit: 5) { "\($0) weitere" }
        #expect(folded.map(\.name) == ["P1", "P2", "P3", "P4", "P5", "3 weitere"])
        let remainder = try #require(folded.last)
        #expect(remainder.isRemainder)
        #expect(remainder.cost == 9.0) // P6 to P8: 4, 3 and 2 dollars
        #expect(remainder.counts.input == 6 + 7 + 8)
        #expect(abs(remainder.share - 0.3) < 1e-12)

        // One entry more than the limit shows in full rather than as "1 more".
        #expect(UsageShare.top(Array(entries.prefix(6)), limit: 5) { "\($0) weitere" }.map(\.name) == ["P1", "P2", "P3", "P4", "P5", "P6"])
    }
}

// MARK: - Cache

struct CacheSavingsTests {
    @Test func `Values cache reads at the normal input rate and cache writes at their surcharge`() {
        // Opus 5.5: input 4, cache read 0.20, 5-minute write 5, 1-hour write 8 dollars per million.
        let stats = statistics([
            record(Berlin.date(day: 30, hour: 9), counts: TokenCounts(
                input: 1_000_000, output: 500_000, cacheWrite5m: 1_000_000, cacheWrite1h: 1_000_000, cacheRead: 7_000_000
            )),
        ])

        let cache = stats.cache
        #expect(cache.promptTokens == 10_000_000)
        #expect(cache.readShare == 0.7)
        #expect(abs(cache.savedByReads - 7 * 3.8) < 1e-9)
        #expect(abs(cache.writeSurcharge - (1 + 4)) < 1e-9)
        #expect(abs(cache.netSavings - (26.6 - 5)) < 1e-9)
    }

    @Test func `Uses the long-prompt rates for long Haiku prompts`() {
        let haiku = APIPricing.pricing(for: "claude-haiku-5-5").pricing
        var short = CacheSavings()
        short.add(record(Berlin.date(day: 30), "claude-haiku-5-5", counts: TokenCounts(input: 1_000, cacheRead: 99_000)), pricing: haiku)
        var long = CacheSavings()
        long.add(record(Berlin.date(day: 30), "claude-haiku-5-5", counts: TokenCounts(input: 1_000, cacheRead: 100_000)), pricing: haiku)

        // 0.10 - 0.01 dollars per million below 100,000 prompt tokens, 0.50 - 0.05 above.
        #expect(abs(short.savedByReads - 0.099 * 0.09) < 1e-12)
        #expect(abs(long.savedByReads - 0.1 * 0.45) < 1e-12)
    }

    @Test func `Prices models of an unknown version like their family`() {
        let stats = statistics([record(Berlin.date(day: 30), "claude-sonnet-9", counts: TokenCounts(cacheRead: 1_000_000))])

        // Sonnet 5.5: input 2, cache read 0.10.
        #expect(abs(stats.cache.savedByReads - 1.9) < 1e-9)
    }
}

// MARK: - Chart

struct DailyCostChartTests {
    private let models = ["claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-5", "claude-sonnet-5"]

    @Test func `Names the four most expensive models and puts the others together`() {
        var records: [TokenUsageRecord] = []
        for (index, model) in models.enumerated() {
            // Fable costs most, Sonnet 5 least.
            records.append(record(Berlin.date(day: 29), model, cost: Double(60 - index * 10)))
            records.append(record(Berlin.date(day: 30), model, cost: 1))
        }
        let chart = DailyCostChart(statistics: statistics(records), remainderName: "Andere")

        #expect(chart.series.map(\.name) == ["Fable 5.2", "Opus 5.5", "Sonnet 5.5", "Haiku 5.5", "Andere"])
        #expect(chart.series.map(\.isRemainder) == [false, false, false, false, true])
        #expect(chart.seriesIndex(of: "claude-opus-5") == 4)
        #expect(chart.seriesIndex(of: "claude-sonnet-5") == 4)
        #expect(chart.seriesIndex(of: "claude-opus-5-5") == 1)
        #expect(chart.bars.count == 10)
        #expect(chart.bars.filter { $0.day == Berlin.date(day: 29, hour: 0) }.map(\.cost) == [60, 50, 40, 30, 20 + 10])
        #expect(chart.bars.filter { $0.day == Berlin.date(day: 30, hour: 0) }.map(\.series) == [0, 1, 2, 3, 4])
    }

    @Test func `Keeps a model in its series on days it costs less than others`() {
        let chart = DailyCostChart(statistics: statistics([
            record(Berlin.date(day: 28), "claude-opus-5-5", cost: 50),
            record(Berlin.date(day: 30), "claude-opus-5-5", cost: 1),
            record(Berlin.date(day: 30), "claude-haiku-5-5", cost: 5),
        ]))

        #expect(chart.series.map(\.name) == ["Opus 5.5", "Haiku 5.5"])
        #expect(chart.bars.map(\.series) == [0, 0, 1])
        #expect(chart.series.map(\.isRemainder) == [false, false])
    }
}

// MARK: - Subscription

struct SubscriptionValueTests {
    @Test(arguments: [
        ("Pro", 20.0), ("Max 5x", 100.0), ("Max 20x", 200.0), ("max 20×", 200.0), ("Claude Max 5x", 100.0),
    ])
    func `Suggests the list price of the plans whose price is known`(plan: String, price: Double) {
        #expect(SubscriptionValue.suggestedMonthlyPrice(forPlan: plan) == price)
    }

    @Test(arguments: ["Ultra", "Team", "Max", "Enterprise", "Pro 5x", ""])
    func `Suggests nothing for other plans`(plan: String) {
        #expect(SubscriptionValue.suggestedMonthlyPrice(forPlan: plan) == nil)
        #expect(SubscriptionValue.suggestedMonthlyPrice(forPlan: nil) == nil)
    }

    @Test func `Compares the API value with the monthly price`() {
        #expect(SubscriptionValue.multiple(of: 1_840, monthlyPrice: 200) == 9.2)
        #expect(SubscriptionValue.multiple(of: 12, monthlyPrice: 20) == 0.6)
        #expect(SubscriptionValue.multiple(of: 1_840, monthlyPrice: nil) == nil)
        #expect(SubscriptionValue.multiple(of: 1_840, monthlyPrice: 0) == nil)
        #expect(SubscriptionValue.multiple(of: 1_840, monthlyPrice: -20) == nil)
    }

    @MainActor
    @Test func `Remembers the monthly price, and nothing until one is entered`() {
        let store = TestDefaults()
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.monthlyPlanPrice == nil)

        settings.monthlyPlanPrice = 89.5
        #expect(AppSettings(defaults: store.defaults).monthlyPlanPrice == 89.5)

        settings.monthlyPlanPrice = nil
        #expect(AppSettings(defaults: store.defaults).monthlyPlanPrice == nil)
        #expect(store.defaults.object(forKey: "monthlyPlanPrice") == nil)
    }
}

// MARK: - CSV

struct TokenUsageCSVTests {
    @Test func `Writes a line per day and model with ISO dates and dot decimals`() {
        let stats = statistics([
            record(Berlin.date(day: 29, hour: 0, minute: 30), "claude-opus-5-5", cost: 1_234.5, counts: TokenCounts(
                input: 1_200, output: 3_400, cacheWrite5m: 500, cacheWrite1h: 250, cacheRead: 98_000
            )),
            record(Berlin.date(day: 30, hour: 8), "claude-haiku-5-5", cost: 0.0004, counts: TokenCounts(input: 10, output: 2)),
        ])

        let csv = TokenUsageCSV.make(stats.daily, calendar: Berlin.calendar)

        // 29 November 00:30 in Berlin is still the 28th in UTC: the local day counts.
        #expect(csv == """
        date,model,input_tokens,output_tokens,cache_write_tokens,cache_read_tokens,cost_usd\r
        2026-11-29,claude-opus-5-5,1200,3400,750,98000,1234.5\r
        2026-11-30,claude-haiku-5-5,10,2,0,0,0.0004\r

        """)
    }

    @Test func `Quotes fields with commas, quotes or line breaks`() {
        #expect(TokenUsageCSV.escape("claude-opus-5-5") == "claude-opus-5-5")
        #expect(TokenUsageCSV.escape("gateway,model") == "\"gateway,model\"")
        #expect(TokenUsageCSV.escape("the \"best\" model") == "\"the \"\"best\"\" model\"")
        #expect(TokenUsageCSV.escape("two\r\nlines") == "\"two\r\nlines\"")
        #expect(TokenUsageCSV.escape("two\nlines") == "\"two\nlines\"")

        let rows = [DailyModelUsage(day: Berlin.date(day: 30, hour: 0), model: "a,\"b\"", counts: TokenCounts(), cost: 0)]
        #expect(TokenUsageCSV.make(rows, calendar: Berlin.calendar).hasSuffix("2026-11-30,\"a,\"\"b\"\"\",0,0,0,0,0\r\n"))
    }

    @Test(arguments: [(168.52, "168.52"), (1_234_567.25, "1234567.25"), (0.0004, "0.0004"), (0, "0"), (2.0000004, "2")])
    func `Writes decimals with a dot and without grouping in every language`(value: Double, text: String) {
        #expect(TokenUsageCSV.decimal(value) == text)
    }

    @Test func `Names the file after the day`() {
        #expect(TokenUsageCSV.fileName(for: Berlin.date(day: 30, hour: 0, minute: 30), calendar: Berlin.calendar)
            == "claude-code-tokens-2026-11-30.csv")
    }
}
