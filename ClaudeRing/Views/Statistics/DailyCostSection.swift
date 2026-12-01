import Charts
import SwiftUI

/// The cost of every day as bars stacked by model, below the totals. A
/// switch splits them by project or by kind of token instead. Resting the
/// pointer on a day shows its models, projects or kinds.
struct DailyCostSection: View {
    enum Grouping: Hashable {
        case model, project, kind
    }

    let statistics: TokenStatistics
    /// The answers the statistics were made of, only the chosen project's:
    /// the split by kind prices them one by one.
    let records: [TokenUsageRecord]
    /// The chart by model, whose colors the models card shares.
    let modelChart: DailyCostChart
    /// A day whose details show as if the pointer rested on it, for snapshot tests.
    private let initialSelection: Date?
    @State private var grouping: Grouping

    init(
        statistics: TokenStatistics, records: [TokenUsageRecord], chart: DailyCostChart, initialSelection: Date? = nil,
        grouping: Grouping = .model
    ) {
        self.statistics = statistics
        self.records = records
        modelChart = chart
        self.initialSelection = initialSelection
        _grouping = State(initialValue: grouping)
    }

    /// What the switch offers: by project only while several projects have
    /// answers, as with a project chosen in the window it would be one series.
    nonisolated static func groupings(projectCount: Int) -> [Grouping] {
        projectCount > 1 ? [.model, .project, .kind] : [.model, .kind]
    }

    /// By model while the chosen grouping isn't offered; it comes back with
    /// the projects.
    private var shownGrouping: Grouping {
        Self.groupings(projectCount: statistics.projects.count).contains(grouping) ? grouping : .model
    }

    /// The bars for `grouping`. By kind they are priced answer by answer,
    /// so only while that is chosen, and not again while the pointer moves,
    /// which redraws only the plot.
    private func chart(for grouping: Grouping) -> DailyCostChart {
        switch grouping {
        case .model: modelChart
        case .project: DailyCostChart.byProject(statistics)
        case .kind: DailyCostChart.byKind(records: records, statistics: statistics)
        }
    }

    /// The lines of a day's tooltip: its models or projects, the most
    /// expensive first, or its kinds in the order of the chart, with tokens.
    private func details(on day: Date, grouping: Grouping, chart: DailyCostChart) -> [DayDetails.Row] {
        switch grouping {
        case .model, .project:
            let rows = grouping == .model ? statistics.daily : statistics.dailyByProject
            return rows.filter { $0.day == day }.map { row in
                DayDetails.Row(
                    id: row.model, name: name(of: row.model, grouping: grouping),
                    color: StatisticsPalette.color(of: row.model, in: chart), cost: row.cost
                )
            }
        case .kind:
            let colors = StatisticsPalette.colors(for: chart)
            return chart.bars.filter { $0.day == day }.map { bar in
                let name = chart.series[bar.series].name
                return DayDetails.Row(id: name, name: name, color: colors[bar.series], tokens: bar.tokens, cost: bar.cost)
            }
        }
    }

    /// What a model's or a project's row is called in the tooltip.
    private func name(of id: String, grouping: Grouping) -> String {
        guard grouping == .project else { return APIPricing.displayName(for: id) }
        return statistics.projects.first { $0.id == id }?.name ?? TokenStatistics.projectName(key: id, folder: nil)
    }

    @ViewBuilder private var figures: some View {
        let dayCount = statistics.days.count
        StatFigure(value: Text(statistics.cost, format: .currency(code: "USD")), label: "\(dayCount) Tage", isHero: true)
        StatFigure(value: Text(statistics.todayCost, format: .currency(code: "USD")), label: "Heute")
        StatFigure(
            value: Text(statistics.counts.total, format: .number.notation(.compactName)),
            label: "Tokens in \(dayCount) Tagen"
        )
    }

    @ViewBuilder private var groupingPicker: some View {
        let byProject = Self.groupings(projectCount: statistics.projects.count).contains(.project)
        let help: LocalizedStringKey = byProject
            ? "Die Balken nach Modell, Projekt oder Art der Tokens aufteilen"
            : "Die Balken nach Modell oder nach Art der Tokens aufteilen"
        Picker("Gruppieren nach", selection: Binding(get: { shownGrouping }, set: { grouping = $0 })) {
            Text("Modell").tag(Grouping.model)
            if byProject {
                Text("Projekt").tag(Grouping.project)
            }
            Text("Art").tag(Grouping.kind)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help(help)
    }

    var body: some View {
        StatisticsCard(.dailyCost) {
            // Side by side when there is room; at the window's narrowest the
            // switch goes below the figures, which would be cut off otherwise.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 28) {
                    figures
                    Spacer(minLength: 0)
                    groupingPicker
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 28) {
                        figures
                    }
                    groupingPicker
                }
            }
            .padding(.bottom, 4)

            let shown = shownGrouping
            let chart = chart(for: shown)
            DailyCostPlot(statistics: statistics, chart: chart, initialSelection: initialSelection) { day in
                details(on: day, grouping: shown, chart: chart)
            }

            PricesAsOfCaption()
        }
    }
}

/// The stacked bars, and the details of the day under the pointer. A view
/// of its own, so hovering redraws only the plot and doesn't split the
/// cost again.
private struct DailyCostPlot: View {
    let statistics: TokenStatistics
    let chart: DailyCostChart
    /// The lines of a day's tooltip.
    let details: (Date) -> [DayDetails.Row]
    /// The day under the pointer.
    @State private var hoveredDay: Date?

    init(
        statistics: TokenStatistics, chart: DailyCostChart, initialSelection: Date?,
        details: @escaping (Date) -> [DayDetails.Row]
    ) {
        self.statistics = statistics
        self.chart = chart
        self.details = details
        _hoveredDay = State(initialValue: initialSelection)
    }

    var body: some View {
        Chart {
            ForEach(chart.bars) { bar in
                BarMark(
                    x: .value("Tag", bar.day, unit: .day),
                    y: .value("Kosten", bar.cost),
                    width: .ratio(0.7)
                )
                .foregroundStyle(by: .value("Reihe", chart.series[bar.series].name))
                .cornerRadius(2)
                .opacity(hoveredDay == nil || hoveredDay == bar.day ? 1 : 0.4)
                .accessibilityLabel(Text(bar.day, format: .dateTime.day().month()))
                .accessibilityValue(Text(verbatim: "\(chart.series[bar.series].name), \(bar.cost.formatted(.currency(code: "USD")))"))
            }
            if let hoveredDay {
                // Beside the bar, on the side with more room, so it covers
                // neither the bar nor the totals above the chart.
                RuleMark(x: .value("Tag", hoveredDay, unit: .day))
                    .foregroundStyle(.clear)
                    .annotation(
                        position: isInRightHalf(hoveredDay) ? .leading : .trailing, alignment: .top, spacing: 8,
                        overflowResolution: .init(x: .disabled, y: .disabled)
                    ) {
                        DayDetails(day: hoveredDay, rows: details(hoveredDay))
                    }
            }
        }
        .chartForegroundStyleScale(domain: chart.series.map(\.name), range: StatisticsPalette.colors(for: chart))
        .chartXScale(domain: (statistics.days.first ?? statistics.end)...statistics.end)
        .chartXAxis {
            if StatisticsPeriod.labelsEveryDay(dayCount: statistics.days.count) {
                // Each day of a week, centered between its midnight and the
                // next: below the middle of its bar. The period's end is
                // today's next midnight and has no label.
                AxisMarks(values: statistics.days + [statistics.end]) { value in
                    let date = value.as(Date.self) ?? .distantPast
                    AxisValueLabel(centered: true) {
                        if date < statistics.end {
                            if date >= (statistics.days.last ?? .distantFuture) {
                                Text("Heute")
                            } else {
                                Text(date, format: .dateTime.day().month(.abbreviated))
                            }
                        }
                    }
                }
            } else {
                // Every seventh day back from today, under the middle of its bar.
                // Today's label ends there, as centered it would stick out.
                AxisMarks(values: axisDays) { value in
                    let date = value.as(Date.self) ?? .distantPast
                    let isToday = date >= (statistics.days.last ?? .distantFuture)
                    AxisValueLabel(anchor: isToday ? .topTrailing : .top) {
                        if isToday {
                            Text("Heute")
                        } else {
                            Text(date, format: .dateTime.day().month(.abbreviated))
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let cost = value.as(Double.self) {
                        Text(cost, format: .currency(code: "USD").precision(.significantDigits(1...3)))
                    }
                }
            }
        }
        .chartLegend(position: .bottom, alignment: .leading, spacing: 12)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onContinuousHover { phase in
                        var day: Date?
                        if case .active(let location) = phase {
                            day = self.day(at: location, proxy: proxy, geometry: geometry)
                        }
                        // Moving within a day changes nothing worth redrawing.
                        if day != hoveredDay {
                            hoveredDay = day
                        }
                    }
            }
        }
        .frame(height: 230)
    }

    private var axisDays: [Date] {
        statistics.days.reversed().enumerated()
            .filter { $0.offset % 7 == 0 }
            .map { $0.element.addingTimeInterval(12 * 3_600) }
    }

    private func isInRightHalf(_ day: Date) -> Bool {
        (statistics.days.firstIndex(of: day) ?? 0) >= statistics.days.count / 2
    }

    /// The day under the pointer, if it is over the plot.
    private func day(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Date? {
        guard let plotFrame = proxy.plotFrame.map({ geometry[$0] }), plotFrame.contains(location),
              let date: Date = proxy.value(atX: location.x - plotFrame.minX)
        else { return nil }
        return statistics.days.last { $0 <= date }
    }
}

/// Which prices all amounts of the window are at, a link to the current
/// ones, as the table built into the app gets older and Anthropic's page
/// doesn't, and the built-in table in a popover.
private struct PricesAsOfCaption: View {
    @Environment(\.locale) private var locale
    @State private var showsPriceList = false

    var body: some View {
        HStack(spacing: 8) {
            Text(APIPricing.pricesAsOfNote(locale: locale))
                .foregroundStyle(.secondary)
            if let url = APIPricing.pageURL {
                Link("Preise ansehen", destination: url)
                    .help("Die aktuellen API-Preise auf der Website von Anthropic öffnen")
            }
            Button("Eingebaute Preise") { showsPriceList = true }
                .buttonStyle(.link)
                .help("Die Listenpreise aller Modelle zeigen, mit denen die App rechnet")
                .popover(isPresented: $showsPriceList) {
                    PriceListPopover()
                }
        }
        .font(.caption)
    }
}

/// The models, projects or kinds of token of one day, as a tooltip over its bar.
private struct DayDetails: View {
    /// A model, a project or a kind of token on the day.
    struct Row: Identifiable {
        let id: String
        let name: String
        let color: Color
        /// Only by kind, and not for the surcharges.
        var tokens: Int?
        let cost: Double
    }

    let day: Date
    let rows: [Row]
    @Environment(\.locale) private var locale

    private static let rowLimit = 5

    var body: some View {
        // A column for the tokens only by kind.
        let showsTokens = rows.contains { $0.tokens != nil }
        VStack(alignment: .leading, spacing: 4) {
            Text(day, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(ExpensiveAnswers.costText(rows.reduce(0) { $0 + $1.cost }, locale: locale))
                .font(.callout.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 4) {
                ForEach(rows.prefix(Self.rowLimit)) { row in
                    DayDetailsLine(row: row, showsTokens: showsTokens)
                }
            }
            .font(.caption)
            .monospacedDigit()
            if rows.count > Self.rowLimit {
                Text("und \(rows.count - Self.rowLimit) weitere")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(8)
        .fixedSize()
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
    }
}

/// One line of a day's tooltip. A view of its own, as a view built by a
/// method with an opaque result crashed SwiftUI inside grid rows.
private struct DayDetailsLine: View {
    let row: DayDetails.Row
    let showsTokens: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        GridRow {
            Circle()
                .fill(row.color)
                .frame(width: 7, height: 7)
            Text(row.name)
                .lineLimit(1)
            if showsTokens {
                if let tokens = row.tokens {
                    Text(tokens, format: .number.notation(.compactName))
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                        .padding(.leading, 6)
                } else {
                    // The surcharges have no tokens of their own. Not a
                    // flexible view: the grid would give it the names' room.
                    Text(verbatim: "")
                }
            }
            // Parts below a cent are common by kind: not "0,00 $" beside their tokens.
            Text(ExpensiveAnswers.costText(row.cost, locale: locale))
                .gridColumnAlignment(.trailing)
                .padding(.leading, 6)
        }
    }
}
