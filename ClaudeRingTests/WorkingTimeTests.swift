import Foundation
import Testing
@testable import ClaudeRing

/// Answers in Berlin, where the days of the statistics start at local midnight.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(month: Int = 11, day: Int, hour: Int, minute: Int = 0, second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    /// Monday, 30 November 2026, 15:00.
    static let now = date(day: 30, hour: 15)
}

private func answer(
    _ date: Date, session: String? = "main", project: String? = "-Users-me-shop", isSidechain: Bool = false, cost: Double = 1
) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(input: 100, output: 10), cost: cost,
                     sessionID: session, projectKey: project, isSidechain: isSidechain)
}

private func workingTime(
    _ records: [TokenUsageRecord], now: Date = Berlin.now, calendar: Calendar = Berlin.calendar,
    pauseLimit: TimeInterval = WorkingTime.pauseLimit
) -> WorkingTime {
    let statistics = TokenStatistics(records: records, now: now, calendar: calendar)
    return WorkingTime(records: records, statistics: statistics, pauseLimit: pauseLimit)
}

/// The seconds of work on the day that starts at `midnight`.
private func seconds(on midnight: Date, in time: WorkingTime) -> TimeInterval? {
    time.daily.first { $0.start == midnight }?.seconds
}

/// A main conversation that waits ten minutes for two subagents working side
/// by side, each answering every two minutes.
private func sessionWithSubagents() -> [TokenUsageRecord] {
    let start: Date = Berlin.date(day: 30, hour: 11)
    var records: [TokenUsageRecord] = [answer(start), answer(start.addingTimeInterval(600))]
    for minute in stride(from: 1, through: 9, by: 2) {
        let first: Date = start.addingTimeInterval(Double(minute) * 60)
        records.append(answer(first, isSidechain: true))
        records.append(answer(first.addingTimeInterval(30), isSidechain: true))
    }
    return records
}

struct WorkingTimeTests {
    @Test func `Adds up the gaps between a session's answers`() {
        let time = workingTime([
            answer(Berlin.date(day: 30, hour: 10)),
            answer(Berlin.date(day: 30, hour: 10, minute: 1)),
            answer(Berlin.date(day: 30, hour: 10, minute: 3, second: 30)),
            answer(Berlin.date(day: 30, hour: 10, minute: 4)),
        ])

        #expect(time.total == 240)
        #expect(time.today == 240)
        #expect(time.daily.count == 30)
        #expect(time.daily.last?.start == Berlin.date(day: 30, hour: 0))
        #expect(time.end == Berlin.date(month: 12, day: 1, hour: 0))
    }

    @Test func `Counts a gap of up to five minutes and none that is longer`() {
        let start: Date = Berlin.date(day: 30, hour: 9)
        let records: [TokenUsageRecord] = [
            answer(start),
            answer(start.addingTimeInterval(300)), // five minutes exactly: counts
            answer(start.addingTimeInterval(601)), // five minutes and a second: a pause
            answer(start.addingTimeInterval(661)),
            answer(start.addingTimeInterval(4_261)), // an hour later
        ]

        #expect(workingTime(records).total == 360)
        // A shorter limit leaves only the minute.
        #expect(workingTime(records, pauseLimit: 60).total == 60)
    }

    @Test func `Counts a single answer as no work`() {
        let time = workingTime([
            answer(Berlin.date(day: 30, hour: 9)),
            answer(Berlin.date(day: 29, hour: 9, minute: 2), session: "other"),
        ])

        #expect(time.total == 0)
        #expect(time.isEmpty)
        #expect(time.workingDays == 0)
        #expect(time.averagePerWorkingDay == nil)
        #expect(time.costPerHour == nil)
        #expect(time.cost == 2)
    }

    @Test func `Merges a session's subagents into its timeline, so parallel ones count once`() {
        let records = sessionWithSubagents()
        let main = records.filter { !$0.isSidechain }

        // Alone, the main conversation's wait is a pause.
        #expect(workingTime(main).total == 0)
        // Ten minutes from its first to its last answer, not ten plus eight for each subagent.
        #expect(workingTime(records).total == 600)
    }

    @Test func `Gives the same result for answers out of order`() {
        let records = sessionWithSubagents()

        #expect(workingTime(Array(records.reversed())) == workingTime(records))
    }

    @Test func `Counts sessions of the same day each on their own, also at the same time`() {
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(day: 30, hour: 9), session: "a"),
            answer(Berlin.date(day: 30, hour: 9, minute: 4), session: "a"),
            answer(Berlin.date(day: 30, hour: 9, minute: 2), session: "b"),
            answer(Berlin.date(day: 30, hour: 9, minute: 5), session: "b"),
            answer(Berlin.date(day: 30, hour: 14), session: "c"),
            answer(Berlin.date(day: 30, hour: 14, minute: 3), session: "c"),
        ]

        let time = workingTime(records)
        #expect(time.total == (4 + 3 + 3) * 60)
        #expect(time.today == time.total)
        #expect(time.workingDays == 1)
    }

    @Test func `Keeps answers without a session apart by project`() {
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(day: 30, hour: 9), session: nil, project: "a"),
            answer(Berlin.date(day: 30, hour: 9, minute: 2), session: nil, project: "a"),
            answer(Berlin.date(day: 30, hour: 9, minute: 1), session: nil, project: "b"),
            answer(Berlin.date(day: 30, hour: 9, minute: 4), session: nil, project: "b"),
            answer(Berlin.date(day: 30, hour: 9), session: nil, project: nil),
            answer(Berlin.date(day: 30, hour: 9, minute: 1), session: nil, project: nil),
            // A session named like a project stays a timeline of its own.
            answer(Berlin.date(day: 30, hour: 9, minute: 3), session: "a", project: "a"),
        ]

        #expect(workingTime(records).total == (2 + 3 + 1) * 60)
    }

    @Test func `Splits a gap across midnight between both days`() {
        let time = workingTime([
            answer(Berlin.date(day: 29, hour: 23, minute: 58)),
            answer(Berlin.date(day: 30, hour: 0, minute: 2)),
        ])

        #expect(seconds(on: Berlin.date(day: 29, hour: 0), in: time) == 120)
        #expect(seconds(on: Berlin.date(day: 30, hour: 0), in: time) == 120)
        #expect(time.workingDays == 2)
        #expect(time.averagePerWorkingDay == 120)
    }

    @Test func `Dates the days in the calendar's time zone`() throws {
        // 05:58 and 06:02 in Berlin are 23:58 and 00:02 in New York.
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(day: 30, hour: 5, minute: 58)),
            answer(Berlin.date(day: 30, hour: 6, minute: 2)),
        ]
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))

        #expect(workingTime(records).today == 240)

        let inNewYork = workingTime(records, calendar: newYork)
        let today = try #require(newYork.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        let yesterday = try #require(newYork.date(from: DateComponents(year: 2026, month: 11, day: 29)))
        #expect(inNewYork.daily.last?.start == today)
        #expect(inNewYork.today == 120)
        #expect(seconds(on: yesterday, in: inNewYork) == 120)
    }

    @Test func `Leaves out the time before the first day`() {
        let time = workingTime([
            answer(Berlin.date(month: 10, day: 31, hour: 23, minute: 50)),
            answer(Berlin.date(month: 10, day: 31, hour: 23, minute: 58)),
            answer(Berlin.date(month: 11, day: 1, hour: 0, minute: 1)),
        ])

        #expect(time.daily.first?.start == Berlin.date(month: 11, day: 1, hour: 0))
        #expect(time.daily.first?.seconds == 60)
        #expect(time.total == 60)
        // Only the answer within the period counts for the cost.
        #expect(time.cost == 1)
    }

    @Test func `Works out today, the average per working day and the cost per hour`() {
        var records: [TokenUsageRecord] = []
        // Half an hour on Saturday: an answer every three minutes.
        let saturday: Date = Berlin.date(day: 28, hour: 10)
        for step in 0...10 {
            records.append(answer(saturday.addingTimeInterval(Double(step) * 180), session: "sat", cost: 0.5))
        }
        // A single answer on Sunday is no work, but costs.
        records.append(answer(Berlin.date(day: 29, hour: 18), session: "sun", cost: 5.5))
        // An hour today: an answer every four minutes.
        let monday: Date = Berlin.date(day: 30, hour: 9)
        for step in 0...15 {
            records.append(answer(monday.addingTimeInterval(Double(step) * 240), session: "mon", cost: 1))
        }

        let time = workingTime(records)
        #expect(time.total == 5_400)
        #expect(time.today == 3_600)
        #expect(time.workingDays == 2)
        #expect(time.averagePerWorkingDay == 2_700)
        #expect(time.cost == 27)
        #expect(time.costPerHour == 18)
    }

    @Test func `Measures one interval like a day of the statistics`() {
        var records = sessionWithSubagents()
        // A gap across midnight, a single answer and a session beside the main one.
        records.append(answer(Berlin.date(day: 29, hour: 23, minute: 58), session: "late"))
        records.append(answer(Berlin.date(day: 30, hour: 0, minute: 2), session: "late"))
        records.append(answer(Berlin.date(day: 30, hour: 7), session: "single"))
        records.append(answer(Berlin.date(day: 30, hour: 11, minute: 2), session: "beside"))
        records.append(answer(Berlin.date(day: 30, hour: 11, minute: 6), session: "beside"))
        let today = DateInterval(start: Berlin.date(day: 30, hour: 0), end: Berlin.now)

        #expect(WorkingTime.seconds(in: today, records: records) == workingTime(records).today)
        #expect(WorkingTime.seconds(in: today, records: records) == 120 + 600 + 240)
    }

    @Test func `Counts only the parts of gaps within the interval`() {
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(day: 30, hour: 9, minute: 50)),
            answer(Berlin.date(day: 30, hour: 9, minute: 57)),
            // Four minutes across the start: one of them inside.
            answer(Berlin.date(day: 30, hour: 10, minute: 1)),
            answer(Berlin.date(day: 30, hour: 10, minute: 4)),
            answer(Berlin.date(day: 30, hour: 10, minute: 11)),
            answer(Berlin.date(day: 30, hour: 10, minute: 14)),
            // Four minutes across the end: one of them inside.
            answer(Berlin.date(day: 30, hour: 10, minute: 18)),
            answer(Berlin.date(day: 30, hour: 12)),
        ]
        let interval = DateInterval(start: Berlin.date(day: 30, hour: 10), end: Berlin.date(day: 30, hour: 10, minute: 15))

        #expect(WorkingTime.seconds(in: interval, records: records) == (1 + 3 + 3 + 1) * 60)
        // Answers more than a pause away change nothing.
        #expect(WorkingTime.seconds(in: interval, records: records.dropFirst().dropLast()) == 480)
        // A shorter limit leaves the two gaps of three minutes.
        #expect(WorkingTime.seconds(in: interval, records: records, pauseLimit: 180) == 360)
    }

    @Test func `Writes hours and minutes, whole hours from ten hours on`() {
        let german = Locale(identifier: "de_DE")

        #expect(WorkingTime.text(0, locale: german) == "0 Min.")
        #expect(WorkingTime.text(45 * 60, locale: german) == "45 Min.")
        #expect(WorkingTime.text(3 * 3_600 + 12 * 60, locale: german) == "3 Std., 12 Min.")
        #expect(WorkingTime.text(9 * 3_600 + 59 * 60 + 50, locale: german) == "10 Std.")
        // Never days: 26 hours and 40 minutes of work are no "1 Tag".
        #expect(WorkingTime.text(26 * 3_600 + 40 * 60, locale: german) == "27 Std.")
        #expect(WorkingTime.text(86 * 3_600 + 40 * 60, locale: Locale(identifier: "en_US")) == "87 hr")
    }

    @Test func `Puts the chart's lines at whole hours, or at parts of an hour for short days`() {
        #expect(WorkingTimeSection.axisHours(highest: 6 * 60) == [0, 0.25])
        #expect(WorkingTimeSection.axisHours(highest: 42 * 60) == [0, 0.25, 0.5, 0.75])
        #expect(WorkingTimeSection.axisHours(highest: 3_600) == [0, 0.5, 1])
        #expect(WorkingTimeSection.axisHours(highest: 90 * 60) == [0, 1, 2])
        #expect(WorkingTimeSection.axisHours(highest: 8 * 3_600 + 36 * 60) == [0, 3, 6, 9])
        // Parallel sessions can add up to more than a day.
        #expect(WorkingTimeSection.axisHours(highest: 30 * 3_600) == [0, 12, 24, 36])
    }

    @Test func `Writes the cost per hour with cents below ten dollars`() {
        let german = Locale(identifier: "de_DE")

        #expect(WorkingTime.hourlyCostText(27.6, locale: german) == "28\u{A0}$")
        #expect(WorkingTime.hourlyCostText(3.494, locale: german) == "3,49\u{A0}$")
        #expect(WorkingTime.hourlyCostText(9.996, locale: german) == "10\u{A0}$")
        #expect(WorkingTime.hourlyCostText(27.6, locale: Locale(identifier: "en_US")) == "$28")
    }
}
