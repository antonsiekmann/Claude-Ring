import Foundation

/// Claude Code's cost against the same span a week earlier: in the tooltip
/// of the popover's week row, and for each week of the statistics' weeks
/// card. Pure, so it is easy to test.
struct WeekComparison: Equatable, Sendable {
    /// What the span a week earlier cost, in US dollars at API list prices.
    let previousCost: Double
    /// The change as a fraction: 0.23 for 23 % more, -0.12 for 12 % less.
    let change: Double
    /// For a week still running: the moment a week earlier up to which the
    /// week before counts. Nil for a whole week.
    let until: Date?

    /// Less than a cent counts as no cost: it shows as "0,00 $", and any
    /// week after it would be a rise of thousands of percent.
    static let minimumCost = 0.01

    /// Nil when the span a week earlier cost nothing to compare with.
    init?(cost: Double, previousCost: Double, until: Date? = nil) {
        guard previousCost >= Self.minimumCost, previousCost.isFinite, cost.isFinite else { return nil }
        self.previousCost = previousCost
        change = (cost - previousCost) / previousCost
        self.until = until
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

    /// The tooltip of a week's change in the weeks card: "Vorwoche: 335,20 $",
    /// or for the running week, like the popover's week row, "Vorwoche bis
    /// zu diesem Zeitpunkt: 120,00 $".
    var weekHelp: String {
        let amount = previousCost.formatted(.currency(code: "USD"))
        return until == nil
            ? String(localized: "Vorwoche: \(amount)")
            : String(localized: "Vorwoche bis zu diesem Zeitpunkt: \(amount)")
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
