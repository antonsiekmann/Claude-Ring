import SwiftUI

/// The period's sessions: how many, what one cost on average, what subagents
/// caused, and the most expensive ones with their project, time and model.
struct SessionsSection: View {
    let statistics: TokenStatistics

    var body: some View {
        StatisticsCard("Sitzungen") {
            Text(summary)
                .font(.callout)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(statistics.topSessions) { session in
                    GridRow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.project)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(verbatim: "\(Self.period(of: session)) · \(session.model)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(Text(session.tokens, format: .number.notation(.compactName))) Tokens")
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(session.cost, format: .currency(code: "USD"))
                            .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.callout)
            .monospacedDigit()
            Text("Die teuersten Sitzungen, Subagenten eingerechnet.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        let money = { (value: Double) in value.formatted(.currency(code: "USD")) }
        let count = statistics.sessionCount
        var text = count == 1
            ? String(localized: "1 Sitzung in 30 Tagen, \(money(statistics.cost)) insgesamt.")
            : String(localized: "\(count) Sitzungen in 30 Tagen, im Schnitt \(money(statistics.cost / Double(max(count, 1)))) pro Sitzung.")
        if statistics.subagentCost > 0, statistics.cost > 0 {
            let share = (statistics.subagentCost / statistics.cost).formatted(.percent.precision(.fractionLength(0)))
            text += " " + String(localized: "Subagenten verursachten \(share) der Kosten.")
        }
        return text
    }

    /// Like "Mo., 24. Nov., 14:05–16:40"; the shared parts appear once.
    private static func period(of session: TokenStatistics.SessionCost) -> String {
        (session.start..<max(session.start, session.end))
            .formatted(.interval.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}
