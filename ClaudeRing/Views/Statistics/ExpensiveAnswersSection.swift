import SwiftUI

/// The period's most expensive answers: how many answers there were and what
/// one cost on average, why an answer gets expensive, and the five most
/// expensive ones with their time, project, model and cost. A row's tooltip
/// splits its cost by kind of token; its context menu shows the session's
/// transcript in Finder.
struct ExpensiveAnswersSection: View {
    let answers: ExpensiveAnswers
    /// Claude Code's projects folder, where the transcripts are looked for;
    /// nil leaves the context menu out.
    var projects: URL?
    /// The days of the period the answers are from.
    var dayCount = TokenStatistics.dayCount
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        StatisticsCard(.expensiveAnswers) {
            HStack(alignment: .firstTextBaseline, spacing: 28) {
                StatFigure(value: Text(answers.count, format: .number), label: "Antworten in \(dayCount) Tagen")
                StatFigure(
                    value: Text(answers.averageCost.map { ExpensiveAnswers.costText($0, locale: locale) } ?? "–"),
                    label: "im Schnitt pro Antwort"
                )
                Spacer(minLength: 0)
            }
            // A word joiner keeps the command in one piece: lines may break after a slash.
            Text("Für jede Antwort liest das Modell die ganze bisherige Unterhaltung noch einmal, meist aus dem Cache. Darum steigt der Preis pro Antwort, je länger die Unterhaltung wird; „\(Text(verbatim: "/\u{2060}compact"))“ oder eine neue Sitzung setzen ihn zurück.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(answers.top) { answer in
                    let record = answer.record
                    // Looked up whenever the card is drawn, like the sessions'
                    // transcripts: Claude Code deletes old ones.
                    let transcript = projects.flatMap { folder in
                        record.sessionID.flatMap { SessionTranscript.url(ofSession: $0, projectKey: record.projectKey, in: folder) }
                    }
                    GridRow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(answer.project)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            HStack(spacing: 6) {
                                Text(verbatim: ExpensiveAnswers.subtitle(of: answer, calendar: calendar, locale: locale))
                                    .lineLimit(1)
                                if record.isEstimate {
                                    EstimateTag()
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(Text(record.counts.total, format: .number.notation(.compactName))) Tokens")
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(ExpensiveAnswers.costText(record.cost, locale: locale))
                            .gridColumnAlignment(.trailing)
                    }
                    // A right click anywhere on the row, not just on its text.
                    .contentShape(.rect)
                    .help(ExpensiveAnswers.details(of: answer, locale: locale))
                    .contextMenu {
                        RevealTranscriptButton(transcript: transcript)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.callout)
            .monospacedDigit()
        }
    }
}

/// Marks an answer at an estimated price the way the models card marks a
/// model. A view of its own, as a view built by a method with an opaque
/// result crashed SwiftUI inside grid rows.
private struct EstimateTag: View {
    var body: some View {
        Text("geschätzt")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(.fill.tertiary, in: Capsule())
            .fixedSize()
            .help(ExpensiveAnswers.estimateNote)
    }
}
