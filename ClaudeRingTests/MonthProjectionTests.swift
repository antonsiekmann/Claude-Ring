import Foundation
import Testing
@testable import ClaudeRing

/// Calendars and dates for the projection: Berlin, where clocks change on
/// the last Sundays of March and October, and New York, where winter time
/// starts on the first Sunday of November.
private enum Zones {
    static let berlin = calendar("Europe/Berlin")
    static let newYork = calendar("America/New_York")

    static func calendar(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier)!
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0, in calendar: Calendar = berlin) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

/// The calendar month's total at the pace so far: the cost up to now
/// divided by the share of the month that has passed.
struct MonthProjectionTests {
    @Test func `Divides the cost so far by the share of the month that has passed`() throws {
        // November has 30 days; at midnight of the 16th, half of it has passed.
        let half = try #require(MonthProjection.cost(soFar: 950, now: Zones.date(2026, 11, 16), calendar: Zones.berlin))
        #expect(abs(half - 1_900) < 1e-9)

        let twoThirds = try #require(MonthProjection.cost(soFar: 1_000, now: Zones.date(2026, 11, 21), calendar: Zones.berlin))
        #expect(abs(twoThirds - 1_500) < 1e-9)

        // As the month ends, the projection comes down to the cost so far.
        let lastSecond = Zones.date(2026, 12, 1).addingTimeInterval(-1)
        let end = try #require(MonthProjection.cost(soFar: 1_000, now: lastSecond, calendar: Zones.berlin))
        #expect(end >= 1_000)
        #expect(end - 1_000 < 0.001)
    }

    /// A dollar an hour comes to as many dollars as the month has hours.
    @Test(arguments: [(2026, 2, 672.0), (2028, 2, 696.0), (2026, 11, 720.0), (2026, 12, 744.0)])
    func `Counts months of 28 to 31 days with their length`(year: Int, month: Int, hours: Double) throws {
        // Noon on the 10th: 9 days and 12 hours have passed.
        let now = Zones.date(year, month, 10, hour: 12)
        let projected = try #require(MonthProjection.cost(soFar: 228, now: now, calendar: Zones.berlin))
        #expect(abs(projected - hours) < 1e-9)
    }

    @Test func `Counts the hour a clock change takes or gives`() throws {
        // March has 743 hours in Berlin. Before the clocks go forward on the
        // 29th, 228 hours have passed at noon on the 10th; at noon on the
        // 30th it is 29 days and 12 hours by the calendar, but one hour less.
        let early = try #require(MonthProjection.cost(soFar: 228, now: Zones.date(2026, 3, 10, hour: 12), calendar: Zones.berlin))
        #expect(abs(early - 743) < 1e-9)
        let late = try #require(MonthProjection.cost(soFar: 707, now: Zones.date(2026, 3, 30, hour: 12), calendar: Zones.berlin))
        #expect(abs(late - 743) < 1e-9)

        // October has 745: the clocks went back on the 25th.
        let october = try #require(MonthProjection.cost(soFar: 613, now: Zones.date(2026, 10, 26, hour: 12), calendar: Zones.berlin))
        #expect(abs(october - 745) < 1e-9)

        // In New York the hour comes back on 1 November, which has 721 hours there.
        let newYorkNoon = Zones.date(2026, 11, 10, hour: 12, in: Zones.newYork)
        let newYork = try #require(MonthProjection.cost(soFar: 229, now: newYorkNoon, calendar: Zones.newYork))
        #expect(abs(newYork - 721) < 1e-9)
    }

    @Test func `Leaves out the first two days of a month`() throws {
        #expect(MonthProjection.cost(soFar: 100, now: Zones.date(2026, 12, 1), calendar: Zones.berlin) == nil)
        #expect(MonthProjection.cost(soFar: 100, now: Zones.date(2026, 12, 1, hour: 15), calendar: Zones.berlin) == nil)
        #expect(MonthProjection.cost(soFar: 100, now: Zones.date(2026, 12, 2, hour: 23, minute: 59), calendar: Zones.berlin) == nil)

        // From the third day's midnight on: 48 of December's 744 hours.
        let third = try #require(MonthProjection.cost(soFar: 100, now: Zones.date(2026, 12, 3), calendar: Zones.berlin))
        #expect(abs(third - 1_550) < 1e-9)

        // The days count in the calendar's time zone: 3:00 on the 3rd in
        // Berlin is still the evening of the 2nd in New York.
        let berlinNight = Zones.date(2026, 12, 3, hour: 3)
        #expect(MonthProjection.cost(soFar: 100, now: berlinNight, calendar: Zones.berlin) != nil)
        #expect(MonthProjection.cost(soFar: 100, now: berlinNight, calendar: Zones.newYork) == nil)
    }

    @Test(arguments: [0.0, -5.0, Double.nan, Double.infinity])
    func `Projects nothing for a month without cost`(cost: Double) {
        #expect(MonthProjection.cost(soFar: cost, now: Zones.date(2026, 11, 16), calendar: Zones.berlin) == nil)
    }

    @Test func `Projects only the running month, when all of its days are known`() throws {
        let november = CostLedger.Month(start: Zones.date(2026, 11, 1), cost: 950, tokens: 1_000, isComplete: true)
        let projected = try #require(MonthProjection.cost(of: november, now: Zones.date(2026, 11, 16), calendar: Zones.berlin))
        #expect(abs(projected - 1_900) < 1e-9)

        // A month known only in part would come out too low.
        let partly = CostLedger.Month(start: Zones.date(2026, 11, 1), cost: 950, tokens: 1_000, isComplete: false)
        #expect(MonthProjection.cost(of: partly, now: Zones.date(2026, 11, 16), calendar: Zones.berlin) == nil)

        // A month that is over has its total already.
        let october = CostLedger.Month(start: Zones.date(2026, 10, 1), cost: 950, tokens: 1_000, isComplete: true)
        #expect(MonthProjection.cost(of: october, now: Zones.date(2026, 11, 16), calendar: Zones.berlin) == nil)

        // Nor on the running month's first two days.
        #expect(MonthProjection.cost(of: november, now: Zones.date(2026, 11, 2, hour: 12), calendar: Zones.berlin) == nil)
    }

    @Test func `Rounds the projection to two significant digits`() {
        let whole = FloatingPointFormatStyle<Double>.Currency(code: "USD").precision(.fractionLength(0))
        #expect(MonthProjection.formatted(1_873.42) == 1_900.0.formatted(whole))
        #expect(MonthProjection.formatted(187.34) == 190.0.formatted(whole))
        #expect(MonthProjection.formatted(18.73) == 19.0.formatted(whole))
        #expect(MonthProjection.formatted(2) == 2.0.formatted(whole))
        let tenths = FloatingPointFormatStyle<Double>.Currency(code: "USD").precision(.fractionLength(1))
        #expect(MonthProjection.formatted(1.87) == 1.9.formatted(tenths))
    }
}

/// The projection in the tooltip of the token card's "Monat" row, and the
/// running month of the ledger the statistics project.
@MainActor
struct MonthProjectionDisplayTests {
    private func window(_ id: TokenUsageWindow.ID, cost: Double) -> TokenUsageWindow {
        let record = TokenUsageRecord(date: Zones.date(2026, 11, 10, hour: 12), model: "claude-opus-5-5",
                                      counts: TokenCounts(output: 1_000), cost: cost)
        let records: [TokenUsageRecord] = cost > 0 ? [record] : []
        return TokenUsageWindow(id: id, totals: TokenUsageTotals(records: records))
    }

    /// The month's tooltip at midnight of 16 November in Berlin, half of the month.
    private func monthTooltip(cost: Double, monthlyPrice: Double?) -> String {
        TokenUsageCard.details(window(.month, cost: cost), monthlyPrice: monthlyPrice, now: Zones.date(2026, 11, 16),
                               calendar: Zones.berlin)
    }

    private func lastLine(_ text: String) -> String {
        text.split(separator: "\n").last.map(String.init) ?? ""
    }

    @Test func `Adds the projection to the month's tooltip, compared with the subscription`() {
        let whole = FloatingPointFormatStyle<Double>.Currency(code: "USD").precision(.fractionLength(0))

        let busy = monthTooltip(cost: 950, monthlyPrice: 100)
        #expect(lastLine(busy) == "Hochgerechnet auf den Monat: etwa \(1_900.0.formatted(whole)), das 19-Fache deines Abos")
        // The line about the month so far stays above it.
        #expect(busy.contains("-Fache deines Abos (\(100.0.formatted(whole)) im Monat)"))

        let factor = 2.5.formatted(.number.precision(.fractionLength(1)))
        #expect(lastLine(monthTooltip(cost: 125, monthlyPrice: 100))
            == "Hochgerechnet auf den Monat: etwa \(250.0.formatted(whole)), das \(factor)-Fache deines Abos")

        let percent = 0.6.formatted(.percent.precision(.fractionLength(0)))
        #expect(lastLine(monthTooltip(cost: 30, monthlyPrice: 100))
            == "Hochgerechnet auf den Monat: etwa \(60.0.formatted(whole)), \(percent) deines Abos")

        // Without a price for the plan, the amount alone.
        #expect(lastLine(monthTooltip(cost: 950, monthlyPrice: nil)) == "Hochgerechnet auf den Monat: etwa \(1_900.0.formatted(whole))")
    }

    @Test func `Leaves the projection out of other rows, the first two days and a month without cost`() {
        let midMonth = Zones.date(2026, 11, 16)
        for id in [TokenUsageWindow.ID.session, .today, .week, .sevenDays, .thirtyDays] {
            let row = TokenUsageCard.details(window(id, cost: 950), monthlyPrice: 100, now: midMonth, calendar: Zones.berlin)
            #expect(!row.contains("Hochgerechnet"), "\(id)")
        }

        let secondDay = TokenUsageCard.details(window(.month, cost: 950), monthlyPrice: 100, now: Zones.date(2026, 12, 2, hour: 23),
                                               calendar: Zones.berlin)
        #expect(!secondDay.contains("Hochgerechnet"))
        let thirdDay = TokenUsageCard.details(window(.month, cost: 950), monthlyPrice: 100, now: Zones.date(2026, 12, 3),
                                              calendar: Zones.berlin)
        #expect(thirdDay.contains("Hochgerechnet"))

        #expect(!monthTooltip(cost: 0, monthlyPrice: 100).contains("Hochgerechnet"))
    }

    @Test func `Projects the ledger's running month from its daily totals`() throws {
        var records: [TokenUsageRecord] = []
        records.append(TokenUsageRecord(date: Zones.date(2026, 10, 30, hour: 12), model: "claude-opus-5-5",
                                        counts: TokenCounts(output: 1_000), cost: 500))
        records.append(TokenUsageRecord(date: Zones.date(2026, 11, 5, hour: 12), model: "claude-opus-5-5",
                                        counts: TokenCounts(output: 1_000), cost: 300))
        records.append(TokenUsageRecord(date: Zones.date(2026, 11, 15, hour: 22), model: "claude-opus-5-5",
                                        counts: TokenCounts(output: 1_000), cost: 650))
        let now = Zones.date(2026, 11, 16)
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: Zones.date(2026, 10, 18), now: now, calendar: Zones.berlin)

        let months = ledger.months(now: now, calendar: Zones.berlin)
        let november = try #require(months.first)
        let projected = try #require(MonthProjection.cost(of: november, now: now, calendar: Zones.berlin))
        #expect(abs(projected - 1_900) < 1e-9)
        // October is over.
        #expect(months.dropFirst().allSatisfy { MonthProjection.cost(of: $0, now: now, calendar: Zones.berlin) == nil })

        // After deleting the collected data on the 10th, only the days from
        // the 11th on are known: no projection for the rest of the month.
        ledger.removeAll(now: Zones.date(2026, 11, 10, hour: 9))
        ledger.update(from: records, coveredSince: Zones.date(2026, 10, 18), now: now, calendar: Zones.berlin)
        let restarted = try #require(ledger.months(now: now, calendar: Zones.berlin).first)
        #expect(!restarted.isComplete)
        #expect(MonthProjection.cost(of: restarted, now: now, calendar: Zones.berlin) == nil)
    }
}
