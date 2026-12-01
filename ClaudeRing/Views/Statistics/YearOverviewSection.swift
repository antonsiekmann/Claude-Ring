import SwiftUI

/// The last 53 weeks of Claude Code as a calendar, from the daily totals
/// Claude Ring keeps: a square per day, darker for more cost, below the
/// days with Claude Code, the longest and the current streak, the most
/// expensive day and what all the days kept cost together. Resting the
/// pointer on a day shows its date and cost.
/// The cells shrink to fit every week into the window's minimum width.
struct YearOverviewSection: View {
    /// The ledger's days, by local date.
    let days: [String: CostLedger.Day]
    let coveredSince: Date?
    /// Which day is today; fixed in snapshot tests.
    var now: Date = .now
    /// A day whose details show as if the pointer rested on it, for snapshot tests.
    var initialSelection: Date?
    @Environment(\.calendar) private var calendar

    var body: some View {
        let overview = YearOverview(totals: days, now: now, calendar: calendar)
        StatisticsCard(.yearOverview) {
            YearFigures(overview: overview, now: now)
                .padding(.bottom, 4)
            // VoiceOver reads the days one by one. Built here rather than in
            // the calendar, so hovering doesn't build them again.
            YearCalendar(overview: overview, initialSelection: initialSelection)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text("Kosten pro Tag der letzten 53 Wochen"))
                .accessibilityChildren {
                    ForEach(overview.days.filter { $0.kind != .future }) { day in
                        CalendarDayAccessibility(day: day)
                    }
                }
            YearLegend(thresholds: overview.thresholds)
            Text(Self.caption(coveredSince: coveredSince))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func caption(coveredSince: Date?) -> String {
        var text = String(localized: "Kosten zu API-Listenpreisen pro Tag; jede der vier Stufen umfasst etwa ein Viertel der Tage mit Claude Code. Eine Serie zählt aufeinanderfolgende Tage mit Kosten; ein Tag, den Claude Ring nicht erfasst hat, beendet sie.")
        if let coveredSince {
            text += " " + String(localized: "Aus den Tagessummen, die Claude Ring seit dem \(coveredSince.formatted(date: .long, time: .omitted)) sammelt; Claude Code selbst löscht seine Protokolle nach einiger Zeit.")
        }
        return text
    }

    /// "Di. 3. Nov. 2026" in the calendar and its time zone, where the
    /// day's start is midnight.
    static func dayStyle(calendar: Calendar) -> Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return style
    }
}

/// The five numbers above the calendar: in one row where there is room,
/// else the days and streaks above the two amounts, else two by two.
private struct YearFigures: View {
    let overview: YearOverview
    /// For the year of the total's first day.
    let now: Date
    @Environment(\.calendar) private var calendar

    var body: some View {
        let days = Text("\(overview.activeDays) von \(overview.knownDays)")
        let longest = Text(YearOverview.dayCountText(overview.longestStreak))
        let current = Text(YearOverview.dayCountText(overview.currentStreak))
        let priciest = Text(overview.mostExpensive?.cost.map { $0.formatted(.currency(code: "USD")) } ?? "–")
        let priciestDay = priciestLabel
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 28) {
                StatFigure(value: days, label: "Tage mit Claude Code")
                StatFigure(value: longest, label: "Längste Serie")
                StatFigure(value: current, label: "Aktuelle Serie")
                StatFigure(value: priciest, label: priciestDay)
                TotalFigure(total: overview.total, now: now)
                Spacer(minLength: 0)
            }
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                GridRow {
                    StatFigure(value: days, label: "Tage mit Claude Code")
                    StatFigure(value: longest, label: "Längste Serie")
                    StatFigure(value: current, label: "Aktuelle Serie")
                }
                GridRow {
                    StatFigure(value: priciest, label: priciestDay)
                    TotalFigure(total: overview.total, now: now)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                GridRow {
                    StatFigure(value: days, label: "Tage mit Claude Code")
                    StatFigure(value: longest, label: "Längste Serie")
                }
                GridRow {
                    StatFigure(value: current, label: "Aktuelle Serie")
                    StatFigure(value: priciest, label: priciestDay)
                }
                GridRow {
                    TotalFigure(total: overview.total, now: now)
                }
            }
        }
    }

    /// The day goes with the label: the amount alone would leave open when it was.
    private var priciestLabel: LocalizedStringKey {
        guard let day = overview.mostExpensive else { return "Teuerster Tag" }
        var style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return "Teuerster Tag · \(day.start.formatted(style))"
    }
}

/// What all the days the ledger keeps cost together, in whole dollars, and
/// since when: "9.876 $" above "Insgesamt seit 2. Feb.". Nothing without a
/// day. A view of its own: built by a property with an opaque result inside
/// the grid's rows, it could crash SwiftUI.
private struct TotalFigure: View {
    let total: YearOverview.Total?
    let now: Date
    @Environment(\.calendar) private var calendar

    var body: some View {
        if let total {
            StatFigure(value: Text(total.cost, format: .currency(code: "USD").precision(.fractionLength(0))),
                       label: "Insgesamt seit \(YearOverview.sinceText(total.since, now: now, calendar: calendar))")
        }
    }
}

/// The cells drawn in one canvas, the month names above them and every
/// other weekday's name beside them.
private struct YearCalendar: View {
    let overview: YearOverview
    /// The day under the pointer. Kept here, so hovering redraws only the calendar.
    @State private var hovered: Date?
    @Environment(\.calendar) private var calendar

    init(overview: YearOverview, initialSelection: Date?) {
        self.overview = overview
        _hovered = State(initialValue: initialSelection)
    }

    var body: some View {
        CalendarFrame(weekCount: overview.weekCount) {
            GeometryReader { proxy in
                let metrics = YearCalendarMetrics(width: proxy.size.width, weekCount: overview.weekCount)
                let hoveredDay = overview.days.first { $0.start == hovered && $0.kind != .future }
                // Placed by their alignment guides, which know their size.
                ZStack(alignment: .topLeading) {
                    Canvas { context, _ in
                        for day in overview.days {
                            YearCalendarPainter.draw(day.kind, in: metrics.frame(column: day.column, row: day.row),
                                                     cornerRadius: metrics.cornerRadius, context: &context)
                        }
                        if let hoveredDay {
                            let frame = metrics.frame(column: hoveredDay.column, row: hoveredDay.row).insetBy(dx: -1, dy: -1)
                            context.stroke(Path(roundedRect: frame, cornerRadius: metrics.cornerRadius + 1), with: .color(.primary),
                                           lineWidth: 1.5)
                        }
                    }
                    ForEach(overview.months) { label in
                        // From its column on; near the end it ends with the calendar instead of sticking out.
                        let x = metrics.frame(column: label.column, row: 0).minX
                        MonthName(month: label.month, calendar: calendar)
                            .alignmentGuide(.leading) { size in -min(x, max(0, metrics.width - size.width)) }
                    }
                    ForEach(overview.weekdays) { label in
                        let row = metrics.frame(column: 0, row: label.row)
                        WeekdayName(name: calendar.shortStandaloneWeekdaySymbols[label.weekday - 1])
                            .alignmentGuide(.top) { size in -(row.midY - size.height / 2) }
                    }
                    if let hoveredDay {
                        // Beside the cell, on the side with more room, and in the
                        // middle of the rows, so it stays within the calendar.
                        let frame = metrics.frame(column: hoveredDay.column, row: hoveredDay.row)
                        let onRight = hoveredDay.column < overview.weekCount / 2
                        let middle = (YearCalendarMetrics.monthHeight + metrics.height) / 2
                        CalendarDayDetails(day: hoveredDay)
                            .alignmentGuide(.leading) { size in onRight ? -(frame.maxX + 6) : -(frame.minX - 6 - size.width) }
                            .alignmentGuide(.top) { size in -max(0, middle - size.height / 2) }
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(.rect)
                .onContinuousHover { phase in
                    var day: Date?
                    if case .active(let location) = phase, let cell = metrics.cell(at: location) {
                        let index = cell.column * 7 + cell.row
                        if overview.days.indices.contains(index), overview.days[index].kind != .future {
                            day = overview.days[index].start
                        }
                    }
                    // Moving within a day changes nothing worth redrawing.
                    if day != hovered {
                        hovered = day
                    }
                }
            }
        }
    }
}

/// Where the calendar puts its cells at a width: square cells as large as
/// the width allows for every week, at most about the size of GitHub's.
/// Steps of half a point keep the cells sharp on Retina displays.
struct YearCalendarMetrics: Equatable, Sendable {
    /// For the weekday names, before the first column.
    static let labelWidth: CGFloat = 26
    /// For the month names, above the first row.
    static let monthHeight: CGFloat = 16
    /// From one column to the next at the most: 12-point cells, 3 apart.
    static let maximumPitch: CGFloat = 15

    let weekCount: Int
    /// From one column or row to the next.
    let pitch: CGFloat
    /// Between two cells.
    let gap: CGFloat

    init(width: CGFloat, weekCount: Int) {
        self.weekCount = max(1, weekCount)
        let fitting = max(0, width - Self.labelWidth) / CGFloat(self.weekCount)
        pitch = (min(fitting, Self.maximumPitch) * 2).rounded(.down) / 2
        gap = min(3, max(1, (pitch * 0.4).rounded() / 2))
    }

    var cellSize: CGFloat { max(0, pitch - gap) }
    var cornerRadius: CGFloat { max(1, cellSize / 5) }
    /// From the weekday names to the last column's end.
    var width: CGFloat { Self.labelWidth + CGFloat(weekCount) * pitch - gap }
    /// From the month names to the last row's end.
    var height: CGFloat { Self.monthHeight + 7 * pitch - gap }

    /// With as much room as the cells take at their largest.
    static func idealWidth(weekCount: Int) -> CGFloat {
        labelWidth + CGFloat(max(1, weekCount)) * maximumPitch
    }

    func frame(column: Int, row: Int) -> CGRect {
        CGRect(x: Self.labelWidth + CGFloat(column) * pitch, y: Self.monthHeight + CGFloat(row) * pitch,
               width: cellSize, height: cellSize)
    }

    /// The cell under a point, the gaps after it included, so the details
    /// don't flicker on the way from one cell to the next.
    func cell(at point: CGPoint) -> (column: Int, row: Int)? {
        let x = point.x - Self.labelWidth
        let y = point.y - Self.monthHeight
        guard pitch > 0, x >= 0, y >= 0 else { return nil }
        let column = Int(x / pitch)
        let row = Int(y / pitch)
        guard column < weekCount, row < 7 else { return nil }
        return (column, row)
    }
}

/// Gives the calendar the height its square cells need at the width it gets.
private struct CalendarFrame: Layout {
    let weekCount: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let offered = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let width = offered ?? YearCalendarMetrics.idealWidth(weekCount: weekCount)
        return CGSize(width: width, height: YearCalendarMetrics(width: width, weekCount: weekCount).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// How a cell looks, the same in the calendar and in its legend.
private enum YearCalendarPainter {
    static func draw(_ kind: YearOverview.Kind, in rect: CGRect, cornerRadius: CGFloat, context: inout GraphicsContext) {
        switch kind {
        case .future:
            break
        case .unknown:
            // No fill: nothing is known about the day.
            let outline = Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: max(0, cornerRadius - 0.5))
            context.stroke(outline, with: .style(.separator), lineWidth: 1)
        case .idle:
            context.fill(Path(roundedRect: rect, cornerRadius: cornerRadius), with: .style(.fill.tertiary))
        case .active(let level):
            context.fill(Path(roundedRect: rect, cornerRadius: cornerRadius),
                         with: .color(StatisticsPalette.accent.opacity(opacity(of: level))))
        }
    }

    /// From faint to full in four steps, on the scale of the heat map of weekdays and hours.
    static func opacity(of level: Int) -> Double {
        0.15 + 0.85 * Double(min(max(level, 1), 4)) / 4
    }
}

/// A month's short name, like "Nov", in the calendar's time zone.
private struct MonthName: View {
    let month: Date
    let calendar: Calendar

    var body: some View {
        Text(month, format: style)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize()
    }

    private var style: Date.FormatStyle {
        var style = Date.FormatStyle.dateTime.month(.abbreviated)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return style
    }
}

/// A weekday's short name, like "Mo".
private struct WeekdayName: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize()
    }
}

/// A day's date and cost, beside its cell.
private struct CalendarDayDetails: View {
    let day: YearOverview.Day
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(day.start, format: YearOverviewSection.dayStyle(calendar: calendar))
                .font(.caption)
                .foregroundStyle(.secondary)
            Group {
                if let cost = day.cost {
                    Text(cost, format: .currency(code: "USD"))
                } else {
                    Text("Nicht erfasst")
                }
            }
            .font(.callout.weight(.semibold))
        }
        .padding(8)
        .fixedSize()
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
        // Opaque below the material: the cells around it are too busy to show through.
        .background(.background, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
    }
}

/// A day for VoiceOver, which reads the calendar day by day.
private struct CalendarDayAccessibility: View {
    let day: YearOverview.Day
    @Environment(\.calendar) private var calendar

    var body: some View {
        Rectangle()
            .accessibilityLabel(Text(day.start, format: YearOverviewSection.dayStyle(calendar: calendar)))
            .accessibilityValue(day.cost.map { Text($0, format: .currency(code: "USD")) } ?? Text("Nicht erfasst"))
    }
}

/// What the looks mean: an outline for the days not collected, and the
/// steps from none to the most. The steps' amounts are in the tooltip.
private struct YearLegend: View {
    let thresholds: [Double]

    var body: some View {
        HStack(spacing: 4) {
            LegendCell(kind: .unknown)
            Text("nicht erfasst")
            Spacer(minLength: 12)
            HStack(spacing: 4) {
                Text("weniger")
                LegendCell(kind: .idle)
                ForEach(1...4, id: \.self) { level in
                    LegendCell(kind: .active(level: level))
                }
                Text("mehr")
            }
            .help(stepsHelp)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        // VoiceOver reads each day's cost instead.
        .accessibilityHidden(true)
    }

    private var stepsHelp: String {
        guard thresholds.count == 3 else { return "" }
        let amounts = thresholds.map { $0.formatted(.currency(code: "USD")) }
        return String(localized: "Eine Stufe dunkler über \(amounts[0]), \(amounts[1]) und \(amounts[2]) am Tag")
    }
}

/// One cell of the legend.
private struct LegendCell: View {
    let kind: YearOverview.Kind

    var body: some View {
        Canvas { context, size in
            YearCalendarPainter.draw(kind, in: CGRect(origin: .zero, size: size), cornerRadius: 2, context: &context)
        }
        .frame(width: 10, height: 10)
    }
}
