import Foundation

/// The last 53 weeks of Claude Code's daily totals as a calendar, for the
/// statistics' year overview: one column per week with the current one
/// last, one row per weekday from the calendar's first weekday. A day's
/// color steps up with its cost at the quartiles of the days with a cost,
/// so one expensive day doesn't wash out all the others. The figures count
/// the days the calendar shows, except the total, which counts every day
/// the ledger knows. Pure, so it is easy to test.
///
/// Only the days the ledger has a total for are known. A day it didn't
/// collect, before its first day or while Claude Ring didn't run for longer
/// than Claude Code keeps its transcripts, may or may not have had Claude
/// Code: it counts neither as a day with Claude Code nor as one without,
/// and a streak ends before it instead of being claimed across it.
struct YearOverview: Equatable, Sendable {
    /// How a day's cell looks.
    enum Kind: Equatable, Sendable {
        /// Claude Code cost something: step 1 to 4, darker for more.
        case active(level: Int)
        /// Known, without Claude Code.
        case idle
        /// Not collected by the ledger.
        case unknown
        /// Still to come in the current week.
        case future
    }

    /// One day's cell.
    struct Day: Equatable, Sendable, Identifiable {
        /// Midnight in the calendar's time zone.
        let start: Date
        /// The week, 0 for the oldest.
        let column: Int
        /// The weekday, 0 for the calendar's first weekday.
        let row: Int
        /// At API list prices; nil for a day not collected or still to come.
        let cost: Double?
        let kind: Kind

        var id: Date { start }

        var isActive: Bool {
            if case .active = kind { true } else { false }
        }
    }

    /// A month's name, above the column with its first day.
    struct MonthLabel: Equatable, Sendable, Identifiable {
        let column: Int
        /// A day of the month, to name it by.
        let month: Date

        var id: Int { column }
    }

    /// A weekday's name, beside its row.
    struct WeekdayLabel: Equatable, Sendable, Identifiable {
        let row: Int
        /// 1 for Sunday, as in `Calendar`.
        let weekday: Int

        var id: Int { row }
    }

    /// What all the days the ledger knows cost together: up to
    /// `CostLedger.keptDays` of them, also those before the calendar's
    /// first week.
    struct Total: Equatable, Sendable {
        /// At API list prices.
        let cost: Double
        /// Midnight of the first day the ledger knows.
        let since: Date
    }

    /// A year, and the week that runs now.
    static let shownWeeks = 53
    /// About as many columns as a month's short name needs: the month the
    /// calendar starts in is named only with this much room before the next.
    static let monthLabelColumns = 3

    let weekCount: Int
    /// Column after column, each from the calendar's first weekday; the
    /// last column holds today.
    let days: [Day]
    let months: [MonthLabel]
    /// Every other row: Monday, Wednesday and Friday where weeks start on
    /// Saturday, Sunday or Monday, else the first, third and fifth.
    let weekdays: [WeekdayLabel]
    /// The quartiles of the days with a cost: a day above the first takes
    /// step 2, above the second step 3 and above the third step 4. Empty
    /// without such a day.
    let thresholds: [Double]
    /// The days shown that the ledger has a total for.
    let knownDays: Int
    /// Those of them with a cost.
    let activeDays: Int
    let longestStreak: Int
    /// The streak that reaches today, or yesterday while today has no cost
    /// yet, so it doesn't drop to zero every morning.
    let currentStreak: Int
    /// The earliest of the most expensive days shown.
    let mostExpensive: Day?
    /// Nil while the ledger knows no day.
    let total: Total?

    /// - Parameters:
    ///   - totals: The ledger's days, keyed like `CostLedger.key(for:calendar:)`.
    ///   - now: Today is the day of `now` in the calendar's time zone.
    init(totals: [String: CostLedger.Day], now: Date = .now, calendar: Calendar = .current, weekCount: Int = Self.shownWeeks) {
        let weekCount = max(1, weekCount)
        self.weekCount = weekCount
        let today: Date = calendar.startOfDay(for: now)
        let thisWeek: Date = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        let first: Date = calendar.date(byAdding: .day, value: -7 * (weekCount - 1), to: thisWeek) ?? thisWeek

        // Each day counted from the first in the calendar, so the days the
        // clocks change on are neither skipped nor doubled.
        var starts: [Date] = []
        var costs: [Double?] = []
        for index in 0..<(weekCount * 7) {
            guard let date = calendar.date(byAdding: .day, value: index, to: first) else { break }
            let start: Date = calendar.startOfDay(for: date)
            starts.append(start)
            costs.append(start > today ? nil : totals[CostLedger.key(for: start, calendar: calendar)]?.cost)
        }

        let positive: [Double] = costs.compactMap { $0 }.filter { $0 > 0 }.sorted()
        let thresholds: [Double] = positive.isEmpty ? [] : [0.25, 0.5, 0.75].map { Self.quantile($0, of: positive) }
        self.thresholds = thresholds
        var days: [Day] = []
        for (index, start) in starts.enumerated() {
            let kind: Kind
            if start > today {
                kind = .future
            } else if let cost = costs[index] {
                kind = cost > 0 ? .active(level: Self.level(of: cost, thresholds: thresholds, highest: positive.last)) : .idle
            } else {
                kind = .unknown
            }
            days.append(Day(start: start, column: index / 7, row: index % 7, cost: costs[index], kind: kind))
        }
        self.days = days

        knownDays = days.filter { $0.cost != nil }.count
        activeDays = days.filter(\.isActive).count
        mostExpensive = days.filter(\.isActive).max { ($0.cost ?? 0) < ($1.cost ?? 0) }
        // From all of the ledger's days, not only those shown.
        if let first = totals.keys.min(), let since = CostLedger.date(for: first, calendar: calendar) {
            total = Total(cost: totals.values.reduce(0) { $0 + $1.cost }, since: since)
        } else {
            total = nil
        }

        // A day without a cost ends a streak, and so does one the ledger
        // doesn't know: it can't tell whether Claude Code ran on it.
        var run = 0
        var longest = 0
        for day in days where day.kind != .future {
            run = day.isActive ? run + 1 : 0
            longest = max(longest, run)
        }
        longestStreak = longest
        var index: Int = days.lastIndex { $0.kind != .future } ?? -1
        if index >= 0, !days[index].isActive {
            index -= 1
        }
        var current = 0
        while index >= 0, days[index].isActive {
            current += 1
            index -= 1
        }
        currentStreak = current

        var months: [MonthLabel] = []
        for day in days where calendar.component(.day, from: day.start) == 1 {
            months.append(MonthLabel(column: day.column, month: day.start))
        }
        // The month the calendar starts in, unless the next name would crowd it.
        if let firstDay = days.first, (months.first?.column ?? weekCount) >= Self.monthLabelColumns {
            months.insert(MonthLabel(column: 0, month: firstDay.start), at: 0)
        }
        self.months = months
        weekdays = Self.weekdayLabels(firstWeekday: calendar.firstWeekday)
    }

    /// Step 1 up to the first quartile, 2 up to the median, 3 up to the third
    /// quartile, 4 above it. The most expensive day always takes step 4, so
    /// a single day, or days that all cost the same, don't show faintest.
    static func level(of cost: Double, thresholds: [Double], highest: Double?) -> Int {
        if let highest, cost >= highest { return 4 }
        return 1 + thresholds.filter { cost > $0 }.count
    }

    /// Between the two nearest of the sorted values, like QUARTILE.INC in
    /// spreadsheets; 0 without values.
    static func quantile(_ fraction: Double, of sorted: [Double]) -> Double {
        guard !sorted.isEmpty else { return 0 }
        let position = min(max(fraction, 0), 1) * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, sorted.count - 1)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
    }

    /// Monday, Wednesday and Friday fall on every other row where weeks
    /// start on Saturday, Sunday or Monday; for other first weekdays the
    /// first, third and fifth rows are named.
    static func weekdayLabels(firstWeekday: Int) -> [WeekdayLabel] {
        let monday = (9 - firstWeekday) % 7
        let rows = monday <= 2 ? [monday, monday + 2, monday + 4] : [0, 2, 4]
        return rows.map { WeekdayLabel(row: $0, weekday: (firstWeekday - 1 + $0) % 7 + 1) }
    }

    /// "12 Tage", "1 Tag", with the plural of the language.
    static func dayCountText(_ count: Int, locale: Locale = .current) -> String {
        Duration.seconds(Double(max(0, count)) * 86_400).formatted(
            .units(allowed: [.days], width: .wide, maximumUnitCount: 1).locale(locale)
        )
    }

    /// The total's first day, like "2. Feb.", with its year where that isn't
    /// the year of `now`: "28. Okt. 2025". In the calendar and its time
    /// zone, where the day's start is midnight.
    static func sinceText(_ since: Date, now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        if !calendar.isDate(since, equalTo: now, toGranularity: .year) {
            style = style.year()
        }
        return since.formatted(style)
    }
}
