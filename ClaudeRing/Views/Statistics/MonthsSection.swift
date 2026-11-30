import SwiftUI

/// Claude Code's months from the daily totals Claude Ring keeps: the cost
/// at API prices and the tokens, the current month so far.
struct MonthsSection: View {
    /// The latest first.
    let months: [CostLedger.Month]
    let coveredSince: Date?
    /// Saves the months as CSV.
    var export: () -> Void = {}
    @Environment(\.calendar) private var calendar

    private static let limit = 12

    var body: some View {
        let shown = Array(months.prefix(Self.limit))
        let highest = shown.map(\.cost).max() ?? 0
        StatisticsCard("Monate") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(shown) { month in
                    GridRow {
                        HStack(spacing: 6) {
                            Text(month.start, format: .dateTime.month(.wide).year())
                            if calendar.isDate(month.start, equalTo: .now, toGranularity: .month) {
                                MonthTag(text: "bisher")
                            } else if !month.isComplete {
                                MonthTag(text: "unvollständig")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ShareBar(fraction: highest > 0 ? month.cost / highest : 0, color: StatisticsPalette.accent)
                            .frame(width: 80)
                        Text("\(Text(month.tokens, format: .number.notation(.compactName))) Tokens")
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(month.cost, format: .currency(code: "USD"))
                            .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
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

/// A small capsule after a month's name. A view of its own: built by a
/// method with an opaque result inside the rows, it crashed SwiftUI.
private struct MonthTag: View {
    let text: LocalizedStringKey

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.fill.tertiary, in: Capsule())
            .fixedSize()
    }
}
