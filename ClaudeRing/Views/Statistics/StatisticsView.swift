import AppKit
import SwiftUI

/// The statistics window: Claude Code's tokens of the last 30 days by day,
/// project and model, what the prompt cache saved and what all of it is
/// worth next to the subscription. One scrolling column of cards.
struct StatisticsView: View {
    let tokenUsage: TokenUsageStore
    let settings: AppSettings
    let monitor: UsageMonitor
    var ledger: CostLedger?
    var exportCSV: () -> Void = {}
    var exportHistoryCSV: () -> Void = {}
    var exportMonthsCSV: () -> Void = {}

    static let minimumSize = CGSize(width: 560, height: 420)

    var body: some View {
        ScrollView {
            StatisticsContent(tokenUsage: tokenUsage, settings: settings, monitor: monitor, ledger: ledger, exportCSV: exportCSV,
                              exportHistoryCSV: exportHistoryCSV, exportMonthsCSV: exportMonthsCSV)
                .padding(20)
                // Lines of numbers get hard to follow across a wide screen.
                .frame(maxWidth: 880)
                .frame(maxWidth: .infinity)
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
    }
}

/// The cards one below the other, without scrolling: the window puts them
/// in a scroll view, the snapshot tests render them in full.
struct StatisticsContent: View {
    let tokenUsage: TokenUsageStore
    let settings: AppSettings
    let monitor: UsageMonitor
    /// The months and weeks, from the daily totals kept beyond the 30 days.
    var ledger: CostLedger?
    var exportCSV: () -> Void = {}
    var exportHistoryCSV: () -> Void = {}
    var exportMonthsCSV: () -> Void = {}
    /// A day whose details show as if the pointer rested on it, for snapshot tests.
    var selectedDay: Date?
    /// How the daily bars start out split; snapshot tests show both.
    var grouping: DailyCostSection.Grouping = .model
    @Environment(\.calendar) private var calendar

    /// More rows would make the cards long without telling much more.
    private static let rowLimit = 6

    var body: some View {
        // Computed again after every scan; hovering the chart doesn't come back here.
        let statistics = TokenStatistics(records: tokenUsage.records, calendar: calendar)
        VStack(alignment: .leading, spacing: 16) {
            let summary = statistics.summary(planName: monitor.planName)
            StatisticsHeader(
                lastScan: tokenUsage.lastScan, canExport: !statistics.isEmpty, export: exportCSV,
                copySummary: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(summary, forType: .string)
                },
                summary: summary
            )

            if tokenUsage.lastScan == nil {
                StatisticsCard("Kosten pro Tag") {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Wird berechnet …")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                }
            } else if statistics.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine Daten", systemImage: "chart.bar.xaxis")
                } description: {
                    Text("Claude Code hat auf diesem Mac in den letzten 30 Tagen nichts protokolliert. Sobald du es benutzt, erscheinen hier Kosten, Projekte und Modelle.")
                }
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                let chart = DailyCostChart(statistics: statistics)
                DailyCostSection(statistics: statistics, chart: chart, initialSelection: selectedDay, grouping: grouping)

                let workingTime = WorkingTime(records: tokenUsage.records, statistics: statistics)
                if !workingTime.isEmpty {
                    WorkingTimeSection(workingTime: workingTime, initialSelection: selectedDay)
                }

                SubscriptionSection(settings: settings, monitor: monitor, apiValue: statistics.cost)

                if let ledger, !ledger.days.isEmpty {
                    MonthsSection(months: ledger.months(calendar: calendar), coveredSince: ledger.coveredSinceDate(calendar: calendar),
                                  export: exportMonthsCSV)
                    WeeksSection(weeks: ledger.weeks(calendar: calendar))
                    YearOverviewSection(days: ledger.days, coveredSince: ledger.coveredSinceDate(calendar: calendar))
                }

                UsageShareSection(
                    title: "Projekte",
                    entries: UsageShare.top(statistics.projects, limit: Self.rowLimit) { String(localized: "\($0) weitere Projekte") }
                )

                UsageShareSection(
                    title: "Modelle",
                    entries: UsageShare.top(statistics.models, limit: Self.rowLimit) { String(localized: "\($0) weitere Modelle") },
                    color: { StatisticsPalette.color(of: $0.id, in: chart) },
                    showsColors: true
                )

                if statistics.counts.total > 0 {
                    WhatIfSection(comparison: ModelComparison(records: tokenUsage.records, statistics: statistics))
                }

                if statistics.sessionCount > 0 {
                    SessionsSection(statistics: statistics, projects: tokenUsage.directory)
                }

                if statistics.cache.promptTokens > 0 {
                    CacheSection(cache: statistics.cache)
                }

                ActivityHeatmapSection(hourly: statistics.hourly)
            }

            // The limits' history comes from the usage requests, not from the
            // transcripts, so it shows without token data too.
            if let history = monitor.history {
                StatisticsCard("Verlauf der Limits") {
                    UsageHistoryChart(history: history, snapshot: monitor.snapshot)
                    if let hits = UsageHistory.sessionLimitHits(in: history.samples) {
                        Group {
                            switch hits {
                            case 0: Text("Das Sitzungslimit war in den letzten 7 Tagen nie aufgebraucht.")
                            case 1: Text("Das Sitzungslimit war in den letzten 7 Tagen einmal aufgebraucht.")
                            default: Text("Das Sitzungslimit war in den letzten 7 Tagen \(hits)-mal aufgebraucht.")
                            }
                        }
                        .font(.callout)
                    }
                    Button("Verlauf als CSV exportieren …", action: exportHistoryCSV)
                        .disabled(history.samples.isEmpty)
                        .help("Jeden Abruf mit Sitzung, Woche und ihren Resets als Tabelle sichern")
                }
            }
        }
    }
}

private struct StatisticsHeader: View {
    let lastScan: Date?
    let canExport: Bool
    let export: () -> Void
    var copySummary: () -> Void = {}
    /// For sharing, as text.
    var summary = ""
    @State private var copied = false

    var body: some View {
        // Side by side when there is room, else the buttons below the title.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                title
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: 10) {
                title
                HStack(spacing: 8) {
                    buttons
                }
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Claude Code auf diesem Mac")
                .font(.title3.weight(.semibold))
            Group {
                if let lastScan {
                    Text("Letzte 30 Tage zu API-Listenpreisen, Stand \(lastScan, format: .dateTime.hour().minute())")
                } else {
                    Text("Letzte 30 Tage zu API-Listenpreisen")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var buttons: some View {
        Button {
            copySummary()
            copied = true
        } label: {
            if copied {
                Text("Kopiert")
            } else {
                Text("Zusammenfassung kopieren")
            }
        }
        .disabled(!canExport)
        .help("Die wichtigsten Zahlen als Text in die Zwischenablage")
        ShareLink(item: summary) {
            Label("Zusammenfassung teilen", systemImage: "square.and.arrow.up")
        }
        .labelStyle(.iconOnly)
        .disabled(!canExport)
        .help("Die wichtigsten Zahlen teilen, etwa per Nachrichten oder AirDrop")
        Button("Als CSV exportieren …", action: export)
            .disabled(!canExport)
            .help("Tokens und Kosten pro Tag und Modell als Tabelle sichern")
    }
}

// MARK: - Building blocks

/// A titled card like those in the popover: a calm fill and no border.
struct StatisticsCard<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 12))
    }
}

/// A number with a short label below it. The one hero number of the window
/// is larger; all of them use the rounded digits of the popover's ring.
struct StatFigure: View {
    let value: Text
    let label: LocalizedStringKey
    var isHero = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            value
                .font(.system(size: isHero ? 30 : 20, weight: .semibold, design: .rounded))
                .lineLimit(1)
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A slim bar for a part of a whole, like the limits in the popover.
struct ShareBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Capsule()
                    .fill(color)
                    .frame(width: max(fraction > 0 ? height : 0, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The colors of the statistics: four hues that stay apart in light and
/// dark mode and for color-blind people (checked with the OKLab distance of
/// simulated color vision), and gray for the rest. Red, orange, yellow and
/// green are left out: the limits and the status dot speak in those.
enum StatisticsPalette {
    private static let hues: [Color] = [
        adaptive(light: 0x257DE0, dark: 0x338CED), // blue
        adaptive(light: 0x00B894, dark: 0x00A888), // aqua
        adaptive(light: 0x6A4CE2, dark: 0x9887EF), // violet
        adaptive(light: 0xEE7FAC, dark: 0xE24D8B), // magenta
    ]

    static let remainder = adaptive(light: 0x9B9B9B, dark: 0x7D7D7D)

    /// The color of the first series, also for charts of a single series.
    static var accent: Color { hues[0] }

    static func series(_ index: Int) -> Color {
        hues.indices.contains(index) ? hues[index] : remainder
    }

    /// A model's color in the daily chart; gray for the models it sums up.
    static func color(of model: String, in chart: DailyCostChart) -> Color {
        guard let index = chart.seriesIndex(of: model), !chart.series[index].isRemainder else { return remainder }
        return series(index)
    }

    /// The range for the chart's foreground style scale, in series order.
    static func colors(for chart: DailyCostChart) -> [Color] {
        chart.series.indices.map { chart.series[$0].isRemainder ? remainder : series($0) }
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}
