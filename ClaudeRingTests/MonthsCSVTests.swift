import Foundation
import Testing
@testable import ClaudeRing

/// The export of the months card: a line per month for spreadsheets.
@MainActor
struct MonthsCSVTests {
    private var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// A time in Berlin in 2026.
    private func date(_ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        berlin.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func `Writes a line per month, the oldest first, with dot decimals`() {
        // As the ledger lists them: the latest first.
        let november = CostLedger.Month(start: date(11, 1, hour: 0), cost: 1_234.5, tokens: 98_000_000, isComplete: true)
        let october = CostLedger.Month(start: date(10, 1, hour: 0), cost: 0.0004, tokens: 120, isComplete: true)
        let september = CostLedger.Month(start: date(9, 1, hour: 0), cost: 42, tokens: 4_000_000, isComplete: false)
        let months: [CostLedger.Month] = [november, october, september]

        let csv = MonthsCSV.make(months, now: date(11, 30, hour: 15), calendar: berlin)

        // Midnight of 1 November in Berlin is still October in UTC: the month
        // counts in the calendar's time zone. The running month isn't
        // complete yet, nor is a month known only in part.
        #expect(csv == """
            month,cost_usd,tokens,complete\r
            2026-09,42,4000000,false\r
            2026-10,0.0004,120,true\r
            2026-11,1234.5,98000000,false\r

            """)
    }

    @Test func `Exports the months the ledger keeps`() {
        let ledger = CostLedger(fileURL: nil)
        var records: [TokenUsageRecord] = []
        records.append(TokenUsageRecord(date: date(10, 20), model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: 10))
        records.append(TokenUsageRecord(date: date(11, 5), model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: 30))
        records.append(TokenUsageRecord(date: date(11, 20), model: "claude-opus-5-5", counts: TokenCounts(output: 2_500), cost: 12.25))
        records.append(TokenUsageRecord(date: date(12, 1), model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: 2))
        let now = date(12, 1, hour: 18)
        ledger.update(from: records, coveredSince: date(10, 18), now: now, calendar: berlin)

        let csv = MonthsCSV.make(ledger.months(now: now, calendar: berlin), now: now, calendar: berlin)

        // October is known from the 19th on; December has just begun.
        #expect(csv == """
            month,cost_usd,tokens,complete\r
            2026-10,10,1000,false\r
            2026-11,42.25,3500,true\r
            2026-12,2,1000,false\r

            """)
    }

    @Test func `Labels months by ISO where they are the Gregorian ones`() {
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        var hijri = Calendar(identifier: .islamicUmmAlQura)
        hijri.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        // The same first of November, made with the Gregorian calendar in each zone.
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = japanese.timeZone
        var bangkok = Calendar(identifier: .gregorian)
        bangkok.timeZone = buddhist.timeZone
        let novemberJapan: Date = tokyo.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let novemberThailand: Date = bangkok.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let hijriMonth: Date = hijri.date(from: DateComponents(year: 1448, month: 6, day: 1))!

        #expect(MonthsCSV.label(for: novemberJapan, calendar: japanese) == "2026-11")
        #expect(MonthsCSV.label(for: novemberThailand, calendar: buddhist) == "2026-11")
        #expect(MonthsCSV.label(for: hijriMonth, calendar: hijri) == "1448-06")
    }

    @Test func `Writes only the header without months`() {
        #expect(MonthsCSV.make([], now: date(11, 30), calendar: berlin) == "month,cost_usd,tokens,complete\r\n")
    }

    @Test func `Names the file after the day`() {
        // 00:30 in Berlin is still the 29th in UTC.
        #expect(MonthsCSV.fileName(for: date(11, 30, hour: 0, minute: 30), calendar: berlin) == "claude-code-months-2026-11-30.csv")
    }
}
