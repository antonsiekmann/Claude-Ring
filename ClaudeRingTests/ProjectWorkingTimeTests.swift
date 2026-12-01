import Foundation
import Testing
@testable import ClaudeRing

/// Answers in Berlin, where the days start at local midnight and the clocks
/// change on 29 March and 25 October 2026.
private enum BerlinTime {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(month: Int = 11, day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Monday, 30 November 2026, 15:00.
    static let now = date(day: 30, hour: 15)
}

/// An answer in the folder `/Users/me/<project>`, or in none for nil.
private func answer(
    _ date: Date, session: String? = "main", project: String? = "claude-ring", isSidechain: Bool = false, cost: Double = 0.25
) -> TokenUsageRecord {
    answer(date, session: session, folder: project.map { "/Users/me/\($0)" }, isSidechain: isSidechain, cost: cost)
}

/// An answer in `folder`, whose transcripts lie under its path with dashes,
/// as Claude Code keeps them.
private func answer(
    _ date: Date, session: String?, folder: String?, isSidechain: Bool = false, cost: Double = 0.25
) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(input: 100, output: 10), cost: cost,
                     sessionID: session, projectKey: folder.map { $0.replacing("/", with: "-") }, cwd: folder,
                     isSidechain: isSidechain)
}

/// A session answering every `step` seconds for `minutes` minutes from
/// `start` on, the last answer at the end.
private func session(
    _ id: String, project: String? = "claude-ring", from start: Date, minutes: Int, step: Int = 60, cost: Double = 0.25
) -> [TokenUsageRecord] {
    var records: [TokenUsageRecord] = []
    for offset in stride(from: 0, through: minutes * 60, by: step) {
        records.append(answer(start.addingTimeInterval(TimeInterval(offset)), session: id, project: project, cost: cost))
    }
    return records
}

/// The key of the folder `/Users/me/<project>`.
private func key(_ project: String) -> String {
    "-Users-me-\(project)"
}

/// What the statistics window measures from the answers.
private struct Measured {
    let statistics: TokenStatistics
    let workingTime: WorkingTime
    let projects: ProjectWorkingTime

    init(_ records: [TokenUsageRecord], now: Date = BerlinTime.now, calendar: Calendar = BerlinTime.calendar) {
        statistics = TokenStatistics(records: records, now: now, calendar: calendar)
        workingTime = WorkingTime(records: records, statistics: statistics)
        projects = ProjectWorkingTime(workingTime: workingTime, statistics: statistics, remainderName: "Andere")
    }

    func course(on day: Date, calendar: Calendar = BerlinTime.calendar) -> WorkingDayCourse {
        WorkingDayCourse(workingTime: workingTime, projects: projects, day: day, calendar: calendar)
    }
}

/// "09:00–09:40" for each bar, on the clock to the minute.
private func clock(_ bars: [WorkingDayCourse.Bar]) -> [String] {
    let text = { (hours: Double) -> String in
        let seconds = Int((hours * 3_600).rounded())
        return String(format: "%02ld:%02ld", seconds / 3_600, seconds / 60 % 60)
    }
    return bars.map { "\(text($0.start))–\(text($0.end))" }
}

// MARK: - Stretches of work

struct WorkingTimeIntervalsTests {
    @Test func `Measures a session with its subagents as one stretch`() {
        // The main conversation waits ten minutes for two subagents side by side.
        let start: Date = BerlinTime.date(day: 30, hour: 11)
        var records: [TokenUsageRecord] = [answer(start), answer(start.addingTimeInterval(600))]
        for minute in stride(from: 1, through: 9, by: 2) {
            let first: Date = start.addingTimeInterval(Double(minute) * 60)
            records.append(answer(first, isSidechain: true))
            records.append(answer(first.addingTimeInterval(30), isSidechain: true))
        }

        let time = Measured(records).workingTime
        #expect(time.intervals == [WorkingTime.Interval(start: start, end: start.addingTimeInterval(600), project: key("claude-ring"))])
        #expect(time.total == 600)
    }

    @Test func `Ends a stretch at a pause and where the answers change project`() {
        let records: [TokenUsageRecord] = [
            answer(BerlinTime.date(day: 30, hour: 9), project: "a"),
            answer(BerlinTime.date(day: 30, hour: 9, minute: 2), project: "a"),
            // The gap up to an answer of another folder counts for that one.
            answer(BerlinTime.date(day: 30, hour: 9, minute: 4), project: "b"),
            answer(BerlinTime.date(day: 30, hour: 9, minute: 6), project: "b"),
            // A pause.
            answer(BerlinTime.date(day: 30, hour: 9, minute: 20), project: "a"),
            answer(BerlinTime.date(day: 30, hour: 9, minute: 23), project: "a"),
        ]

        let time = Measured(records).workingTime
        #expect(time.intervals == [
            WorkingTime.Interval(start: BerlinTime.date(day: 30, hour: 9), end: BerlinTime.date(day: 30, hour: 9, minute: 2),
                                 project: key("a")),
            WorkingTime.Interval(start: BerlinTime.date(day: 30, hour: 9, minute: 2), end: BerlinTime.date(day: 30, hour: 9, minute: 6),
                                 project: key("b")),
            WorkingTime.Interval(start: BerlinTime.date(day: 30, hour: 9, minute: 20),
                                 end: BerlinTime.date(day: 30, hour: 9, minute: 23), project: key("a")),
        ])
        #expect(time.total == 9 * 60)
    }

    @Test func `Keeps sessions at the same time apart`() {
        var records: [TokenUsageRecord] = session("a", from: BerlinTime.date(day: 30, hour: 9), minutes: 30)
        records += session("b", from: BerlinTime.date(day: 30, hour: 9, minute: 10), minutes: 30)

        let time = Measured(records).workingTime
        #expect(time.intervals.count == 2)
        #expect(time.intervals.map(\.seconds) == [1_800, 1_800])
        #expect(time.total == 3_600)
    }

    @Test func `Cuts a stretch at the start of the period`() {
        let records: [TokenUsageRecord] = session("early", from: BerlinTime.date(month: 10, day: 31, hour: 23, minute: 58), minutes: 5)

        let time = Measured(records).workingTime
        let first: Date = BerlinTime.date(day: 1, hour: 0)
        #expect(time.daily.first?.start == first)
        #expect(time.intervals == [WorkingTime.Interval(start: first, end: BerlinTime.date(day: 1, hour: 0, minute: 3),
                                                        project: key("claude-ring"))])
    }

    @Test func `Gives the same stretches for answers out of order`() {
        var records: [TokenUsageRecord] = session("a", from: BerlinTime.date(day: 30, hour: 9), minutes: 30)
        records += session("b", project: "shop-app", from: BerlinTime.date(day: 29, hour: 23, minute: 50), minutes: 20)
        records.append(answer(BerlinTime.date(day: 30, hour: 9, minute: 7), session: "a", project: "shop-app"))

        #expect(Measured(Array(records.reversed())).workingTime == Measured(records).workingTime)
    }
}

// MARK: - By project

struct ProjectWorkingTimeTests {
    @Test func `Sums each project's sessions, so the projects add up to the working time`() {
        // Two sessions of claude-ring at the same time count each, as in the total.
        var records: [TokenUsageRecord] = session("a", from: BerlinTime.date(day: 30, hour: 9), minutes: 30)
        records += session("b", from: BerlinTime.date(day: 30, hour: 9, minute: 10), minutes: 30)
        records += session("c", project: "shop-app", from: BerlinTime.date(day: 29, hour: 14), minutes: 45, step: 180)
        // Answers without a session form one timeline per project.
        records.append(answer(BerlinTime.date(day: 28, hour: 16), session: nil, project: "notes"))
        records.append(answer(BerlinTime.date(day: 28, hour: 16, minute: 3), session: nil, project: "notes"))
        records += session("d", project: nil, from: BerlinTime.date(day: 27, hour: 18), minutes: 10)

        let measured = Measured(records)
        let projects: [ProjectWorkingTime.Project] = measured.projects.projects
        #expect(projects.map(\.id) == [key("claude-ring"), key("shop-app"), "", key("notes")])
        #expect(projects.map(\.seconds) == [3_600, 2_700, 600, 180])
        #expect(projects.map(\.seconds).reduce(0, +) == measured.workingTime.total)
        let total: Double = 7_080
        let shares: [Double] = [3_600 / total, 2_700 / total, 600 / total, 180 / total]
        #expect(projects.map(\.share) == shares)
        #expect(projects.map(\.color) == [0, 1, 2, 3])
    }

    @Test func `Adds up to the working time also with answers between whole seconds`() {
        var records: [TokenUsageRecord] = []
        let start: Date = BerlinTime.date(day: 30, hour: 8)
        let projects: [String] = ["claude-ring", "shop-app", "notes"]
        for step in 0..<120 {
            let date: Date = start.addingTimeInterval(Double(step) * 61.7)
            records.append(answer(date, session: "s\(step / 40)", project: projects[step / 40]))
            records.append(answer(date.addingTimeInterval(13.3), session: "parallel", project: "website"))
        }

        let measured = Measured(records)
        let sum: TimeInterval = measured.projects.projects.map(\.seconds).reduce(0, +)
        let shares: Double = measured.projects.projects.map(\.share).reduce(0, +)
        #expect(abs(sum - measured.workingTime.total) < 0.000_001)
        #expect(abs(shares - 1) < 0.000_000_001)
    }

    @Test func `Names projects like the projects card, namesakes with the folder they lie in`() {
        var records: [TokenUsageRecord] = []
        let folders: [String] = ["/Users/me/website", "/Users/me/kunden/website", "/Users/me/claude-ring"]
        for (index, folder) in folders.enumerated() {
            // Four minutes for the first folder down to two for the last.
            let start: Date = BerlinTime.date(day: 30, hour: 9 + index)
            records.append(answer(start, session: folder, folder: folder))
            records.append(answer(start.addingTimeInterval(Double(60 * (4 - index))), session: folder, folder: folder))
        }
        records += session("unknown", project: nil, from: BerlinTime.date(day: 29, hour: 9), minutes: 1)

        let projects: [ProjectWorkingTime.Project] = Measured(records).projects.projects
        #expect(projects.map(\.name) == [
            "website (/Users/me)", "website (/Users/me/kunden)", "claude-ring", TokenStatistics.projectName(key: "", folder: nil),
        ])
        #expect(projects.map(\.path) == ["/Users/me/website", "/Users/me/kunden/website", "/Users/me/claude-ring", nil])
    }

    @Test func `Shows six projects and sums up the rest in one row`() {
        var records: [TokenUsageRecord] = []
        for index in 0..<9 {
            // Nine minutes for the first project down to one for the last.
            records += session("s\(index)", project: "p\(index)", from: BerlinTime.date(day: 30, hour: 9 + index), minutes: 9 - index)
        }
        let projects = Measured(records).projects

        let rows: [ProjectWorkingTime.Project] = projects.rows(limit: 6) { "\($0) weitere" }
        #expect(rows.count == 7)
        #expect(rows.prefix(6).map(\.id) == (0..<6).map { key("p\($0)") })
        let remainder = rows[6]
        #expect(remainder.isRemainder)
        #expect(remainder.name == "3 weitere")
        #expect(remainder.seconds == (3 + 2 + 1) * 60)
        #expect(abs(remainder.share - 6.0 / 45) < 0.000_000_001)
        #expect(remainder.color == nil)

        // A single project left over keeps its row.
        #expect(projects.rows(limit: 8) { "\($0) weitere" } == projects.projects)
    }

    @Test func `Gives four projects a color and a lane each and the rest one gray lane`() {
        var records: [TokenUsageRecord] = []
        for index in 0..<6 {
            records += session("s\(index)", project: "p\(index)", from: BerlinTime.date(day: 30, hour: 8 + index), minutes: 6 - index)
        }
        let six = Measured(records).projects
        #expect(six.projects.map(\.color) == [0, 1, 2, 3, nil, nil])
        #expect(six.lanes.map(\.name) == ["p0", "p1", "p2", "p3", "Andere"])
        #expect(six.lanes.map(\.color) == [0, 1, 2, 3, nil])
        #expect(six.lanes.last?.projects == [key("p4"), key("p5")])

        // A single project after the four keeps its name, in gray.
        let five = Measured(records.filter { $0.projectKey != key("p5") }).projects
        #expect(five.lanes.map(\.name) == ["p0", "p1", "p2", "p3", "p4"])
        #expect(five.lanes.map(\.color) == [0, 1, 2, 3, nil])

        // The window's chosen project alone.
        let one = Measured(ProjectFilter.records(records, of: key("p2"))).projects
        #expect(one.lanes.map(\.name) == ["p2"])
        #expect(one.lanes.map(\.color) == [0])
    }
}

// MARK: - A day's course

struct WorkingDayCourseTests {
    @Test func `Puts a day's stretches on the clock in their project's lane`() {
        // Two sessions of claude-ring overlap and show as one bar.
        var records: [TokenUsageRecord] = session("a", from: BerlinTime.date(day: 30, hour: 9), minutes: 30)
        records += session("b", from: BerlinTime.date(day: 30, hour: 9, minute: 10), minutes: 30)
        records += session("c", from: BerlinTime.date(day: 30, hour: 13), minutes: 15)
        records += session("d", project: "shop-app", from: BerlinTime.date(day: 30, hour: 14), minutes: 45, step: 180)
        let measured = Measured(records)

        let course = measured.course(on: BerlinTime.date(day: 30, hour: 0))
        #expect(course.lanes.map(\.name) == ["claude-ring", "shop-app"])
        #expect(course.lanes.map(\.color) == [0, 1])
        #expect(clock(course.lanes[0].bars) == ["09:00–09:40", "13:00–13:15"])
        #expect(clock(course.lanes[1].bars) == ["14:00–14:45"])
        // Each session counts on its own, also where the bars overlap.
        #expect(course.lanes.map(\.seconds) == [4_500, 2_700])
        #expect(course.seconds == measured.workingTime.today)
    }

    @Test func `Splits a stretch across midnight between both days`() {
        let measured = Measured(session("late", from: BerlinTime.date(day: 29, hour: 23, minute: 58), minutes: 4))

        let evening = measured.course(on: BerlinTime.date(day: 29, hour: 0))
        let morning = measured.course(on: BerlinTime.date(day: 30, hour: 0))
        #expect(clock(evening.lanes[0].bars) == ["23:58–24:00"])
        #expect(clock(morning.lanes[0].bars) == ["00:00–00:02"])
        #expect(evening.seconds == 120)
        #expect(morning.seconds == 120)
    }

    @Test func `Follows the clock on the day it changes to summer time`() {
        // At 2:00 the clocks go to 3:00: four minutes from 1:58 to 3:02.
        let now: Date = BerlinTime.date(month: 3, day: 29, hour: 15)
        var records: [TokenUsageRecord] = [
            answer(BerlinTime.date(month: 3, day: 29, hour: 1, minute: 58), session: "night"),
            answer(BerlinTime.date(month: 3, day: 29, hour: 3, minute: 2), session: "night"),
        ]
        // The day has 23 hours and still ends at 24:00.
        records += session("late", from: BerlinTime.date(month: 3, day: 29, hour: 23, minute: 58), minutes: 4)
        let measured = Measured(records, now: now)

        let course = measured.course(on: BerlinTime.date(month: 3, day: 29, hour: 0))
        #expect(clock(course.lanes[0].bars) == ["01:58–02:00", "03:00–03:02", "23:58–24:00"])
        #expect(course.seconds == 360)
        #expect(course.seconds == measured.workingTime.today)
    }

    @Test func `Follows the clock on the day it changes back to winter time`() throws {
        // At 3:00 summer time the clocks go back to 2:00: four minutes from
        // 2:58 summer time to 2:02 winter time, and an hour from 2:30 summer
        // time to 2:30 winter time, which covers the hour shown twice once.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        let change: Date = try #require(utc.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 1)))
        var records: [TokenUsageRecord] = [
            answer(change.addingTimeInterval(-120), session: "short", project: "shop-app"),
            answer(change.addingTimeInterval(120), session: "short", project: "shop-app"),
        ]
        for minutes in stride(from: -30, through: 30, by: 4) {
            records.append(answer(change.addingTimeInterval(Double(minutes) * 60), session: "hour"))
        }
        let measured = Measured(records, now: BerlinTime.date(month: 10, day: 25, hour: 15))

        let course = measured.course(on: BerlinTime.date(month: 10, day: 25, hour: 0))
        #expect(course.lanes.map(\.name) == ["claude-ring", "shop-app"])
        #expect(clock(course.lanes[0].bars) == ["02:00–03:00"])
        #expect(clock(course.lanes[1].bars) == ["02:00–02:02", "02:58–03:00"])
        #expect(course.lanes.map(\.seconds) == [3_600, 240])
        #expect(course.lanes.allSatisfy { lane in lane.bars.allSatisfy { $0.start < $0.end } })
    }

    @Test func `Shows the rest's projects together in the gray lane`() {
        // The four projects in color worked long enough yesterday to stay ahead.
        let minutes: [Int] = [200, 190, 180, 170, 60, 50]
        var records: [TokenUsageRecord] = []
        for index in 0..<6 {
            records += session("s\(index)", project: "p\(index)", from: BerlinTime.date(day: 29, hour: 8 + index), minutes: minutes[index])
        }
        records += session("today-p4", project: "p4", from: BerlinTime.date(day: 30, hour: 9), minutes: 20)
        records += session("today-p5", project: "p5", from: BerlinTime.date(day: 30, hour: 9, minute: 15), minutes: 15)
        let measured = Measured(records)

        let course = measured.course(on: BerlinTime.date(day: 30, hour: 0))
        #expect(course.lanes.map(\.name) == ["p0", "p1", "p2", "p3", "Andere"])
        #expect(course.lanes.prefix(4).allSatisfy { $0.bars.isEmpty && $0.seconds == 0 })
        #expect(clock(course.lanes[4].bars) == ["09:00–09:30"])
        #expect(course.lanes[4].seconds == 35 * 60)
    }

    @Test func `Keeps every lane on a day without work`() {
        var records: [TokenUsageRecord] = session("a", from: BerlinTime.date(day: 28, hour: 9), minutes: 30)
        records += session("b", project: "shop-app", from: BerlinTime.date(day: 28, hour: 11), minutes: 10)
        let measured = Measured(records)

        let course = measured.course(on: BerlinTime.date(day: 30, hour: 0))
        #expect(course.lanes.map(\.name) == ["claude-ring", "shop-app"])
        #expect(course.lanes.allSatisfy { $0.bars.isEmpty })
        #expect(course.seconds == 0)
        // A day outside the period has no work either.
        #expect(measured.course(on: BerlinTime.date(month: 12, day: 1, hour: 0)).lanes.allSatisfy { $0.bars.isEmpty })
    }
}

// MARK: - CSV

struct WorkingTimeCSVTests {
    /// Two days of two projects and one whose name needs quotes, an evening
    /// session past midnight and a single answer that costs but takes no time.
    private static func records() -> [TokenUsageRecord] {
        var records: [TokenUsageRecord] = session("a", from: BerlinTime.date(day: 29, hour: 9), minutes: 90, step: 180)
        let customer = "/Users/me/Kunde \"Nord\", Shop"
        for step in 0...10 {
            records.append(answer(BerlinTime.date(day: 29, hour: 14, minute: 2 * step), session: "b", folder: customer, cost: 0.5))
        }
        records += session("c", from: BerlinTime.date(day: 29, hour: 23, minute: 50), minutes: 20, step: 120)
        records += session("d", from: BerlinTime.date(day: 30, hour: 10), minutes: 45, step: 180)
        records.append(answer(BerlinTime.date(day: 30, hour: 12), session: "e", project: "shop-app", cost: 2))
        return records
    }

    @Test func `Writes a line per day and project with its hours and cost`() {
        let measured = Measured(Self.records())
        let lines = WorkingTimeCSV.lines(workingTime: measured.workingTime, statistics: measured.statistics)

        // The session past midnight counts ten minutes on each day.
        #expect(WorkingTimeCSV.make(lines, calendar: BerlinTime.calendar) == """
            date,project,hours,cost_usd\r
            2026-11-29,claude-ring,1.67,9\r
            2026-11-29,"Kunde ""Nord"", Shop",0.33,5.5\r
            2026-11-30,claude-ring,0.92,5.5\r
            2026-11-30,shop-app,0.00,2\r

            """)
    }

    @Test func `Adds up to the card's working time and the period's cost`() {
        let measured = Measured(Self.records())
        let lines = WorkingTimeCSV.lines(workingTime: measured.workingTime, statistics: measured.statistics)

        #expect(lines.map(\.seconds).reduce(0, +) == measured.workingTime.total)
        #expect(lines.map(\.cost).reduce(0, +) == measured.statistics.cost)
        // For one project only its own lines.
        let records: [TokenUsageRecord] = ProjectFilter.records(Self.records(), of: key("claude-ring"))
        let project = Measured(records)
        let projectLines = WorkingTimeCSV.lines(workingTime: project.workingTime, statistics: project.statistics)
        #expect(projectLines.map(\.name) == ["claude-ring", "claude-ring"])
        #expect(projectLines.map(\.seconds) == [6_000, 3_300])
    }

    @Test func `Dates the days in the calendar's time zone`() throws {
        // 0:30 to 0:40 on the 30th in Berlin is still the 29th in UTC.
        var records: [TokenUsageRecord] = session("a", from: BerlinTime.date(day: 29, hour: 23, minute: 30), minutes: 10)
        records += session("b", from: BerlinTime.date(day: 30, hour: 0, minute: 30), minutes: 10)
        let measured = Measured(records)
        let lines = WorkingTimeCSV.lines(workingTime: measured.workingTime, statistics: measured.statistics)

        #expect(WorkingTimeCSV.make(lines, calendar: BerlinTime.calendar).hasSuffix("""
            2026-11-29,claude-ring,0.17,2.75\r
            2026-11-30,claude-ring,0.17,2.75\r

            """))
    }

    @Test func `Rounds the hours to two decimals, halves up`() {
        #expect(WorkingTimeCSV.hours(0) == "0.00")
        #expect(WorkingTimeCSV.hours(1) == "0.00")
        #expect(WorkingTimeCSV.hours(450) == "0.13")
        #expect(WorkingTimeCSV.hours(1_350) == "0.38")
        #expect(WorkingTimeCSV.hours(5_400) == "1.50")
        #expect(WorkingTimeCSV.hours(9 * 3_600 + 3 * 60) == "9.05")
        // No grouping, whatever the language.
        #expect(WorkingTimeCSV.hours(1_234 * 3_600) == "1234.00")
    }

    @Test func `Writes only the header without work`() {
        #expect(WorkingTimeCSV.make([], calendar: BerlinTime.calendar) == "date,project,hours,cost_usd\r\n")
    }

    @Test func `Names the file after the period and the day, and the project if one is chosen`() {
        // 00:30 in Berlin is still the 29th in UTC.
        let date: Date = BerlinTime.date(day: 30, hour: 0, minute: 30)

        #expect(WorkingTimeCSV.fileName(for: date, calendar: BerlinTime.calendar) == "claude-code-working-time-30-days-2026-11-30.csv")
        #expect(WorkingTimeCSV.fileName(for: date, calendar: BerlinTime.calendar, project: "claude-ring (~/IdeaProjects)")
            == "claude-code-working-time-claude-ring-IdeaProjects-30-days-2026-11-30.csv")
        #expect(WorkingTimeCSV.fileName(for: date, calendar: BerlinTime.calendar, project: "claude-ring", dayCount: 7)
            == "claude-code-working-time-claude-ring-7-days-2026-11-30.csv")
    }
}
