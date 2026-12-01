import Charts
import SwiftUI

/// The cost of every day as bars stacked by model, below the totals. Resting
/// the pointer on a day shows its models.
struct DailyCostSection: View {
    enum Grouping: Hashable {
        case model, project
    }

    let statistics: TokenStatistics
    /// The chart by model, whose colors the models card shares.
    let modelChart: DailyCostChart
    /// The day under the pointer. Kept here, so hovering redraws only this card.
    @State private var hoveredDay: Date?
    @State private var grouping: Grouping

    init(statistics: TokenStatistics, chart: DailyCostChart, initialSelection: Date? = nil, grouping: Grouping = .model) {
        self.statistics = statistics
        modelChart = chart
        _hoveredDay = State(initialValue: initialSelection)
        _grouping = State(initialValue: grouping)
    }

    /// By model while only one project has answers, as with a project chosen
    /// in the window: split by project, it would be one series.
    private var shownGrouping: Grouping {
        statistics.projects.count > 1 ? grouping : .model
    }

    private var chart: DailyCostChart {
        shownGrouping == .model ? modelChart : DailyCostChart.byProject(statistics)
    }

    private var rows: [DailyModelUsage] {
        shownGrouping == .model ? statistics.daily : statistics.dailyByProject
    }

    /// What a day's row is called in its tooltip.
    private func name(of id: String) -> String {
        switch shownGrouping {
        case .model: APIPricing.displayName(for: id)
        case .project: statistics.projects.first { $0.id == id }?.name ?? TokenStatistics.projectName(key: id, folder: nil)
        }
    }

    @ViewBuilder private var figures: some View {
        StatFigure(value: Text(statistics.cost, format: .currency(code: "USD")), label: "30 Tage", isHero: true)
        StatFigure(value: Text(statistics.todayCost, format: .currency(code: "USD")), label: "Heute")
        StatFigure(
            value: Text(statistics.counts.total, format: .number.notation(.compactName)),
            label: "Tokens in 30 Tagen"
        )
    }

    @ViewBuilder private var groupingPicker: some View {
        if statistics.projects.count > 1 {
            Picker("Gruppieren nach", selection: $grouping) {
                Text("Modell").tag(Grouping.model)
                Text("Projekt").tag(Grouping.project)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Die Balken nach Modell oder nach Projekt aufteilen")
        }
    }

    var body: some View {
        StatisticsCard("Kosten pro Tag") {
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

            let chart = chart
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
                            DayDetails(day: hoveredDay, rows: rows.filter { $0.day == hoveredDay }, chart: chart, name: name)
                        }
                }
            }
            .chartForegroundStyleScale(domain: chart.series.map(\.name), range: StatisticsPalette.colors(for: chart))
            .chartXScale(domain: (statistics.days.first ?? statistics.end)...statistics.end)
            .chartXAxis {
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

            PricesAsOfCaption()
        }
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

/// Which prices all amounts of the window are at, and a link to the current
/// ones: the table built into the app gets older, Anthropic's page doesn't.
private struct PricesAsOfCaption: View {
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 8) {
            Text(APIPricing.pricesAsOfNote(locale: locale))
                .foregroundStyle(.secondary)
            if let url = APIPricing.pageURL {
                Link("Preise ansehen", destination: url)
                    .help("Die aktuellen API-Preise auf der Website von Anthropic öffnen")
            }
        }
        .font(.caption)
    }
}

/// The models or projects of one day, as a tooltip over its bar.
private struct DayDetails: View {
    let day: Date
    /// The day's models or projects, most expensive first.
    let rows: [DailyModelUsage]
    let chart: DailyCostChart
    let name: (String) -> String

    private static let rowLimit = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(rows.reduce(0) { $0 + $1.cost }, format: .currency(code: "USD"))
                .font(.callout.weight(.semibold))
            ForEach(rows.prefix(Self.rowLimit)) { row in
                HStack(spacing: 6) {
                    Circle()
                        .fill(StatisticsPalette.color(of: row.model, in: chart))
                        .frame(width: 7, height: 7)
                    Text(name(row.model))
                        .lineLimit(1)
                    Spacer(minLength: 12)
                    Text(row.cost, format: .currency(code: "USD"))
                        .monospacedDigit()
                }
                .font(.caption)
            }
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
