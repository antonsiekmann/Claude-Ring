import SwiftUI

/// The period's sessions: how many, what one cost on average, what subagents
/// caused, and the most expensive ones with their project, time and model.
/// A click on a row shows the session's course in a popover; the row's
/// context menu does too, and shows the session's transcript in Finder.
struct SessionsSection: View {
    let statistics: TokenStatistics
    /// The answers behind the statistics, only the chosen project's, which a
    /// session's course is taken from; nil leaves the course out.
    var records: [TokenUsageRecord]?
    /// Claude Code's projects folder, where the transcripts are looked for;
    /// nil leaves the transcript out of the context menu.
    var projects: URL?
    /// The session whose course shows beside its row.
    @State private var shownSession: String?

    var body: some View {
        // Read here, not only in the popover's binding, which SwiftUI calls
        // outside the body: a click must draw the card again to open it.
        let shown = shownSession
        StatisticsCard(.sessions) {
            Text(Self.summary(of: statistics))
                .font(.callout)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(statistics.topSessions) { session in
                    // Five lookups, made whenever the card is drawn instead
                    // of remembered as in the popover: Claude Code deletes
                    // transcripts after 30 days, about the age of the oldest
                    // sessions here.
                    let transcript = projects.flatMap {
                        SessionTranscript.url(ofSession: session.id, projectKey: session.projectKey, in: $0)
                    }
                    let showCourse: (() -> Void)? = records == nil ? nil : { shownSession = session.id }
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
                        .modifier(ShowCourseByVoiceOver(action: showCourse))
                        // On one cell only: a grid row hands its modifiers to
                        // each cell, which would open a popover for each.
                        .popover(isPresented: isShowingCourse(of: session, shown: shown)) {
                            if let records {
                                SessionCoursePopover(records: records, session: session, statistics: statistics)
                            }
                        }
                        Text("\(Text(session.tokens, format: .number.notation(.compactName))) Tokens")
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                        Text(session.cost, format: .currency(code: "USD"))
                            .gridColumnAlignment(.trailing)
                    }
                    // A click or a right click anywhere on the row, not just on its text.
                    .contentShape(.rect)
                    .modifier(ShowCourseOnClick(action: showCourse))
                    .contextMenu {
                        if let showCourse {
                            Button("Verlauf zeigen", systemImage: "chart.bar.xaxis", action: showCourse)
                        }
                        RevealTranscriptButton(transcript: transcript)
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
        .onChange(of: statistics.topSessions.map(\.id)) { _, ids in
            // A row that drops out after a scan takes its popover along; it
            // doesn't open again by itself when the session comes back.
            if let shown = shownSession, !ids.contains(shown) {
                shownSession = nil
            }
        }
    }

    /// "12 Sitzungen in 7 Tagen, im Schnitt 4,10 $ pro Sitzung.", then what
    /// subagents caused, if anything.
    nonisolated static func summary(of statistics: TokenStatistics) -> String {
        let money = { (value: Double) in value.formatted(.currency(code: "USD")) }
        let count = statistics.sessionCount
        let days = statistics.days.count
        var text = count == 1
            ? String(localized: "1 Sitzung in \(days) Tagen, \(money(statistics.cost)) insgesamt.")
            : String(localized: "\(count) Sitzungen in \(days) Tagen, im Schnitt \(money(statistics.cost / Double(max(count, 1)))) pro Sitzung.")
        if statistics.subagentCost > 0, statistics.cost > 0 {
            let share = (statistics.subagentCost / statistics.cost).formatted(.percent.precision(.fractionLength(0)))
            text += " " + String(localized: "Subagenten verursachten \(share) der Kosten.")
        }
        return text
    }

    /// Whether the session's course shows, from `shown` as the body read it.
    /// Closing its popover forgets it, unless a click on another row has
    /// chosen that one meanwhile.
    private func isShowingCourse(of session: TokenStatistics.SessionCost, shown: String?) -> Binding<Bool> {
        Binding(
            get: { shown == session.id },
            set: { isShown in
                if isShown {
                    shownSession = session.id
                } else if shownSession == session.id {
                    shownSession = nil
                }
            }
        )
    }

    /// Like "Mo., 24. Nov., 14:05–16:40"; the shared parts appear once.
    static func period(of session: TokenStatistics.SessionCost) -> String {
        (session.start..<max(session.start, session.end))
            .formatted(.interval.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}

/// Picks the session's answers when its popover shows, not with every
/// redraw of the card.
private struct SessionCoursePopover: View {
    let records: [TokenUsageRecord]
    let session: TokenStatistics.SessionCost
    let statistics: TokenStatistics

    var body: some View {
        SessionCourseView(course: SessionCourse(records: records, session: session.id, statistics: statistics), session: session)
    }
}

/// A click anywhere on a cell of the row shows the session's course; the
/// pointer and the tooltip tell that it can.
private struct ShowCourseOnClick: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content
                .onTapGesture(perform: action)
                .pointerStyle(.link)
                .help("Ein Klick zeigt den Verlauf der Sitzung.")
        } else {
            content
        }
    }
}

/// The row's first cell shows the course for VoiceOver.
private struct ShowCourseByVoiceOver: ViewModifier {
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
