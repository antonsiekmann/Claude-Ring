import SwiftUI

/// Projects or models by cost: their share as a bar and in percent, their
/// tokens and their cost. The tooltip of a row has the details.
struct UsageShareSection: View {
    /// What a click on a row does, such as showing only that project.
    struct Choice {
        /// The entries that can be chosen; the other rows stay plain.
        let ids: Set<String>
        /// The last line of a row's tooltip, which tells what a click does.
        let help: String
        let action: (UsageShare) -> Void
    }

    /// Projects, models or branches, which gives the card its title.
    let card: StatisticsCardID
    let entries: [UsageShare]
    /// A model's color in the daily chart; projects all share one.
    var color: (UsageShare) -> Color = { _ in StatisticsPalette.accent }
    /// Puts a dot in the entry's color before its name, to find it in the chart.
    var showsColors = false
    /// Nil leaves all rows plain.
    var choice: Choice?
    /// One more line in the tooltip of an entry's row, by the entry's id,
    /// such as what a project used of its monthly budget.
    var extraHelp: [String: String] = [:]
    /// Short notes below the rows, such as how an entry is counted.
    var notes: [Text] = []

    var body: some View {
        StatisticsCard(card) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(entries) { entry in
                    let choose = action(for: entry)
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
                        // A grid row hands its modifiers to each cell, so the name
                        // combines its dot and tag here and carries the click
                        // for VoiceOver alone, not once per cell.
                        .accessibilityElement(children: .combine)
                        .modifier(ChooseByVoiceOver(action: choose))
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
                    .help(Self.details(entry, extra: extraHelp[entry.id], clickHelp: choose == nil ? nil : choice?.help))
                    .modifier(ChooseOnClick(action: choose))
                }
            }
            .font(.callout)
            .monospacedDigit()
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(notes.indices, id: \.self) { index in
                        notes[index]
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// What a click on the entry's row does; nil for a plain row.
    private func action(for entry: UsageShare) -> (() -> Void)? {
        guard let choice, choice.ids.contains(entry.id) else { return nil }
        return { choice.action(entry) }
    }

    /// Whole percent, one decimal below one percent, so small shares don't read as nothing.
    private static func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(share < 0.01 ? 1 : 0)))
    }

    /// The tooltip: the project's folder, the tokens by kind, an `extra`
    /// line and what a click does.
    private static func details(_ entry: UsageShare, extra: String?, clickHelp: String?) -> String {
        let counts = entry.counts
        let tokens = { (value: Int) in value.formatted(.number.notation(.compactName)) }
        let lines = [
            entry.path,
            String(localized: "Eingabe \(tokens(counts.input)) · Ausgabe \(tokens(counts.output)) · Cache schreiben \(tokens(counts.cacheWrite)) · Cache lesen \(tokens(counts.cacheRead))"),
            extra,
            clickHelp,
        ]
        return lines.compactMap(\.self).joined(separator: "\n")
    }
}

/// A click anywhere on a cell of the row chooses its entry; the pointer
/// shows that it can.
private struct ChooseOnClick: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content
                .contentShape(.rect)
                .onTapGesture(perform: action)
                .pointerStyle(.link)
        } else {
            content
        }
    }
}

/// The row's name acts as a button for VoiceOver.
private struct ChooseByVoiceOver: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, action)
        } else {
            content
        }
    }
}
