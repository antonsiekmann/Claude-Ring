import Foundation

// MARK: - Statistics of the last days

/// Claude Code's answers of the last days, summed up for the statistics
/// window: the cost per day and model, per project and per model, and what
/// the prompt cache saved. One pass over the records, so the window can
/// simply compute it again after every scan of the transcripts.
struct TokenStatistics: Equatable, Sendable {
    /// Today and the days before it, unless the statistics are asked for
    /// fewer, as for the window's 7 days. The store keeps 32 days of answers
    /// back from every scan, which covers today and the 29 days before.
    static let dayCount = StatisticsPeriod.thirtyDays.dayCount

    /// Midnight of every day covered, oldest first; the last one is today.
    let days: [Date]
    /// Midnight after today, where the period ends.
    let end: Date
    /// Tokens and cost per day and model, oldest day first and the most
    /// expensive model first within a day.
    let daily: [DailyModelUsage]
    /// The same by project: `model` holds the project's key here.
    let dailyByProject: [DailyModelUsage]
    let counts: TokenCounts
    /// US dollars at API list prices.
    let cost: Double
    let todayCost: Double
    /// Most expensive first.
    let models: [UsageShare]
    /// Most expensive first.
    let projects: [UsageShare]
    let cache: CacheSavings
    /// Cost by weekday and hour of the day in local time, for the heat map:
    /// when Claude Code works. Only cells with answers.
    let hourly: [HourlyUsage]
    /// The most expensive sessions, at most `sessionLimit`, most expensive first.
    let topSessions: [SessionCost]
    /// Sessions with answers in the period.
    let sessionCount: Int
    /// What subagents cost; their answers count for the session that started them.
    let subagentCost: Double

    static let sessionLimit = 5

    var isEmpty: Bool { daily.isEmpty }

    struct SessionCost: Equatable, Sendable, Identifiable {
        let id: String
        let project: String
        /// The folder of the session's transcripts under `~/.claude/projects`,
        /// to find its transcript; nil when the answers didn't tell.
        let projectKey: String?
        /// The first and the last answer in the period.
        let start: Date
        let end: Date
        /// The display name of the model that cost the most.
        let model: String
        let tokens: Int
        let cost: Double
    }

    struct HourlyUsage: Equatable, Sendable, Identifiable {
        /// 1 is Sunday, as in `Calendar`.
        let weekday: Int
        /// 0...23.
        let hour: Int
        let cost: Double

        var id: Int { weekday * 24 + hour }
    }

    init(
        records: some Sequence<TokenUsageRecord>,
        now: Date = .now,
        calendar: Calendar = .current,
        dayCount: Int = TokenStatistics.dayCount
    ) {
        let today = calendar.startOfDay(for: now)
        let days = (0..<max(dayCount, 1)).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now

        var byDay: [DayModel: Sum] = [:]
        var byModel: [String: Sum] = [:]
        var byProject: [String: Sum] = [:]
        var shortestFolder: [String: String] = [:]
        var pricing: [String: ModelPricing] = [:]
        var cache = CacheSavings()
        var total = Sum()
        var byHour: [Int: Double] = [:]
        var byDayProject: [DayModel: Sum] = [:]
        var bySession: [String: SessionSum] = [:]
        var subagentCost = 0.0

        for record in records {
            guard let day = Self.dayIndex(of: record.date, in: days, end: end) else { continue }
            byDay[DayModel(day: day, model: record.model), default: Sum()].add(record)
            byModel[record.model, default: Sum()].add(record)
            let project = record.projectKey ?? ""
            byProject[project, default: Sum()].add(record)
            byDayProject[DayModel(day: day, model: project), default: Sum()].add(record)
            if let folder = record.cwd, !folder.isEmpty, Self.isShorter(folder, than: shortestFolder[project]) {
                shortestFolder[project] = folder
            }
            // Looking up the prices canonicalizes the id with regular
            // expressions: once per model, not once per answer.
            let modelPricing: ModelPricing
            if let known = pricing[record.model] {
                modelPricing = known
            } else {
                modelPricing = APIPricing.pricing(for: record.model).pricing
                pricing[record.model] = modelPricing
            }
            cache.add(record, pricing: modelPricing)
            total.add(record)
            let time = calendar.dateComponents([.weekday, .hour], from: record.date)
            if let weekday = time.weekday, let hour = time.hour {
                byHour[weekday * 24 + hour, default: 0] += record.cost
            }
            if let session = record.sessionID {
                bySession[session, default: SessionSum()].add(record)
            }
            if record.isSidechain {
                subagentCost += record.cost
            }
        }

        let lastDay = days.count - 1
        self.days = days
        self.end = end
        daily = Self.dailyRows(byDay, days: days)
        dailyByProject = Self.dailyRows(byDayProject, days: days)
        todayCost = byDay.filter { $0.key.day == lastDay }.reduce(0) { $0 + $1.value.cost }
        counts = total.counts
        cost = total.cost
        let totalCost = total.cost
        models = byModel
            .map { model, sum in
                UsageShare(
                    id: model, name: APIPricing.displayName(for: model), counts: sum.counts, cost: sum.cost,
                    share: Self.share(sum.cost, of: totalCost), includesEstimates: sum.isEstimate
                )
            }
            .sorted(by: UsageShare.isMoreExpensive)
        projects = byProject
            .map { key, sum in
                let folder = shortestFolder[key]
                return UsageShare(
                    id: key, name: Self.projectName(key: key, folder: folder), path: folder, counts: sum.counts,
                    cost: sum.cost, share: Self.share(sum.cost, of: totalCost), includesEstimates: sum.isEstimate
                )
            }
            .sorted(by: UsageShare.isMoreExpensive)
        self.cache = cache
        hourly = byHour
            .map { HourlyUsage(weekday: $0.key / 24, hour: $0.key % 24, cost: $0.value) }
            .sorted { $0.id < $1.id }
        sessionCount = bySession.count
        self.subagentCost = subagentCost
        topSessions = bySession
            .sorted { $0.value.cost != $1.value.cost ? $0.value.cost > $1.value.cost : $0.key < $1.key }
            .prefix(Self.sessionLimit)
            .map { id, sum in
                let key = sum.projectKey ?? ""
                let model = sum.costByModel.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? ""
                return SessionCost(
                    id: id, project: Self.projectName(key: key, folder: shortestFolder[key]), projectKey: sum.projectKey,
                    start: sum.start, end: sum.end, model: APIPricing.displayName(for: model), tokens: sum.tokens, cost: sum.cost
                )
            }
    }

    /// From midnight of the first of `dayCount` days up to midnight after
    /// today: what statistics of that many days cover.
    static func span(dayCount: Int = Self.dayCount, now: Date = .now, calendar: Calendar = .current) -> Range<Date> {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: 1 - max(dayCount, 1), to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        return start..<max(start, end)
    }

    /// A few lines to paste into a chat or a note, naming the period's days.
    /// With `projectName`, the statistics are those of that one project, and
    /// the first line says so.
    func summary(planName: String?, projectName: String? = nil) -> String {
        let money = { (value: Double) in value.formatted(.currency(code: "USD").precision(.fractionLength(0))) }
        let tokens = counts.total.formatted(.number.notation(.compactName))
        let dayCount = days.count
        let headline: String = if let projectName {
            String(localized: "Claude Code im Projekt „\(projectName)“, letzte \(dayCount) Tage: \(money(cost)) zu API-Listenpreisen, \(tokens) Tokens")
        } else {
            String(localized: "Claude Code, letzte \(dayCount) Tage: \(money(cost)) zu API-Listenpreisen, \(tokens) Tokens")
        }
        var lines = [headline]
        // The one project's share would always be 100 %.
        if projectName == nil, let project = projects.first {
            lines.append(String(localized: "Teuerstes Projekt: \(project.name) (\(project.share.formatted(.percent.precision(.fractionLength(0)))))"))
        }
        if let model = models.first {
            lines.append(String(localized: "Teuerstes Modell: \(model.name) (\(model.share.formatted(.percent.precision(.fractionLength(0)))))"))
        }
        if cache.netSavings > 0 {
            lines.append(String(localized: "Der Prompt-Cache hat \(money(cache.netSavings)) gespart"))
        }
        if let planName {
            lines.append(String(localized: "Plan: \(planName)"))
        }
        return lines.joined(separator: "\n")
    }

    /// A project is named after the folder Claude Code was started in: the
    /// shortest working folder seen, as subfolders and worktrees are longer.
    /// Without one, the key of its transcripts folder stands in.
    static func projectName(key: String, folder: String?) -> String {
        if let folder {
            let name = (folder as NSString).lastPathComponent
            if !name.isEmpty { return name }
        }
        return key.isEmpty ? String(localized: "Unbekannter Ordner") : key
    }

    /// The index of the day `date` falls on, by binary search; nil outside the period.
    fileprivate static func dayIndex(of date: Date, in days: [Date], end: Date) -> Int? {
        guard let first = days.first, date >= first, date < end else { return nil }
        var low = 0
        var high = days.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if days[middle] <= date {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return low
    }

    /// Oldest day first, the most expensive first within a day.
    private static func dailyRows(_ sums: [DayModel: Sum], days: [Date]) -> [DailyModelUsage] {
        sums
            .map { DailyModelUsage(day: days[$0.key.day], model: $0.key.model, counts: $0.value.counts, cost: $0.value.cost) }
            .sorted { ($0.day, -$0.cost, $0.model) < ($1.day, -$1.cost, $1.model) }
    }

    /// By bytes: counting characters would walk every path of every answer.
    static func isShorter(_ folder: String, than other: String?) -> Bool {
        guard let other else { return true }
        let length = folder.utf8.count
        let otherLength = other.utf8.count
        return length == otherLength ? folder < other : length < otherLength
    }

    private static func share(_ cost: Double, of total: Double) -> Double {
        total > 0 ? cost / total : 0
    }

    private struct DayModel: Hashable {
        var day: Int
        var model: String
    }

    /// A session's answers in the period.
    private struct SessionSum {
        var cost = 0.0
        var tokens = 0
        var start = Date.distantFuture
        var end = Date.distantPast
        var projectKey: String?
        var costByModel: [String: Double] = [:]

        mutating func add(_ record: TokenUsageRecord) {
            cost += record.cost
            tokens += record.counts.total
            start = min(start, record.date)
            end = max(end, record.date)
            if projectKey == nil {
                projectKey = record.projectKey
            }
            costByModel[record.model, default: 0] += record.cost
        }
    }

    private struct Sum {
        var counts = TokenCounts()
        var cost = 0.0
        var isEstimate = false

        mutating func add(_ record: TokenUsageRecord) {
            counts += record.counts
            cost += record.cost
            isEstimate = isEstimate || record.isEstimate
        }
    }
}

/// What one model used on one day.
struct DailyModelUsage: Equatable, Sendable, Identifiable {
    /// Midnight of the day.
    var day: Date
    var model: String
    var counts: TokenCounts
    var cost: Double

    var id: String { "\(day.timeIntervalSinceReferenceDate) \(model)" }
}

/// A model's or a project's part of the period.
struct UsageShare: Equatable, Sendable, Identifiable {
    /// The model id or the key of the project's transcripts folder.
    var id: String
    var name: String
    /// The project's folder, for the tooltip.
    var path: String?
    var counts: TokenCounts
    /// US dollars at API list prices.
    var cost: Double
    /// Part of the period's cost, from 0 to 1.
    var share: Double
    var includesEstimates = false
    /// Stands for the entries after the top ones, summed up.
    var isRemainder = false

    static func isMoreExpensive(_ lhs: UsageShare, _ rhs: UsageShare) -> Bool {
        lhs.cost == rhs.cost ? lhs.name < rhs.name : lhs.cost > rhs.cost
    }

    /// The first `limit` entries and one more that sums up the rest, named by
    /// `remainderName` with their number. A single entry left over stays as
    /// it is: a row for "1 more" would take just as much room.
    static func top(_ entries: [UsageShare], limit: Int, remainderName: (Int) -> String) -> [UsageShare] {
        guard entries.count > limit + 1 else { return entries }
        let rest = entries.dropFirst(limit)
        var remainder = UsageShare(
            id: "\u{1}remainder", name: remainderName(rest.count), counts: TokenCounts(), cost: 0, share: 0, isRemainder: true
        )
        for entry in rest {
            remainder.counts += entry.counts
            remainder.cost += entry.cost
            remainder.share += entry.share
            remainder.includesEstimates = remainder.includesEstimates || entry.includesEstimates
        }
        return Array(entries.prefix(limit)) + [remainder]
    }
}

// MARK: - Prompt cache

/// What the prompt cache did for the prompts of a period.
struct CacheSavings: Equatable, Sendable {
    /// Prompt tokens sent without the cache.
    var input = 0
    var cacheWrite = 0
    var cacheRead = 0
    /// US dollars the cache reads would have cost more at the normal input rate.
    var savedByReads = 0.0
    /// US dollars that writing to the cache cost more than normal input.
    var writeSurcharge = 0.0

    var promptTokens: Int { input + cacheWrite + cacheRead }

    /// Part of the prompt tokens read from the cache, from 0 to 1; nil without prompts.
    var readShare: Double? {
        promptTokens > 0 ? Double(cacheRead) / Double(promptTokens) : nil
    }

    /// What the cache saved in the end: the cheap reads minus the dearer writes.
    var netSavings: Double { savedByReads - writeSurcharge }

    /// Counts the answer at its model's standard rates, or at the long-prompt
    /// rates where its prompt is longer than their threshold (Haiku 5.5). The
    /// record doesn't keep fast mode or US-only inference, which would make
    /// both amounts a little larger.
    mutating func add(_ record: TokenUsageRecord, pricing: ModelPricing) {
        let counts = record.counts
        input += counts.input
        cacheWrite += counts.cacheWrite
        cacheRead += counts.cacheRead
        // Long-prompt rates for the tokens of long rounds, as in the cost.
        let long = pricing.longPrompt == nil ? TokenCounts() : record.longPromptCounts
        add(counts - long, at: pricing.standard)
        if let longPrompt = pricing.longPrompt {
            add(long, at: longPrompt.rates)
        }
    }

    private mutating func add(_ counts: TokenCounts, at rates: TokenRates) {
        savedByReads += Double(counts.cacheRead) * (rates.input - rates.cacheRead) / 1_000_000
        writeSurcharge += (Double(counts.cacheWrite5m) * (rates.cacheWrite5m - rates.input)
            + Double(counts.cacheWrite1h) * (rates.cacheWrite1h - rates.input)) / 1_000_000
    }
}

// MARK: - Daily chart

/// The stacked bars of the daily cost. The most expensive models of the
/// period get a series each and the others share one, so a few colors tell
/// them apart; a model keeps its series on every day.
struct DailyCostChart: Equatable, Sendable {
    struct Series: Equatable, Sendable {
        var name: String
        /// The series of all models after the named ones, or by kind the
        /// surcharges: gray in the chart.
        var isRemainder = false
    }

    struct Bar: Equatable, Sendable, Identifiable {
        /// Midnight of the day.
        var day: Date
        /// Index into `series`; lower ones stack below higher ones.
        var series: Int
        var cost: Double
        /// By kind, the day's tokens of that kind; nil for the surcharges,
        /// which have none of their own, and by model or project.
        var tokens: Int?

        var id: String { "\(day.timeIntervalSinceReferenceDate) \(series)" }
    }

    /// What the chart by kind splits a day's cost into, in the order the
    /// parts stack: the four kinds of token at the models' list prices, then
    /// what the answers cost beyond them.
    private enum Kind: CaseIterable {
        case input, cacheWrite, cacheRead, output, surcharges

        var name: String {
            switch self {
            case .input: String(localized: "Eingabe")
            case .cacheWrite: String(localized: "Cache schreiben")
            case .cacheRead: String(localized: "Cache lesen")
            case .output: String(localized: "Ausgabe")
            case .surcharges: String(localized: "Aufpreise")
            }
        }
    }

    /// The named models in order of their cost, then the remainder, if any;
    /// by kind, the kinds in their order.
    let series: [Series]
    /// Ordered by day, then by series.
    let bars: [Bar]
    private let seriesOfModel: [String: Int]

    /// Four named models and gray for the rest: more colors in one stack get
    /// hard to tell apart.
    init(statistics: TokenStatistics, namedModels: Int = 4, remainderName: String = String(localized: "Andere")) {
        self.init(shares: statistics.models, daily: statistics.daily, named: namedModels, remainderName: remainderName)
    }

    /// The same chart by project instead of by model.
    static func byProject(
        _ statistics: TokenStatistics, namedProjects: Int = 4, remainderName: String = String(localized: "Andere")
    ) -> DailyCostChart {
        DailyCostChart(shares: statistics.projects, daily: statistics.dailyByProject, named: namedProjects,
                       remainderName: remainderName)
    }

    /// The same chart by kind of token: what input, cache writes, cache
    /// reads and output cost each day at the models' list prices, always in
    /// this order, and on top what the answers cost beyond that, for fast
    /// mode, US-only inference and web searches; that series only when there
    /// was any. Each day's parts add up to its cost. One pass over `records`,
    /// which are those the statistics were made of, such as one project's.
    static func byKind(records: some Sequence<TokenUsageRecord>, statistics: TokenStatistics) -> DailyCostChart {
        var sums = [KindSum](repeating: KindSum(), count: statistics.days.count)
        var pricing: [String: ModelPricing] = [:]
        for record in records {
            guard let day = TokenStatistics.dayIndex(of: record.date, in: statistics.days, end: statistics.end) else { continue }
            // Looking up the prices canonicalizes the id with regular
            // expressions: once per model, not once per answer.
            let modelPricing: ModelPricing
            if let known = pricing[record.model] {
                modelPricing = known
            } else {
                modelPricing = APIPricing.pricing(for: record.model).pricing
                pricing[record.model] = modelPricing
            }
            sums[day].add(record, pricing: modelPricing)
        }

        let hasSurcharges = sums.contains { $0.surcharges > 0 }
        let kinds = Kind.allCases.filter { $0 != .surcharges || hasSurcharges }
        var bars: [Bar] = []
        for (day, sum) in zip(statistics.days, sums) {
            for (series, kind) in kinds.enumerated() {
                let part = sum.part(kind)
                if part.cost > 0 {
                    bars.append(Bar(day: day, series: series, cost: part.cost, tokens: part.tokens))
                }
            }
        }
        let series = kinds.map { Series(name: $0.name, isRemainder: $0 == .surcharges) }
        return DailyCostChart(series: series, bars: bars, seriesOfModel: [:])
    }

    /// Series for the first `named` shares, the most expensive first, and
    /// one for the rest; `daily` rows name their share by its id.
    init(shares: [UsageShare], daily: [DailyModelUsage], named namedCount: Int, remainderName: String) {
        let named = shares.prefix(namedCount)
        var series: [Series] = []
        var seriesOfModel: [String: Int] = [:]
        for model in named {
            // The chart tells series apart by name, so no two may share one.
            let name = series.contains { $0.name == model.name } ? model.id : model.name
            seriesOfModel[model.id] = series.count
            series.append(Series(name: name))
        }
        if shares.count > named.count {
            for model in shares.dropFirst(named.count) {
                seriesOfModel[model.id] = series.count
            }
            series.append(Series(name: remainderName, isRemainder: true))
        }

        var costs: [Date: [Int: Double]] = [:]
        for row in daily {
            guard let index = seriesOfModel[row.model] else { continue }
            costs[row.day, default: [:]][index, default: 0] += row.cost
        }
        bars = costs
            .flatMap { day, bySeries in bySeries.map { Bar(day: day, series: $0.key, cost: $0.value) } }
            .sorted { ($0.day, $0.series) < ($1.day, $1.series) }
        self.series = series
        self.seriesOfModel = seriesOfModel
    }

    private init(series: [Series], bars: [Bar], seriesOfModel: [String: Int]) {
        self.series = series
        self.bars = bars
        self.seriesOfModel = seriesOfModel
    }

    /// The series a model's cost is part of; nil for a model of another period.
    func seriesIndex(of model: String) -> Int? {
        seriesOfModel[model]
    }

    /// What one day's answers cost by kind.
    private struct KindSum {
        var costs = TokenCosts()
        var counts = TokenCounts()
        var surcharges = 0.0

        mutating func add(_ record: TokenUsageRecord, pricing: ModelPricing) {
            var parts = TokenCosts(record, pricing: pricing)
            surcharges += parts.surcharges(in: record.cost)
            // Parts priced above the answer's cost, as for an answer priced
            // at other rates, shrink to it: the bars stay as high as by model.
            if parts.total > record.cost, parts.total > 0 {
                parts = parts * (max(record.cost, 0) / parts.total)
            }
            costs += parts
            counts += record.counts
        }

        func part(_ kind: Kind) -> (cost: Double, tokens: Int?) {
            switch kind {
            case .input: (costs.input, counts.input)
            case .cacheWrite: (costs.cacheWrite, counts.cacheWrite)
            case .cacheRead: (costs.cacheRead, counts.cacheRead)
            case .output: (costs.output, counts.output)
            case .surcharges: (surcharges, nil)
            }
        }
    }
}

// MARK: - Subscription

/// Compares the API value of Claude Code's tokens with the price of the plan.
enum SubscriptionValue {
    /// The monthly list price in US dollars of the plans whose price is
    /// known: Pro, Max 5x and Max 20x. Nil for every other plan, whose price
    /// people enter themselves.
    static func suggestedMonthlyPrice(forPlan planName: String?) -> Double? {
        SubscriptionPlan(planName: planName)?.monthlyPrice
    }

    /// The API value as a multiple of the monthly price; nil without a price
    /// above zero.
    static func multiple(of value: Double, monthlyPrice: Double?) -> Double? {
        guard let monthlyPrice, monthlyPrice > 0, value.isFinite else { return nil }
        return value / monthlyPrice
    }
}

// MARK: - CSV

/// The daily rows as CSV for spreadsheets: one line per day and model, ISO
/// dates and dot decimals whatever the language, fields quoted where needed
/// (RFC 4180).
enum TokenUsageCSV {
    static let header = [
        "date", "model", "input_tokens", "output_tokens", "cache_write_tokens", "cache_read_tokens", "cost_usd",
    ]

    /// The days are dated in the calendar's time zone, like the chart.
    static func make(_ rows: [DailyModelUsage], calendar: Calendar) -> String {
        let dateStyle = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
        var lines = [header.joined(separator: ",")]
        for row in rows {
            let fields = [
                row.day.formatted(dateStyle), row.model, String(row.counts.input), String(row.counts.output),
                String(row.counts.cacheWrite), String(row.counts.cacheRead), decimal(row.cost),
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return lines.map { $0 + "\r\n" }.joined()
    }

    /// Quotes a field with a comma, a quote or a line break and doubles its quotes.
    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return field }
        return "\"" + field.replacing("\"", with: "\"\"") + "\""
    }

    /// Up to six decimals after a dot, without grouping.
    static func decimal(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(0...6)))
    }

    /// `claude-code-tokens-30-days-2026-11-30.csv`, for one project
    /// `claude-code-tokens-claude-ring-30-days-2026-11-30.csv`: the rows name
    /// neither the project nor the period.
    static func fileName(
        for date: Date, calendar: Calendar, project: String? = nil, dayCount: Int = TokenStatistics.dayCount
    ) -> String {
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
        let stem = project.flatMap(ProjectFilter.fileNamePart).map { "claude-code-tokens-\($0)" } ?? "claude-code-tokens"
        return "\(stem)-\(dayCount)-days-\(day).csv"
    }
}
