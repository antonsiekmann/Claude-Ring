import Charts
import SwiftUI

/// How long Claude Code worked, from the times of its answers: the 30 days,
/// today, the average per working day and what an hour of work cost at API
/// prices, above a small bar per day. Resting the pointer on a day shows its
/// working time.
struct WorkingTimeSection: View {
    let workingTime: WorkingTime
    /// The day under the pointer. Kept here, so hovering redraws only this card.
    @State private var hoveredDay: Date?

    init(workingTime: WorkingTime, initialSelection: Date? = nil) {
        self.workingTime = workingTime
        _hoveredDay = State(initialValue: initialSelection)
    }

    var body: some View {
        let total = Text(WorkingTime.text(workingTime.total))
        let today = Text(WorkingTime.text(workingTime.today))
        let average = Text(WorkingTime.text(workingTime.averagePerWorkingDay ?? 0))
        let perHour = Text(workingTime.costPerHour.map { WorkingTime.hourlyCostText($0) } ?? "–")
        StatisticsCard("Arbeitszeit") {
            // In one row where there is room, else two by two.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 28) {
                    StatFigure(value: total, label: "30 Tage")
                    StatFigure(value: today, label: "Heute")
                    StatFigure(value: average, label: "pro Arbeitstag")
                    StatFigure(value: perHour, label: "pro Arbeitsstunde")
                    Spacer(minLength: 0)
                }
                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                    GridRow {
                        StatFigure(value: total, label: "30 Tage")
                        StatFigure(value: today, label: "Heute")
                    }
                    GridRow {
                        StatFigure(value: average, label: "pro Arbeitstag")
                        StatFigure(value: perHour, label: "pro Arbeitsstunde")
                    }
                }
            }
            .padding(.bottom, 4)

            let axisHours = Self.axisHours(highest: workingTime.daily.map(\.seconds).max() ?? 0)
            Chart {
                ForEach(workingTime.daily.filter { $0.seconds > 0 }) { day in
                    BarMark(
                        x: .value("Tag", day.start, unit: .day),
                        y: .value("Arbeitszeit", day.seconds / 3_600),
                        width: .ratio(0.7)
                    )
                    .foregroundStyle(StatisticsPalette.accent)
                    .cornerRadius(2)
                    .opacity(hoveredDay == nil || hoveredDay == day.start ? 1 : 0.4)
                    .accessibilityLabel(Text(day.start, format: .dateTime.day().month()))
                    .accessibilityValue(Text(WorkingTime.text(day.seconds)))
                }
                if let hoveredDay, let day = workingTime.daily.first(where: { $0.start == hoveredDay }) {
                    // Beside the bar, on the side with more room, like the daily cost.
                    RuleMark(x: .value("Tag", hoveredDay, unit: .day))
                        .foregroundStyle(.clear)
                        .annotation(
                            position: isInRightHalf(hoveredDay) ? .leading : .trailing, alignment: .top, spacing: 8,
                            overflowResolution: .init(x: .disabled, y: .disabled)
                        ) {
                            WorkingDayDetails(day: day)
                        }
                }
            }
            .chartXScale(domain: (workingTime.daily.first?.start ?? workingTime.end)...workingTime.end)
            .chartYScale(domain: 0...(axisHours.last ?? 1))
            .chartXAxis {
                // The same days as below the daily cost.
                AxisMarks(values: axisDays) { value in
                    let date = value.as(Date.self) ?? .distantPast
                    let isToday = date >= (workingTime.daily.last?.start ?? .distantFuture)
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
                AxisMarks(values: axisHours) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let hours = value.as(Double.self), hours > 0 {
                            Text(WorkingTime.text(hours * 3_600))
                        }
                    }
                }
            }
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
                            if day != hoveredDay {
                                hoveredDay = day
                            }
                        }
                }
            }
            .frame(height: 120)

            Text("Die Zeit zwischen den Antworten derselben Sitzung, ihre Subagenten eingeschlossen. Pausen über \(Int(WorkingTime.pauseLimit / 60)) Minuten zählen nicht, gleichzeitige Sitzungen zählen jede für sich. Der Schnitt gilt für die Tage, an denen Claude Code gearbeitet hat.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Lines at whole hours, at most three above zero, or at quarter and
    /// half hours while no day reaches an hour; the last is the chart's top.
    nonisolated static func axisHours(highest seconds: TimeInterval) -> [Double] {
        let hours = seconds / 3_600
        let steps: [Double] = hours <= 1 ? [0.25, 0.5, 1] : [1, 2, 3, 4, 6, 8, 12]
        let step = steps.first { hours / $0 <= 3 } ?? (hours / 3).rounded(.up)
        let top = max(step, (hours / step).rounded(.up) * step)
        return Array(stride(from: 0, through: top, by: step))
    }

    /// Every seventh day back from today, under the middle of its bar.
    private var axisDays: [Date] {
        workingTime.daily.reversed().enumerated()
            .filter { $0.offset % 7 == 0 }
            .map { $0.element.start.addingTimeInterval(12 * 3_600) }
    }

    private func isInRightHalf(_ day: Date) -> Bool {
        (workingTime.daily.firstIndex { $0.start == day } ?? 0) >= workingTime.daily.count / 2
    }

    /// The day under the pointer, if it is over the plot.
    private func day(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Date? {
        guard let plotFrame = proxy.plotFrame.map({ geometry[$0] }), plotFrame.contains(location),
              let date: Date = proxy.value(atX: location.x - plotFrame.minX)
        else { return nil }
        return workingTime.daily.last { $0.start <= date }?.start
    }
}

/// One day's working time, as a tooltip over its bar.
private struct WorkingDayDetails: View {
    let day: WorkingTime.Day

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day.start, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(WorkingTime.text(day.seconds))
                .font(.callout.weight(.semibold))
        }
        .padding(8)
        .fixedSize()
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
    }
}
