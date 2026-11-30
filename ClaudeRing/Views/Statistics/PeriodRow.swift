import SwiftUI

/// A month's or week's line in a `Grid`: its name with a tag, its cost as a
/// bar next to the highest one shown, its tokens and its cost.
struct PeriodRow: View {
    let name: Text
    let period: CostLedger.Period
    /// The running month or week says "bisher" instead of "unvollständig".
    let isCurrent: Bool
    /// The highest cost of the periods shown, where the bar is full.
    let highest: Double

    var body: some View {
        GridRow {
            HStack(spacing: 6) {
                name
                if isCurrent {
                    PeriodTag(text: "bisher")
                } else if !period.isComplete {
                    PeriodTag(text: "unvollständig")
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
        }
        .accessibilityElement(children: .combine)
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
