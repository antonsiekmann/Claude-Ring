import Foundation
import Testing
@testable import ClaudeRing

/// The weeks card: the ledger's days summed per calendar week, and the
/// weeks' names.
@MainActor
struct WeeksTests {
    /// Berlin with weeks from Monday, numbered like ISO 8601, as in Germany.
    private var mondays: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// Berlin with weeks from Sunday, numbered as in the US.
    private var sundays: Calendar {
        var calendar = mondays
        calendar.firstWeekday = 1
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    /// A time in Berlin in 2026; 30 November is a Monday.
    private func date(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
        mondays.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func record(_ date: Date, cost: Double) -> TokenUsageRecord {
        TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: cost)
    }

    /// Known from Monday 9 November to Monday the 30th, with answers late on
    /// two Sundays and early on the Mondays after them.
    private func boundaryLedger() -> CostLedger {
        var records: [TokenUsageRecord] = []
        records.append(record(date(11, 22, hour: 23), cost: 1))
        records.append(record(date(11, 23, hour: 1), cost: 2))
        records.append(record(date(11, 29, hour: 23), cost: 4))
        records.append(record(date(11, 30, hour: 1), cost: 8))
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: date(11, 8, hour: 5), now: date(11, 30, hour: 18), calendar: mondays)
        return ledger
    }

    @Test func `Starts a week on Monday where the calendar does`() {
        let weeks = boundaryLedger().weeks(now: date(11, 30, hour: 18), calendar: mondays)

        // Sunday night still ends its week; Monday's first hour begins the next.
        let starts: [Date] = [date(11, 30, hour: 0), date(11, 23, hour: 0), date(11, 16, hour: 0), date(11, 9, hour: 0)]
        let costs: [Double] = [8, 6, 1, 0]
        let complete: [Bool] = [true, true, true, true]
        #expect(weeks.map(\.start) == starts)
        #expect(weeks.map(\.cost) == costs)
        #expect(weeks.map(\.isComplete) == complete)
    }

    @Test func `Starts a week on Sunday where the calendar does`() {
        let weeks = boundaryLedger().weeks(now: date(11, 30, hour: 18), calendar: sundays)

        // Each Sunday's answer opens a week, together with the Monday after it.
        let starts: [Date] = [date(11, 29, hour: 0), date(11, 22, hour: 0), date(11, 15, hour: 0), date(11, 8, hour: 0)]
        let costs: [Double] = [12, 3, 0, 0]
        let complete: [Bool] = [true, true, true, false]
        #expect(weeks.map(\.start) == starts)
        #expect(weeks.map(\.cost) == costs)
        // The ledger begins on Monday the 9th, a day into the week from Sunday the 8th.
        #expect(weeks.map(\.isComplete) == complete)
    }

    @Test func `Calls a week complete only when it knows every day of it`() {
        // Scans on 4 and 30 November only, reaching back to Monday 19 October
        // and to Thursday 19 November: Claude Ring didn't run in between.
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: [record(date(10, 21), cost: 5)], coveredSince: date(10, 18), now: date(11, 4), calendar: mondays)
        ledger.update(from: [record(date(11, 24), cost: 7)], coveredSince: date(11, 18), now: date(11, 30), calendar: mondays)

        let weeks = ledger.weeks(now: date(11, 30), calendar: mondays)

        // The week of 9 November was never seen and isn't there; those of the
        // 2nd and the 16th are known in part. The week of 19 October is
        // complete although its Sunday had 25 hours.
        let starts: [Date] = [
            date(11, 30, hour: 0), date(11, 23, hour: 0), date(11, 16, hour: 0), date(11, 2, hour: 0), date(10, 26, hour: 0),
            date(10, 19, hour: 0),
        ]
        let complete: [Bool] = [true, true, false, false, true, true]
        let costs: [Double] = [0, 7, 0, 0, 0, 5]
        #expect(weeks.map(\.start) == starts)
        #expect(weeks.map(\.isComplete) == complete)
        #expect(weeks.map(\.cost) == costs)
    }

    @Test func `Counts the current week up to today`() throws {
        let now = date(11, 25, hour: 15) // a Wednesday
        var records: [TokenUsageRecord] = []
        records.append(record(date(11, 22), cost: 9))
        records.append(record(date(11, 23, hour: 9), cost: 3))
        records.append(record(date(11, 25, hour: 14), cost: 5))
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: date(11, 15), now: now, calendar: mondays)

        let current = try #require(ledger.weeks(now: now, calendar: mondays).first)

        // The card calls the week that starts where the calendar's current one does "bisher".
        #expect(current.start == mondays.dateInterval(of: .weekOfYear, for: now)?.start)
        #expect(current.cost == 8)
        // Monday to today are known; the days still to come don't count against it.
        #expect(current.isComplete)

        // Known only from Tuesday on, the same week misses its Monday.
        let late = CostLedger(fileURL: nil)
        late.update(from: records, coveredSince: date(11, 23), now: now, calendar: mondays)
        #expect(late.weeks(now: now, calendar: mondays).first?.isComplete == false)
    }

    @Test func `Names a week by its number and its days`() {
        #expect(WeeksSection.name(of: date(11, 23, hour: 0), calendar: mondays) == "KW 48 · 23.–29. Nov.")

        // Across months and years both ends say theirs. (The spaces around the
        // dash differ between versions of macOS.)
        let december = WeeksSection.name(of: date(11, 30, hour: 0), calendar: mondays)
        #expect(december.hasPrefix("KW 49 · 30. Nov."))
        #expect(december.hasSuffix("6. Dez."))
        let newYear = WeeksSection.name(of: date(12, 28, hour: 0), calendar: mondays)
        #expect(newYear.hasPrefix("KW 53 · 28. Dez. 2026"))
        #expect(newYear.hasSuffix("3. Jan. 2027"))

        // Weeks from Sunday count as in the US.
        let sunday = WeeksSection.name(of: date(11, 29, hour: 0), calendar: sundays)
        #expect(sunday.hasPrefix("KW 49 · 29. Nov."))
        #expect(sunday.hasSuffix("5. Dez."))
    }
}
