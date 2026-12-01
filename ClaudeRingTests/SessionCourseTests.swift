import Foundation
import Testing
@testable import ClaudeRing

/// A session's answers over time, for the popover of its row in the
/// statistics' sessions card: its figures, the main conversation's context
/// and where Claude Code compacted it.
struct SessionCourseTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private let german = Locale(identifier: "de_DE")

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    /// 30 Nov 2026, 08:00 in Berlin, where the answers start.
    private var start: Date { now.addingTimeInterval(-3_600) }

    /// An answer `minutes` after the start whose request sent `context`
    /// tokens, nearly all of them read from the cache.
    private func answer(
        _ minutes: Double, context: Int, cost: Double = 0.5, session: String = "s1", subagent: Bool = false,
        project: String = "shop"
    ) -> TokenUsageRecord {
        let input: Int = min(context, 10)
        let counts = TokenCounts(input: input, output: 2_000, cacheRead: context - input)
        return TokenUsageRecord(date: start.addingTimeInterval(minutes * 60), model: "claude-opus-5-5", counts: counts, cost: cost,
                                sessionID: session, projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)",
                                isSidechain: subagent)
    }

    private func statistics(_ records: [TokenUsageRecord]) -> TokenStatistics {
        TokenStatistics(records: records, now: now, calendar: calendar)
    }

    /// The course of session s1 within the statistics' 30 days.
    private func course(_ records: [TokenUsageRecord], session: String = "s1") -> SessionCourse {
        SessionCourse(records: records, session: session, statistics: statistics(records))
    }

    @Test func `Lists the session's answers in order with its figures`() throws {
        let records: [TokenUsageRecord] = [
            answer(30, context: 180_000, cost: 0.9),
            answer(0, context: 20_000, cost: 0.2),
            answer(10, context: 90_000, cost: 1.4, session: "other"),
            answer(12, context: 60_000, cost: 0.4),
            answer(47.5, context: 210_000, cost: 1.1),
        ]

        let course = self.course(records)

        #expect(course.answers.map(\.id) == [0, 1, 2, 3])
        #expect(course.answers.map(\.context) == [20_000, 60_000, 180_000, 210_000])
        #expect(course.answers.map(\.position) == [0, 1, 2, 3])
        #expect(course.answers.allSatisfy { $0.record.sessionID == "s1" && !$0.isSubagent })
        #expect(abs(course.cost - 2.6) < 1e-12)
        #expect(course.duration == 47.5 * 60)
        #expect(course.mostExpensive?.id == 3)
        #expect(course.largestContext?.id == 3)
        #expect(course.contextLine.map(\.id) == [0, 1, 2, 3])
        #expect(course.compactions.isEmpty)
        #expect(!course.hasSubagents)
        #expect(course.hasMainConversation)
        #expect(!course.isEmpty)
        // The cost of the session's row in the sessions card.
        let row = try #require(statistics(records).topSessions.first { $0.id == "s1" })
        #expect(abs(course.cost - row.cost) < 1e-12)
    }

    @Test func `Marks a compaction where the main conversation's context falls below half`() {
        // Exactly half (70,000 to 35,000) is no compaction yet.
        let contexts: [Int] = [100_000, 150_000, 160_000, 40_000, 70_000, 35_000, 90_000, 44_999]
        var records: [TokenUsageRecord] = []
        for (index, context) in contexts.enumerated() {
            records.append(answer(Double(index), context: context))
        }

        let course = self.course(records)

        #expect(course.answers.map(\.followsCompaction) == [false, false, false, true, false, false, false, true])
        #expect(course.compactions.map(\.id) == [3, 7])
        #expect(course.compactions.map(\.context) == [40_000, 44_999])
        #expect(course.contextLine.count == 8)
        #expect(course.largestContext?.context == 160_000)
    }

    @Test func `Leaves subagents out of the context line and the compactions`() {
        let records: [TokenUsageRecord] = [
            answer(0, context: 200_000, cost: 1),
            // Contexts of their own: smaller, then larger than the main
            // conversation's, then falling to a tenth.
            answer(1, context: 30_000, cost: 0.1, subagent: true),
            answer(2, context: 600_000, cost: 3, subagent: true),
            answer(3, context: 20_000, cost: 0.1, subagent: true),
            answer(4, context: 210_000, cost: 1.2),
            answer(5, context: 90_000, cost: 0.4),
        ]

        let course = self.course(records)

        #expect(course.answers.filter(\.isSubagent).map(\.id) == [1, 2, 3])
        #expect(course.compactions.map(\.id) == [5])
        #expect(course.contextLine.map(\.id) == [0, 4, 5])
        #expect(course.largestContext?.id == 4)
        // The subagents count for the cost and the dearest answer.
        #expect(course.mostExpensive?.id == 2)
        #expect(abs(course.cost - 5.8) < 1e-12)
        #expect(course.hasSubagents)
        #expect(course.hasMainConversation)
    }

    @Test func `Has no context line in a session of subagents alone`() {
        let records: [TokenUsageRecord] = [
            answer(0, context: 80_000, cost: 0.3, subagent: true),
            answer(4, context: 9_000, cost: 0.1, subagent: true),
            answer(9, context: 120_000, cost: 0.6, subagent: true),
        ]

        let course = self.course(records)

        #expect(course.answers.count == 3)
        #expect(course.contextLine.isEmpty)
        #expect(course.largestContext == nil)
        #expect(course.compactions.isEmpty)
        #expect(course.mostExpensive?.id == 2)
        #expect(course.duration == 9 * 60)
        #expect(course.hasSubagents)
        #expect(!course.hasMainConversation)
    }

    @Test func `Takes a single answer as the whole course`() {
        let course = self.course([answer(5, context: 50_000, cost: 0.7)])

        #expect(course.answers.count == 1)
        #expect(course.duration == 0)
        #expect(course.compactions.isEmpty)
        #expect(course.mostExpensive == course.answers.first)
        #expect(course.largestContext == course.answers.first)
        #expect(course.contextLine == course.answers)
        #expect(course.axisAnswers() == [0])
        #expect(!course.spansDays(calendar: calendar))

        let none = self.course([answer(5, context: 50_000)], session: "other")
        #expect(none.isEmpty)
        #expect(none.duration == 0)
        #expect(none.cost == 0)
        #expect(none.mostExpensive == nil)
        #expect(none.largestContext == nil)
        #expect(none.axisAnswers().isEmpty)
    }

    @Test func `Skips answers without a prompt for the context`() {
        // A lone web search sends no prompt tokens.
        let records: [TokenUsageRecord] = [
            answer(0, context: 120_000), answer(1, context: 0, cost: 0.01), answer(2, context: 125_000),
        ]

        let course = self.course(records)

        #expect(course.answers.count == 3)
        #expect(course.contextLine.map(\.id) == [0, 2])
        #expect(course.compactions.isEmpty)
        #expect(course.answers.map(\.tellsContext) == [true, false, true])
    }

    @Test func `Covers the statistics' period and the records it is given`() {
        let records: [TokenUsageRecord] = [
            // The day before the first of the 30 days, and at midnight after today.
            answer(-30 * 24 * 60, context: 10_000, cost: 5),
            answer(0, context: 20_000, cost: 1),
            answer(1, context: 30_000, cost: 2, project: "web"),
            answer(16 * 60, context: 40_000, cost: 7),
        ]

        let all = course(records)
        #expect(all.answers.map(\.context) == [20_000, 30_000])
        #expect(all.cost == 3)

        // As the window gives them with one project chosen.
        let shop = ProjectFilter.records(records, of: "-Users-me-shop")
        let chosen = SessionCourse(records: shop, session: "s1", statistics: statistics(shop))
        #expect(chosen.answers.map(\.context) == [20_000])
        #expect(chosen.cost == 1)
    }

    @Test func `Puts a subagent's answer at the same moment after the main conversation's`() {
        let records: [TokenUsageRecord] = [
            answer(5, context: 10_000, subagent: true), answer(5, context: 100_000), answer(0, context: 90_000),
        ]

        let course = self.course(records)

        #expect(course.answers.map(\.context) == [90_000, 100_000, 10_000])
        #expect(course.answers.map(\.isSubagent) == [false, false, true])
        // Whatever order the transcripts were read in.
        #expect(self.course(records.reversed()) == course)
    }

    @Test func `Spreads the axis labels over the answers, the first and the last among them`() {
        var records: [TokenUsageRecord] = []
        for index in 0..<100 {
            records.append(answer(Double(index), context: 10_000 + index * 1_000))
        }
        let long = course(records)

        #expect(long.axisAnswers() == [0, 33, 66, 99])
        #expect(long.axisAnswers(count: 2) == [0, 99])
        #expect(long.axisAnswers(count: 1) == [0])
        #expect(course(Array(records.prefix(2))).axisAnswers() == [0, 1])
        #expect(course(Array(records.prefix(3))).axisAnswers() == [0, 1, 2])
    }

    @Test func `Writes the times in the calendar's time zone, with the weekday across days`() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        // 23:30 and 00:30 in Berlin, but 22:30 and 23:30 of the same day in UTC.
        let aroundMidnight = course([answer(-8.5 * 60, context: 1_000), answer(-7.5 * 60, context: 2_000)])
        #expect(aroundMidnight.spansDays(calendar: calendar))
        #expect(!aroundMidnight.spansDays(calendar: utc))
        #expect(!course([answer(0, context: 1_000), answer(50, context: 2_000)]).spansDays(calendar: calendar))

        // Monday, 30 November, 08:00 in Berlin.
        let monday = try #require(course([answer(0, context: 1_000)]).answers.first)
        #expect(SessionCourse.axisLabel(for: monday.record.date, spansDays: false, calendar: calendar, locale: german) == "08:00")
        #expect(SessionCourse.axisLabel(for: monday.record.date, spansDays: false, calendar: utc, locale: german) == "07:00")
        // Whether a comma follows the weekday differs between macOS versions.
        let weekday = SessionCourse.axisLabel(for: monday.record.date, spansDays: true, calendar: calendar, locale: german)
        #expect(weekday.hasPrefix("Mo"))
        #expect(weekday.hasSuffix("08:00"))

        let time = SessionCourse.timeText(of: monday, calendar: calendar, locale: german)
        #expect(time.hasPrefix("Mo"))
        #expect(time.contains("30. Nov."))
        #expect(time.hasSuffix("08:00"))
    }

    @Test func `Names the model and marks a subagent's answer`() throws {
        let course = self.course([answer(0, context: 1_000), answer(1, context: 1_000, subagent: true)])
        let main = try #require(course.answers.first)
        let subagent = try #require(course.answers.last)

        #expect(SessionCourse.modelText(of: main) == "Opus 5.5")
        #expect(SessionCourse.modelText(of: subagent) == "Opus 5.5 · Subagent")
    }

    @Test func `Writes how long the session took, in seconds below a minute`() {
        #expect(SessionCourse.durationText(9_300, locale: german) == "2 Std., 35 Min.")
        #expect(SessionCourse.durationText(252, locale: german) == "4 Min., 12 Sek.")
        #expect(SessionCourse.durationText(20.4, locale: german) == "20 Sek.")
        #expect(SessionCourse.durationText(0, locale: german) == "0 Sek.")
        #expect(SessionCourse.durationText(-5, locale: german) == "0 Sek.")
    }
}
