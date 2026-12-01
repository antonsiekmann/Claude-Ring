import CoreGraphics
import Foundation
import Testing
@testable import ClaudeRing

/// The statistics' year overview: the ledger's days as a calendar of 53
/// weeks, the steps of its colors, the streaks and the most expensive day.
@MainActor
struct YearOverviewTests {
    /// Berlin with weeks from Monday, as in Germany.
    private var mondays: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// Berlin with weeks from Sunday, as in the US.
    private var sundays: Calendar {
        var calendar = mondays
        calendar.firstWeekday = 1
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    /// A time in Berlin; 1 December 2026 is a Tuesday.
    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        mondays.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// The ledger's totals for the given days, keyed as the ledger keys them.
    private func totals(_ costs: [(date: Date, cost: Double)], calendar: Calendar) -> [String: CostLedger.Day] {
        var totals: [String: CostLedger.Day] = [:]
        for entry in costs {
            totals[CostLedger.key(for: entry.date, calendar: calendar)] = CostLedger.Day(cost: entry.cost, tokens: 1_000)
        }
        return totals
    }

    /// The same cost on every day from `first` to `last`.
    private func span(_ first: Date, _ last: Date, cost: Double) -> [(date: Date, cost: Double)] {
        var costs: [(date: Date, cost: Double)] = []
        var day: Date = first
        while day <= last {
            costs.append((day, cost))
            day = mondays.date(byAdding: .day, value: 1, to: day)!
        }
        return costs
    }

    private func day(_ date: Date, in overview: YearOverview) throws -> YearOverview.Day {
        try #require(overview.days.first { $0.start == mondays.startOfDay(for: date) })
    }

    // MARK: - Layout

    @Test func `Puts the current week last, starting on Monday where the calendar does`() throws {
        let overview = YearOverview(totals: [:], now: date(2026, 12, 1, hour: 15), calendar: mondays)

        #expect(overview.weekCount == 53)
        #expect(overview.days.count == 53 * 7)
        // 52 weeks before Monday 30 November.
        let first = try #require(overview.days.first)
        #expect(first.start == date(2025, 12, 1, hour: 0))
        #expect(first.column == 0)
        #expect(first.row == 0)
        // Today is the Tuesday of the last column; the rest of its week is still to come.
        let today = try day(date(2026, 12, 1), in: overview)
        #expect(today.column == 52)
        #expect(today.row == 1)
        #expect(overview.days.last?.start == date(2026, 12, 6, hour: 0))
        let future: [Date] = overview.days.filter { $0.kind == .future }.map(\.start)
        let lastFive: [Date] = overview.days.suffix(5).map(\.start)
        #expect(future == lastFive)
        // Monday on top, Sunday at the bottom.
        for day in overview.days {
            let weekday: Int = (day.row + 1) % 7 + 1
            #expect(mondays.component(.weekday, from: day.start) == weekday)
        }
        let rows: [Int] = overview.weekdays.map(\.row)
        let weekdays: [Int] = overview.weekdays.map(\.weekday)
        #expect(rows == [0, 2, 4])
        #expect(weekdays == [2, 4, 6])
    }

    @Test func `Starts the rows on Sunday where the calendar does`() throws {
        let overview = YearOverview(totals: [:], now: date(2026, 12, 1, hour: 15), calendar: sundays)

        #expect(overview.days.first?.start == date(2025, 11, 30, hour: 0))
        let today = try day(date(2026, 12, 1), in: overview)
        #expect(today.column == 52)
        #expect(today.row == 2)
        #expect(overview.days.last?.start == date(2026, 12, 5, hour: 0))
        for day in overview.days {
            let weekday: Int = day.row + 1
            #expect(sundays.component(.weekday, from: day.start) == weekday)
        }
        // Monday, Wednesday and Friday are named here too, a row lower.
        let rows: [Int] = overview.weekdays.map(\.row)
        let weekdays: [Int] = overview.weekdays.map(\.weekday)
        #expect(rows == [1, 3, 5])
        #expect(weekdays == [2, 4, 6])
    }

    /// From Saturday, Monday is the third row; from Tuesday, Monday would
    /// be the last, so the first, third and fifth rows are named.
    @Test(arguments: [(7, [2, 4, 6], [2, 4, 6]), (3, [0, 2, 4], [3, 5, 7])])
    func `Names every other weekday`(firstWeekday: Int, rows: [Int], weekdays: [Int]) {
        let labels = YearOverview.weekdayLabels(firstWeekday: firstWeekday)
        #expect(labels.map(\.row) == rows)
        #expect(labels.map(\.weekday) == weekdays)
    }

    /// The Sundays the clocks change on have 23 and 25 hours.
    @Test(arguments: [
        ("Europe/Berlin", [DateComponents(year: 2026, month: 3, day: 29), DateComponents(year: 2026, month: 10, day: 25)]),
        ("America/New_York", [DateComponents(year: 2026, month: 3, day: 8), DateComponents(year: 2026, month: 11, day: 1)]),
    ])
    func `Keeps every day once across the clock changes`(zone: String, changes: [DateComponents]) throws {
        var calendar: Calendar = mondays
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let now: Date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15)))
        var costs: [(date: Date, cost: Double)] = []
        for change in changes {
            let sunday: Date = try #require(calendar.date(from: change))
            costs.append((sunday, 7))
        }
        let overview = YearOverview(totals: totals(costs, calendar: calendar), now: now, calendar: calendar)

        // Midnight after midnight, a calendar day apart.
        for (previous, day) in zip(overview.days, overview.days.dropFirst()) {
            #expect(calendar.dateComponents([.day], from: previous.start, to: day.start).day == 1)
            #expect(calendar.component(.hour, from: day.start) == 0)
        }
        let keys: Set<String> = Set(overview.days.map { CostLedger.key(for: $0.start, calendar: calendar) })
        #expect(keys.count == 371)
        // Each of those Sundays ends its week and has its cost; Monday starts the next column.
        for change in changes {
            let start: Date = try #require(calendar.date(from: change))
            let index: Int = try #require(overview.days.firstIndex { $0.start == start })
            #expect(overview.days[index].row == 6)
            #expect(overview.days[index].cost == 7)
            #expect(overview.days[index + 1].row == 0)
            #expect(overview.days[index + 1].column == overview.days[index].column + 1)
        }
    }

    @Test func `Counts the days in the calendar's time zone`() throws {
        // 3:00 on Tuesday 1 December in Berlin is still Monday evening in New York.
        let now = date(2026, 12, 1, hour: 3)
        var newYork: Calendar = mondays
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let totals: [String: CostLedger.Day] = [
            "2026-11-30": CostLedger.Day(cost: 3, tokens: 1_000),
            "2026-12-01": CostLedger.Day(cost: 5, tokens: 1_000),
        ]

        let berlin = YearOverview(totals: totals, now: now, calendar: mondays)
        let berlinToday = try #require(berlin.days.last { $0.kind != .future })
        #expect(berlinToday.cost == 5)
        #expect(berlinToday.row == 1)
        #expect(berlin.currentStreak == 2)

        let american = YearOverview(totals: totals, now: now, calendar: newYork)
        let americanToday = try #require(american.days.last { $0.kind != .future })
        let monday: Date? = newYork.date(from: DateComponents(year: 2026, month: 11, day: 30))
        #expect(americanToday.start == monday)
        #expect(americanToday.cost == 3)
        #expect(americanToday.row == 0)
        #expect(american.currentStreak == 1)
        // Tuesday is still to come there, its total notwithstanding.
        let tuesday = try #require(american.days.first { CostLedger.key(for: $0.start, calendar: newYork) == "2026-12-01" })
        #expect(tuesday.kind == .future)
        #expect(tuesday.cost == nil)
        #expect(american.activeDays == 1)
    }

    @Test func `Carries a streak and the months across the turn of the year`() throws {
        // Sunday 3 January 2027, before any cost today.
        var costs: [(date: Date, cost: Double)] = span(date(2026, 12, 30), date(2027, 1, 2), cost: 4)
        costs.append((date(2027, 1, 3), 0))
        let overview = YearOverview(totals: totals(costs, calendar: mondays), now: date(2027, 1, 3, hour: 9), calendar: mondays)

        // The last column runs from Monday 28 December to today.
        let last = Array(overview.days.suffix(7))
        #expect(last.first?.start == date(2026, 12, 28, hour: 0))
        #expect(last.last?.start == date(2027, 1, 3, hour: 0))
        #expect(!last.contains { $0.kind == .future })
        // January is named above the column with its first day.
        let january = try #require(overview.months.last)
        #expect(january.column == 52)
        #expect(january.month == date(2027, 1, 1, hour: 0))
        // Wednesday to Saturday; today has no cost yet, so the streak ends yesterday.
        #expect(overview.longestStreak == 4)
        #expect(overview.currentStreak == 4)
    }

    @Test func `Names each month above the column with its first day`() throws {
        let overview = YearOverview(totals: [:], now: date(2026, 12, 1, hour: 15), calendar: mondays)

        // December 2025 to December 2026, the first and the last on a Monday and a Tuesday of their columns.
        #expect(overview.months.count == 13)
        #expect(overview.months.first?.column == 0)
        #expect(overview.months.last?.column == 52)
        for label in overview.months {
            let column = overview.days.filter { $0.column == label.column }
            #expect(column.contains { mondays.component(.day, from: $0.start) == 1 && $0.start == label.month })
        }
    }

    @Test func `Names the month the calendar starts in only with room before the next`() throws {
        // From Monday 8 December 2025: January follows three columns later.
        let early = YearOverview(totals: [:], now: date(2026, 12, 8, hour: 15), calendar: mondays)
        let first = try #require(early.months.first)
        #expect(first.column == 0)
        #expect(first.month == date(2025, 12, 8, hour: 0))
        #expect(early.months.dropFirst().first?.column == 3)

        // From Monday 15 December 2025, two columns before January: only January is named.
        let late = YearOverview(totals: [:], now: date(2026, 12, 15, hour: 15), calendar: mondays)
        #expect(late.months.first?.column == 2)
        #expect(late.months.first?.month == date(2026, 1, 1, hour: 0))
    }

    // MARK: - Colors

    @Test func `Steps the colors at the quartiles of the days with a cost`() throws {
        // 1 to 8 dollars and one day at 1,000, between days without Claude Code.
        let now = date(2026, 12, 1, hour: 15)
        var costs: [(date: Date, cost: Double)] = span(date(2026, 11, 1), date(2026, 11, 12), cost: 0)
        let amounts: [Double] = [1, 2, 3, 4, 5, 6, 7, 8, 1_000]
        for (offset, amount) in amounts.enumerated() {
            costs.append((date(2026, 11, 13 + offset), amount))
        }
        let overview = YearOverview(totals: totals(costs, calendar: mondays), now: now, calendar: mondays)

        // The quartiles of the nine: 3, 5 and 7; the expensive day doesn't wash out the rest.
        #expect(overview.thresholds == [3, 5, 7])
        var levels: [Int] = []
        for offset in amounts.indices {
            let cell = try day(date(2026, 11, 13 + offset), in: overview)
            guard case .active(let level) = cell.kind else {
                Issue.record("Day \(offset) has no step")
                continue
            }
            levels.append(level)
        }
        #expect(levels == [1, 1, 1, 2, 2, 3, 3, 4, 4])
        #expect(try day(date(2026, 11, 5), in: overview).kind == .idle)
    }

    @Test func `Shows a single day, or days that cost the same, at the darkest step`() throws {
        let now = date(2026, 12, 1, hour: 15)
        var lone: [(date: Date, cost: Double)] = []
        lone.append((date(2026, 11, 20), 0.5))
        let single = YearOverview(totals: totals(lone, calendar: mondays), now: now, calendar: mondays)
        #expect(try day(date(2026, 11, 20), in: single).kind == .active(level: 4))

        let same = YearOverview(totals: totals(span(date(2026, 11, 20), date(2026, 11, 23), cost: 12), calendar: mondays),
                                now: now, calendar: mondays)
        #expect(same.days.filter(\.isActive).allSatisfy { $0.kind == .active(level: 4) })
        #expect(same.thresholds == [12, 12, 12])

        // Many cheap days and a few expensive ones: the cheap ones stay faint.
        var mixed: [(date: Date, cost: Double)] = span(date(2026, 11, 1), date(2026, 11, 20), cost: 0.01)
        mixed += span(date(2026, 11, 21), date(2026, 11, 24), cost: 100)
        let skewed = YearOverview(totals: totals(mixed, calendar: mondays), now: now, calendar: mondays)
        #expect(try day(date(2026, 11, 10), in: skewed).kind == .active(level: 1))
        #expect(try day(date(2026, 11, 22), in: skewed).kind == .active(level: 4))
    }

    @Test func `Works out quartiles between the nearest values`() {
        #expect(YearOverview.quantile(0.5, of: [1, 2, 3, 4]) == 2.5)
        #expect(YearOverview.quantile(0.25, of: [1, 2, 3, 4]) == 1.75)
        #expect(YearOverview.quantile(0.75, of: [10]) == 10)
        #expect(YearOverview.quantile(0.5, of: []) == 0)
    }

    // MARK: - Figures

    @Test func `Tells days not collected from days without Claude Code`() throws {
        // Collected from 1 November, but not from the 10th to the 14th.
        let now = date(2026, 12, 1, hour: 15)
        var costs: [(date: Date, cost: Double)] = span(date(2026, 11, 1), date(2026, 11, 9), cost: 2)
        costs += span(date(2026, 11, 15), date(2026, 11, 30), cost: 0)
        costs.append((date(2026, 12, 1), 6))
        let overview = YearOverview(totals: totals(costs, calendar: mondays), now: now, calendar: mondays)

        #expect(try day(date(2026, 10, 31), in: overview).kind == .unknown)
        #expect(try day(date(2026, 11, 12), in: overview).kind == .unknown)
        #expect(try day(date(2026, 11, 12), in: overview).cost == nil)
        #expect(try day(date(2026, 11, 20), in: overview).kind == .idle)
        #expect(try day(date(2026, 11, 20), in: overview).cost == 0)
        #expect(try day(date(2026, 12, 2), in: overview).kind == .future)
        // 9 + 16 + today are known, 10 of them with Claude Code.
        #expect(overview.knownDays == 26)
        #expect(overview.activeDays == 10)
    }

    @Test func `Doesn't claim a streak across days it didn't collect`() {
        // Five days, two the ledger doesn't know, four more up to yesterday, then today.
        let now = date(2026, 12, 1, hour: 15)
        var costs: [(date: Date, cost: Double)] = span(date(2026, 11, 20), date(2026, 11, 24), cost: 3)
        costs += span(date(2026, 11, 27), date(2026, 11, 30), cost: 3)
        costs.append((date(2026, 12, 1), 0))
        let overview = YearOverview(totals: totals(costs, calendar: mondays), now: now, calendar: mondays)

        #expect(overview.longestStreak == 5)
        #expect(overview.currentStreak == 4)

        // A day without Claude Code ends one just the same.
        var idle = costs
        idle.append((date(2026, 11, 22), 0))
        let broken = YearOverview(totals: totals(idle, calendar: mondays), now: now, calendar: mondays)
        #expect(broken.longestStreak == 4)
    }

    @Test func `Counts today in the current streak once it has a cost`() {
        let now = date(2026, 12, 1, hour: 15)
        let week: [(date: Date, cost: Double)] = span(date(2026, 11, 25), date(2026, 11, 30), cost: 3)

        var busy = week
        busy.append((date(2026, 12, 1), 1))
        #expect(YearOverview(totals: totals(busy, calendar: mondays), now: now, calendar: mondays).currentStreak == 7)

        // Without a cost so far, or before the first scan of the day, it ends yesterday.
        var quiet = week
        quiet.append((date(2026, 12, 1), 0))
        #expect(YearOverview(totals: totals(quiet, calendar: mondays), now: now, calendar: mondays).currentStreak == 6)
        #expect(YearOverview(totals: totals(week, calendar: mondays), now: now, calendar: mondays).currentStreak == 6)

        // Without Claude Code yesterday, there is no current streak.
        var gap = week
        gap.append((date(2026, 11, 30), 0))
        let ended = YearOverview(totals: totals(gap, calendar: mondays), now: now, calendar: mondays)
        #expect(ended.currentStreak == 0)
        #expect(ended.longestStreak == 5)
    }

    @Test func `Names the most expensive day shown`() throws {
        let now = date(2026, 12, 1, hour: 15)
        var costs: [(date: Date, cost: Double)] = [(date(2026, 3, 4), 80), (date(2026, 7, 9), 120), (date(2026, 9, 1), 120)]
        // Older than the calendar's 53 weeks.
        costs.append((date(2025, 11, 20), 500))
        let overview = YearOverview(totals: totals(costs, calendar: mondays), now: now, calendar: mondays)

        // The earlier of two equally expensive days.
        let priciest = try #require(overview.mostExpensive)
        #expect(priciest.start == date(2026, 7, 9, hour: 0))
        #expect(priciest.cost == 120)
        #expect(overview.activeDays == 3)

        #expect(YearOverview(totals: [:], now: now, calendar: mondays).mostExpensive == nil)
        #expect(YearOverview(totals: [:], now: now, calendar: mondays).thresholds.isEmpty)
    }

    @Test func `Adds up every day the ledger knows, also those before the calendar`() throws {
        let now = date(2026, 12, 1, hour: 15)
        var costs: [(date: Date, cost: Double)] = [(date(2026, 3, 4), 80), (date(2026, 12, 1), 6.5)]
        // Older than the calendar's 53 weeks, which begin on 1 December 2025.
        costs.append((date(2025, 10, 28), 10))
        costs += span(date(2025, 11, 20), date(2025, 11, 22), cost: 0)
        let overview = YearOverview(totals: totals(costs, calendar: mondays), now: now, calendar: mondays)

        let total = try #require(overview.total)
        #expect(total.cost == 96.5)
        #expect(total.since == date(2025, 10, 28, hour: 0))
        // The calendar's figures count only the days it shows.
        #expect(overview.activeDays == 2)
        #expect(overview.knownDays == 2)

        #expect(YearOverview(totals: [:], now: now, calendar: mondays).total == nil)
    }

    @Test func `Names the total's first day, with its year only before this one`() throws {
        let now = date(2026, 12, 1, hour: 15)
        let german = Locale(identifier: "de_DE")
        let american = Locale(identifier: "en_US")
        #expect(YearOverview.sinceText(date(2026, 2, 2, hour: 0), now: now, calendar: mondays, locale: german) == "2. Feb.")
        #expect(YearOverview.sinceText(date(2025, 10, 28, hour: 0), now: now, calendar: mondays, locale: german) == "28. Okt. 2025")
        #expect(YearOverview.sinceText(date(2026, 2, 2, hour: 0), now: now, calendar: mondays, locale: american) == "Feb 2")
        #expect(YearOverview.sinceText(date(2025, 10, 28, hour: 0), now: now, calendar: mondays, locale: american) == "Oct 28, 2025")

        // Midnight in Tokyo is the afternoon before in Berlin: the day is
        // named in the calendar's time zone.
        var tokyo: Calendar = mondays
        tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let overview = YearOverview(totals: ["2026-02-02": CostLedger.Day(cost: 5, tokens: 1_000)], now: now, calendar: tokyo)
        let since: Date = try #require(overview.total?.since)
        #expect(YearOverview.sinceText(since, now: now, calendar: tokyo, locale: german) == "2. Feb.")
    }

    @Test func `Writes a number of days with its plural`() {
        let german = Locale(identifier: "de_DE")
        #expect(YearOverview.dayCountText(1, locale: german).hasSuffix("Tag"))
        #expect(YearOverview.dayCountText(12, locale: german).hasPrefix("12"))
        #expect(YearOverview.dayCountText(12, locale: german).hasSuffix("Tage"))
        #expect(YearOverview.dayCountText(1, locale: Locale(identifier: "en_US")).hasSuffix("day"))
    }

    // MARK: - Size

    @Test func `Fits every week into the window's minimum width`() throws {
        // The card's content: the window's and the card's padding off.
        let width: CGFloat = StatisticsView.minimumSize.width - 2 * 20 - 2 * 16
        let narrow = YearCalendarMetrics(width: width, weekCount: 53)
        #expect(narrow.width <= width)
        #expect(narrow.cellSize >= 6)
        // A scroll bar that always shows takes 15 points more.
        #expect(YearCalendarMetrics(width: width - 15, weekCount: 53).width <= width - 15)

        // On a wide window the cells stop growing.
        let wide = YearCalendarMetrics(width: 2_000, weekCount: 53)
        #expect(wide.pitch == YearCalendarMetrics.maximumPitch)
        #expect(wide.cellSize == 12)

        // The pointer finds the cell under it, the gap after it included.
        let cell = narrow.frame(column: 10, row: 3)
        let found = try #require(narrow.cell(at: CGPoint(x: cell.maxX + narrow.gap / 2, y: cell.midY)))
        #expect(found.column == 10)
        #expect(found.row == 3)
        #expect(narrow.cell(at: CGPoint(x: 5, y: cell.midY)) == nil)
        #expect(narrow.cell(at: CGPoint(x: cell.midX, y: narrow.height + narrow.pitch)) == nil)
        #expect(narrow.cell(at: CGPoint(x: narrow.width + narrow.pitch, y: cell.midY)) == nil)
    }
}
