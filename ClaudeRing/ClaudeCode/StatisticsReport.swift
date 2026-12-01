import Foundation

/// The statistics window's 7 or 30 days as a report to save as PDF, for an
/// expense report or to bill a client: the key figures, the daily cost by
/// model, every model and project with tokens, cost and share, the most
/// expensive branches and sessions. Built from the statistics the window
/// shows, so with a project chosen only from that project's answers, and
/// then without the projects, whose one row would always be 100 %. Pure, so
/// it is easy to test; `StatisticsReportPDF` draws it on A4 pages.
struct StatisticsReport: Equatable, Sendable {
    /// Branches with a row of their own; the rest share one, as in the card.
    static let branchLimit = 10

    /// A model, a project or a branch with its part of the period.
    struct Row: Equatable, Sendable, Identifiable {
        /// The model id, the key of the project's transcripts folder, or the
        /// branch with its project.
        var id: String
        var name: String
        var tokens: Int
        /// US dollars at API list prices.
        var cost: Double
        /// Part of the period's cost, from 0 to 1.
        var share: Double
        /// Prices estimated for a model the app doesn't know.
        var includesEstimates = false
        /// Sums up several entries: the branches after the top ones, or the
        /// answers without a branch.
        var isRemainder = false
    }

    /// One of the most expensive sessions.
    struct Session: Equatable, Sendable, Identifiable {
        var id: String
        var project: String
        /// The first and the last answer in the period.
        var start: Date
        var end: Date
        /// The display name of the model that cost the most.
        var model: String
        var tokens: Int
        /// US dollars at API list prices.
        var cost: Double
    }

    /// The chosen project's name; nil for all projects.
    var projectName: String?
    /// The plan, like "Max 5x"; nil while unknown.
    var planName: String?
    /// When the report was made.
    var created: Date
    /// Midnight of every day covered, oldest first; the last one is the day
    /// the report was made.
    var days: [Date]
    /// Midnight after the last day, where the period ends.
    var end: Date
    /// US dollars at API list prices.
    var cost: Double
    var tokens: Int
    /// Seconds of work, measured like the working time card.
    var workingTime: TimeInterval
    /// Answers of the API, those of subagents included.
    var answers: Int
    var sessionCount: Int
    /// The daily bars by model, the same as in the window.
    var chart: DailyCostChart
    /// Every model, the most expensive first.
    var models: [Row]
    /// Every project, the most expensive first; empty with a project chosen.
    var projects: [Row]
    /// The most expensive branches, one row for the rest, then the answers
    /// without a branch; empty when no answer named a branch.
    var branches: [Row]
    /// Some answers named no branch; they are the last of `branches`.
    var hasAnswersWithoutBranch: Bool
    /// The most expensive sessions, at most `TokenStatistics.sessionLimit`.
    var sessions: [Session]

    var firstDay: Date { days.first ?? end }
    var lastDay: Date { days.last ?? end }

    /// Some model's prices are estimated.
    var includesEstimates: Bool { models.contains(where: \.includesEstimates) }
}

extension StatisticsReport {
    /// The report of `statistics`, made from `records`, which are those of
    /// the project named `projectName` if one is chosen, like the window's.
    init(records: [TokenUsageRecord], statistics: TokenStatistics, projectName: String?, planName: String?, created: Date) {
        let start = min(statistics.days.first ?? statistics.end, statistics.end)
        let period = start..<statistics.end
        let branches = BranchCosts(records: records, statistics: statistics, namesProjects: projectName == nil)
        // Namesakes carry the folder they lie in, as in the window's menu.
        var titles: [String: String] = [:]
        for option in ProjectFilter.options(in: statistics) {
            titles[option.id] = option.title
        }
        self.init(
            projectName: projectName,
            planName: planName,
            created: created,
            days: statistics.days,
            end: statistics.end,
            cost: statistics.cost,
            tokens: statistics.counts.total,
            workingTime: WorkingTime(records: records, statistics: statistics).total,
            answers: records.count(where: { period.contains($0.date) }),
            sessionCount: statistics.sessionCount,
            chart: DailyCostChart(statistics: statistics),
            models: statistics.models.map { Row($0) },
            projects: projectName == nil ? statistics.projects.map { Row($0, name: titles[$0.id]) } : [],
            // Like the card: nothing to tell when no answer named a branch.
            branches: branches.isEmpty ? [] : branches.rows(limit: Self.branchLimit).map { Row($0) },
            hasAnswersWithoutBranch: !branches.isEmpty && branches.withoutBranch != nil,
            sessions: statistics.topSessions.map { session in
                Session(session, project: session.projectKey.flatMap { titles[$0] } ?? session.project)
            }
        )
    }
}

extension StatisticsReport.Row {
    /// The entry of a card, under another name if one is given.
    init(_ entry: UsageShare, name: String? = nil) {
        self.init(id: entry.id, name: name ?? entry.name, tokens: entry.counts.total, cost: entry.cost, share: entry.share,
                  includesEstimates: entry.includesEstimates, isRemainder: entry.isRemainder)
    }
}

extension StatisticsReport.Session {
    init(_ session: TokenStatistics.SessionCost, project: String) {
        self.init(id: session.id, project: project, start: session.start, end: session.end, model: session.model,
                  tokens: session.tokens, cost: session.cost)
    }
}

// MARK: - Texts

extension StatisticsReport {
    /// "2. November – 1. Dezember 2026", in the calendar's time zone like the days.
    static func periodText(from first: Date, to last: Date, locale: Locale, calendar: Calendar) -> String {
        var style = Date.IntervalFormatStyle().day().month(.wide).year()
        style.locale = locale
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return (min(first, last)..<max(first, last)).formatted(style)
    }

    /// "Letzte 7 Tage (25. November – 1. Dezember 2026)": how many days the
    /// report covers, and which.
    static func periodDetail(dayCount: Int, from first: Date, to last: Date, locale: Locale, calendar: Calendar) -> String {
        let period = periodText(from: first, to: last, locale: locale, calendar: calendar)
        return String(localized: "Letzte \(dayCount) Tage (\(period))")
    }

    /// "1. Dezember 2026 um 15:00".
    static func createdText(_ date: Date, locale: Locale, calendar: Calendar) -> String {
        date.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    /// "1.234,56 $": cents always, as on an invoice, and "< 0,01 $" for an
    /// amount above zero that would read as nothing.
    static func costText(_ dollars: Double, locale: Locale) -> String {
        ExpensiveAnswers.costText(dollars, locale: locale)
    }

    /// "412.345.678": every token, as the CSV export counts them.
    static func tokensText(_ tokens: Int, locale: Locale) -> String {
        tokens.formatted(.number.locale(locale))
    }

    /// "412 Mio.", for the key figure.
    static func compactTokensText(_ tokens: Int, locale: Locale) -> String {
        tokens.formatted(.number.notation(.compactName).locale(locale))
    }

    /// Whole percent, one decimal below one percent, so small shares don't
    /// read as nothing, as in the cards.
    static func shareText(_ share: Double, locale: Locale) -> String {
        share.formatted(.percent.precision(.fractionLength(share < 0.01 ? 1 : 0)).locale(locale))
    }

    /// "Mo., 23. Nov., 14:05–16:40"; the shared parts appear once.
    static func sessionText(_ session: Session, locale: Locale, calendar: Calendar) -> String {
        var style = Date.IntervalFormatStyle().weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        style.locale = locale
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return (session.start..<max(session.start, session.end)).formatted(style)
    }

    /// `claude-code-bericht-30-tage-2026-12-01.pdf`, for one project
    /// `claude-code-bericht-claude-ring-30-tage-2026-12-01.pdf`, like the CSV export.
    static func fileName(
        for date: Date, calendar: Calendar, project: String? = nil, dayCount: Int = TokenStatistics.dayCount
    ) -> String {
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
        // Part of a file name: lower case and without spaces in every language.
        let word = String(localized: "bericht")
        let stem = project.flatMap(ProjectFilter.fileNamePart).map { "claude-code-\(word)-\($0)" } ?? "claude-code-\(word)"
        return "\(stem)-\(StatisticsPeriod.fileNamePart(dayCount: dayCount))-\(day).pdf"
    }
}
