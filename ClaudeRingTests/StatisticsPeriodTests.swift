import AppKit
import PDFKit
import Testing
@testable import ClaudeRing

/// Answers of the last days in Berlin: today in "app", three days ago in
/// "web" and eight days ago in "legacy". The answers eight days old count for
/// the statistics of 30 days but not for those of 7.
private enum Period {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// 1 Dec 2026, 15:00 in Berlin, a Tuesday.
    static let now = Date(timeIntervalSince1970: 1_796_133_600)

    static func date(month: Int = 11, day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private static func answer(_ date: Date, cost: Double, project: String, model: String, session: String,
                               branch: String?) -> TokenUsageRecord {
        TokenUsageRecord(date: date, model: model, counts: TokenCounts(input: 100, output: 1_000, cacheRead: 9_000), cost: cost,
                         sessionID: session, projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)", gitBranch: branch)
    }

    /// Eight days ago two answers four minutes apart, three days ago two
    /// answers three minutes apart without a branch, today three answers two
    /// minutes apart. Built step by step for the CI's compiler.
    static var records: [TokenUsageRecord] {
        var records: [TokenUsageRecord] = []
        let old: Date = date(day: 23, hour: 10)
        for step in 0..<2 {
            let time: Date = old.addingTimeInterval(Double(step * 240))
            records.append(answer(time, cost: 50, project: "legacy", model: "claude-fable-5-2", session: "old", branch: "release"))
        }
        let recent: Date = date(day: 28, hour: 10)
        for step in 0..<2 {
            let time: Date = recent.addingTimeInterval(Double(step * 180))
            records.append(answer(time, cost: 1, project: "web", model: "claude-sonnet-5-5", session: "recent", branch: nil))
        }
        let today: Date = date(month: 12, day: 1, hour: 14)
        for step in 0..<3 {
            let time: Date = today.addingTimeInterval(Double(step * 120))
            records.append(answer(time, cost: 2, project: "app", model: "claude-opus-5-5", session: "today", branch: "main"))
        }
        return records
    }

    /// As the window computes them for `period`.
    static func statistics(_ period: StatisticsPeriod, of records: [TokenUsageRecord] = records) -> TokenStatistics {
        TokenStatistics(records: records, now: now, calendar: calendar, dayCount: period.dayCount)
    }
}

// MARK: - Statistics

/// Every card from the transcripts follows the period: the answers eight days
/// old count for 30 days and not for 7.
struct StatisticsPeriodTests {
    @Test func `Covers today and the 6 days before for 7 days, the 29 before for 30`() {
        let week: TokenStatistics = Period.statistics(.sevenDays)
        let month: TokenStatistics = Period.statistics(.thirtyDays)

        #expect(week.days.count == 7)
        #expect(week.days.first == Period.date(day: 25))
        #expect(week.days.last == Period.date(month: 12, day: 1))
        #expect(week.end == Period.date(month: 12, day: 2))
        #expect(month.days.count == 30)
        #expect(month.days.first == Period.date(day: 2))
        #expect(month.end == week.end)
        // The span the subscription's 30 days are summed over is the same.
        #expect(TokenStatistics.span(dayCount: 7, now: Period.now, calendar: Period.calendar) == Period.date(day: 25)..<week.end)
        #expect(TokenStatistics.span(now: Period.now, calendar: Period.calendar) == Period.date(day: 2)..<month.end)

        // Summer time ended on 25 October: a week across it still starts at local midnight.
        let acrossClockChange = TokenStatistics(records: [], now: Period.date(month: 10, day: 30, hour: 12), calendar: Period.calendar,
                                                dayCount: StatisticsPeriod.sevenDays.dayCount)
        #expect(acrossClockChange.days.count == 7)
        #expect(acrossClockChange.days.first == Period.date(month: 10, day: 24))
        #expect(acrossClockChange.days.allSatisfy {
            Period.calendar.dateComponents([.hour, .minute], from: $0) == DateComponents(hour: 0, minute: 0)
        })
    }

    @Test func `Counts an answer 8 days old for 30 days but not for 7`() {
        let week: TokenStatistics = Period.statistics(.sevenDays)
        let month: TokenStatistics = Period.statistics(.thirtyDays)

        #expect(week.cost == 8)
        #expect(month.cost == 108)
        #expect(week.projects.map(\.name) == ["app", "web"])
        #expect(month.projects.map(\.name) == ["legacy", "app", "web"])
        #expect(week.models.map(\.name) == ["Opus 5.5", "Sonnet 5.5"])
        #expect(month.models.map(\.name) == ["Fable 5.2", "Opus 5.5", "Sonnet 5.5"])
        #expect(week.sessionCount == 2)
        #expect(month.sessionCount == 3)
        #expect(week.topSessions.map(\.id) == ["today", "recent"])
        #expect(month.topSessions.map(\.id) == ["old", "today", "recent"])
        #expect(week.counts.output == 5_000)
        #expect(month.counts.output == 7_000)
        #expect(week.cache.cacheRead == 45_000)
        // Tuesday at 14 and Saturday at 10 o'clock; Monday at 10 only in the 30 days.
        #expect(week.hourly.map(\.id) == [3 * 24 + 14, 7 * 24 + 10])
        #expect(month.hourly.map(\.id) == [2 * 24 + 10, 3 * 24 + 14, 7 * 24 + 10])
        #expect(DailyCostChart(statistics: week).bars.count == 2)
        #expect(DailyCostChart(statistics: month).bars.count == 3)
        #expect(ProjectFilter.options(in: week).map(\.id) == ["-Users-me-app", "-Users-me-web"])
    }

    @Test func `Takes the working time, answers, branches and what-if from the same days`() {
        let records: [TokenUsageRecord] = Period.records
        let week: TokenStatistics = Period.statistics(.sevenDays)
        let month: TokenStatistics = Period.statistics(.thirtyDays)

        // Four minutes today, three three days ago and four eight days ago.
        let weekTime = WorkingTime(records: records, statistics: week)
        let monthTime = WorkingTime(records: records, statistics: month)
        #expect(weekTime.daily.count == 7)
        #expect(weekTime.total == 7 * 60)
        #expect(monthTime.total == 11 * 60)
        #expect(ProjectWorkingTime(workingTime: weekTime, statistics: week).projects.map(\.name) == ["app", "web"])
        #expect(ProjectWorkingTime(workingTime: monthTime, statistics: month).projects.map(\.name) == ["app", "legacy", "web"])

        #expect(ExpensiveAnswers(records: records, statistics: week).count == 5)
        #expect(ExpensiveAnswers(records: records, statistics: month).count == 7)
        #expect(ExpensiveAnswers(records: records, statistics: week).top.first?.record.cost == 2)
        #expect(BranchCosts(records: records, statistics: week, namesProjects: true).rows(limit: 6).map(\.name)
            == ["app · main", "Ohne Branch"])
        #expect(BranchCosts(records: records, statistics: month, namesProjects: true).rows(limit: 6).map(\.name)
            == ["legacy · release", "app · main", "Ohne Branch"])
        #expect(ModelComparison(records: records, statistics: week).actualCost == 8)
        #expect(ModelComparison(records: records, statistics: month).actualCost == 108)
    }

    /// The plan is paid by the month, so its card sums up 30 days while the
    /// window shows 7.
    @MainActor
    @Test func `Keeps the subscription on 30 days in both periods`() {
        let folder = TemporaryFolder("statistics-period")
        let store = TokenUsageStore(directory: folder.url)
        store.showPreview(records: Period.records)

        let span: Range<Date> = TokenStatistics.span(now: Period.now, calendar: Period.calendar)

        #expect(store.cost(in: span) == Period.statistics(.thirtyDays).cost)
        #expect(store.cost(in: span) != Period.statistics(.sevenDays).cost)
    }
}

// MARK: - Texts

/// The texts name the period's days.
struct StatisticsPeriodTextTests {
    @Test func `Names the period in the summary`() {
        let week: TokenStatistics = Period.statistics(.sevenDays)
        let month: TokenStatistics = Period.statistics(.thirtyDays)

        #expect(week.summary(planName: nil).hasPrefix("Claude Code, letzte 7 Tage: "))
        #expect(month.summary(planName: nil).hasPrefix("Claude Code, letzte 30 Tage: "))
        // The most expensive project of 30 days isn't in the 7.
        #expect(month.summary(planName: nil).contains("Teuerstes Projekt: legacy"))
        #expect(week.summary(planName: nil).contains("Teuerstes Projekt: app"))

        let app: [TokenUsageRecord] = ProjectFilter.records(Period.records, of: "-Users-me-app")
        let appWeek: TokenStatistics = Period.statistics(.sevenDays, of: app)
        #expect(appWeek.summary(planName: "Max 5x", projectName: "app").hasPrefix("Claude Code im Projekt „app“, letzte 7 Tage: "))
    }

    @Test func `Counts the sessions in the period's days`() {
        let week: String = SessionsSection.summary(of: Period.statistics(.sevenDays))
        let month: String = SessionsSection.summary(of: Period.statistics(.thirtyDays))

        #expect(week.hasPrefix("2 Sitzungen in 7 Tagen, im Schnitt "))
        #expect(month.hasPrefix("3 Sitzungen in 30 Tagen, im Schnitt "))

        let web: [TokenUsageRecord] = ProjectFilter.records(Period.records, of: "-Users-me-web")
        #expect(SessionsSection.summary(of: Period.statistics(.sevenDays, of: web)).hasPrefix("1 Sitzung in 7 Tagen, "))
    }

    @Test func `Labels the switch and the figures with the days`() {
        #expect(StatisticsPeriod.allCases == [.sevenDays, .thirtyDays])
        #expect(StatisticsPeriod.allCases.map(\.dayCount) == [7, 30])
        #expect(StatisticsPeriod.allCases.map { String(localized: $0.label) } == ["7 Tage", "30 Tage"])
        #expect(TokenStatistics.dayCount == StatisticsPeriod.thirtyDays.dayCount)
        // Every day of a week below the charts, every seventh day of 30.
        #expect(StatisticsPeriod.labelsEveryDay(dayCount: 7))
        #expect(!StatisticsPeriod.labelsEveryDay(dayCount: 30))
    }
}

// MARK: - Settings

/// The period chosen in the window's header stays across launches.
@MainActor
struct StatisticsPeriodSettingsTests {
    private let store = TestDefaults()

    @Test func `Shows 30 days until 7 are chosen, also after a relaunch`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.statisticsPeriod == .thirtyDays)

        settings.statisticsPeriod = .sevenDays
        #expect(AppSettings(defaults: store.defaults).statisticsPeriod == .sevenDays)
        #expect(store.defaults.integer(forKey: "statisticsPeriod") == 7)

        settings.statisticsPeriod = .thirtyDays
        #expect(AppSettings(defaults: store.defaults).statisticsPeriod == .thirtyDays)
    }

    @Test func `Falls back to 30 days for a period it doesn't offer`() {
        store.defaults.set(14, forKey: "statisticsPeriod")

        #expect(AppSettings(defaults: store.defaults).statisticsPeriod == .thirtyDays)
    }
}

// MARK: - Exports

/// The exports cover the window's period and name it.
@MainActor
struct StatisticsPeriodExportTests {
    private let german = Locale(identifier: "de_DE")

    @Test func `Writes only the period's days into the CSV files`() {
        let records: [TokenUsageRecord] = Period.records
        let week: TokenStatistics = Period.statistics(.sevenDays)
        let month: TokenStatistics = Period.statistics(.thirtyDays)

        let weekRows: String = TokenUsageCSV.make(week.daily, calendar: Period.calendar)
        let monthRows: String = TokenUsageCSV.make(month.daily, calendar: Period.calendar)
        #expect(weekRows.contains("2026-11-28,claude-sonnet-5-5,"))
        #expect(weekRows.contains("2026-12-01,claude-opus-5-5,"))
        #expect(!weekRows.contains("2026-11-23"))
        #expect(monthRows.contains("2026-11-23,claude-fable-5-2,"))

        let weekLines = WorkingTimeCSV.lines(workingTime: WorkingTime(records: records, statistics: week), statistics: week)
        let monthLines = WorkingTimeCSV.lines(workingTime: WorkingTime(records: records, statistics: month), statistics: month)
        #expect(weekLines.map(\.name) == ["web", "app"])
        #expect(monthLines.map(\.name) == ["legacy", "web", "app"])
        #expect(WorkingTimeCSV.make(monthLines, calendar: Period.calendar).contains("2026-11-23,legacy,0.07,100\r\n"))
    }

    @Test func `Names the period in the files' names`() {
        let day: Date = Period.now

        #expect(TokenUsageCSV.fileName(for: day, calendar: Period.calendar, dayCount: 7) == "claude-code-tokens-7-days-2026-12-01.csv")
        #expect(WorkingTimeCSV.fileName(for: day, calendar: Period.calendar, dayCount: 7)
            == "claude-code-working-time-7-days-2026-12-01.csv")
        #expect(StatisticsReport.fileName(for: day, calendar: Period.calendar, dayCount: 7) == "claude-code-bericht-7-tage-2026-12-01.pdf")
        #expect(ShareCardImage.fileName(for: day, calendar: Period.calendar, dayCount: 7) == "claude-code-7-tage-2026-12-01.png")
        #expect(StatisticsPeriod.fileNamePart(dayCount: 30) == "30-tage")
    }

    @Test func `Reports the period's numbers and names its days in the PDF`() throws {
        let records: [TokenUsageRecord] = Period.records
        let week = StatisticsReport(records: records, statistics: Period.statistics(.sevenDays), projectName: nil,
                                    planName: nil, created: Period.now)
        let month = StatisticsReport(records: records, statistics: Period.statistics(.thirtyDays), projectName: nil,
                                     planName: nil, created: Period.now)

        #expect(week.days.count == 7)
        #expect(week.cost == 8)
        #expect(week.answers == 5)
        #expect(week.projects.map(\.name) == ["app", "web"])
        #expect(week.sessions.map(\.id) == ["today", "recent"])
        #expect(month.cost == 108)
        #expect(month.answers == 7)

        // The separators of date ranges differ between versions of macOS.
        let detail: String = StatisticsReport.periodDetail(dayCount: week.days.count, from: week.firstDay, to: week.lastDay,
                                                           locale: german, calendar: Period.calendar)
        #expect(detail.hasPrefix("Letzte 7 Tage (25. November"))
        #expect(detail.hasSuffix("1. Dezember 2026)"))

        let weekText: String = try #require(PDFDocument(data: try StatisticsReportPDF.data(week, locale: german,
                                                                                            calendar: Period.calendar))?.string)
        #expect(weekText.contains("Letzte 7 Tage (25. November"))
        #expect(!weekText.contains("legacy"))
        let monthText: String = try #require(PDFDocument(data: try StatisticsReportPDF.data(month, locale: german,
                                                                                             calendar: Period.calendar))?.string)
        #expect(monthText.contains("Letzte 30 Tage (2. November"))
        #expect(monthText.contains("legacy"))
    }

    @Test func `Shares a picture of the period, named after it`() async throws {
        let records: [TokenUsageRecord] = Period.records
        let week: TokenStatistics = Period.statistics(.sevenDays)
        let content = ShareCardContent(statistics: week, workingTime: WorkingTime(records: records, statistics: week), projectName: nil)

        #expect(content.dayCount == 7)
        #expect(content.dailyCosts == [0, 0, 0, 2, 0, 0, 6])
        #expect(content.firstDay == Period.date(day: 25))
        #expect(content.topProject?.name == "app")
        let image = try #require(await ShareCardImage.render(content, locale: german, calendar: Period.calendar))
        #expect(image.fileName == "claude-code-7-tage-2026-12-01.png")
    }
}
