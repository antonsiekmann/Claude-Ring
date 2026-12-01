import Foundation
import Testing
@testable import ClaudeRing

/// Berlin with weeks from Monday, numbered like ISO 8601, as in Germany. In
/// 2026 its clocks go forward on Sunday 29 March and back on Sunday 25 October.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }()

    /// A time in Berlin in 2026; 23 November is a Monday.
    static func date(_ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
}

/// An answer in a session of its own per project.
private func answer(_ date: Date, cost: Double, project: String = "shop") -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: cost,
                     sessionID: "\(project)-session", projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)")
}

private func dollars(_ value: Double) -> String {
    value.formatted(.currency(code: "USD"))
}

/// The change against a week earlier and how it reads.
struct WeekComparisonTests {
    private let german = Locale(identifier: "de_DE")

    @Test func `Works out the change against the week before`() throws {
        let rise = try #require(WeekComparison(cost: 125, previousCost: 100))
        #expect(rise.change == 0.25)
        #expect(rise.previousCost == 100)
        #expect(rise.until == nil)

        #expect(WeekComparison(cost: 75, previousCost: 100)?.change == -0.25)
        // A week without cost after one with cost: all of it gone.
        #expect(WeekComparison(cost: 0, previousCost: 40)?.change == -1)
    }

    @Test func `Compares with nothing when the week before cost nothing`() {
        #expect(WeekComparison(cost: 100, previousCost: 0) == nil)
        // Below a cent it shows as 0,00 $, and the change would be thousands of percent.
        #expect(WeekComparison(cost: 100, previousCost: 0.009) == nil)
        #expect(WeekComparison(cost: 100, previousCost: 0.01) != nil)
        #expect(WeekComparison(cost: 100, previousCost: -5) == nil)
        #expect(WeekComparison(cost: 100, previousCost: .infinity) == nil)
        #expect(WeekComparison(cost: .nan, previousCost: 100) == nil)
    }

    @Test func `Writes whole percent with a sign, halves away from zero`() {
        #expect(WeekComparison.text(0.23, locale: german) == "+23\u{A0}%")
        // A minus sign as wide as the plus, not the locale's hyphen.
        #expect(WeekComparison.text(-0.12, locale: german) == "\u{2212}12\u{A0}%")
        #expect(WeekComparison.text(0.125, locale: german) == "+13\u{A0}%")
        #expect(WeekComparison.text(-0.125, locale: german) == "\u{2212}13\u{A0}%")
        #expect(WeekComparison.text(-1, locale: german) == "\u{2212}100\u{A0}%")
        #expect(WeekComparison.text(12.5, locale: german) == "+1.250\u{A0}%")

        let american = Locale(identifier: "en_US")
        #expect(WeekComparison.text(0.23, locale: american) == "+23%")
        #expect(WeekComparison.text(-0.12, locale: american) == "\u{2212}12%")
    }

    @Test func `Writes a change that rounds to nothing without a direction`() {
        #expect(WeekComparison.text(0, locale: german) == "±0\u{A0}%")
        // Less than half a percent either way, then a little more.
        #expect(WeekComparison.text(0.00390625, locale: german) == "±0\u{A0}%")
        #expect(WeekComparison.text(-0.00390625, locale: german) == "±0\u{A0}%")
        #expect(WeekComparison.text(0.0078125, locale: german) == "+1\u{A0}%")
        #expect(WeekComparison.text(-0.0078125, locale: german) == "\u{2212}1\u{A0}%")
    }

    @Test func `Moves the popover's week back by seven days`() {
        // The limit's week began on Thursday at 10:00, and it is Tuesday 15:00.
        let start = Berlin.date(11, 19, hour: 10)
        let now = Berlin.date(11, 24, hour: 15)

        let span = WeekComparison.previousSpan(start: start, now: now)

        #expect(span == Berlin.date(11, 12, hour: 10)..<Berlin.date(11, 17, hour: 15))
        // The last 7 days compare with the 7 days before them.
        let lastSevenDays = WeekComparison.previousSpan(start: now.addingTimeInterval(-7 * 86_400), now: now)
        #expect(lastSevenDays == now.addingTimeInterval(-14 * 86_400)..<now.addingTimeInterval(-7 * 86_400))
    }

    @Test func `Keeps both spans equally long across a clock change`() {
        // The clocks went back on Sunday 25 October. Like the limit's window,
        // the span counts 7 × 24 hours: before Tuesday 15:00 that was 16:00
        // on the clock.
        let start = Berlin.date(10, 22, hour: 10)
        let now = Berlin.date(10, 27, hour: 15)

        let span = WeekComparison.previousSpan(start: start, now: now)

        #expect(span == Berlin.date(10, 15, hour: 10)..<Berlin.date(10, 20, hour: 16))
        #expect(span.upperBound.timeIntervalSince(span.lowerBound) == now.timeIntervalSince(start))
    }

    @Test func `Finds an empty span while the week starts ahead`() {
        #expect(WeekComparison.previousSpan(start: Berlin.date(11, 30), now: Berlin.date(11, 29)).isEmpty)
    }
}

/// The weeks card: each week the ledger knows against the week before.
@MainActor
struct WeekComparisonLedgerTests {
    private func makeLedger(_ records: [TokenUsageRecord], coveredSince: Date, now: Date) -> CostLedger {
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records.sorted { $0.date < $1.date }, coveredSince: coveredSince, now: now, calendar: Berlin.calendar)
        return ledger
    }

    /// Known from Sunday 25 October on: a week of 100 $, one of 125 $, a quiet
    /// one, one of 80 $ and the running week from Monday 23 November.
    private func autumnRecords() -> [TokenUsageRecord] {
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(10, 27), cost: 60))
        records.append(answer(Berlin.date(10, 29), cost: 40))
        records.append(answer(Berlin.date(11, 3), cost: 100))
        records.append(answer(Berlin.date(11, 8, hour: 20), cost: 25))
        // Nothing in the week of 9 November.
        records.append(answer(Berlin.date(11, 16), cost: 24))
        records.append(answer(Berlin.date(11, 18, hour: 22), cost: 16))
        records.append(answer(Berlin.date(11, 19), cost: 40))
        records.append(answer(Berlin.date(11, 23), cost: 30))
        records.append(answer(Berlin.date(11, 25, hour: 14), cost: 20))
        return records
    }

    private func autumn(now: Date = Berlin.date(11, 25, hour: 15)) -> CostLedger {
        makeLedger(autumnRecords(), coveredSince: Berlin.date(10, 24), now: now)
    }

    /// What the answers in a span cost, as the token store tells the weeks card.
    private func costBetween(_ records: [TokenUsageRecord]) -> (Range<Date>) -> Double {
        { span in records.filter { span.contains($0.date) }.reduce(0) { $0 + $1.cost } }
    }

    @Test func `Compares each whole week with the one before`() throws {
        let now = Berlin.date(11, 25, hour: 15)

        let comparisons = autumn(now: now).weekComparisons(now: now, calendar: Berlin.calendar, costBetween: costBetween(autumnRecords()))

        // The week of 26 October follows one known from its Sunday only, and
        // the week of 16 November one without cost.
        let compared: [Date] = [Berlin.date(11, 23, hour: 0), Berlin.date(11, 9, hour: 0), Berlin.date(11, 2, hour: 0)]
        #expect(comparisons.keys.sorted(by: >) == compared)
        let second = try #require(comparisons[Berlin.date(11, 2, hour: 0)])
        #expect(second.previousCost == 100)
        #expect(second.change == 0.25)
        #expect(second.until == nil)
        // A quiet week after a busy one.
        #expect(comparisons[Berlin.date(11, 9, hour: 0)]?.change == -1)
    }

    /// Today so far against all of the same weekday a week earlier would
    /// read as a steep drop every morning.
    @Test func `Compares the running week with the week before up to the same moment`() throws {
        let week: Date = Berlin.date(11, 23, hour: 0)
        let costs: (Range<Date>) -> Double = costBetween(autumnRecords())

        // Monday to Wednesday 15:00 against the same a week earlier: that
        // Wednesday's 16 $ came in the evening, after this moment.
        let wednesday = Berlin.date(11, 25, hour: 15)
        let midweekAll: [Date: WeekComparison] = autumn(now: wednesday).weekComparisons(now: wednesday, calendar: Berlin.calendar,
                                                                                        costBetween: costs)
        let midweek = try #require(midweekAll[week])
        #expect(midweek.previousCost == 24)
        #expect(abs(midweek.change - 26.0 / 24.0) < 1e-12)
        #expect(midweek.until == Berlin.date(11, 18, hour: 15))

        // On Monday afternoon, Monday until then.
        let monday = Berlin.date(11, 23, hour: 15)
        let firstAll: [Date: WeekComparison] = autumn(now: monday).weekComparisons(now: monday, calendar: Berlin.calendar, costBetween: costs)
        let first = try #require(firstAll[week])
        #expect(first.previousCost == 24)
        #expect(first.change == 0.25)
        #expect(first.until == Berlin.date(11, 16, hour: 15))

        // On Sunday evening, the week before up to its Sunday evening.
        let sunday = Berlin.date(11, 29, hour: 20)
        let lastAll: [Date: WeekComparison] = autumn(now: sunday).weekComparisons(now: sunday, calendar: Berlin.calendar, costBetween: costs)
        let last = try #require(lastAll[week])
        #expect(last.previousCost == 80)
        #expect(last.change == -0.375)
        #expect(last.until == Berlin.date(11, 22, hour: 20))

        // Without the answers, the running week has no comparison.
        #expect(autumn(now: wednesday).weekComparisons(now: wednesday, calendar: Berlin.calendar)[week] == nil)
    }

    /// Claude Code deleted last week's transcripts (cleanupPeriodDays under
    /// 14): the ledger still has those days, as in last week's own row.
    @Test func `Takes the whole days a week earlier from the ledger`() throws {
        let wednesday = Berlin.date(11, 25, hour: 15)
        let thisWeek: Date = Berlin.date(11, 23, hour: 0)
        let left: [TokenUsageRecord] = autumnRecords().filter { $0.date >= thisWeek }

        let comparisons = autumn(now: wednesday).weekComparisons(now: wednesday, calendar: Berlin.calendar, costBetween: costBetween(left))

        let running = try #require(comparisons[thisWeek])
        #expect(running.previousCost == 24)
        #expect(running.weekHelp == "Vorwoche bis zu diesem Zeitpunkt: \(dollars(24))")
    }

    @Test func `Names what the week before cost in the help`() throws {
        let now = Berlin.date(11, 25, hour: 15)
        let comparisons = autumn(now: now).weekComparisons(now: now, calendar: Berlin.calendar, costBetween: costBetween(autumnRecords()))
        let whole = try #require(comparisons[Berlin.date(11, 2, hour: 0)])
        let running = try #require(comparisons[Berlin.date(11, 23, hour: 0)])

        #expect(whole.weekHelp == "Vorwoche: \(dollars(100))")
        #expect(running.weekHelp == "Vorwoche bis zu diesem Zeitpunkt: \(dollars(24))")
    }

    @Test func `Leaves out weeks known in part and the weeks after them`() {
        // Scans on 4 and 30 November only, reaching back to Monday 19 October
        // and to Thursday 19 November: Claude Ring didn't run in between.
        let ledger = CostLedger(fileURL: nil)
        var early: [TokenUsageRecord] = []
        early.append(answer(Berlin.date(10, 21), cost: 5))
        early.append(answer(Berlin.date(10, 27), cost: 10))
        early.append(answer(Berlin.date(11, 3), cost: 12))
        ledger.update(from: early, coveredSince: Berlin.date(10, 18), now: Berlin.date(11, 4), calendar: Berlin.calendar)
        var late: [TokenUsageRecord] = []
        late.append(answer(Berlin.date(11, 23, hour: 10), cost: 6))
        late.append(answer(Berlin.date(11, 24), cost: 7))
        late.append(answer(Berlin.date(11, 30, hour: 9), cost: 3))
        ledger.update(from: late, coveredSince: Berlin.date(11, 18), now: Berlin.date(11, 30), calendar: Berlin.calendar)

        let comparisons = ledger.weekComparisons(now: Berlin.date(11, 30), calendar: Berlin.calendar, costBetween: costBetween(early + late))

        // The weeks of 2 and 16 November are known in part, and so is the week
        // before the 23rd's; the week before 19 October isn't known at all.
        let compared: [Date] = [Berlin.date(11, 30, hour: 0), Berlin.date(10, 26, hour: 0)]
        #expect(comparisons.keys.sorted(by: >) == compared)
        #expect(comparisons[Berlin.date(10, 26, hour: 0)]?.change == 1)
        // Monday against Monday until noon.
        #expect(comparisons[Berlin.date(11, 30, hour: 0)]?.previousCost == 6)
    }

    @Test func `Steps back a calendar week across the clock change in spring`() throws {
        // The clocks went forward on Sunday 29 March, so that week had 167
        // hours: 7 × 24 hours before the next Monday's midnight it was still
        // Sunday evening.
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(3, 23), cost: 2))
        records.append(answer(Berlin.date(3, 29, hour: 22), cost: 64))
        records.append(answer(Berlin.date(3, 30, hour: 9), cost: 3))
        let monday = Berlin.date(3, 30, hour: 15)
        let ledger = makeLedger(records, coveredSince: Berlin.date(3, 15), now: monday)

        let springAll: [Date: WeekComparison] = ledger.weekComparisons(now: monday, calendar: Berlin.calendar, costBetween: costBetween(records))
        let running = try #require(springAll[Berlin.date(3, 30, hour: 0)])
        #expect(running.previousCost == 2)
        #expect(running.change == 0.5)
        // The same wall clock time a week earlier, an hour more than 7 × 24 hours back.
        #expect(running.until == Berlin.date(3, 23, hour: 15))

        // Once the week is over, all of the short week before counts.
        let nextMonday = Berlin.date(4, 6)
        ledger.update(from: records, coveredSince: Berlin.date(3, 15), now: nextMonday, calendar: Berlin.calendar)
        let whole = try #require(ledger.weekComparisons(now: nextMonday, calendar: Berlin.calendar)[Berlin.date(3, 30, hour: 0)])
        #expect(whole.previousCost == 66)
        #expect(whole.until == nil)
    }

    @Test func `Compares the week of the clock change in autumn up to the same time`() throws {
        // The clocks went back on Sunday 25 October, so that week had 169
        // hours; late that evening it compares with the Sunday before up to
        // the same wall clock time.
        var records: [TokenUsageRecord] = []
        records.append(answer(Berlin.date(10, 12), cost: 10))
        records.append(answer(Berlin.date(10, 18, hour: 20), cost: 6))
        records.append(answer(Berlin.date(10, 19), cost: 8))
        records.append(answer(Berlin.date(10, 25, hour: 20), cost: 4))
        let sundayNight = Berlin.date(10, 25, hour: 23, minute: 30)
        let ledger = makeLedger(records, coveredSince: Berlin.date(10, 11), now: sundayNight)

        let autumnAll: [Date: WeekComparison] = ledger.weekComparisons(now: sundayNight, calendar: Berlin.calendar,
                                                                       costBetween: costBetween(records))
        let running = try #require(autumnAll[Berlin.date(10, 19, hour: 0)])

        #expect(running.previousCost == 16)
        #expect(running.change == -0.25)
        #expect(running.until == Berlin.date(10, 18, hour: 23, minute: 30))
    }
}

/// The tooltips of the token card's week and today rows: the comparison with
/// a week earlier, the week's most expensive projects and today's working
/// time, from the store's windows.
@MainActor
struct WeekRowTooltipTests {
    /// Wednesday 25 November 2026, 15:00 in Berlin.
    private let now = Berlin.date(11, 25, hour: 15)

    private func store(_ records: [TokenUsageRecord]) -> TokenUsageStore {
        let store = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        store.showPreview(records: records)
        return store
    }

    /// The weekly limit resets on Thursday at 10:00, so its week began a week before.
    private var weekly: UsageSnapshot {
        let info = UsageWindowInfo(id: "weekly", usedPercent: 40, resetsAt: Berlin.date(11, 26, hour: 10))
        return UsageSnapshot(session: nil, weekly: info, scopedWeekly: [], breakdown: [], planName: nil)
    }

    private func row(_ id: TokenUsageWindow.ID, in windows: [TokenUsageWindow]) throws -> TokenUsageWindow {
        try #require(windows.first { $0.id == id })
    }

    @Test func `Compares the limit's week with the week before up to the same point`() throws {
        var records: [TokenUsageRecord] = []
        // The week before began on Thursday 12 November at 10:00; this point
        // of it was Wednesday 18 November, 15:00.
        records.append(answer(Berlin.date(11, 12, hour: 9, minute: 59), cost: 100))
        records.append(answer(Berlin.date(11, 12, hour: 10), cost: 30))
        records.append(answer(Berlin.date(11, 18, hour: 14, minute: 59), cost: 10))
        records.append(answer(Berlin.date(11, 18, hour: 15), cost: 200))
        records.append(answer(Berlin.date(11, 23), cost: 50))

        let windows = store(records).windows(for: weekly, now: now, calendar: Berlin.calendar)
        let week = try row(.week, in: windows)

        #expect(week.previousWeekCost == 40)
        #expect(week.totals.cost == 50)
        let compared: [TokenUsageWindow.ID] = windows.filter { $0.previousWeekCost != nil }.map(\.id)
        #expect(compared == [.week])
        let line = "Vorwoche bis zu diesem Zeitpunkt: \(dollars(40)) (\(WeekComparison.text(0.25)))"
        #expect(TokenUsageCard.details(week).split(separator: "\n").contains { $0 == line })
    }

    @Test func `Compares the last 7 days with the 7 days before them`() throws {
        var records: [TokenUsageRecord] = []
        records.append(answer(now.addingTimeInterval(-14 * 86_400 - 1), cost: 100))
        records.append(answer(now.addingTimeInterval(-14 * 86_400), cost: 64))
        records.append(answer(now.addingTimeInterval(-7 * 86_400 - 1), cost: 16))
        // From here on the last 7 days.
        records.append(answer(now.addingTimeInterval(-7 * 86_400), cost: 40))
        records.append(answer(now.addingTimeInterval(-3_600), cost: 20))

        let week = try row(.sevenDays, in: store(records).windows(for: nil, now: now, calendar: Berlin.calendar))

        #expect(week.previousWeekCost == 80)
        #expect(week.totals.cost == 60)
        let line = "Die 7 Tage davor: \(dollars(80)) (\(WeekComparison.text(-0.25)))"
        #expect(TokenUsageCard.details(week).split(separator: "\n").contains { $0 == line })
    }

    @Test func `Leaves the comparison out when the week before cost nothing`() throws {
        let records: [TokenUsageRecord] = [answer(Berlin.date(11, 23), cost: 50)]

        let week = try row(.week, in: store(records).windows(for: weekly, now: now, calendar: Berlin.calendar))

        #expect(week.previousWeekCost == 0)
        #expect(!TokenUsageCard.details(week).contains("Vorwoche"))
        let belowACent = TokenUsageWindow(id: .sevenDays, totals: week.totals, previousWeekCost: 0.004)
        #expect(!TokenUsageCard.details(belowACent).contains("davor"))
    }

    @Test func `Names the week's most expensive projects below the comparison`() throws {
        var records: [TokenUsageRecord] = []
        // In the week before, up to this point of it.
        records.append(answer(Berlin.date(11, 16), cost: 20, project: "shop"))
        records.append(answer(Berlin.date(11, 18), cost: 500, project: "website"))
        // In the limit's week, and from Wednesday 15:00 on in the last 7 days.
        records.append(answer(Berlin.date(11, 19, hour: 11), cost: 30, project: "shop"))
        records.append(answer(Berlin.date(11, 20), cost: 45, project: "claude-ring"))
        records.append(answer(Berlin.date(11, 23), cost: 5, project: "notes"))
        records.append(answer(Berlin.date(11, 24), cost: 2, project: "dotfiles"))
        let tokens = store(records)

        let week = try row(.week, in: tokens.windows(for: weekly, now: now, calendar: Berlin.calendar))

        #expect(week.topProjects.map(\.name) == ["claude-ring", "shop", "notes"])
        let tooltip = TokenUsageCard.details(week)
        #expect(tooltip.hasSuffix("""
            Teuerste Projekte der Woche:
            claude-ring: \(dollars(45))
            shop: \(dollars(30))
            notes: \(dollars(5))
            """))
        let lines: [Substring] = tooltip.split(separator: "\n")
        #expect(lines.dropLast(4).last?.hasPrefix("Vorwoche bis zu diesem Zeitpunkt: \(dollars(520))") == true)

        let sevenDays = try row(.sevenDays, in: tokens.windows(for: nil, now: now, calendar: Berlin.calendar))
        #expect(TokenUsageCard.details(sevenDays).contains("Teuerste Projekte der letzten 7 Tage:\nclaude-ring: \(dollars(45))"))
    }

    @Test func `Adds today's working time to today's tooltip, above its projects`() throws {
        var records: [TokenUsageRecord] = []
        // Two minutes after midnight, of a session that began the evening before.
        records.append(answer(Berlin.date(11, 24, hour: 23, minute: 58), cost: 1, project: "shop"))
        records.append(answer(Berlin.date(11, 25, hour: 0, minute: 2), cost: 1, project: "shop"))
        // 77 minutes in the morning, an answer every three and a half.
        let morning: Date = Berlin.date(11, 25, hour: 9)
        for step in 0...22 {
            records.append(answer(morning.addingTimeInterval(Double(step) * 210), cost: 0.5, project: "claude-ring"))
        }

        let windows = store(records).windows(for: weekly, now: now, calendar: Berlin.calendar)
        let today = try row(.today, in: windows)

        let expected: TimeInterval = 79 * 60
        #expect(today.workingTime == expected)
        #expect(today.topProjects.map(\.name) == ["claude-ring", "shop"])
        let measured: [TokenUsageWindow.ID] = windows.filter { $0.workingTime != nil }.map(\.id)
        #expect(measured == [.today])
        let lines: [String] = TokenUsageCard.details(today).split(separator: "\n").map(String.init)
        let projects = try #require(lines.firstIndex(of: "Teuerste Projekte heute:"))
        #expect(lines[projects - 1] == "Arbeitszeit heute: \(WorkingTime.text(expected))")
    }

    @Test func `Leaves out a working time below a minute`() {
        let totals = TokenUsageTotals(records: [answer(Berlin.date(11, 25, hour: 9), cost: 1)])

        #expect(!TokenUsageCard.details(TokenUsageWindow(id: .today, totals: totals, workingTime: 59)).contains("Arbeitszeit"))
        #expect(!TokenUsageCard.details(TokenUsageWindow(id: .today, totals: totals)).contains("Arbeitszeit"))
        let minute = TokenUsageCard.details(TokenUsageWindow(id: .today, totals: totals, workingTime: 60))
        #expect(minute.contains("Arbeitszeit heute: \(WorkingTime.text(60))"))
    }

    @Test func `Measures today's working time like the statistics`() {
        var records: [TokenUsageRecord] = []
        // A minute after midnight.
        records.append(answer(Berlin.date(11, 24, hour: 23, minute: 57), cost: 1))
        records.append(answer(Berlin.date(11, 25, hour: 0, minute: 1), cost: 1))
        // Two sessions side by side, each answering every two and a half
        // minutes, with a quarter of an hour's pause after every nine answers.
        let morning: Date = Berlin.date(11, 25, hour: 8)
        for step in 0..<40 {
            let offset: Double = Double(step) * 150 + Double(step / 9) * 900
            records.append(answer(morning.addingTimeInterval(offset), cost: 0.25, project: "shop"))
            records.append(answer(morning.addingTimeInterval(offset + 60), cost: 0.25, project: "claude-ring"))
        }
        let statistics = TokenStatistics(records: records, now: now, calendar: Berlin.calendar)

        let measured = store(records).workingTime(since: Berlin.date(11, 25, hour: 0), now: now)

        #expect(measured == WorkingTime(records: records, statistics: statistics).today)
        // 35 gaps of 150 seconds in each session.
        #expect(measured == 60 + 2 * 35 * 150)
    }
}
