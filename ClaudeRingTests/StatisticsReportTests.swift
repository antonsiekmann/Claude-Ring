import AppKit
import PDFKit
import Testing
@testable import ClaudeRing

/// The statistics as a PDF report: its numbers and rows come from the
/// statistics the window shows, it fills A4 pages, moves or continues
/// tables that don't fit, keeps its text searchable and stays light.
@MainActor
struct StatisticsReportTests {
    private let german = Locale(identifier: "de_DE")

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 1 Dec 2026, 15:00 in Berlin, a Tuesday.
    private let now = Date(timeIntervalSince1970: 1_796_133_600)

    private func record(minutesAgo: Double, cost: Double, project: String, model: String = "claude-opus-5-5",
                        session: String, branch: String? = nil) -> TokenUsageRecord {
        TokenUsageRecord(date: now.addingTimeInterval(-minutesAgo * 60), model: model, counts: TokenCounts(output: 1_000),
                         cost: cost, sessionID: session, projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)",
                         gitBranch: branch)
    }

    /// Today three answers two minutes apart in "app" on main, yesterday two
    /// answers three minutes apart in "web" without a branch, ten days ago a
    /// single one in "app" on a feature branch, and one from before the period.
    private var records: [TokenUsageRecord] {
        let day: Double = 24 * 60
        return [
            record(minutesAgo: 40 * day, cost: 100, project: "app", session: "ancient", branch: "main"),
            record(minutesAgo: 10 * day, cost: 4, project: "app", session: "old", branch: "feature/report"),
            record(minutesAgo: day + 3, cost: 1, project: "web", model: "claude-sonnet-5-5", session: "web"),
            record(minutesAgo: day, cost: 1, project: "web", model: "claude-sonnet-5-5", session: "web"),
            record(minutesAgo: 64, cost: 2, project: "app", session: "app", branch: "main"),
            record(minutesAgo: 62, cost: 2, project: "app", session: "app", branch: "main"),
            record(minutesAgo: 60, cost: 2, project: "app", session: "app", branch: "main"),
        ]
    }

    /// As the window builds it: from the chosen project's answers only.
    private func report(of records: [TokenUsageRecord], project: String? = nil, planName: String? = "Max 5x") -> StatisticsReport {
        let shown: [TokenUsageRecord] = ProjectFilter.records(records, of: project.map { "-Users-me-\($0)" })
        let statistics = TokenStatistics(records: shown, now: now, calendar: calendar)
        return StatisticsReport(records: shown, statistics: statistics, projectName: project, planName: planName, created: now)
    }

    /// Sixty projects with an answer each, the most expensive first.
    private var manyProjects: [TokenUsageRecord] {
        (0..<60).map { index in
            record(minutesAgo: Double(index * 7), cost: Double(60 - index), project: "project-\(index)", session: "session-\(index)")
        }
    }

    // MARK: - Numbers and rows

    @Test func `Takes the numbers and rows from the statistics the window shows`() throws {
        let all = report(of: records)

        #expect(all.projectName == nil)
        #expect(all.planName == "Max 5x")
        #expect(all.created == now)
        #expect(all.days.count == TokenStatistics.dayCount)
        #expect(all.firstDay == calendar.date(from: DateComponents(year: 2026, month: 11, day: 2)))
        #expect(all.lastDay == calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        // The answer from before the period counts nowhere.
        #expect(all.cost == 12)
        #expect(all.tokens == 6_000)
        #expect(all.answers == 6)
        #expect(all.sessionCount == 3)
        // Four minutes today and three yesterday; a single answer counts nothing.
        #expect(all.workingTime == 7 * 60)
        #expect(all.models.map(\.name) == ["Opus 5.5", "Sonnet 5.5"])
        #expect(all.models.map(\.cost) == [10, 2])
        // Typed step by step: as one literal it took the CI's compiler too long.
        let opusShare: Double = 10.0 / 12
        let sonnetShare: Double = 2.0 / 12
        let shares: [Double] = all.models.map(\.share)
        #expect(shares == [opusShare, sonnetShare])
        #expect(all.models.map(\.tokens) == [4_000, 2_000])
        #expect(all.projects.map(\.name) == ["app", "web"])
        #expect(all.projects.map(\.cost) == [10, 2])
        // Named with their project, then the answers without a branch.
        #expect(all.branches.map(\.name) == ["app · main", "app · feature/report", "Ohne Branch"])
        #expect(all.branches.map(\.cost) == [6, 4, 2])
        #expect(all.branches.map(\.isRemainder) == [false, false, true])
        #expect(all.hasAnswersWithoutBranch)
        #expect(all.sessions.map(\.id) == ["app", "old", "web"])
        #expect(all.sessions.map(\.project) == ["app", "app", "web"])
        #expect(all.sessions.map(\.model) == ["Opus 5.5", "Opus 5.5", "Sonnet 5.5"])
        #expect(all.sessions.map(\.cost) == [6, 4, 2])
        let session = try #require(all.sessions.first)
        #expect(session.start == now.addingTimeInterval(-64 * 60))
        #expect(session.end == now.addingTimeInterval(-60 * 60))
        #expect(all.chart == DailyCostChart(statistics: TokenStatistics(records: records, now: now, calendar: calendar)))
        #expect(!all.includesEstimates)
    }

    @Test func `Covers only the chosen project and leaves the projects out`() {
        let app = report(of: records, project: "app")

        #expect(app.projectName == "app")
        #expect(app.cost == 10)
        #expect(app.tokens == 4_000)
        #expect(app.answers == 4)
        #expect(app.sessionCount == 2)
        #expect(app.workingTime == 4 * 60)
        #expect(app.models.map(\.share) == [1])
        // Its one row would always be 100 %.
        #expect(app.projects.isEmpty)
        // Branches stand alone; every answer here had one.
        #expect(app.branches.map(\.name) == ["main", "feature/report"])
        #expect(!app.hasAnswersWithoutBranch)
        #expect(app.sessions.map(\.id) == ["app", "old"])

        let web = report(of: records, project: "web", planName: nil)

        #expect(web.planName == nil)
        // No answer named a branch, so there is nothing to tell.
        #expect(web.branches.isEmpty)
        #expect(!web.hasAnswersWithoutBranch)
    }

    @Test func `Tells namesakes apart by their folder, as the window's menu does`() {
        var records: [TokenUsageRecord] = records
        records.append(TokenUsageRecord(date: now.addingTimeInterval(-30 * 60), model: "claude-opus-5-5",
                                        counts: TokenCounts(output: 1_000), cost: 1, sessionID: "work",
                                        projectKey: "-Users-me-work-app", cwd: "/Users/me/work/app"))

        let all = report(of: records)

        #expect(all.projects.map(\.name) == ["app (/Users/me)", "web", "app (/Users/me/work)"])
        #expect(all.sessions.map(\.project) == ["app (/Users/me)", "app (/Users/me)", "web", "app (/Users/me/work)"])
    }

    @Test func `Marks models with estimated prices`() throws {
        var records: [TokenUsageRecord] = records
        records.append(TokenUsageRecord(date: now.addingTimeInterval(-20 * 60), model: "claude-sonnet-9",
                                        counts: TokenCounts(output: 1_000), cost: 0.5, isEstimate: true, sessionID: "app",
                                        projectKey: "-Users-me-app", cwd: "/Users/me/app"))

        let all = report(of: records)

        let estimated = try #require(all.models.last)
        #expect(estimated.name == "Sonnet 9")
        #expect(estimated.includesEstimates)
        #expect(all.includesEstimates)
        #expect(StatisticsReportLayout.captions(of: .models, in: all) == [.estimates])
    }

    // MARK: - Texts

    @Test func `Writes the period, the amounts and the sessions' times in the calendar's time zone`() throws {
        let all = report(of: records)
        let session = try #require(all.sessions.first)

        // The separators of date ranges differ between versions of macOS.
        let period: String = StatisticsReport.periodText(from: all.firstDay, to: all.lastDay, locale: german, calendar: calendar)
        #expect(period.hasPrefix("2. November"))
        #expect(period.hasSuffix("1. Dezember 2026"))
        let created: String = StatisticsReport.createdText(now, locale: german, calendar: calendar)
        #expect(created.hasPrefix("1. Dezember 2026"))
        #expect(created.hasSuffix("15:00"))
        #expect(StatisticsReport.costText(1_234.5, locale: german) == "1.234,50\u{A0}$")
        // An amount above zero doesn't read as nothing.
        #expect(StatisticsReport.costText(0.004, locale: german) == "<\u{A0}0,01\u{A0}$")
        #expect(StatisticsReport.tokensText(412_345_678, locale: german) == "412.345.678")
        #expect(StatisticsReport.compactTokensText(412_345_678, locale: german).hasPrefix("412"))
        #expect(StatisticsReport.shareText(0.25, locale: german) == "25\u{A0}%")
        #expect(StatisticsReport.shareText(0.004, locale: german) == "0,4\u{A0}%")
        // The session ran from 13:56 to 14:00 in Berlin, an hour earlier in UTC.
        let time: String = StatisticsReport.sessionText(session, locale: german, calendar: calendar)
        #expect(time.contains("1. Dez."))
        #expect(time.contains("13:56"))
        #expect(time.hasSuffix("14:00"))
    }

    @Test func `Names the file after the period and the day, and the project if one is chosen`() {
        #expect(StatisticsReport.fileName(for: now, calendar: calendar) == "claude-code-bericht-30-tage-2026-12-01.pdf")
        #expect(StatisticsReport.fileName(for: now, calendar: calendar, project: "claude-ring")
            == "claude-code-bericht-claude-ring-30-tage-2026-12-01.pdf")
        #expect(StatisticsReport.fileName(for: now, calendar: calendar, project: "app (~/work)", dayCount: 7)
            == "claude-code-bericht-app-work-7-tage-2026-12-01.pdf")
        // Half past midnight in Berlin is still the evening before in UTC.
        let afterMidnight: Date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 0, minute: 30)) ?? now
        #expect(StatisticsReport.fileName(for: afterMidnight, calendar: calendar) == "claude-code-bericht-30-tage-2026-12-01.pdf")
    }

    // MARK: - Pages

    @Test func `Fits a short report on one page`() {
        let web = report(of: records, project: "web")

        let pages = StatisticsReportLayout(report: web).pages

        #expect(pages == [StatisticsReportLayout.Page(blocks: [
            .header, .figures, .chart,
            .table(.models, rows: 0..<1, isContinued: false, isLast: true),
            .table(.sessions, rows: 0..<1, isContinued: false, isLast: true),
        ])])
        expectFits(pages, of: web)
    }

    @Test func `Moves a table that fits on a page of its own to the next page`() {
        let all = report(of: records)

        let pages = StatisticsReportLayout(report: all).pages

        #expect(pages.count == 2)
        #expect(pages.first?.blocks.prefix(3) == [.header, .figures, .chart])
        // The branches don't fit below the projects; whole on the next page.
        let branches = pages.flatMap(\.blocks).filter {
            if case .table(.branches, _, _, _) = $0 { true } else { false }
        }
        #expect(branches == [.table(.branches, rows: 0..<3, isContinued: false, isLast: true)])
        #expect(pages.last?.blocks.first == .table(.branches, rows: 0..<3, isContinued: false, isLast: true))
        expectFits(pages, of: all)
    }

    @Test func `Continues a table longer than a page on the next pages`() {
        let many = report(of: manyProjects)

        let pages = StatisticsReportLayout(report: many).pages

        var parts: [(page: Int, rows: Range<Int>, isContinued: Bool, isLast: Bool)] = []
        for (index, page) in pages.enumerated() {
            for block in page.blocks {
                if case let .table(.projects, rows, isContinued, isLast) = block {
                    parts.append((index, rows, isContinued, isLast))
                }
            }
        }
        // Every project once, in order, over at least two pages.
        #expect(parts.flatMap { Array($0.rows) } == Array(0..<60))
        #expect(Set(parts.map(\.page)).count >= 2)
        #expect(parts.map(\.isContinued) == [false] + Array(repeating: true, count: parts.count - 1))
        // Only the last part carries the total.
        #expect(parts.map(\.isLast) == Array(repeating: false, count: parts.count - 1) + [true])
        // The table starts below the models on the first page, which has room for a few rows.
        #expect(parts.first?.page == 0)
        #expect((parts.first?.rows.count ?? 0) >= StatisticsReportLayout.minimumRows)
        expectFits(pages, of: many)
    }

    /// No page holds more than its content's height.
    private func expectFits(_ pages: [StatisticsReportLayout.Page], of report: StatisticsReport,
                            sourceLocation: SourceLocation = #_sourceLocation) {
        for page in pages {
            let heights: [CGFloat] = page.blocks.map { StatisticsReportLayout.height(of: $0, in: report) }
            let used: CGFloat = heights.reduce(0, +) + CGFloat(max(heights.count - 1, 0)) * StatisticsReportLayout.blockSpacing
            #expect(used <= StatisticsReportLayout.contentHeight, sourceLocation: sourceLocation)
            #expect(!page.blocks.isEmpty, sourceLocation: sourceLocation)
        }
    }

    // MARK: - PDF

    @Test func `Renders an A4 PDF whose text can be found`() throws {
        let all = report(of: records)

        let data = try StatisticsReportPDF.data(all, locale: german, calendar: calendar)

        #expect(data.starts(with: Data("%PDF".utf8)))
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount == StatisticsReportLayout(report: all).pages.count)
        #expect(document.pageCount == 2)
        for index in 0..<document.pageCount {
            let bounds = try #require(document.page(at: index)).bounds(for: .mediaBox)
            #expect(abs(bounds.width - 595.28) < 0.01)
            #expect(abs(bounds.height - 841.89) < 0.01)
        }
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Claude Code · Bericht")
        let first: String = try #require(document.page(at: 0)?.string)
        for text in ["Claude Code · Bericht", "2. November", "1. Dezember 2026", "Alle Projekte", "Erstellt am", "Max 5x",
                     "Kosten zu API-Listenpreisen", "12,00", "Opus 5.5", "Sonnet 5.5", "Summe", "Projekte", "Seite 1 von 2",
                     "nicht, was ein Claude-Abo kostet"] {
            #expect(first.contains(text), "Page 1 lacks \(text)")
        }
        let second: String = try #require(document.page(at: 1)?.string)
        for text in ["Branches", "app · main", "Ohne Branch", "Teuerste Sitzungen", "1. Dez.", "13:56", "Seite 2 von 2"] {
            #expect(second.contains(text), "Page 2 lacks \(text)")
        }
    }

    @Test func `Names the chosen project and spreads a long report over more pages`() throws {
        let many = report(of: manyProjects + records, project: nil)
        let app = report(of: records, project: "app")

        let manyDocument = try #require(PDFDocument(data: try StatisticsReportPDF.data(many, locale: german, calendar: calendar)))
        let appDocument = try #require(PDFDocument(data: try StatisticsReportPDF.data(app, locale: german, calendar: calendar)))

        let pageCount: Int = StatisticsReportLayout(report: many).pages.count
        #expect(pageCount >= 3)
        #expect(manyDocument.pageCount == pageCount)
        let last: String = try #require(manyDocument.page(at: pageCount - 1)?.string)
        #expect(last.contains("Seite \(pageCount) von \(pageCount)"))
        let second: String = try #require(manyDocument.page(at: 1)?.string)
        #expect(second.contains("Fortsetzung"))
        #expect(second.contains("project-30"))

        let appText: String = try #require(appDocument.string)
        #expect(appText.contains("Projekt „app“"))
        #expect(!appText.contains("Alle Projekte"))
        #expect(!appText.contains("web"))
    }

    /// Drawn without a pause, so no other test sees the dark appearance.
    @Test func `Stays light in dark mode`() throws {
        let app = report(of: records, project: "app")
        let light = try firstPage(of: StatisticsReportPDF.data(app, locale: german, calendar: calendar))
        let appearance = NSApp.appearance
        NSApp.appearance = NSAppearance(named: .darkAqua)
        defer { NSApp.appearance = appearance }

        let dark = try firstPage(of: StatisticsReportPDF.data(app, locale: german, calendar: calendar))

        let corner = try #require(dark.colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB))
        #expect(corner.brightnessComponent > 0.95)
        #expect(dark.tiffRepresentation == light.tiffRepresentation)
    }

    /// The PDF's first page drawn at half its size.
    private func firstPage(of data: Data) throws -> NSBitmapImageRep {
        let page = try #require(PDFDocument(data: data)?.page(at: 0))
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 298, pixelsHigh: 421, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        context.cgContext.scaleBy(x: 0.5, y: 0.5)
        page.draw(with: .mediaBox, to: context.cgContext)
        context.flushGraphics()
        return bitmap
    }
}
