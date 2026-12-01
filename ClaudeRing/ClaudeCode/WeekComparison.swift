import Foundation

/// Claude Code's cost against the same span a week earlier: in the tooltip
/// of the popover's week row, and for each week of the statistics' weeks
/// card; for each month of the months card, against the month before.
/// Pure, so it is easy to test.
struct WeekComparison: Equatable, Sendable {
    /// What the cost is compared with: the week before, or the month before.
    enum Period: Equatable, Sendable {
        case week
        case month
    }

    /// What the span a week or month earlier cost, in US dollars at API list prices.
    let previousCost: Double
    /// The change as a fraction: 0.23 for 23 % more, -0.12 for 12 % less.
    let change: Double
    /// For a week or month still running: the moment a week or month
    /// earlier up to which the one before counts. Nil where all of it counts.
    let until: Date?
    let period: Period

    /// Less than a cent counts as no cost: it shows as "0,00 $", and any
    /// week or month after it would be a rise of thousands of percent.
    static let minimumCost = 0.01

    /// Nil when the span a week or month earlier cost nothing to compare with.
    init?(cost: Double, previousCost: Double, until: Date? = nil, period: Period = .week) {
        guard previousCost >= Self.minimumCost, previousCost.isFinite, cost.isFinite else { return nil }
        self.previousCost = previousCost
        change = (cost - previousCost) / previousCost
        self.until = until
        self.period = period
    }

    // MARK: - Texts

    /// "+23 %" or "−12 %".
    var text: String { Self.text(change) }

    /// Whole percent, rounded half away from zero, with a minus sign as wide
    /// as the plus (many locales write a hyphen). A change that rounds to
    /// nothing reads "±0 %", never "−0 %".
    static func text(_ change: Double, locale: Locale = .current) -> String {
        let percent = (change * 100).rounded()
        let magnitude = (abs(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
        if percent > 0 {
            return "+" + magnitude
        }
        if percent < 0 {
            return "\u{2212}" + magnitude
        }
        return "±" + magnitude
    }

    /// The tooltip of a change in the weeks or months card: "Vorwoche:
    /// 335,20 $", or for the running week, like the popover's week row,
    /// "Vorwoche bis zu diesem Zeitpunkt: 120,00 $"; for a month the same
    /// with "Vormonat".
    var help: String {
        let amount = previousCost.formatted(.currency(code: "USD"))
        switch period {
        case .week:
            return until == nil
                ? String(localized: "Vorwoche: \(amount)")
                : String(localized: "Vorwoche bis zu diesem Zeitpunkt: \(amount)")
        case .month:
            return until == nil
                ? String(localized: "Vormonat: \(amount)")
                : String(localized: "Vormonat bis zu diesem Zeitpunkt: \(amount)")
        }
    }

    // MARK: - Spans

    /// For the popover's week row, which runs from `start` up to `now`: the
    /// same span a week earlier, from 7 days before its start up to, not
    /// including, 7 days before now. For the last 7 days that is the 7 days
    /// before them. Counted in hours like the limit's window, so both spans
    /// are equally long across a clock change.
    static func previousSpan(start: Date, now: Date) -> Range<Date> {
        let week: TimeInterval = 7 * 86_400
        return start.addingTimeInterval(-week)..<max(start, now).addingTimeInterval(-week)
    }
}

extension CostLedger {
    /// Each week's change against the week before, by the week's start, for
    /// the weeks card. The running week compares with the week before up to
    /// the same moment: its whole days from the ledger, and the day of that
    /// moment from the answers, which `costBetween` tells. The ledger knows
    /// only whole days, and today so far against all of the same weekday a
    /// week earlier would read as a steep drop every morning.
    /// Without `costBetween` the running week has no comparison. Left out for
    /// a week the ledger doesn't know in full, and where the days to compare
    /// with aren't all known or cost nothing. The days are counted in the
    /// calendar, so a week with a clock change has seven like any other.
    func weekComparisons(now: Date = .now, calendar: Calendar = .current,
                         costBetween: ((Range<Date>) -> Double)? = nil) -> [Date: WeekComparison] {
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return [:] }
        var comparisons: [Date: WeekComparison] = [:]
        for week in weeks(now: now, calendar: calendar) where week.isComplete {
            guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: week.start),
                  let next = calendar.date(byAdding: .weekOfYear, value: 1, to: week.start)
            else { continue }
            let length = calendar.dateComponents([.day], from: week.start, to: next).day ?? 0
            // The whole week, or the running one's days so far: all of them
            // must be known a week earlier.
            let count = min(length, calendar.dateComponents([.day], from: week.start, to: tomorrow).day ?? 0)
            guard count > 0, let earlier = cost(ofDays: count, from: previous, calendar: calendar) else { continue }
            let comparison: WeekComparison?
            if now < next {
                // The whole days before from the ledger, like the week's own
                // row, which keeps them after Claude Code deleted the
                // transcripts; only the day of the same moment from the answers.
                guard let costBetween, let sameMoment = calendar.date(byAdding: .weekOfYear, value: -1, to: now),
                      let wholeDays = cost(ofDays: count - 1, from: previous, calendar: calendar)
                else { continue }
                let dayStart = calendar.startOfDay(for: sameMoment)
                comparison = WeekComparison(cost: week.cost, previousCost: wholeDays + costBetween(dayStart..<max(dayStart, sameMoment)),
                                            until: sameMoment)
            } else {
                comparison = WeekComparison(cost: week.cost, previousCost: earlier)
            }
            comparisons[week.start] = comparison
        }
        return comparisons
    }

    /// Each month's change against the month before, by the month's start,
    /// for the months card. A month that is over compares with all of the
    /// month before, whatever their lengths. The running month compares with
    /// the month before up to the same day of the month and time of day,
    /// like the running week: the whole days from the ledger, the day of that
    /// moment from the answers, which `costBetween` tells. A month back is
    /// about where Claude Code deletes its transcripts, so this needs answers
    /// that still know all of that day. On a day the month before doesn't
    /// have, as February has no 30th, the running month compares with all of
    /// it, from the ledger alone. Left out for a month the ledger doesn't
    /// know in full, and where the days to compare with aren't all known or
    /// cost nothing.
    func monthComparisons(now: Date = .now, calendar: Calendar = .current,
                          costBetween: ((Range<Date>) -> Double)? = nil) -> [Date: WeekComparison] {
        let today = calendar.startOfDay(for: now)
        var comparisons: [Date: WeekComparison] = [:]
        for month in months(now: now, calendar: calendar) where month.isComplete {
            guard let previous = calendar.date(byAdding: .month, value: -1, to: month.start),
                  let next = calendar.date(byAdding: .month, value: 1, to: month.start),
                  let length = calendar.dateComponents([.day], from: previous, to: month.start).day,
                  // Today's day of the month, counted from 0.
                  let elapsed = calendar.dateComponents([.day], from: month.start, to: today).day, elapsed >= 0
            else { continue }
            if now >= next || elapsed >= length {
                // Over, or on a day the month before doesn't have: all of it.
                guard let earlier = cost(ofDays: length, from: previous, calendar: calendar) else { continue }
                comparisons[month.start] = WeekComparison(cost: month.cost, previousCost: earlier, period: .month)
                continue
            }
            // The whole days from the ledger, which keeps them after Claude
            // Code deleted the transcripts; only the day of the same moment
            // from the answers.
            guard let costBetween, let sameMoment = calendar.date(byAdding: .month, value: -1, to: now),
                  let wholeDays = cost(ofDays: elapsed, from: previous, calendar: calendar)
            else { continue }
            let dayStart = calendar.startOfDay(for: sameMoment)
            guard answersKnowAll(ofDay: dayStart, costBetween: costBetween, calendar: calendar) else { continue }
            comparisons[month.start] = WeekComparison(
                cost: month.cost, previousCost: wholeDays + costBetween(dayStart..<max(dayStart, sameMoment)), until: sameMoment,
                period: .month
            )
        }
        return comparisons
    }

    /// Whether the answers `costBetween` sums know the day from `start` on
    /// as fully as the ledger does: not a day the ledger doesn't know, nor
    /// one whose transcripts Claude Code has deleted in part since.
    private func answersKnowAll(ofDay start: Date, costBetween: (Range<Date>) -> Double, calendar: Calendar) -> Bool {
        guard let known = days[Self.key(for: start, calendar: calendar)],
              let end = calendar.date(byAdding: .day, value: 1, to: start)
        else { return false }
        // Less than a cent apart counts as the same: sums in another order
        // may differ in their last digits.
        return costBetween(start..<end) > known.cost - WeekComparison.minimumCost
    }

    /// What `count` days from `start` on cost; nil unless the ledger knows
    /// every one.
    private func cost(ofDays count: Int, from start: Date, calendar: Calendar) -> Double? {
        var cost = 0.0
        for offset in 0..<count {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                  let known = days[Self.key(for: day, calendar: calendar)]
            else { return nil }
            cost += known.cost
        }
        return cost
    }
}
