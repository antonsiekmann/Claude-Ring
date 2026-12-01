import Foundation
import Testing
@testable import ClaudeRing

/// Berlin, whose clocks go forward on Sunday 29 March 2026 and back on
/// Sunday 25 October 2026.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

private func answer(_ date: Date, cost: Double) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: cost)
}

private func dollars(_ value: Double) -> String {
    value.formatted(.currency(code: "USD"))
}

/// A change against the month before and how its tooltip reads.
struct MonthComparisonTests {
    @Test func `Names the month before in the help`() throws {
        let whole = try #require(WeekComparison(cost: 125, previousCost: 100, period: .month))
        #expect(whole.change == 0.25)
        #expect(whole.help == "Vormonat: \(dollars(100))")

        let running = try #require(WeekComparison(cost: 30, previousCost: 24, until: Berlin.date(2026, 10, 20, hour: 15),
                                                  period: .month))
        #expect(running.help == "Vormonat bis zu diesem Zeitpunkt: \(dollars(24))")

        // A comparison is with the week before unless it says otherwise.
        #expect(WeekComparison(cost: 125, previousCost: 100)?.help == "Vorwoche: \(dollars(100))")
        #expect(WeekComparison(cost: 100, previousCost: 0.009, period: .month) == nil)
    }
}

/// The months card: each month the ledger knows against the month before.
@MainActor
struct MonthComparisonLedgerTests {
    private func makeLedger(_ records: [TokenUsageRecord], coveredSince: Date, now: Date) -> CostLedger {
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records.sorted { $0.date < $1.date }, coveredSince: coveredSince, now: now, calendar: Berlin.calendar)
        return ledger
    }

    /// What the answers in a span cost, as the token store tells the months card.
    private func costBetween(_ records: [TokenUsageRecord]) -> (Range<Date>) -> Double {
        { span in records.filter { span.contains($0.date) }.reduce(0) { $0 + $1.cost } }
    }

    private func comparisons(_ records: [TokenUsageRecord], coveredSince: Date, now: Date) -> [Date: WeekComparison] {
        makeLedger(records, coveredSince: coveredSince, now: now)
            .monthComparisons(now: now, calendar: Berlin.calendar, costBetween: costBetween(records))
    }

    /// Known from Thursday 1 October on, with answers on the first, the third
    /// and the 20th of October and three in November up to the 20th.
    private func autumnRecords() -> [TokenUsageRecord] {
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(2026, 10, 1, hour: 10), cost: 16))
        records.append(answer(Berlin.date(2026, 10, 1, hour: 20), cost: 4))
        records.append(answer(Berlin.date(2026, 10, 3), cost: 40))
        records.append(answer(Berlin.date(2026, 10, 20, hour: 14), cost: 8))
        records.append(answer(Berlin.date(2026, 10, 20, hour: 16), cost: 25))
        records.append(answer(Berlin.date(2026, 10, 25), cost: 100))
        records.append(answer(Berlin.date(2026, 11, 1, hour: 9), cost: 20))
        records.append(answer(Berlin.date(2026, 11, 2), cost: 50))
        records.append(answer(Berlin.date(2026, 11, 20, hour: 9), cost: 15))
        return records
    }

    private func autumn(now: Date) -> CostLedger {
        makeLedger(autumnRecords(), coveredSince: Berlin.date(2026, 9, 30), now: now)
    }

    @Test func `Compares each month that is over with all of the month before`() throws {
        // Known from 31 December 2025 on. Answers just before and after
        // midnight count for their own months.
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(2025, 12, 31), cost: 1_000))
        records.append(answer(Berlin.date(2026, 1, 10), cost: 120))
        records.append(answer(Berlin.date(2026, 1, 31, hour: 23, minute: 30), cost: 80))
        records.append(answer(Berlin.date(2026, 2, 1, hour: 0, minute: 30), cost: 50))
        records.append(answer(Berlin.date(2026, 2, 28, hour: 22), cost: 100))
        records.append(answer(Berlin.date(2026, 3, 1), cost: 100))
        records.append(answer(Berlin.date(2026, 3, 31, hour: 23, minute: 30), cost: 200))
        let now = Berlin.date(2026, 4, 10, hour: 15)

        let all = comparisons(records, coveredSince: Berlin.date(2025, 12, 30), now: now)

        // January follows a December known from its last day only.
        let compared: [Date] = [Berlin.date(2026, 4, 1, hour: 0), Berlin.date(2026, 3, 1, hour: 0), Berlin.date(2026, 2, 1, hour: 0)]
        #expect(all.keys.sorted(by: >) == compared)
        // February's 28 days against January's 31, and March's 31 against February's 28.
        let february = try #require(all[Berlin.date(2026, 2, 1, hour: 0)])
        #expect(february.previousCost == 200)
        #expect(february.change == -0.25)
        #expect(february.until == nil)
        #expect(february.period == .month)
        #expect(february.help == "Vormonat: \(dollars(200))")
        let march = try #require(all[Berlin.date(2026, 3, 1, hour: 0)])
        #expect(march.previousCost == 150)
        #expect(march.change == 1)
    }

    @Test func `Leaves out the first month known and the month after one known in part`() {
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(2026, 9, 5), cost: 40))
        records.append(answer(Berlin.date(2026, 10, 7), cost: 50))
        records.append(answer(Berlin.date(2026, 11, 3), cost: 20))
        let now = Berlin.date(2026, 11, 20, hour: 15)

        // Known from 1 September on: there is nothing to compare September with.
        let fromFirst = comparisons(records, coveredSince: Berlin.date(2026, 8, 31), now: now)
        let compared: [Date] = [Berlin.date(2026, 11, 1, hour: 0), Berlin.date(2026, 10, 1, hour: 0)]
        #expect(fromFirst.keys.sorted(by: >) == compared)
        #expect(fromFirst[Berlin.date(2026, 10, 1, hour: 0)]?.change == 0.25)

        // Known from 2 September on: October has no whole September either.
        let fromSecond = comparisons(records, coveredSince: Berlin.date(2026, 9, 1), now: now)
        let running: [Date] = [Berlin.date(2026, 11, 1, hour: 0)]
        #expect(fromSecond.keys.sorted(by: >) == running)
    }

    /// The month so far against all of the month before would read as a
    /// steep drop for most of the month.
    @Test func `Compares the running month with the month before up to the same day and time`() throws {
        let november: Date = Berlin.date(2026, 11, 1, hour: 0)
        let costs: (Range<Date>) -> Double = costBetween(autumnRecords())

        // The 1st to the 19th of October, and the 20th up to 15:00: its 25 $
        // came in the late afternoon.
        let twentieth = Berlin.date(2026, 11, 20, hour: 15)
        let midMonthAll: [Date: WeekComparison] = autumn(now: twentieth).monthComparisons(now: twentieth, calendar: Berlin.calendar,
                                                                                          costBetween: costs)
        let midMonth = try #require(midMonthAll[november])
        #expect(midMonth.previousCost == 68)
        #expect(midMonth.change == 0.25)
        #expect(midMonth.until == Berlin.date(2026, 10, 20, hour: 15))
        #expect(midMonth.help == "Vormonat bis zu diesem Zeitpunkt: \(dollars(68))")
        // October has no September to compare with.
        #expect(Array(midMonthAll.keys) == [november])

        // On the first afternoon, the first of October until then.
        let first = Berlin.date(2026, 11, 1, hour: 15)
        let firstAll: [Date: WeekComparison] = autumn(now: first).monthComparisons(now: first, calendar: Berlin.calendar, costBetween: costs)
        let firstDay = try #require(firstAll[november])
        #expect(firstDay.previousCost == 16)
        #expect(firstDay.change == 0.25)
        #expect(firstDay.until == Berlin.date(2026, 10, 1, hour: 15))

        // Without the answers, the running month has no comparison.
        #expect(autumn(now: twentieth).monthComparisons(now: twentieth, calendar: Berlin.calendar)[november] == nil)
    }

    /// Claude Code deleted the transcripts from before the 20th of October:
    /// the ledger still has those days, as in October's own row.
    @Test func `Takes the whole days a month earlier from the ledger`() throws {
        let twentieth = Berlin.date(2026, 11, 20, hour: 15)
        let left: [TokenUsageRecord] = autumnRecords().filter { $0.date >= Berlin.date(2026, 10, 20, hour: 0) }

        let all = autumn(now: twentieth).monthComparisons(now: twentieth, calendar: Berlin.calendar, costBetween: costBetween(left))

        let running = try #require(all[Berlin.date(2026, 11, 1, hour: 0)])
        #expect(running.previousCost == 68)
        #expect(running.help == "Vormonat bis zu diesem Zeitpunkt: \(dollars(68))")
    }

    /// A month back is about where Claude Code deletes its transcripts: after
    /// Claude Ring started again, the answers may miss part of that day, and
    /// what it cost up to the same time can't be told.
    @Test func `Leaves out the running month while the answers miss part of the day a month earlier`() throws {
        let november: Date = Berlin.date(2026, 11, 1, hour: 0)
        let twentieth = Berlin.date(2026, 11, 20, hour: 15)
        let deleted: Date = Berlin.date(2026, 10, 20, hour: 14)
        let left: [TokenUsageRecord] = autumnRecords().filter { $0.date != deleted }

        #expect(autumn(now: twentieth).monthComparisons(now: twentieth, calendar: Berlin.calendar, costBetween: costBetween(left))[november] == nil)

        // Once November is over, it compares with all of October from the ledger.
        let december = Berlin.date(2026, 12, 1, hour: 10)
        let over = try #require(autumn(now: december).monthComparisons(now: december, calendar: Berlin.calendar,
                                                                       costBetween: costBetween(left))[november])
        #expect(over.previousCost == 193)
        #expect(over.until == nil)

        // Less than a cent missing is no gap.
        var records: [TokenUsageRecord] = autumnRecords()
        records.append(answer(Berlin.date(2026, 10, 20, hour: 13), cost: 0.004))
        let ledger = makeLedger(records, coveredSince: Berlin.date(2026, 9, 30), now: twentieth)
        let almost = ledger.monthComparisons(now: twentieth, calendar: Berlin.calendar, costBetween: costBetween(autumnRecords()))
        #expect(almost[november]?.previousCost == 68)
    }

    /// February has no 29th to 31st, November no 31st: those days compare
    /// with all of the month before; the day before them up to the same time.
    @Test(arguments: [(2026, 3, 28), (2028, 3, 29), (2026, 12, 30)])
    func `Compares a day the month before doesn't have with all of it`(year: Int, month: Int, previousLength: Int) throws {
        let start: Date = Berlin.date(year, month, 1, hour: 0)
        let previousStart: Date = try #require(Berlin.calendar.date(byAdding: .month, value: -1, to: start))
        let previousYear: Int = Berlin.calendar.component(.year, from: previousStart)
        let previousMonth: Int = Berlin.calendar.component(.month, from: previousStart)
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(previousYear, previousMonth, 1), cost: 64))
        records.append(answer(Berlin.date(previousYear, previousMonth, previousLength, hour: 10), cost: 32))
        records.append(answer(Berlin.date(previousYear, previousMonth, previousLength, hour: 20), cost: 4))
        records.append(answer(Berlin.date(year, month, 1), cost: 120))
        let coveredSince: Date = previousStart.addingTimeInterval(-12 * 3_600)

        // The last day both months have: up to the same time.
        let sameDay = Berlin.date(year, month, previousLength, hour: 15)
        let last = try #require(comparisons(records, coveredSince: coveredSince, now: sameDay)[start])
        #expect(last.previousCost == 96)
        #expect(last.change == 0.25)
        #expect(last.until == Berlin.date(previousYear, previousMonth, previousLength, hour: 15))

        // Every day after it: all of the month before, from the ledger alone.
        for day in (previousLength + 1)...31 {
            let now = Berlin.date(year, month, day, hour: 15)
            let ledger = makeLedger(records, coveredSince: coveredSince, now: now)
            let whole = try #require(ledger.monthComparisons(now: now, calendar: Berlin.calendar, costBetween: costBetween(records))[start])
            #expect(whole.previousCost == 100)
            #expect(whole.change == 0.2)
            #expect(whole.until == nil)
            #expect(whole.help == "Vormonat: \(dollars(100))")
            #expect(ledger.monthComparisons(now: now, calendar: Berlin.calendar)[start]?.previousCost == 100)
        }
    }

    @Test func `Steps back a month across the clock change in spring`() throws {
        // The clocks went forward on Sunday 29 March: a month before 15:00 on
        // 29 April is 15:00 on the clock that Sunday, 14 hours after its midnight.
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(2026, 3, 10), cost: 40))
        records.append(answer(Berlin.date(2026, 3, 29, hour: 1, minute: 30), cost: 8))
        records.append(answer(Berlin.date(2026, 3, 29, hour: 14, minute: 30), cost: 16))
        records.append(answer(Berlin.date(2026, 3, 29, hour: 15, minute: 30), cost: 50))
        records.append(answer(Berlin.date(2026, 3, 30), cost: 100))
        records.append(answer(Berlin.date(2026, 4, 5), cost: 60))
        records.append(answer(Berlin.date(2026, 4, 29, hour: 10), cost: 20))
        let coveredSince = Berlin.date(2026, 2, 28)
        let april: Date = Berlin.date(2026, 4, 1, hour: 0)

        let now = Berlin.date(2026, 4, 29, hour: 15)
        let running = try #require(comparisons(records, coveredSince: coveredSince, now: now)[april])
        #expect(running.previousCost == 64)
        #expect(running.change == 0.25)
        let until: Date = try #require(running.until)
        #expect(until == Berlin.date(2026, 3, 29, hour: 15))
        #expect(until.timeIntervalSince(Berlin.date(2026, 3, 29, hour: 0)) == 14 * 3_600)

        // Once April is over, all of March, its short Sunday included.
        let may = Berlin.date(2026, 5, 3)
        let whole = try #require(comparisons(records, coveredSince: coveredSince, now: may)[april])
        #expect(whole.previousCost == 214)
        #expect(whole.until == nil)
    }

    @Test func `Compares up to the same time across the clock change in autumn`() throws {
        // The clocks went back on Sunday 25 October, which had 25 hours: both
        // of its half past twos came before half past eleven.
        let halfPastTwo: Date = Berlin.date(2026, 10, 25, hour: 1, minute: 30).addingTimeInterval(3_600)
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(2026, 10, 12), cost: 60))
        records.append(answer(halfPastTwo, cost: 4))
        records.append(answer(halfPastTwo.addingTimeInterval(3_600), cost: 4))
        records.append(answer(Berlin.date(2026, 10, 25, hour: 20), cost: 12))
        records.append(answer(Berlin.date(2026, 10, 25, hour: 23, minute: 45), cost: 30))
        records.append(answer(Berlin.date(2026, 11, 3), cost: 70))
        records.append(answer(Berlin.date(2026, 11, 25, hour: 22), cost: 30))
        let now = Berlin.date(2026, 11, 25, hour: 23, minute: 30)

        let all = comparisons(records, coveredSince: Berlin.date(2026, 9, 30), now: now)

        let running = try #require(all[Berlin.date(2026, 11, 1, hour: 0)])
        #expect(running.previousCost == 80)
        #expect(running.change == 0.25)
        #expect(running.until == Berlin.date(2026, 10, 25, hour: 23, minute: 30))
    }

    @Test func `Leaves out months known in part and the months after them`() throws {
        // Scans on 10 October, 10 November and 2 December only, reaching back
        // to 1 October, 16 October and 10 November: Claude Ring didn't run
        // from the 11th to the 15th of October.
        let ledger = CostLedger(fileURL: nil)
        var early: [TokenUsageRecord] = []
        early.append(answer(Berlin.date(2026, 10, 2), cost: 20))
        early.append(answer(Berlin.date(2026, 10, 10, hour: 9), cost: 5))
        ledger.update(from: early, coveredSince: Berlin.date(2026, 9, 30), now: Berlin.date(2026, 10, 10, hour: 20),
                      calendar: Berlin.calendar)
        var late: [TokenUsageRecord] = []
        late.append(answer(Berlin.date(2026, 10, 20), cost: 30))
        late.append(answer(Berlin.date(2026, 11, 2, hour: 9), cost: 6.25))
        late.append(answer(Berlin.date(2026, 11, 4), cost: 20))
        late.append(answer(Berlin.date(2026, 11, 10, hour: 10), cost: 5))
        let tenth = Berlin.date(2026, 11, 10, hour: 15)
        ledger.update(from: late, coveredSince: Berlin.date(2026, 10, 15), now: tenth, calendar: Berlin.calendar)

        // November against the 1st to the 10th of October, which are known;
        // October itself isn't.
        let midMonth: [Date: WeekComparison] = ledger.monthComparisons(now: tenth, calendar: Berlin.calendar, costBetween: costBetween(early + late))
        let november = try #require(midMonth[Berlin.date(2026, 11, 1, hour: 0)])
        #expect(Array(midMonth.keys) == [Berlin.date(2026, 11, 1, hour: 0)])
        #expect(november.previousCost == 25)
        #expect(november.change == 0.25)

        // Once November is over, it has all of October to compare with.
        var later: [TokenUsageRecord] = late
        later.append(answer(Berlin.date(2026, 11, 20), cost: 40))
        later.append(answer(Berlin.date(2026, 12, 1), cost: 10))
        let december = Berlin.date(2026, 12, 2)
        ledger.update(from: later, coveredSince: Berlin.date(2026, 11, 9), now: december, calendar: Berlin.calendar)
        let afterwards: [Date: WeekComparison] = ledger.monthComparisons(now: december, calendar: Berlin.calendar,
                                                                         costBetween: costBetween(early + later))
        #expect(Array(afterwards.keys) == [Berlin.date(2026, 12, 1, hour: 0)])
    }
}
