import SwiftUI

/// A month's or week's line in a `Grid`: its name with a tag, its cost as a
/// bar next to the highest one shown, its tokens and its cost, for a week
/// also its change against the week before.
struct PeriodRow: View {
    let name: Text
    let period: CostLedger.Period
    /// The running month or week says "bisher" instead of "unvollständig".
    let isCurrent: Bool
    /// The highest cost of the periods shown, where the bar is full.
    let highest: Double
    /// The running month's total at the pace so far, shown below its name;
    /// nil for every other row.
    var projection: Double?
    /// A week's change against the week before, small after its cost; nil
    /// leaves the cell out, and a grid without any gets no column for it.
    var comparison: WeekComparison?
    @Environment(\.calendar) private var calendar

    /// The running month or week says "bisher", one the ledger doesn't know
    /// in full "unvollständig".
    private var tag: LocalizedStringKey? {
        if isCurrent {
            return "bisher"
        }
        return period.isComplete ? nil : "unvollständig"
    }

    var body: some View {
        GridRow {
            VStack(alignment: .leading, spacing: 1) {
                PeriodName(name: name, tag: tag)
                if let projection {
                    Text("Hochgerechnet: etwa \(projection, format: MonthProjection.style)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ShareBar(fraction: highest > 0 ? period.cost / highest : 0, color: StatisticsPalette.accent)
                .frame(width: 80)
            Text("\(Text(period.tokens, format: .number.notation(.compactName))) Tokens")
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.trailing)
            Text(period.cost, format: .currency(code: "USD"))
                .gridColumnAlignment(.trailing)
            if let comparison {
                let help = comparison.weekHelp(calendar: calendar)
                Text(comparison.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .gridColumnAlignment(.trailing)
                    .help(help)
                    .accessibilityLabel(Text(verbatim: "\(comparison.text), \(help)"))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A period's name with its tag after it, or below it where the row is too
/// narrow for both, as for a week across two months next to the weeks'
/// changes at the window's minimum width.
private struct PeriodName: View {
    let name: Text
    let tag: LocalizedStringKey?

    var body: some View {
        if let tag {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    name
                    PeriodTag(text: tag)
                }
                VStack(alignment: .leading, spacing: 2) {
                    name
                    PeriodTag(text: tag)
                }
            }
        } else {
            name
        }
    }
}

/// A small capsule after a period's name. A view of its own: built by a
/// method with an opaque result inside the rows, it crashed SwiftUI.
private struct PeriodTag: View {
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
