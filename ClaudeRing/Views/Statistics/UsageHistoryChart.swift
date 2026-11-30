import Charts
import SwiftUI

/// The session usage of the last 24 hours and the weekly usage of the last
/// seven days, from the usage history, with the resets as dashed lines.
struct UsageHistoryChart: View {
    let history: UsageHistory
    /// Where both charts end; nil follows the clock. For snapshot tests.
    var now: Date?

    var body: some View {
        let end = now ?? .now
        VStack(alignment: .leading, spacing: 18) {
            UsageTimelineChart(
                title: "Sitzung, letzte 24 Stunden",
                timeline: UsageTimeline(samples: history.samples, windowID: "session",
                                        from: end.addingTimeInterval(-86_400), to: end),
                axis: .hours
            )
            UsageTimelineChart(
                title: "Woche, letzte 7 Tage",
                timeline: UsageTimeline(samples: history.samples, windowID: "weekly",
                                        from: end.addingTimeInterval(-7 * 86_400), to: end),
                axis: .days
            )
            Text("Gestrichelte Linien markieren Resets. Aufgezeichnet wird bei jedem Abruf, solange Claude Ring läuft.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The readings of one window in a time span, prepared for the chart. A new
/// segment starts with every window, so the line doesn't run down across a
/// reset; the resets in the span become rules.
struct UsageTimeline: Equatable {
    struct Point: Equatable, Identifiable {
        let date: Date
        /// Percent used.
        let used: Double
        /// Counts the windows, so that each gets a line of its own.
        let segment: Int

        var id: Date { date }
    }

    let start: Date
    let end: Date
    /// Oldest first.
    let points: [Point]
    /// The resets that took place in the span.
    let resets: [Date]

    init(samples: [UsageSample], windowID: String, from start: Date, to end: Date) {
        self.start = start
        self.end = end
        var points: [Point] = []
        var segment = 0
        var previous: UsageSample.Reading?
        for sample in samples where sample.date >= start && sample.date <= end {
            guard let reading = sample.reading(for: windowID) else {
                // No reading breaks the line as well.
                if previous != nil { segment += 1 }
                previous = nil
                continue
            }
            if let previous, !UsageSample.Reading.isSameWindow(previous, reading) {
                segment += 1
            }
            points.append(Point(date: sample.date, used: reading.usedPercent, segment: segment))
            previous = reading
        }
        self.points = points

        // Also windows whose samples lie before the span may reset in it.
        var resets: [Date] = []
        for date in samples.compactMap({ $0.reading(for: windowID)?.resetsAt }).sorted()
        where date >= start && date <= end {
            if let last = resets.last, date.timeIntervalSince(last) <= UsageSample.Reading.resetTolerance { continue }
            resets.append(date)
        }
        self.resets = resets
    }

    /// The newest reading in the span.
    var latest: Point? { points.last }
}

/// One of the two charts: title, latest value, the usage as a line over a
/// light area, and the resets.
private struct UsageTimelineChart: View {
    enum Axis {
        case hours, days
    }

    let title: LocalizedStringKey
    let timeline: UsageTimeline
    let axis: Axis

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if let latest = timeline.latest {
                    Text("\(Int(latest.used.rounded())) % genutzt")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Chart {
                ForEach(timeline.points) { point in
                    AreaMark(
                        x: .value("Zeit", point.date),
                        yStart: .value("Genutzt", 0),
                        yEnd: .value("Genutzt", point.used),
                        series: .value("Fenster", point.segment)
                    )
                    .foregroundStyle(
                        .linearGradient(colors: [.accentColor.opacity(0.25), .accentColor.opacity(0.03)],
                                        startPoint: .top, endPoint: .bottom)
                    )
                    LineMark(
                        x: .value("Zeit", point.date),
                        y: .value("Genutzt", point.used),
                        series: .value("Fenster", point.segment)
                    )
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                ForEach(timeline.resets, id: \.self) { reset in
                    RuleMark(x: .value("Reset", reset))
                        .foregroundStyle(Color.accentColor.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
            }
            .chartXScale(domain: timeline.start...timeline.end)
            .chartYScale(domain: 0...100)
            // Solid grid lines, so that only the resets are dashed.
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    AxisValueLabel {
                        if let percent = value.as(Int.self) {
                            Text("\(percent) %")
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: axis.ticks(from: timeline.start, to: timeline.end)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    AxisValueLabel(format: axis.format, centered: axis == .days)
                }
            }
            .overlay {
                if timeline.points.isEmpty {
                    Text("Noch keine Daten")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 130)
        }
    }
}

private extension UsageTimelineChart.Axis {
    var component: Calendar.Component {
        switch self {
        case .hours: .hour
        case .days: .day
        }
    }

    var count: Int {
        switch self {
        case .hours: 6
        case .days: 1
        }
    }

    var format: Date.FormatStyle {
        switch self {
        case .hours: .dateTime.hour(.defaultDigits(amPM: .abbreviated))
        case .days: .dateTime.weekday(.abbreviated)
        }
    }

    /// Local midnights in the span, and for hours every six hours from
    /// there, so the marks fall on 0, 6, 12 and 18 o'clock.
    func ticks(from start: Date, to end: Date, calendar: Calendar = .current) -> [Date] {
        var ticks: [Date] = []
        var date = calendar.startOfDay(for: start)
        while date <= end {
            if date >= start { ticks.append(date) }
            guard let next = calendar.date(byAdding: component, value: count, to: date) else { break }
            date = next
        }
        return ticks
    }
}
