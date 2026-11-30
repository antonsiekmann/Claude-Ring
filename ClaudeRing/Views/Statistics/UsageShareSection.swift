import SwiftUI

/// Projects or models by cost: their share as a bar and in percent, their
/// tokens and their cost. The tooltip of a row has the details.
struct UsageShareSection: View {
    let title: LocalizedStringKey
    let entries: [UsageShare]
    /// A model's color in the daily chart; projects all share one.
    var color: (UsageShare) -> Color = { _ in StatisticsPalette.accent }
    /// Puts a dot in the entry's color before its name, to find it in the chart.
    var showsColors = false

    var body: some View {
        StatisticsCard(title) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(entries) { entry in
                    GridRow {
                        HStack(spacing: 6) {
                            if showsColors {
                                Circle()
                                    .fill(color(entry))
                                    .frame(width: 8, height: 8)
                            }
                            Text(entry.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if entry.includesEstimates && !entry.isRemainder && showsColors {
                                Text("geschätzt")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(.fill.tertiary, in: Capsule())
                                    .fixedSize()
                                    .help("Enthält geschätzte Preise für unbekannte Modelle.")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ShareBar(fraction: entry.share, color: color(entry))
                            .frame(width: 80)
                        Text(Self.percent(entry.share))
                            .gridColumnAlignment(.trailing)
                        Text("\(Text(entry.counts.total, format: .number.notation(.compactName))) Tokens")
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(entry.cost, format: .currency(code: "USD"))
                            .gridColumnAlignment(.trailing)
                    }
                    .foregroundStyle(entry.isRemainder ? .secondary : .primary)
                    .help(Self.details(entry))
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.callout)
            .monospacedDigit()
        }
    }

    /// Whole percent, one decimal below one percent, so small shares don't read as nothing.
    private static func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(share < 0.01 ? 1 : 0)))
    }

    /// The tooltip: the project's folder and the tokens by kind.
    private static func details(_ entry: UsageShare) -> String {
        let counts = entry.counts
        let tokens = { (value: Int) in value.formatted(.number.notation(.compactName)) }
        let lines = [
            entry.path,
            String(localized: "Eingabe \(tokens(counts.input)) · Ausgabe \(tokens(counts.output)) · Cache schreiben \(tokens(counts.cacheWrite)) · Cache lesen \(tokens(counts.cacheRead))"),
        ]
        return lines.compactMap(\.self).joined(separator: "\n")
    }
}
