import SwiftUI

/// What the 30 days' tokens would have cost if every answer had used one
/// model, below what they cost with the models actually used. A mark on each
/// model's bar shows where the actual cost ends, like the pace mark in the
/// popover: a bar reaching past it would have cost more.
struct WhatIfSection: View {
    let comparison: ModelComparison

    /// The actual cost's bar and the marks share a color, which ties them together.
    private static let actualColor = Color.primary.opacity(0.55)

    var body: some View {
        let highest = comparison.highestCost
        let actualFraction = highest > 0 ? comparison.actualCost / highest : 0
        StatisticsCard("Was wäre, wenn …") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                GridRow {
                    Text("Tatsächlich")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ShareBar(fraction: actualFraction, color: Self.actualColor)
                        .frame(width: 80)
                    Text(comparison.actualCost, format: .currency(code: "USD"))
                        .gridColumnAlignment(.trailing)
                }
                .fontWeight(.semibold)
                .help("Mit den Modellen, die Claude Code tatsächlich genutzt hat")
                .accessibilityElement(children: .combine)

                ForEach(comparison.alternatives) { alternative in
                    GridRow {
                        Text(alternative.name)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        MarkedShareBar(
                            fraction: highest > 0 ? alternative.cost / highest : 0, mark: actualFraction, markColor: Self.actualColor
                        )
                        .frame(width: 80)
                        Text(alternative.cost, format: .currency(code: "USD"))
                            .gridColumnAlignment(.trailing)
                        Text(ModelComparison.signedCost(alternative.difference))
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                    }
                    .help(ModelComparison.relation(of: alternative.cost, toActual: comparison.actualCost) ?? "")
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.callout)
            .monospacedDigit()
            Text("Was dieselben Tokens zu API-Listenpreisen gekostet hätten, wenn jede Antwort das jeweilige Modell genutzt hätte, ohne die Aufpreise für Fast-Modus und US-Inferenz. Mit einem anderen Modell wären die Antworten natürlich andere gewesen.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A share bar with a thin mark across it. A view of its own, as a view
/// built by a method with an opaque result crashed SwiftUI inside grid rows.
private struct MarkedShareBar: View {
    let fraction: Double
    /// Where the mark sits, as a part of the bar's length.
    let mark: Double
    let markColor: Color

    var body: some View {
        ShareBar(fraction: fraction, color: StatisticsPalette.accent)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(markColor)
                        .frame(width: 2, height: proxy.size.height + 6)
                        .offset(x: proxy.size.width * min(max(mark, 0), 1) - 1, y: -3)
                }
            }
            .accessibilityHidden(true)
    }
}
