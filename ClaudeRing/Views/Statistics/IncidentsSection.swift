import SwiftUI

/// Claude's incidents of the last 30 days from status.claude.com: how many
/// there were, how long they lasted together and the longest, above the
/// incidents themselves, newest first, with impact, time, duration and the
/// parts of Claude they affected. A click on an incident opens it on the
/// status page. The card asks the page when it appears; the window asks
/// again when it comes to the front an hour later.
struct IncidentsSection: View {
    let store: IncidentHistoryStore
    @Environment(\.calendar) private var calendar
    /// All incidents instead of the newest; kept while the window is open.
    @State private var showsAll = false

    /// The newest show right away; a busy month has a few dozen incidents.
    static let rowLimit = 6

    var body: some View {
        StatisticsCard(.incidents) {
            // Spaced like the card's own rows. One view inside the card, so
            // that it also asks when the card is shown again after hiding.
            VStack(alignment: .leading, spacing: 12) {
                if let answer = store.answer {
                    let history = IncidentHistory(incidents: answer.incidents, now: answer.fetchedAt, calendar: calendar)
                    if history.incidents.isEmpty {
                        Text("Die Statusseite meldet für die letzten 30 Tage keine Störung.")
                            .font(.callout)
                    } else {
                        IncidentFigures(history: history)
                            .padding(.bottom, 4)
                        let shown: [IncidentHistory.Incident] = showsAll
                            ? history.incidents : Array(history.incidents.prefix(Self.rowLimit))
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(shown) { incident in
                                IncidentRow(incident: incident, now: history.now)
                            }
                        }
                        if history.incidents.count > Self.rowLimit {
                            let title: LocalizedStringKey = showsAll ? "Weniger zeigen" : "Alle \(history.incidents.count) zeigen"
                            Button(title) { showsAll.toggle() }
                                .buttonStyle(.link)
                                .font(.callout)
                        }
                    }
                    // Below the older answer, which stays.
                    if store.hasFailed {
                        UnreachableLine(store: store)
                    }
                    IncidentNotes(history: history, fetchedAt: answer.fetchedAt)
                } else if store.hasFailed && !store.isLoading {
                    UnreachableLine(store: store)
                } else {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Wird geladen …")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
            .onAppear { store.refreshIfStale() }
        }
    }
}

/// How many incidents, how long all of them together and the longest: in
/// one row where there is room, else two by two.
private struct IncidentFigures: View {
    let history: IncidentHistory

    var body: some View {
        let count = Text(history.incidents.count, format: .number)
        let total = Text(IncidentHistory.durationText(history.totalDuration))
        let longest = Text(history.longest.map { IncidentHistory.durationText($0.duration(until: history.now)) } ?? "–")
        // The longest incident's name, in English as Anthropic writes it.
        let longestName = history.longest?.name ?? ""
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 28) {
                StatFigure(value: count, label: "Störungen in 30 Tagen")
                StatFigure(value: total, label: "Dauer insgesamt")
                StatFigure(value: longest, label: "Längste Störung")
                    .help(longestName)
                Spacer(minLength: 0)
            }
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                GridRow {
                    StatFigure(value: count, label: "Störungen in 30 Tagen")
                    StatFigure(value: total, label: "Dauer insgesamt")
                }
                GridRow {
                    StatFigure(value: longest, label: "Längste Störung")
                        .help(longestName)
                }
            }
        }
    }
}

/// An incident with its impact as in the popover's note, its name, time and
/// the parts of Claude it affected, and on the right how long it lasted.
/// A click opens it on the status page.
private struct IncidentRow: View {
    let incident: IncidentHistory.Incident
    /// Where an incident still going on is measured to.
    let now: Date
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            openURL(incident.link)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // The caption names the impact for VoiceOver.
                Image(systemName: incident.impact.symbolName)
                    .foregroundStyle(incident.impact.color)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    // Anthropic writes the names in English only.
                    Text(verbatim: incident.name)
                    Group {
                        Text(verbatim: "\(incident.impact.impactLabel) · \(IncidentHistory.period(of: incident, calendar: calendar, locale: locale))")
                        if !incident.components.isEmpty {
                            Text("Betrifft \(incident.components.formatted(.list(type: .and).locale(locale)))")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                Text(IncidentHistory.durationText(incident.duration(until: now), locale: locale))
                    .monospacedDigit()
                    .fixedSize()
            }
            .font(.callout)
            // A click anywhere on the row, not just on its text.
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help("Ein Klick öffnet die Störung auf status.claude.com.")
    }
}

/// A quiet line when the page can't be reached, instead of the incidents or
/// below an older answer.
private struct UnreachableLine: View {
    let store: IncidentHistoryStore

    var body: some View {
        HStack(spacing: 8) {
            Text("Statusseite nicht erreichbar")
                .foregroundStyle(.secondary)
            Button("Erneut versuchen") {
                Task { await store.refresh() }
            }
            .buttonStyle(.link)
            .disabled(store.isLoading)
        }
        .font(.callout)
    }
}

/// Where the incidents come from and how the total counts them, and when
/// the page's list may lack older ones.
private struct IncidentNotes: View {
    let history: IncidentHistory
    let fetchedAt: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let completeSince = history.completeSince {
                Text("Die Statusseite nennt nur ihre letzten \(IncidentHistory.listLimit) Störungen; was vor dem \(completeSince, format: .dateTime.day().month()) endete, kann fehlen.")
            }
            if history.incidents.isEmpty {
                Text("Laut status.claude.com, Stand \(fetchedAt, format: .dateTime.hour().minute()).")
            } else {
                Text("Laut status.claude.com, Stand \(fetchedAt, format: .dateTime.hour().minute()). Die Dauer insgesamt zählt gleichzeitige Störungen einmal und nur die Zeit in den 30 Tagen.")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
