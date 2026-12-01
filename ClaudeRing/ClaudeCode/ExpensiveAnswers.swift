import Foundation

/// The most expensive single answers of a period, for the statistics' card
/// "Teuerste Antworten": every `TokenUsageRecord` is one answer of the API,
/// those of subagents included. Beside them, how many answers there were
/// and what one cost on average. One pass over the answers that keeps only
/// the top ones, so the window can compute it again after every scan; pure,
/// so it is easy to test.
struct ExpensiveAnswers: Equatable, Sendable {
    /// As many as the sessions card shows: more rows would make the card
    /// long without telling much more.
    static let limit = 5

    /// One answer and what the card tells about it.
    struct Answer: Equatable, Sendable, Identifiable {
        /// Its place, from 0 for the most expensive: answers have no id of their own.
        let id: Int
        let record: TokenUsageRecord
        /// The project's name, as in the projects and sessions cards.
        let project: String
        /// The model's name, such as "Opus 5.5", as in the models card.
        let model: String
        /// What its tokens cost by kind at the model's list prices.
        let costs: TokenCosts
        /// What the answer cost beyond that: the surcharges for fast mode and
        /// US-only inference, and web searches. The record keeps them only
        /// in its cost.
        let surcharges: Double
    }

    /// The answers in the period.
    let count: Int
    /// What they cost together, in US dollars at API list prices.
    let cost: Double
    /// The most expensive answers, at most `limit`, the most expensive first.
    let top: [Answer]

    /// What an answer cost on average; nil without answers.
    var averageCost: Double? {
        count > 0 ? cost / Double(count) : nil
    }

    /// Ranks the answers within `period`. Of two equally expensive answers
    /// the newer comes first: its transcript is the likelier to be still
    /// there, and it tells more about how Claude Code is used now.
    init(records: some Sequence<TokenUsageRecord>, period: Range<Date>, limit: Int = Self.limit) {
        let limit = max(limit, 0)
        var count = 0
        var cost = 0.0
        var top: [TokenUsageRecord] = []
        // Projects are named as in the projects card, after the shortest
        // working folder among their answers in the period.
        var shortestFolder: [String: String] = [:]

        for record in records where period.contains(record.date) {
            count += 1
            cost += record.cost
            let key = record.projectKey ?? ""
            if let folder = record.cwd, !folder.isEmpty, TokenStatistics.isShorter(folder, than: shortestFolder[key]) {
                shortestFolder[key] = folder
            }
            // Once the list is full, an answer has to rank before its last one to get in.
            if top.count >= limit {
                guard let last = top.last, Self.ranks(record, before: last) else { continue }
            }
            let index = top.firstIndex { Self.ranks(record, before: $0) } ?? top.endIndex
            top.insert(record, at: index)
            if top.count > limit {
                top.removeLast()
            }
        }

        self.count = count
        self.cost = cost
        self.top = top.enumerated().map { index, record in
            let key = record.projectKey ?? ""
            let costs = TokenCosts(record, pricing: APIPricing.pricing(for: record.model).pricing)
            return Answer(
                id: index, record: record, project: TokenStatistics.projectName(key: key, folder: shortestFolder[key]),
                model: APIPricing.displayName(for: record.model), costs: costs, surcharges: costs.surcharges(in: record.cost)
            )
        }
    }

    /// The answers the statistics cover, so the count and the cost are theirs.
    init(records: some Sequence<TokenUsageRecord>, statistics: TokenStatistics, limit: Int = Self.limit) {
        let start = min(statistics.days.first ?? statistics.end, statistics.end)
        self.init(records: records, period: start..<statistics.end, limit: limit)
    }

    /// The more expensive answer first; of two that cost the same the newer,
    /// then by session and model, so the order doesn't depend on the order
    /// the transcripts were read in.
    private static func ranks(_ lhs: TokenUsageRecord, before rhs: TokenUsageRecord) -> Bool {
        if lhs.cost != rhs.cost {
            return lhs.cost > rhs.cost
        }
        if lhs.date != rhs.date {
            return lhs.date > rhs.date
        }
        return (lhs.sessionID ?? "", lhs.model) < (rhs.sessionID ?? "", rhs.model)
    }
}

// MARK: - Texts

extension ExpensiveAnswers {
    /// "1,84 $", or "< 0,01 $" for an amount above zero that would read as
    /// nothing: the parts of a single answer often cost less than a cent.
    static func costText(_ value: Double, locale: Locale = .current) -> String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: locale)
        let text = value.formatted(style)
        guard value > 0, text == 0.0.formatted(style) else { return text }
        return "<\u{00A0}" + 0.01.formatted(style)
    }

    /// "Mo. 30. Nov., 09:00 · Opus 5.5": when the answer came, in the
    /// calendar and its time zone, and which model gave it.
    static func subtitle(of answer: Answer, calendar: Calendar, locale: Locale = .current) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = locale
        return "\(answer.record.date.formatted(style)) · \(answer.model)"
    }

    /// The tooltip of an answer's row: its tokens by kind with what they cost
    /// at the model's list prices, then what the answer cost beyond them and
    /// whether its price is an estimate.
    static func details(of answer: Answer, locale: Locale = .current) -> String {
        let counts = answer.record.counts
        let costs = answer.costs
        let tokens = { (value: Int) in value.formatted(.number.notation(.compactName).locale(locale)) }
        let money = { (value: Double) in costText(value, locale: locale) }
        var lines = [
            String(localized: "Eingabe \(tokens(counts.input)) · \(money(costs.input))"),
            String(localized: "Cache lesen \(tokens(counts.cacheRead)) · \(money(costs.cacheRead))"),
            String(localized: "Cache schreiben \(tokens(counts.cacheWrite)) · \(money(costs.cacheWrite))"),
            String(localized: "Ausgabe \(tokens(counts.output)) · \(money(costs.output))"),
        ]
        if answer.surcharges > 0 {
            lines.append(String(localized: "Aufpreise (Fast-Modus, US-Inferenz) und Websuchen · \(money(answer.surcharges))"))
        }
        if answer.record.isEstimate {
            lines.append(estimateNote)
        }
        return lines.joined(separator: "\n")
    }

    /// Why an answer's price is marked as estimated.
    static var estimateNote: String {
        String(localized: "Geschätzter Preis für ein unbekanntes Modell.")
    }
}

// MARK: - Cost by kind of token

/// What tokens cost by kind, in US dollars at API list prices: the parts of
/// an answer's cost, for the tooltip of its row and the daily cost by kind.
struct TokenCosts: Equatable, Sendable {
    var input = 0.0
    var cacheRead = 0.0
    /// 5-minute and 1-hour cache writes together.
    var cacheWrite = 0.0
    var output = 0.0

    /// Less than a millionth of a dollar between an answer's cost and its
    /// parts comes from adding them up in another order, not from a surcharge.
    private static let roundingError = 0.000_001

    var total: Double { input + cacheRead + cacheWrite + output }

    /// Zero, to add up the parts of several answers.
    init() {}

    /// `counts` at `rates`, which are per million tokens.
    init(_ counts: TokenCounts, at rates: TokenRates) {
        input = Double(counts.input) * rates.input / 1_000_000
        cacheRead = Double(counts.cacheRead) * rates.cacheRead / 1_000_000
        cacheWrite = (Double(counts.cacheWrite5m) * rates.cacheWrite5m + Double(counts.cacheWrite1h) * rates.cacheWrite1h) / 1_000_000
        output = Double(counts.output) * rates.output / 1_000_000
    }

    /// An answer at its model's standard rates, and the tokens of its long
    /// rounds at the long-prompt rates where the model has them (Haiku 5.5),
    /// as in its cost. Fast mode, US-only inference and web searches, which
    /// its cost includes, the record doesn't keep.
    init(_ record: TokenUsageRecord, pricing: ModelPricing) {
        guard let longPrompt = pricing.longPrompt else {
            self.init(record.counts, at: pricing.standard)
            return
        }
        let long = record.longPromptCounts
        self.init(record.counts - long, at: pricing.standard)
        self += TokenCosts(long, at: longPrompt.rates)
    }

    /// The rest of an answer's whole `cost` beyond these parts: the
    /// surcharges for fast mode and US-only inference, and web searches,
    /// which the record keeps only in its cost. Zero where the parts come to
    /// as much or more.
    func surcharges(in cost: Double) -> Double {
        let rest = cost - total
        return rest > Self.roundingError ? rest : 0
    }

    static func += (lhs: inout TokenCosts, rhs: TokenCosts) {
        lhs.input += rhs.input
        lhs.cacheRead += rhs.cacheRead
        lhs.cacheWrite += rhs.cacheWrite
        lhs.output += rhs.output
    }

    /// Each part times `factor`.
    static func * (lhs: TokenCosts, factor: Double) -> TokenCosts {
        var costs = lhs
        costs.input *= factor
        costs.cacheRead *= factor
        costs.cacheWrite *= factor
        costs.output *= factor
        return costs
    }
}
