import Charts
import SwiftUI

/// How long Claude Code worked, from the times of its answers: the period,
/// today, the average per working day and what an hour of work cost at API
/// prices, above a small bar per day. Resting the pointer on a day shows its
/// working time, and below the bars when it worked on which project that
/// day, today's by default. Last, each project's part of the period.
struct WorkingTimeSection: View {
    let workingTime: WorkingTime
    /// The same working time by project, for the day's course and the list.
    let projects: ProjectWorkingTime
    /// False while the window shows one project, which would be the list's only row.
    var showsProjects = true
    /// The day under the pointer. Kept here, so hovering redraws only this card.
    @State private var hoveredDay: Date?
    @Environment(\.calendar) private var calendar

    /// As in the projects card: more rows would make the card long without
    /// telling much more.
    private static let rowLimit = 6

    init(workingTime: WorkingTime, projects: ProjectWorkingTime, showsProjects: Bool = true, initialSelection: Date? = nil) {
        self.workingTime = workingTime
        self.projects = projects
        self.showsProjects = showsProjects
        _hoveredDay = State(initialValue: initialSelection)
    }

    var body: some View {
        let total = Text(WorkingTime.text(workingTime.total))
        let today = Text(WorkingTime.text(workingTime.today))
        let average = Text(WorkingTime.text(workingTime.averagePerWorkingDay ?? 0))
        let perHour = Text(workingTime.costPerHour.map { WorkingTime.hourlyCostText($0) } ?? "–")
        let period: LocalizedStringKey = "\(workingTime.daily.count) Tage"
        StatisticsCard(.workingTime) {
            // In one row where there is room, else two by two.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 28) {
                    StatFigure(value: total, label: period)
                    StatFigure(value: today, label: "Heute")
                    StatFigure(value: average, label: "pro Arbeitstag")
                    StatFigure(value: perHour, label: "pro Arbeitsstunde")
                    Spacer(minLength: 0)
                }
                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                    GridRow {
                        StatFigure(value: total, label: period)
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
                if StatisticsPeriod.labelsEveryDay(dayCount: workingTime.daily.count) {
                    AxisMarks(values: workingTime.daily.map(\.start) + [workingTime.end]) { value in
                        let date = value.as(Date.self) ?? .distantPast
                        AxisValueLabel(centered: true) {
                            if date < workingTime.end {
                                if date >= (workingTime.daily.last?.start ?? .distantFuture) {
                                    Text("Heute")
                                } else {
                                    Text(date, format: .dateTime.day().month(.abbreviated))
                                }
                            }
                        }
                    }
                } else {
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

            let todayStart = workingTime.daily.last?.start ?? workingTime.end
            let shownDay = hoveredDay ?? todayStart
            WorkingDayCourseView(
                course: WorkingDayCourse(workingTime: workingTime, projects: projects, day: shownDay, calendar: calendar),
                isToday: shownDay == todayStart
            )
            .padding(.top, 4)

            if showsProjects {
                WorkingTimeProjectList(rows: projects.rows(limit: Self.rowLimit) { String(localized: "\($0) weitere Projekte") })
                    .padding(.top, 4)
            }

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

/// A day's work on the clock: a lane per project with its stretches as bars
/// between 0 and 24 o'clock, its name before them and its working time that
/// day after them. The lanes stay the same from day to day.
private struct WorkingDayCourseView: View {
    let course: WorkingDayCourse
    let isToday: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if isToday {
                    Text("Tagesverlauf heute")
                } else {
                    Text("Tagesverlauf am \(course.day, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            // Long names in full where the plot keeps room for its hours,
            // else shortened in the middle, as at the window's minimum width.
            ViewThatFits(in: .horizontal) {
                WorkingDayLanes(course: course, nameWidth: 220, plotWidth: 300)
                WorkingDayLanes(course: course, nameWidth: 120, plotWidth: 0)
            }
        }
    }
}

/// The lanes of a day's course: the names and times in rows as high as the
/// lanes, beside a plot of exactly that height.
private struct WorkingDayLanes: View {
    let course: WorkingDayCourse
    /// How wide a name gets before it is shortened.
    let nameWidth: CGFloat
    /// How narrow the plot may get.
    let plotWidth: CGFloat
    @Environment(\.locale) private var locale

    private static let laneHeight: CGFloat = 18
    /// A stretch of a minute or two would be thinner than a hairline.
    private static let shortestBar = 4.0 / 60

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(course.lanes) { lane in
                    Text(lane.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: nameWidth, alignment: .leading)
                        .frame(height: Self.laneHeight)
                }
            }
            .fixedSize()
            chart
                .frame(minWidth: plotWidth, idealWidth: plotWidth, maxWidth: .infinity)
            VStack(alignment: .trailing, spacing: 0) {
                ForEach(course.lanes) { lane in
                    Text(lane.seconds > 0 ? WorkingTime.text(lane.seconds, locale: locale) : "")
                        .foregroundStyle(.secondary)
                        .frame(height: Self.laneHeight)
                }
            }
            .fixedSize()
        }
        .font(.caption)
        .monospacedDigit()
    }

    private var chart: some View {
        let count = course.lanes.count
        return Chart(segments) { segment in
            // The first lane at the top.
            let top = Double(count - segment.row)
            RectangleMark(
                xStart: .value("Uhrzeit", segment.start),
                xEnd: .value("Uhrzeit", segment.end),
                yStart: .value("Projekt", top - 0.8),
                yEnd: .value("Projekt", top - 0.2)
            )
            .foregroundStyle(segment.color)
            .cornerRadius(2)
            .accessibilityHidden(segment.isTrack)
            .accessibilityLabel(Text(segment.name))
            .accessibilityValue(Text(verbatim: segment.time))
        }
        .chartXScale(domain: 0.0...24.0)
        .chartYScale(domain: 0.0...Double(max(count, 1)))
        .chartXAxis {
            AxisMarks(values: [0.0, 6, 12, 18, 24]) { _ in
                AxisGridLine()
            }
            // Each label from its line on; the day's end needs none, and at
            // the window's narrowest it would run into 18 o'clock.
            AxisMarks(values: [0.0, 6, 12, 18]) { value in
                AxisValueLabel {
                    Text("\(Int(value.as(Double.self) ?? 0)) Uhr")
                }
            }
        }
        .chartYAxis(.hidden)
        .chartPlotStyle { plot in
            plot.frame(height: CGFloat(count) * Self.laneHeight)
        }
        .accessibilityLabel(Text("Tagesverlauf"))
    }

    /// Each lane's track, then its bars on top, so a day without work still
    /// shows the lane's hours.
    private var segments: [CourseSegment] {
        let track = Color.primary.opacity(0.06)
        var segments: [CourseSegment] = []
        for (row, lane) in course.lanes.enumerated() {
            segments.append(CourseSegment(id: segments.count, row: row, start: 0, end: 24, color: track, isTrack: true,
                                          name: lane.name, time: ""))
            let color = lane.color.map(StatisticsPalette.series) ?? StatisticsPalette.remainder
            for bar in lane.bars {
                segments.append(CourseSegment(
                    id: segments.count, row: row, start: bar.start, end: min(24, max(bar.end, bar.start + Self.shortestBar)),
                    color: color, isTrack: false, name: lane.name, time: Self.timeText(bar)
                ))
            }
        }
        return segments
    }

    /// "09:12–10:47", for VoiceOver.
    private static func timeText(_ bar: WorkingDayCourse.Bar) -> String {
        let clock = { (hours: Double) -> String in
            let minutes = Int((hours * 60).rounded())
            return String(format: "%02ld:%02ld", minutes / 60, minutes % 60)
        }
        return "\(clock(bar.start))–\(clock(bar.end))"
    }
}

/// A mark of the day's course: a lane's track or one of its bars.
private struct CourseSegment: Identifiable {
    let id: Int
    /// The lane's place from the top.
    let row: Int
    /// Hours on the clock.
    let start: Double
    let end: Double
    let color: Color
    let isTrack: Bool
    let name: String
    let time: String
}

/// Each project's part of the period's working time, laid out like the
/// projects card: its share as a bar and in percent, then its time. The dot
/// is the project's color in the day's course.
private struct WorkingTimeProjectList: View {
    let rows: [ProjectWorkingTime.Project]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nach Projekt")
                .font(.caption)
                .foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                ForEach(rows) { project in
                    WorkingTimeProjectRow(project: project)
                }
            }
            .font(.callout)
            .monospacedDigit()
        }
    }
}

/// One project's row. A view of its own, as a view built by a method with an
/// opaque result crashed SwiftUI inside grid rows.
private struct WorkingTimeProjectRow: View {
    let project: ProjectWorkingTime.Project

    var body: some View {
        let color = project.color.map(StatisticsPalette.series) ?? StatisticsPalette.remainder
        GridRow {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                Text(project.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            ShareBar(fraction: project.share, color: color)
                .frame(width: 80)
            // Whole percent, one decimal below one percent, so small shares don't read as nothing.
            Text(project.share.formatted(.percent.precision(.fractionLength(project.share < 0.01 ? 1 : 0))))
                .gridColumnAlignment(.trailing)
            Text(WorkingTime.text(project.seconds))
                .gridColumnAlignment(.trailing)
        }
        .foregroundStyle(project.isRemainder ? .secondary : .primary)
        // The folder, as in the projects card.
        .help(project.path ?? "")
    }
}
