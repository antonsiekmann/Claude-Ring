import SwiftUI

/// Claude Code's last calendar weeks from the daily totals Claude Ring
/// keeps, like the months card: the cost at API prices and the tokens, the
/// current week so far, and each week's change against the week before.
struct WeeksSection: View {
    /// The latest first.
    let weeks: [CostLedger.Week]
    /// Each week's change against the week before, by the week's start; a
    /// week without one shows none.
    var comparisons: [Date: WeekComparison] = [:]
    /// Which week is the running one; fixed in snapshot tests.
    var now: Date = .now
    @Environment(\.calendar) private var calendar

    /// Two months of weeks; the months card looks further back.
    private static let limit = 8

    var body: some View {
        let shown = Array(weeks.prefix(Self.limit))
        let highest = shown.map(\.cost).max() ?? 0
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        StatisticsCard("Wochen") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(shown) { week in
                    PeriodRow(name: Text(Self.name(of: week.start, calendar: calendar)), period: week,
                              isCurrent: week.start == thisWeek, highest: highest, comparison: comparisons[week.start])
                }
            }
            .font(.callout)
            .monospacedDigit()
        }
    }

    /// Like "KW 48 · 23.–29. Nov.": the calendar's number of the week that
    /// begins at `start`, and its first and last day. Formatted in the
    /// calendar's time zone, where the start is midnight.
    static func name(of start: Date, calendar: Calendar) -> String {
        let number = calendar.component(.weekOfYear, from: start)
        let last = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let days = (start..<last).formatted(
            Date.IntervalFormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        )
        return String(localized: "KW \(number) · \(days)")
    }
}
