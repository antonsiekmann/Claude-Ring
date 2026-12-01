import Charts
import SwiftUI

// MARK: - Pages

/// How the report fills A4 pages: blocks of fixed height one below the
/// other. A table that doesn't fit where it would start moves to the next
/// page; only one longer than a whole page is split between two rows, its
/// title repeated above the rest. Fixed heights let the pages be counted
/// before anything is drawn; every row keeps to its lines, so they hold.
struct StatisticsReportLayout: Equatable, Sendable {
    /// A4 portrait in points: 210 × 297 mm.
    static let pageSize = CGSize(width: 595.28, height: 841.89)
    static let horizontalMargin: CGFloat = 50
    static let topMargin: CGFloat = 40
    /// Below the content: the footer and the margin under it.
    static let bottomMargin: CGFloat = 58
    /// Below the footer.
    static let footerMargin: CGFloat = 24
    static let blockSpacing: CGFloat = 22

    static let headerHeight: CGFloat = 104
    static let figuresHeight: CGFloat = 130
    static let chartHeight: CGFloat = 196
    static let tableTitleHeight: CGFloat = 24
    static let columnsHeight: CGFloat = 18
    static let rowHeight: CGFloat = 19
    /// Two lines: the project, below it the time.
    static let sessionRowHeight: CGFloat = 30
    static let totalHeight: CGFloat = 22
    /// Up to two lines.
    static let captionHeight: CGFloat = 24
    /// A long table starts at the end of a page only with this many rows.
    static let minimumRows = 3

    static var contentWidth: CGFloat { pageSize.width - 2 * horizontalMargin }
    static var contentHeight: CGFloat { pageSize.height - topMargin - bottomMargin }

    enum Table: CaseIterable, Equatable, Sendable {
        case models, projects, branches, sessions
    }

    /// A note below a table's last rows.
    enum Caption: Equatable, Sendable {
        case estimates, branches, withoutBranch, sessions
    }

    enum Block: Equatable, Sendable {
        /// The title, the period, the project, when it was made and the plan.
        case header
        /// The key figures and what the amounts are.
        case figures
        /// The daily cost by model.
        case chart
        /// Some rows of a table: its title above them, and below its last
        /// rows, the total, if it has one, and its captions.
        case table(Table, rows: Range<Int>, isContinued: Bool, isLast: Bool)
    }

    struct Page: Equatable, Sendable {
        var blocks: [Block] = []
    }

    let pages: [Page]

    init(report: StatisticsReport) {
        var builder = Builder(report: report)
        builder.place(.header)
        builder.place(.figures)
        builder.place(.chart)
        for table in Table.allCases {
            builder.place(table)
        }
        pages = builder.finish()
    }

    static func height(of block: Block, in report: StatisticsReport) -> CGFloat {
        switch block {
        case .header: headerHeight
        case .figures: figuresHeight
        case .chart: chartHeight
        case let .table(table, rows, _, isLast):
            tableTitleHeight + columnsHeight + CGFloat(rows.count) * rowHeight(of: table)
                + (isLast ? endHeight(of: table, in: report) : 0)
        }
    }

    static func rowCount(of table: Table, in report: StatisticsReport) -> Int {
        table == .sessions ? report.sessions.count : rows(of: table, in: report).count
    }

    /// The rows of a table of shares; none for the sessions.
    static func rows(of table: Table, in report: StatisticsReport) -> [StatisticsReport.Row] {
        switch table {
        case .models: report.models
        case .projects: report.projects
        case .branches: report.branches
        case .sessions: []
        }
    }

    static func rowHeight(of table: Table) -> CGFloat {
        table == .sessions ? sessionRowHeight : rowHeight
    }

    /// The period's tokens and cost below the models and the projects, for
    /// adding up; below the branches they would only show the same again.
    static func hasTotal(_ table: Table) -> Bool {
        table == .models || table == .projects
    }

    static func captions(of table: Table, in report: StatisticsReport) -> [Caption] {
        switch table {
        case .models: report.includesEstimates ? [.estimates] : []
        case .projects: []
        case .branches: report.hasAnswersWithoutBranch ? [.branches, .withoutBranch] : [.branches]
        case .sessions: [.sessions]
        }
    }

    /// What follows a table's last rows.
    static func endHeight(of table: Table, in report: StatisticsReport) -> CGFloat {
        (hasTotal(table) ? totalHeight : 0) + CGFloat(captions(of: table, in: report).count) * captionHeight
    }

    /// Fills one page after the other.
    private struct Builder {
        let report: StatisticsReport
        private var pages: [Page] = []
        private var page = Page()
        private var used: CGFloat = 0

        init(report: StatisticsReport) {
            self.report = report
        }

        /// What is left of the page for the next block, after the space before it.
        private var room: CGFloat {
            StatisticsReportLayout.contentHeight - used - (page.blocks.isEmpty ? 0 : StatisticsReportLayout.blockSpacing)
        }

        mutating func place(_ block: Block) {
            let height = StatisticsReportLayout.height(of: block, in: report)
            if height > room, !page.blocks.isEmpty {
                breakPage()
            }
            append(block, height: height)
        }

        mutating func place(_ table: Table) {
            let count = StatisticsReportLayout.rowCount(of: table, in: report)
            let rowHeight = StatisticsReportLayout.rowHeight(of: table)
            let frame = StatisticsReportLayout.tableTitleHeight + StatisticsReportLayout.columnsHeight
            let end = StatisticsReportLayout.endHeight(of: table, in: report)
            var start = 0
            while start < count {
                let left = count - start
                let whole = frame + CGFloat(left) * rowHeight + end
                if whole <= room || page.blocks.isEmpty && left == 1 {
                    append(.table(table, rows: start..<count, isContinued: start > 0, isLast: true), height: whole)
                    return
                }
                // A table that fits on a page of its own isn't torn apart.
                if whole <= StatisticsReportLayout.contentHeight, !page.blocks.isEmpty {
                    breakPage()
                    continue
                }
                // As many rows as fit, but not the last: it carries the
                // total and the captions onto the next page.
                let fitting = max(0, Int(((room - frame) / rowHeight).rounded(.down)))
                let rows = page.blocks.isEmpty ? max(1, min(fitting, left - 1)) : min(fitting, left - 1)
                if page.blocks.isEmpty || rows >= StatisticsReportLayout.minimumRows {
                    let block = Block.table(table, rows: start..<(start + rows), isContinued: start > 0, isLast: false)
                    append(block, height: frame + CGFloat(rows) * rowHeight)
                    start += rows
                }
                breakPage()
            }
        }

        mutating func finish() -> [Page] {
            if !page.blocks.isEmpty {
                breakPage()
            }
            return pages
        }

        private mutating func append(_ block: Block, height: CGFloat) {
            used += (page.blocks.isEmpty ? 0 : StatisticsReportLayout.blockSpacing) + height
            page.blocks.append(block)
        }

        private mutating func breakPage() {
            pages.append(page)
            page = Page()
            used = 0
        }
    }
}

// MARK: - Rendering

/// Draws the report into a PDF of A4 pages. Each page is a SwiftUI view
/// that `ImageRenderer` draws into the PDF context, so text and bars stay
/// vector graphics: sharp at any zoom, and the text can be searched and copied.
@MainActor
enum StatisticsReportPDF {
    /// The locale and calendar are the window's, as an image renderer
    /// doesn't inherit them; the days are those of the calendar's time zone.
    static func data(_ report: StatisticsReport, locale: Locale = .current, calendar: Calendar = .current) throws -> Data {
        let pages = StatisticsReportLayout(report: report).pages
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: StatisticsReportLayout.pageSize)
        let info: [String: String] = [
            kCGPDFContextTitle as String: String(localized: "Claude Code · Bericht"),
            kCGPDFContextCreator as String: "Claude Ring",
        ]
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, info as CFDictionary)
        else { throw CocoaError(.fileWriteUnknown) }

        for (index, page) in pages.enumerated() {
            let view = StatisticsReportPage(report: report, page: page, number: index + 1, count: pages.count)
                .environment(\.locale, locale)
                .environment(\.calendar, calendar)
                .environment(\.timeZone, calendar.timeZone)
            let renderer = ImageRenderer(content: view)
            renderer.proposedSize = ProposedViewSize(StatisticsReportLayout.pageSize)
            renderer.render { _, draw in
                context.beginPDFPage(nil)
                draw(context)
                context.endPDFPage()
            }
        }
        context.closePDF()
        return data as Data
    }
}

// MARK: - Page

/// One A4 page of the report: its blocks one below the other, and a footer
/// with the period and the page number, as pages get separated. Always
/// light with colors of its own, like the share card: paper has no dark mode.
struct StatisticsReportPage: View {
    let report: StatisticsReport
    let page: StatisticsReportLayout.Page
    /// From 1.
    let number: Int
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: StatisticsReportLayout.blockSpacing) {
                ForEach(page.blocks.indices, id: \.self) { index in
                    ReportBlock(report: report, block: page.blocks[index])
                }
            }
            .frame(width: StatisticsReportLayout.contentWidth, height: StatisticsReportLayout.contentHeight, alignment: .top)
            Spacer(minLength: 0)
            ReportFooter(report: report, number: number, count: count)
                .frame(width: StatisticsReportLayout.contentWidth)
        }
        .padding(.top, StatisticsReportLayout.topMargin)
        .padding(.bottom, StatisticsReportLayout.footerMargin)
        .frame(width: StatisticsReportLayout.pageSize.width, height: StatisticsReportLayout.pageSize.height)
        .foregroundStyle(ReportStyle.ink)
        .background(ReportStyle.paper)
        .environment(\.colorScheme, .light)
    }
}

/// One block, in the height the layout gave it.
private struct ReportBlock: View {
    let report: StatisticsReport
    let block: StatisticsReportLayout.Block

    var body: some View {
        Group {
            switch block {
            case .header:
                ReportHeader(report: report)
            case .figures:
                ReportFigures(report: report)
            case .chart:
                ReportChart(report: report)
            case let .table(table, rows, isContinued, isLast):
                ReportTable(report: report, table: table, rows: rows, isContinued: isContinued, isLast: isLast)
            }
        }
        .frame(width: StatisticsReportLayout.contentWidth, height: StatisticsReportLayout.height(of: block, in: report),
               alignment: .topLeading)
    }
}

// MARK: - Blocks

/// The title, then what the report covers and when it was made.
private struct ReportHeader: View {
    let report: StatisticsReport
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Claude Code · Bericht")
                    .font(.system(size: 22, weight: .semibold))
                Spacer(minLength: 0)
                Text(verbatim: "Claude Ring")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(ReportStyle.secondaryInk)
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                ReportDetail(label: "Zeitraum", value: StatisticsReport.periodDetail(
                    dayCount: report.days.count, from: report.firstDay, to: report.lastDay, locale: locale, calendar: calendar))
                ReportDetail(label: "Projekt", value: report.projectName ?? String(localized: "Alle Projekte"))
                if let planName = report.planName {
                    ReportDetail(label: "Plan", value: planName)
                }
                ReportDetail(label: "Erstellt am", value: StatisticsReport.createdText(report.created, locale: locale, calendar: calendar))
            }
            .font(.system(size: 9.5))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        // At the block's foot, however many details there are.
        .overlay(alignment: .bottom) {
            ReportRule(width: 0.75)
        }
    }
}

/// A line of the header's details.
private struct ReportDetail: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        GridRow {
            Text(label)
                .foregroundStyle(ReportStyle.secondaryInk)
            Text(verbatim: value)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

/// The key figures, and what the amounts and the working time are.
private struct ReportFigures: View {
    let report: StatisticsReport
    @Environment(\.locale) private var locale

    /// Single answers measure no time; under a minute would read "0 Min.".
    private var showsWorkingTime: Bool {
        report.workingTime >= DailyDigest.minimumWorkingTime
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 22) {
                ReportFigure(value: StatisticsReport.costText(report.cost, locale: locale), label: "Kosten zu API-Listenpreisen",
                             isHero: true)
                Spacer(minLength: 0)
                ReportFigure(value: StatisticsReport.compactTokensText(report.tokens, locale: locale), label: "Tokens")
                if showsWorkingTime {
                    ReportFigure(value: WorkingTime.text(report.workingTime, locale: locale), label: "Arbeitszeit")
                }
                ReportFigure(value: report.answers.formatted(.number.locale(locale)), label: "Antworten")
                ReportFigure(value: report.sessionCount.formatted(.number.locale(locale)), label: "Sitzungen")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Alle Beträge in US-Dollar zu den API-Listenpreisen von Anthropic vom \(APIPricing.pricesAsOfText(locale: locale)): so viel hätten dieselben Tokens über die API gekostet. Das ist nicht, was ein Claude-Abo kostet: Mit einem Abo fallen diese Beträge nicht an. Erfasst ist nur Claude Code auf diesem Mac.")
                    .lineLimit(4)
                if showsWorkingTime {
                    Text("Arbeitszeit: die Zeit zwischen den Antworten derselben Sitzung, ihre Subagenten eingeschlossen. Pausen über \(Int(WorkingTime.pauseLimit / 60)) Minuten zählen nicht, gleichzeitige Sitzungen zählen jede für sich.")
                        .lineLimit(2)
                }
            }
            .font(.system(size: 8))
            .foregroundStyle(ReportStyle.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ReportStyle.fill, in: .rect(cornerRadius: 6))
        }
    }
}

/// A number above its label; the cost is larger.
private struct ReportFigure: View {
    let value: String
    let label: LocalizedStringKey
    var isHero = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(.system(size: isHero ? 24 : 15, weight: isHero ? .bold : .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 8.5))
                .foregroundStyle(ReportStyle.secondaryInk)
                .lineLimit(1)
        }
        // The cost keeps its size; the others give way first.
        .layoutPriority(isHero ? 1 : 0)
    }
}

/// Each day's cost as bars stacked by model, like the window's chart
/// without its pointer: dates below, amounts beside, the models below it.
private struct ReportChart: View {
    let report: StatisticsReport
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        let chart = report.chart
        VStack(alignment: .leading, spacing: 8) {
            Text("Kosten pro Tag")
                .font(.system(size: 11.5, weight: .semibold))
            Chart(chart.bars) { bar in
                BarMark(
                    x: .value("Tag", bar.day, unit: .day),
                    y: .value("Kosten", bar.cost),
                    width: .ratio(0.7)
                )
                .foregroundStyle(by: .value("Reihe", chart.series[bar.series].name))
                .cornerRadius(1.5)
            }
            .chartForegroundStyleScale(domain: chart.series.map(\.name), range: ReportStyle.colors(for: chart))
            .chartLegend(.hidden)
            .chartXScale(domain: report.firstDay...report.end)
            .chartXAxis {
                if StatisticsPeriod.labelsEveryDay(dayCount: report.days.count) {
                    // Each day of a week, centered between its midnight and
                    // the next: below the middle of its bar. The period's end
                    // is the last day's next midnight and has no label.
                    AxisMarks(values: report.days + [report.end]) { value in
                        let date = value.as(Date.self) ?? .distantPast
                        AxisValueLabel(centered: true) {
                            if date < report.end {
                                dayLabel(date)
                            }
                        }
                    }
                } else {
                    // Every seventh day back from the last, under the middle of its
                    // bar; the last one's label ends there, as centered it would stick out.
                    AxisMarks(values: axisDays) { value in
                        let date = value.as(Date.self) ?? .distantPast
                        AxisValueLabel(anchor: date >= report.lastDay ? .topTrailing : .top) {
                            dayLabel(date)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(ReportStyle.line)
                    AxisValueLabel {
                        if let cost = value.as(Double.self) {
                            Text(verbatim: cost.formatted(.currency(code: "USD").precision(.significantDigits(1...3)).locale(locale)))
                                .font(.system(size: 7.5))
                                .foregroundStyle(ReportStyle.secondaryInk)
                        }
                    }
                }
            }
            .frame(height: 150)
            HStack(spacing: 14) {
                ForEach(chart.series.indices, id: \.self) { index in
                    ReportLegendItem(name: chart.series[index].name, color: ReportStyle.color(ofSeries: index, in: chart))
                }
            }
            .font(.system(size: 8.5))
        }
    }

    private var axisDays: [Date] {
        report.days.reversed().enumerated()
            .filter { $0.offset % 7 == 0 }
            .map { $0.element.addingTimeInterval(12 * 3_600) }
    }

    /// "24. Nov.", in the calendar's time zone like the days.
    private func dayLabel(_ date: Date) -> Text {
        let text = date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated))
        return Text(verbatim: text)
            .font(.system(size: 7.5))
            .foregroundStyle(ReportStyle.secondaryInk)
    }
}

/// A model of the chart: its color, then its name.
private struct ReportLegendItem: View {
    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(verbatim: name)
                .lineLimit(1)
        }
    }
}

/// Some rows of a table, with its title and the names of its columns above
/// them; below the last rows the total and the table's captions.
private struct ReportTable: View {
    let report: StatisticsReport
    let table: StatisticsReportLayout.Table
    let rows: Range<Int>
    let isContinued: Bool
    let isLast: Bool

    private var title: LocalizedStringKey {
        switch table {
        case .models: "Modelle"
        case .projects: "Projekte"
        case .branches: "Branches"
        case .sessions: "Teuerste Sitzungen"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                if isContinued {
                    Text("Fortsetzung")
                        .font(.system(size: 8.5))
                        .foregroundStyle(ReportStyle.secondaryInk)
                }
            }
            .frame(height: StatisticsReportLayout.tableTitleHeight, alignment: .topLeading)
            ReportColumns(table: table)
            if table == .sessions {
                ForEach(Array(rows), id: \.self) { index in
                    ReportSessionRow(session: report.sessions[index])
                }
            } else {
                let entries = StatisticsReportLayout.rows(of: table, in: report)
                ForEach(Array(rows), id: \.self) { index in
                    // Only models get their chart color and, like in the window, the estimate tag.
                    ReportShareRow(row: entries[index],
                                   color: table == .models ? ReportStyle.color(of: entries[index].id, in: report.chart) : nil)
                }
            }
            if isLast {
                if StatisticsReportLayout.hasTotal(table) {
                    ReportTotalRow(tokens: report.tokens, cost: report.cost)
                }
                ForEach(StatisticsReportLayout.captions(of: table, in: report), id: \.self) { caption in
                    ReportCaption(caption: caption)
                }
            }
        }
    }
}

/// The names of a table's columns, over a line.
private struct ReportColumns: View {
    let table: StatisticsReportLayout.Table

    private var name: LocalizedStringKey {
        switch table {
        case .models: "Modell"
        case .projects: "Projekt"
        case .branches: "Branch"
        case .sessions: "Sitzung"
        }
    }

    var body: some View {
        HStack(spacing: ReportColumn.spacing) {
            Text(name)
                .frame(maxWidth: .infinity, alignment: .leading)
            if table == .sessions {
                Text("Modell")
                    .frame(width: ReportColumn.model, alignment: .leading)
            }
            Text("Tokens")
                .frame(width: ReportColumn.tokens, alignment: .trailing)
            if table != .sessions {
                Text("Anteil")
                    .frame(width: ReportColumn.share, alignment: .trailing)
            }
            Text("Kosten")
                .frame(width: ReportColumn.cost, alignment: .trailing)
        }
        .font(.system(size: 8, weight: .medium))
        .foregroundStyle(ReportStyle.secondaryInk)
        .lineLimit(1)
        .frame(height: StatisticsReportLayout.columnsHeight, alignment: .top)
        .overlay(alignment: .bottom) {
            ReportRule(width: 0.75)
        }
    }
}

/// The widths of the columns after the name, which takes the rest.
private enum ReportColumn {
    static let spacing: CGFloat = 10
    static let model: CGFloat = 72
    static let tokens: CGFloat = 92
    static let share: CGFloat = 48
    static let cost: CGFloat = 80
}

/// A model, a project or a branch: name, tokens, share and cost.
private struct ReportShareRow: View {
    let row: StatisticsReport.Row
    /// The model's color in the chart; nil for projects and branches, which
    /// leave out the estimate tag too: the caption explains it for models.
    let color: Color?
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: ReportColumn.spacing) {
            HStack(spacing: 6) {
                if let color {
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                }
                Text(verbatim: row.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if color != nil && row.includesEstimates && !row.isRemainder {
                    Text("geschätzt")
                        .font(.system(size: 7.5))
                        .foregroundStyle(ReportStyle.secondaryInk)
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: StatisticsReport.tokensText(row.tokens, locale: locale))
                .frame(width: ReportColumn.tokens, alignment: .trailing)
            Text(verbatim: StatisticsReport.shareText(row.share, locale: locale))
                .frame(width: ReportColumn.share, alignment: .trailing)
            Text(verbatim: StatisticsReport.costText(row.cost, locale: locale))
                .frame(width: ReportColumn.cost, alignment: .trailing)
        }
        .font(.system(size: 9))
        .monospacedDigit()
        .foregroundStyle(row.isRemainder ? ReportStyle.secondaryInk : ReportStyle.ink)
        .lineLimit(1)
        .frame(height: StatisticsReportLayout.rowHeight)
        .overlay(alignment: .bottom) {
            ReportRule(width: 0.5, color: ReportStyle.faintLine)
        }
    }
}

/// A session: its project with its time below, the model, tokens and cost.
private struct ReportSessionRow: View {
    let session: StatisticsReport.Session
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ReportColumn.spacing) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: session.project)
                    .truncationMode(.middle)
                Text(verbatim: StatisticsReport.sessionText(session, locale: locale, calendar: calendar))
                    .font(.system(size: 7.5))
                    .foregroundStyle(ReportStyle.secondaryInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: session.model)
                .truncationMode(.tail)
                .frame(width: ReportColumn.model, alignment: .leading)
            Text(verbatim: StatisticsReport.tokensText(session.tokens, locale: locale))
                .frame(width: ReportColumn.tokens, alignment: .trailing)
            Text(verbatim: StatisticsReport.costText(session.cost, locale: locale))
                .frame(width: ReportColumn.cost, alignment: .trailing)
        }
        .font(.system(size: 9))
        .monospacedDigit()
        .lineLimit(1)
        .frame(height: StatisticsReportLayout.sessionRowHeight)
        .overlay(alignment: .bottom) {
            ReportRule(width: 0.5, color: ReportStyle.faintLine)
        }
    }
}

/// The period's tokens and cost below the models or the projects.
private struct ReportTotalRow: View {
    let tokens: Int
    let cost: Double
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: ReportColumn.spacing) {
            Text("Summe")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: StatisticsReport.tokensText(tokens, locale: locale))
                .frame(width: ReportColumn.tokens, alignment: .trailing)
            Text(verbatim: StatisticsReport.shareText(1, locale: locale))
                .frame(width: ReportColumn.share, alignment: .trailing)
            Text(verbatim: StatisticsReport.costText(cost, locale: locale))
                .frame(width: ReportColumn.cost, alignment: .trailing)
        }
        .font(.system(size: 9, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .frame(height: StatisticsReportLayout.totalHeight)
    }
}

/// A note below a table, such as how its rows are counted.
private struct ReportCaption: View {
    let caption: StatisticsReportLayout.Caption

    private var text: LocalizedStringKey {
        switch caption {
        case .estimates: "„geschätzt“: Für dieses Modell kennt die App keine Listenpreise; sie sind nach seiner Modellfamilie geschätzt."
        case .branches: "Jede Antwort zählt für den Branch, den Claude Code beim Antworten sah; eine Sitzung, die den Branch gewechselt hat, zählt anteilig bei jedem."
        case .withoutBranch: "„Ohne Branch“: Antworten, zu denen Claude Code keinen Branch protokolliert hat, etwa außerhalb eines Git-Repositorys oder bei losgelöstem HEAD."
        case .sessions: "Die teuersten Sitzungen, Subagenten eingerechnet."
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 8))
            .foregroundStyle(ReportStyle.secondaryInk)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, minHeight: StatisticsReportLayout.captionHeight,
                   maxHeight: StatisticsReportLayout.captionHeight, alignment: .topLeading)
    }
}

/// What the report covers and the page number, below a line.
private struct ReportFooter: View {
    let report: StatisticsReport
    let number: Int
    let count: Int
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    private var subject: String {
        let parts: [String?] = [
            String(localized: "Claude Code · Bericht"),
            StatisticsReport.periodText(from: report.firstDay, to: report.lastDay, locale: locale, calendar: calendar),
            report.projectName.map { String(localized: "Projekt „\($0)“") },
        ]
        return parts.compactMap(\.self).joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: subject)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Text("Seite \(number) von \(count)")
                .fixedSize()
        }
        .font(.system(size: 7.5))
        .foregroundStyle(ReportStyle.secondaryInk)
        .padding(.top, 6)
        .overlay(alignment: .top) {
            ReportRule(width: 0.5)
        }
    }
}

/// A thin line across the width.
private struct ReportRule: View {
    let width: CGFloat
    var color = ReportStyle.line

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(height: width)
    }
}

// MARK: - Colors

/// The report's own colors: it is always light, whatever the appearance of
/// the system.
private enum ReportStyle {
    static let paper = Color.white
    static let ink = srgb(0x1B1E33)
    static let secondaryInk = srgb(0x5F6579)
    static let line = srgb(0xC9CDD6)
    static let faintLine = srgb(0xE6E8EE)
    static let fill = srgb(0xF3F4F7)

    /// The light hues of `StatisticsPalette`, so the models keep the colors
    /// they have in the window in light mode.
    private static let hues = [srgb(0x257DE0), srgb(0x00B894), srgb(0x6A4CE2), srgb(0xEE7FAC)]
    private static let remainder = srgb(0x9B9B9B)

    static func color(ofSeries index: Int, in chart: DailyCostChart) -> Color {
        guard chart.series.indices.contains(index), !chart.series[index].isRemainder, hues.indices.contains(index) else {
            return remainder
        }
        return hues[index]
    }

    /// A model's color in the chart; gray for the models it sums up.
    static func color(of model: String, in chart: DailyCostChart) -> Color {
        chart.seriesIndex(of: model).map { color(ofSeries: $0, in: chart) } ?? remainder
    }

    /// The range for the chart's foreground style scale, in series order.
    static func colors(for chart: DailyCostChart) -> [Color] {
        chart.series.indices.map { color(ofSeries: $0, in: chart) }
    }

    private static func srgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
