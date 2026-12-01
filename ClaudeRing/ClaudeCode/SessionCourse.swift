import Foundation

/// The course of one Claude Code session, for the popover of its row in the
/// statistics' sessions card: its answers in the order they came, each with
/// its cost and the context it sent, the session's figures, and where
/// Claude Code compacted the main conversation.
///
/// Subagents (`isSidechain`) answer in contexts of their own: their answers
/// count for the cost and the figures, but the context line and the
/// compactions follow the main conversation alone. A compaction shows as
/// the main conversation's context falling to less than half from one of
/// its answers to the next. Answers without a prompt, such as a lone web
/// search, say nothing about the context and are left out of it.
///
/// One pass over the window's answers picks the session's, a few thousand
/// at most, and one more goes over those; pure, so it is easy to test.
struct SessionCourse: Equatable, Sendable {
    /// One answer of the API and where it stands in the course.
    struct Answer: Equatable, Sendable, Identifiable {
        /// Its place in the course, from 0 for the first answer: answers
        /// have no id of their own.
        let id: Int
        let record: TokenUsageRecord
        /// The first answer of the main conversation after a compaction:
        /// its context is less than half of the one before.
        let followsCompaction: Bool

        /// Answered for a subagent, in a context of its own.
        var isSubagent: Bool { record.isSidechain }

        /// What the request sent, which is everything in its context then.
        var context: Int { record.promptTokens }

        /// Where the chart puts it: one step per answer.
        var position: Double { Double(id) }

        var tellsContext: Bool { Self.tellsContext(record) }

        /// Whether an answer tells the main conversation's context:
        /// subagents have their own, and one without a prompt says nothing.
        static func tellsContext(_ record: TokenUsageRecord) -> Bool {
            !record.isSidechain && record.promptTokens > 0
        }
    }

    /// In the order they came; of two at the same moment, the main
    /// conversation's first.
    let answers: [Answer]
    /// The answers that tell the main conversation's context, for its line.
    let contextLine: [Answer]
    /// What the answers cost together, subagents included, in US dollars at
    /// API list prices: the cost of the session's row.
    let cost: Double
    /// The most expensive answer, the earlier of equally expensive ones;
    /// nil without answers.
    let mostExpensive: Answer?
    /// The main conversation's answer with the largest context, the earlier
    /// of equal ones; nil without an answer that tells it.
    let largestContext: Answer?
    /// Some answers came from the main conversation, which a session whose
    /// main answers lie before the period lacks.
    let hasMainConversation: Bool
    let hasSubagents: Bool

    var isEmpty: Bool { answers.isEmpty }

    /// From the first answer to the last; zero for a single answer.
    var duration: TimeInterval {
        guard let first = answers.first, let last = answers.last else { return 0 }
        return last.record.date.timeIntervalSince(first.record.date)
    }

    /// The first answers after a compaction, in order.
    var compactions: [Answer] {
        answers.filter(\.followsCompaction)
    }

    /// The answers of `session` within `period`.
    init(records: some Sequence<TokenUsageRecord>, session: String, period: Range<Date>) {
        var picked: [TokenUsageRecord] = []
        for record in records where record.sessionID == session && period.contains(record.date) {
            picked.append(record)
        }
        // The store's answers come in order already, which makes this quick.
        picked.sort { ($0.date, $0.isSidechain ? 1 : 0) < ($1.date, $1.isSidechain ? 1 : 0) }

        var answers: [Answer] = []
        answers.reserveCapacity(picked.count)
        var contextLine: [Answer] = []
        var cost = 0.0
        var mostExpensive: Answer?
        var largestContext: Answer?
        var hasMainConversation = false
        var hasSubagents = false
        // The context at the main conversation's previous answer that told it.
        var previousContext: Int?

        for (index, record) in picked.enumerated() {
            let context = record.promptTokens
            let tellsContext = Answer.tellsContext(record)
            // Falling by more than half: Claude Code replaced the conversation
            // with a summary. Growing or shrinking a little is normal.
            let followsCompaction = tellsContext && previousContext.map { context * 2 < $0 } == true
            let answer = Answer(id: index, record: record, followsCompaction: followsCompaction)
            answers.append(answer)
            cost += record.cost
            hasMainConversation = hasMainConversation || !record.isSidechain
            hasSubagents = hasSubagents || record.isSidechain
            if mostExpensive.map({ record.cost > $0.record.cost }) ?? true {
                mostExpensive = answer
            }
            guard tellsContext else { continue }
            previousContext = context
            contextLine.append(answer)
            if largestContext.map({ context > $0.context }) ?? true {
                largestContext = answer
            }
        }

        self.answers = answers
        self.contextLine = contextLine
        self.cost = cost
        self.mostExpensive = mostExpensive
        self.largestContext = largestContext
        self.hasMainConversation = hasMainConversation
        self.hasSubagents = hasSubagents
    }

    /// The session's answers in the statistics' period, as its row counts
    /// them, so the cost is the row's.
    init(records: some Sequence<TokenUsageRecord>, session: String, statistics: TokenStatistics) {
        let start = min(statistics.days.first ?? statistics.end, statistics.end)
        self.init(records: records, session: session, period: start..<statistics.end)
    }

    /// The answers whose time labels the axis: the first, the last and up to
    /// `count` in all, evenly spread.
    func axisAnswers(count: Int = 4) -> [Int] {
        guard answers.count > 1, count > 1 else { return answers.isEmpty || count < 1 ? [] : [0] }
        let last = answers.count - 1
        let steps = min(count, answers.count) - 1
        var positions: [Int] = []
        for step in 0...steps {
            let position = (last * step + steps / 2) / steps
            if positions.last != position {
                positions.append(position)
            }
        }
        return positions
    }

    /// Whether the answers fall on more than one day, so the axis needs the
    /// weekday beside the time.
    func spansDays(calendar: Calendar) -> Bool {
        guard let first = answers.first, let last = answers.last else { return false }
        return !calendar.isDate(first.record.date, inSameDayAs: last.record.date)
    }
}

// MARK: - Texts

extension SessionCourse {
    /// "2 Std., 35 Min.", "4 Min., 12 Sek.", "2 Tg., 1 Std.": a session is
    /// often shorter than a minute and can last for days when resumed.
    static func durationText(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        Duration.seconds(max(0, seconds).rounded()).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2).locale(locale)
        )
    }

    /// "14:05" under the chart, "Mo., 14:05" for a session across days, in
    /// the calendar and its time zone.
    static func axisLabel(for date: Date, spansDays: Bool, calendar: Calendar, locale: Locale = .current) -> String {
        var style = spansDays ? Date.FormatStyle.dateTime.weekday(.abbreviated).hour().minute() : .dateTime.hour().minute()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = locale
        return date.formatted(style)
    }

    /// "Mo., 24. Nov., 14:05": when an answer came, for its tooltip.
    static func timeText(of answer: Answer, calendar: Calendar, locale: Locale = .current) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = locale
        return answer.record.date.formatted(style)
    }

    /// "Opus 5.5" or "Opus 5.5 · Subagent": who gave an answer.
    static func modelText(of answer: Answer) -> String {
        let model = APIPricing.displayName(for: answer.record.model)
        return answer.isSubagent ? String(localized: "\(model) · Subagent") : model
    }
}
