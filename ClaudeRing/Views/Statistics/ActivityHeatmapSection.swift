import Charts
import SwiftUI

/// When Claude Code works: the cost of the last days by weekday and hour, as
/// a heat map. The calendar's first weekday is the top row.
struct ActivityHeatmapSection: View {
    let hourly: [TokenStatistics.HourlyUsage]
    /// The days of the period the cost is from.
    var dayCount = TokenStatistics.dayCount
    @Environment(\.calendar) private var calendar

    var body: some View {
        StatisticsCard(.activity) {
            let highest = hourly.map(\.cost).max() ?? 0
            // Numeric rows, so every cell fills its hour and its day.
            Chart(hourly) { cell in
                let row = row(of: cell.weekday)
                RectangleMark(
                    xStart: .value("Stunde", cell.hour),
                    xEnd: .value("Stunde", cell.hour + 1),
                    yStart: .value("Wochentag", row),
                    yEnd: .value("Wochentag", row + 1)
                )
                .foregroundStyle(Color.accentColor.opacity(highest > 0 ? 0.15 + 0.85 * cell.cost / highest : 0))
                .cornerRadius(2)
            }
            .chartXScale(domain: 0...24)
            .chartYScale(domain: 0...7)
            .chartXAxis {
                AxisMarks(values: [0, 6, 12, 18, 24]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        Text("\(value.as(Int.self) ?? 0) Uhr")
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: (0..<7).map { Double($0) + 0.5 }) { value in
                    AxisValueLabel {
                        Text(label(atRow: value.as(Double.self) ?? 0))
                    }
                }
            }
            .frame(height: 190)
            .accessibilityLabel(Text("Kosten nach Wochentag und Uhrzeit"))
            Text("Kosten zu API-Listenpreisen nach Wochentag und Uhrzeit der letzten \(dayCount) Tage; je kräftiger, desto mehr.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Row 6 is at the top: the calendar's first weekday.
    private func row(of weekday: Int) -> Int {
        let position = (weekday - calendar.firstWeekday + 7) % 7
        return 6 - position
    }

    private func label(atRow center: Double) -> String {
        let position = 6 - Int(center.rounded(.down))
        let weekday = (calendar.firstWeekday - 1 + position) % 7 + 1
        return calendar.shortWeekdaySymbols[weekday - 1]
    }
}
