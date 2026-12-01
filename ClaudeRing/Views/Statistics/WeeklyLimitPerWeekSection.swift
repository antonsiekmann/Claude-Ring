import Charts
import SwiftUI

/// How close each of the last weeks came to the weekly limit: a bar per
/// week at its highest level, colored like the popover's weekly bar, the
/// running week so far and a dash for a week Claude Ring didn't record.
/// Below, a hint at another plan where the weeks clearly suggest one.
struct WeeklyLimitPerWeekSection: View {
    let perWeek: WeeklyLimitPerWeek
    /// Where the bars turn orange and red, as in the popover.
    let thresholds: UsageThresholds
    /// The current plan, for the hint; nil gives none.
    let planName: String?

    var body: some View {
        StatisticsCard("Wochenlimit pro Woche") {
            WeeklyLimitPerWeekChart(perWeek: perWeek, thresholds: thresholds)
            Text("Wie viel vom Wochenlimit jede Woche bis zu ihrem Reset genutzt hat; unter dem Balken steht der Tag des Resets, bei der laufenden Woche „bisher“. „≥“: Claude Ring hat die letzten Stunden vor dem Reset nicht gesehen, die Woche kann mehr genutzt haben. Ein Strich: keine Daten, weil Claude Ring nicht lief oder Claude in der Woche nicht genutzt wurde.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let hint = WeeklyLimitPlanHint(perWeek: perWeek, planName: planName) {
                WeeklyLimitPlanHintView(hint: hint)
            }
        }
    }
}

/// A bar per week with its highest level on top, and the percents of the
/// limit on the leading side like the history's lines.
private struct WeeklyLimitPerWeekChart: View {
    let perWeek: WeeklyLimitPerWeek
    let thresholds: UsageThresholds

    var body: some View {
        let weeks = perWeek.weeks
        // Fixed places with the latest week on the right, so that the bars
        // keep their width and the running week its place while the first
        // weeks fill in. Places as categories rather than numbers: on a
        // number axis the labels land between the bars.
        let places = (0..<max(WeeklyLimitPerWeek.limit, weeks.count)).map(String.init)
        let first = places.count - weeks.count
        Chart {
            ForEach(Array(weeks.enumerated()), id: \.element.id) { index, week in
                // A week not recorded gets a bar of no height, to carry its dash.
                BarMark(
                    x: .value("Woche", places[first + index]),
                    y: .value("Höchststand", week.peak ?? 0),
                    width: .fixed(22)
                )
                // Lighter while the week still runs.
                .foregroundStyle(UsageLevel(usedPercent: week.peak ?? 0, thresholds: thresholds).color
                    .opacity(week.isRunning ? 0.55 : 1))
                .cornerRadius(2)
                .annotation(position: .top, spacing: 3) {
                    WeeklyPeakValue(peak: week.peak, isAtLeast: !week.isSeenToTheEnd)
                }
                .accessibilityLabel(week.isRunning
                    ? Text("Laufende Woche")
                    : Text("Woche bis \(week.end.formatted(.dateTime.day().month(.wide)))"))
                .accessibilityValue(WeeklyPeakValue.spoken(peak: week.peak, isAtLeast: !week.isSeenToTheEnd))
            }
        }
        .chartXScale(domain: places)
        // Room above a full bar for its value.
        .chartYScale(domain: 0...118)
        // Like the lines of the history: solid grid lines, percents on the leading side.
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
            AxisMarks(values: places) { value in
                AxisValueLabel {
                    if let place = value.as(String.self).flatMap({ Int($0) }), weeks.indices.contains(place - first) {
                        WeeklyPeakAxisLabel(week: weeks[place - first])
                    }
                }
            }
        }
        .overlay {
            if weeks.isEmpty {
                Text("Noch keine Daten")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 130)
    }
}

/// A week's highest level above its bar: the rounded percent, "≥" before
/// it for a week whose last hours Claude Ring didn't see, or a dash for a
/// week without data.
private struct WeeklyPeakValue: View {
    let peak: Double?
    var isAtLeast = false

    /// What VoiceOver reads for it.
    static func spoken(peak: Double?, isAtLeast: Bool) -> Text {
        guard let peak else { return Text("Keine Daten") }
        let percent = Int(peak.rounded())
        return isAtLeast ? Text("mindestens \(percent) %") : Text("\(percent) %")
    }

    var body: some View {
        Group {
            if let peak, isAtLeast {
                Text("≥ \(Int(peak.rounded())) %")
            } else if let peak {
                Text("\(Int(peak.rounded())) %")
            } else {
                Text(verbatim: "–")
            }
        }
        .font(.caption2)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
}

/// Under a bar: the day of the week's reset, "bisher" for the running week.
private struct WeeklyPeakAxisLabel: View {
    let week: WeeklyLimitPerWeek.Week

    var body: some View {
        if week.isRunning {
            Text("bisher")
        } else {
            Text(week.end, format: .dateTime.day().month(.twoDigits))
        }
    }
}

/// The hint at another plan, and what it rests on.
private struct WeeklyLimitPlanHintView: View {
    let hint: WeeklyLimitPlanHint

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "lightbulb")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(hint.text)
                Text("Eine grobe Schätzung allein aus dem Wochenlimit, mit etwa dem 5-Fachen von Pro für Max 5x und dem 20-Fachen für Max 20x. Sitzungslimits zählen nicht mit, und die tatsächlichen Limits von Anthropic können abweichen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }
}
