import SwiftUI

/// Claude Code's months from the daily totals Claude Ring keeps: the cost
/// at API prices and the tokens, the current month so far and, from its
/// third day, what it comes to at that pace, and each month's change
/// against the month before.
struct MonthsSection: View {
    /// The latest first.
    let months: [CostLedger.Month]
    let coveredSince: Date?
    /// Each month's change against the month before, by the month's start;
    /// a month without one shows none.
    var comparisons: [Date: WeekComparison] = [:]
    /// Saves the months as CSV.
    var export: () -> Void = {}
    /// Which month is the running one and how much of it has passed; fixed
    /// in snapshot tests.
    var now: Date = .now
    @Environment(\.calendar) private var calendar

    private static let limit = 12

    var body: some View {
        let shown = Array(months.prefix(Self.limit))
        let highest = shown.map(\.cost).max() ?? 0
        StatisticsCard(.months) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(shown) { month in
                    PeriodRow(name: Text(month.start, format: .dateTime.month(.wide).year()), period: month,
                              isCurrent: calendar.isDate(month.start, equalTo: now, toGranularity: .month), highest: highest,
                              projection: MonthProjection.cost(of: month, now: now, calendar: calendar),
                              comparison: comparisons[month.start])
                }
            }
            .font(.callout)
            .monospacedDigit()
            if let coveredSince {
                Text("Aus den Tagessummen, die Claude Ring seit dem \(coveredSince.formatted(date: .long, time: .omitted)) sammelt; Claude Code selbst löscht seine Protokolle nach einiger Zeit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Monate als CSV exportieren …", action: export)
                .disabled(months.isEmpty)
                .help("Kosten und Tokens jedes Monats als Tabelle sichern")
        }
    }
}
