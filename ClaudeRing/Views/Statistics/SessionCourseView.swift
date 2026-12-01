import Charts
import SwiftUI

/// A session's answers over time, in the popover of its row in the
/// statistics' sessions card: its figures, a bar per answer for its cost
/// with the subagents' in a second color, and below them the main
/// conversation's context, marked where Claude Code compacted it. Two
/// charts on one axis of answers instead of one with two scales. Resting
/// the pointer on an answer shows its time, model, tokens and cost.
struct SessionCourseView: View {
    let course: SessionCourse
    /// The session's row, for its project, period and model.
    let session: TokenStatistics.SessionCost
    /// The answer under the pointer. Kept here, so both charts mark it.
    @State private var hovered: Int?

    /// The popover's width; its height follows the content.
    nonisolated static let width: CGFloat = 520
    nonisolated static let padding: CGFloat = 16

    init(course: SessionCourse, session: TokenStatistics.SessionCost, initialSelection: Int? = nil) {
        self.course = course
        self.session = session
        _hovered = State(initialValue: initialSelection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.project)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: "\(SessionsSection.period(of: session)) · \(session.model)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            CourseFigures(course: course)
            if !course.isEmpty {
                // The times go below the lower chart; without a main
                // conversation, there is no context to show.
                let showsContext = !course.contextLine.isEmpty
                VStack(alignment: .leading, spacing: 6) {
                    Text("Kosten pro Antwort")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    CourseCostChart(course: course, hovered: hovered, showsTimes: !showsContext) { hovered = $0 }
                        .frame(height: showsContext ? 120 : 140)
                    if showsContext {
                        Text("Kontext der Hauptunterhaltung")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 6)
                        CourseContextChart(course: course, hovered: hovered) { hovered = $0 }
                            .frame(height: 110)
                    }
                }
                CourseLegend(course: course)
                Group {
                    if course.compactions.isEmpty {
                        Text("Ein Balken pro Antwort, in der Reihenfolge, in der sie kamen.")
                    } else {
                        Text("Ein Balken pro Antwort, in der Reihenfolge, in der sie kamen. Wo der Kontext der Hauptunterhaltung auf weniger als die Hälfte fiel, hat Claude Code die Unterhaltung meist komprimiert; auch ein Sprung zurück zu einer früheren Nachricht verkleinert ihn.")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Self.padding)
        .frame(width: Self.width, alignment: .leading)
    }
}

/// The session's answers, the time from the first to the last, what they
/// cost, the dearest answer and the largest context: in one row where there
/// is room, else three and two.
private struct CourseFigures: View {
    let course: SessionCourse
    @Environment(\.locale) private var locale

    var body: some View {
        let answers = Text(course.answers.count, format: .number)
        let duration = Text(course.isEmpty ? "–" : SessionCourse.durationText(course.duration, locale: locale))
        let cost = Text(course.cost, format: .currency(code: "USD"))
        let dearest = Text(course.mostExpensive.map { ExpensiveAnswers.costText($0.record.cost, locale: locale) } ?? "–")
        let context = Text(course.largestContext.map { $0.context.formatted(.number.notation(.compactName).locale(locale)) } ?? "–")
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 22) {
                StatFigure(value: answers, label: "Antworten")
                StatFigure(value: duration, label: "Dauer")
                StatFigure(value: cost, label: "Kosten")
                StatFigure(value: dearest, label: "teuerste Antwort")
                StatFigure(value: context, label: "größter Kontext")
                Spacer(minLength: 0)
            }
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 10) {
                GridRow {
                    StatFigure(value: answers, label: "Antworten")
                    StatFigure(value: duration, label: "Dauer")
                    StatFigure(value: cost, label: "Kosten")
                }
                GridRow {
                    StatFigure(value: dearest, label: "teuerste Antwort")
                    StatFigure(value: context, label: "größter Kontext")
                }
            }
        }
    }
}

/// A bar per answer for its cost, the subagents' in their own color, with
/// the tooltip of the answer under the pointer.
private struct CourseCostChart: View {
    let course: SessionCourse
    let hovered: Int?
    /// Puts the times below the bars, when no context chart follows.
    let showsTimes: Bool
    let hover: (Int?) -> Void
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        // Made again when the pointer moves, which is quick next to drawing them.
        let halfWidth = course.barHalfWidth
        let bars = course.answers.map { CostBar(answer: $0, halfWidth: halfWidth, hovered: hovered) }
        Chart {
            RectanglePlot(
                bars,
                xStart: .value("Antwort", \.start),
                xEnd: .value("Antwort", \.end),
                yStart: .value("Kosten", \.bottom),
                yEnd: .value("Kosten", \.cost)
            )
            .foregroundStyle(\.color)
            .opacity(\.opacity)
            ForEach(course.compactions) { answer in
                RuleMark(x: .value("Antwort", answer.position - 0.5))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(CourseStyle.compactionLine)
            }
            if let answer = hovered.flatMap({ course.answer(at: $0) }) {
                // Beside the answer, on the side with more room, like the daily cost.
                RuleMark(x: .value("Antwort", answer.position))
                    .foregroundStyle(CourseStyle.hoverLine)
                    .annotation(
                        position: course.isInRightHalf(answer) ? .leading : .trailing, alignment: .top, spacing: 8,
                        overflowResolution: .init(x: .disabled, y: .disabled)
                    ) {
                        AnswerDetails(answer: answer)
                    }
            }
        }
        .chartXScale(domain: course.chartDomain)
        // Headroom above the dearest answer instead of up to the next round amount.
        .chartYScale(domain: 0...max((course.mostExpensive?.record.cost ?? 0) * 1.15, 0.01))
        .chartXAxis {
            AxisMarks(values: course.axisAnswers().map(Double.init)) { value in
                AxisGridLine()
                if showsTimes {
                    AxisValueLabel(anchor: course.axisAnchor(at: value.as(Double.self))) {
                        Text(verbatim: course.axisTime(at: value.as(Double.self), calendar: calendar, locale: locale))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let cost = value.as(Double.self) {
                        Text(cost, format: .currency(code: "USD").precision(.significantDigits(1...3)))
                            .frame(width: CourseStyle.axisLabelWidth, alignment: .leading)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            AnswerHover(proxy: proxy, count: course.answers.count, hovered: hovered, hover: hover)
        }
    }
}

/// An answer's bar in the cost chart, measured in answers along the axis.
private struct CostBar {
    let start: Double
    let end: Double
    let cost: Double
    let color: Color
    /// The other bars fade while the pointer rests on one, as in the daily
    /// cost; not where bars overlap, as overlapping faded bars hardly fade.
    let opacity: CGFloat

    var bottom: Double { 0 }

    init(answer: SessionCourse.Answer, halfWidth: Double, hovered: Int?) {
        start = answer.position - halfWidth
        end = answer.position + halfWidth
        cost = answer.record.cost
        color = answer.barColor
        opacity = hovered == nil || hovered == answer.id || halfWidth > 0.5 ? 1 : 0.4
    }
}

/// The main conversation's context at each of its answers, marked where
/// Claude Code compacted it, above the times of the answers.
private struct CourseContextChart: View {
    let course: SessionCourse
    let hovered: Int?
    let hover: (Int?) -> Void
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    /// Up to this many answers get a dot each; more would blur into the line.
    private static let dotLimit = 40

    var body: some View {
        Chart {
            AreaPlot(course.contextLine, x: .value("Antwort", \.position), y: .value("Kontext", \.context))
                .foregroundStyle(CourseStyle.main.opacity(0.12))
            LinePlot(course.contextLine, x: .value("Antwort", \.position), y: .value("Kontext", \.context))
                .foregroundStyle(CourseStyle.main)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            if course.contextLine.count <= Self.dotLimit {
                PointPlot(course.contextLine, x: .value("Antwort", \.position), y: .value("Kontext", \.context))
                    .foregroundStyle(CourseStyle.main)
                    .symbolSize(16)
            }
            ForEach(course.compactions) { answer in
                RuleMark(x: .value("Antwort", answer.position - 0.5))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(CourseStyle.compactionLine)
                    // After the drop, where the line runs low.
                    .annotation(position: .trailing, alignment: .topLeading, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .plot), y: .disabled)) {
                        Text("komprimiert")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
            if let answer = hovered.flatMap({ course.answer(at: $0) }) {
                RuleMark(x: .value("Antwort", answer.position))
                    .foregroundStyle(CourseStyle.hoverLine)
                if answer.tellsContext {
                    PointMark(x: .value("Antwort", answer.position), y: .value("Kontext", answer.context))
                        .foregroundStyle(CourseStyle.main)
                        .symbolSize(40)
                }
            }
        }
        .chartXScale(domain: course.chartDomain)
        .chartYScale(domain: 0...max(Int(Double(course.largestContext?.context ?? 0) * 1.15), 1))
        .chartXAxis {
            AxisMarks(values: course.axisAnswers().map(Double.init)) { value in
                AxisGridLine()
                AxisValueLabel(anchor: course.axisAnchor(at: value.as(Double.self))) {
                    Text(verbatim: course.axisTime(at: value.as(Double.self), calendar: calendar, locale: locale))
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let tokens = value.as(Int.self) {
                        Text(tokens.formatted(.number.notation(.compactName).locale(locale)))
                            .frame(width: CourseStyle.axisLabelWidth, alignment: .leading)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            AnswerHover(proxy: proxy, count: course.answers.count, hovered: hovered, hover: hover)
        }
    }
}

/// Follows the pointer over a chart's plot and reports the answer under it.
private struct AnswerHover: View {
    let proxy: ChartProxy
    let count: Int
    let hovered: Int?
    let hover: (Int?) -> Void

    var body: some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.clear)
                .contentShape(.rect)
                .onContinuousHover { phase in
                    var answer: Int?
                    if case .active(let location) = phase {
                        answer = self.answer(at: location, geometry: geometry)
                    }
                    // Moving within an answer changes nothing worth redrawing.
                    if answer != hovered {
                        hover(answer)
                    }
                }
        }
    }

    /// The nearest answer to the pointer, if it is over the plot.
    private func answer(at location: CGPoint, geometry: GeometryProxy) -> Int? {
        guard let plotFrame = proxy.plotFrame.map({ geometry[$0] }), plotFrame.contains(location),
              let position: Double = proxy.value(atX: location.x - plotFrame.minX)
        else { return nil }
        let index = Int(position.rounded())
        return (0..<count).contains(index) ? index : nil
    }
}

/// One answer, as a tooltip beside it: when it came, what it cost, who
/// gave it and how many tokens it sent and wrote.
private struct AnswerDetails: View {
    let answer: SessionCourse.Answer
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale

    var body: some View {
        // Exact here, where there is room for every digit.
        let tokens = { (value: Int) in value.formatted(.number.locale(locale)) }
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: SessionCourse.timeText(of: answer, calendar: calendar, locale: locale))
                .foregroundStyle(.secondary)
            Text(ExpensiveAnswers.costText(answer.record.cost, locale: locale))
                .font(.callout.weight(.semibold))
            HStack(spacing: 6) {
                Circle()
                    .fill(answer.barColor)
                    .frame(width: 7, height: 7)
                Text(verbatim: SessionCourse.modelText(of: answer))
            }
            Text("Kontext: \(tokens(answer.context)) Tokens")
            Text("Ausgabe: \(tokens(answer.record.counts.output)) Tokens")
            if answer.followsCompaction {
                Text("Hier fiel der Kontext auf weniger als die Hälfte, meist weil Claude Code komprimiert hat.")
                    .foregroundStyle(.secondary)
            }
            if answer.record.isEstimate {
                Text(ExpensiveAnswers.estimateNote)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .padding(8)
        .fixedSize()
        .background(.regularMaterial, in: .rect(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
    }
}

/// What the colors and the dashed lines stand for; only what the charts show.
private struct CourseLegend: View {
    let course: SessionCourse

    var body: some View {
        HStack(spacing: 16) {
            if course.hasMainConversation {
                LegendSwatch(color: CourseStyle.main, title: "Hauptunterhaltung")
            }
            if course.hasSubagents {
                LegendSwatch(color: CourseStyle.subagent, title: "Subagenten")
            }
            if !course.compactions.isEmpty {
                HStack(spacing: 6) {
                    Path { path in
                        path.move(to: CGPoint(x: 0.5, y: 0))
                        path.addLine(to: CGPoint(x: 0.5, y: 10))
                    }
                    .stroke(.secondary, style: CourseStyle.compactionLine)
                    .frame(width: 1, height: 10)
                    Text("komprimiert")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// A colored square before the name of what it stands for.
private struct LegendSwatch: View {
    let color: Color
    let title: LocalizedStringKey

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(title)
        }
    }
}

/// The colors, lines and measures of the course's charts.
private enum CourseStyle {
    /// The main conversation in the statistics' first color, subagents in
    /// the second, which stays apart from it for color-blind people too.
    static let main = StatisticsPalette.accent
    static let subagent = StatisticsPalette.series(1)
    static let compactionLine = StrokeStyle(lineWidth: 1, dash: [3, 3])
    static let hoverLine = Color.primary.opacity(0.3)
    /// Both charts' labels take the same room, so their plots line up.
    static let axisLabelWidth: CGFloat = 52
    /// About what is left of the popover for the plots beside their labels.
    static let plotWidth: Double = SessionCourseView.width - 2 * SessionCourseView.padding - axisLabelWidth - 10
}

private extension SessionCourse {
    /// Room for at least this many answers along the axis.
    static let minimumSteps = 12

    /// The answer at `index`, if there is one.
    func answer(at index: Int) -> Answer? {
        answers.indices.contains(index) ? answers[index] : nil
    }

    /// The few answers of a short session in the middle: a single bar
    /// across the whole width would read as something else.
    var chartDomain: ClosedRange<Double> {
        let padding = Double(max(0, Self.minimumSteps - answers.count)) / 2
        return (-0.5 - padding)...(Double(answers.count) - 0.5 + padding)
    }

    /// Half a bar's width, in answers: with a gap while bars are a few
    /// points wide; without one, and at least a point wide, where there are
    /// many, as narrower bars only look paler.
    var barHalfWidth: Double {
        let step = CourseStyle.plotWidth / Double(max(answers.count, Self.minimumSteps))
        return step >= 3 ? 0.35 : max(0.5, 0.5 / step)
    }

    func isInRightHalf(_ answer: Answer) -> Bool {
        answer.id * 2 >= answers.count
    }

    /// Where the time below the answer at `position` hangs: once the answers
    /// fill the axis, the first label starts at its answer and the last ends
    /// there, as centered they would stick out.
    func axisAnchor(at position: Double?) -> UnitPoint {
        guard answers.count >= Self.minimumSteps, let position else { return .top }
        let index = Int(position.rounded())
        return index == 0 ? .topLeading : index == answers.count - 1 ? .topTrailing : .top
    }

    /// The time of the answer at `position`, with its weekday when the
    /// session runs across days.
    func axisTime(at position: Double?, calendar: Calendar, locale: Locale) -> String {
        guard let position, let answer = answer(at: Int(position.rounded())) else { return "" }
        return SessionCourse.axisLabel(for: answer.record.date, spansDays: spansDays(calendar: calendar), calendar: calendar,
                                       locale: locale)
    }
}

private extension SessionCourse.Answer {
    var barColor: Color { isSubagent ? CourseStyle.subagent : CourseStyle.main }
}
