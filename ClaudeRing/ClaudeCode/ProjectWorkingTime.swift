import Foundation

/// The statistics' working time by project: each project's working time in
/// the period with its share and the color it has in the card "Arbeitszeit",
/// from the stretches `WorkingTime` measured per session. Each session counts
/// for its project as measured there, so the projects add up to the period's
/// working time, and parallel sessions of a project count each on their own.
struct ProjectWorkingTime: Equatable, Sendable {
    /// A project's working time in the period.
    struct Project: Equatable, Sendable, Identifiable {
        /// The key of the project's transcripts folder; empty for answers without one.
        let id: String
        /// As in the projects card; namesakes with the folder they lie in,
        /// as in the window's menu.
        var name: String
        /// The project's folder, for the tooltip.
        var path: String?
        var seconds: TimeInterval
        /// Part of the period's working time, from 0 to 1.
        var share: Double
        /// Index into the statistics' colors; nil for the gray of the rest.
        var color: Int?
        /// Stands for the projects after the top ones, summed up.
        var isRemainder = false
    }

    /// A row of the day's course: a project in color, or the rest together.
    struct Lane: Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        /// Index into the statistics' colors; nil for gray.
        let color: Int?
        /// The keys of the projects whose work the lane shows.
        let projects: Set<String>
    }

    /// Four projects in color and gray for the rest, as in the daily cost by
    /// project: more colors side by side get hard to tell apart.
    static let colorCount = 4

    /// Every project with working time, the most first.
    let projects: [Project]
    /// The day's course shows a lane for each project in color, then one
    /// for the rest, named after its project where only one is left.
    let lanes: [Lane]

    init(workingTime: WorkingTime, statistics: TokenStatistics, remainderName: String = String(localized: "Andere")) {
        var secondsByProject: [String: TimeInterval] = [:]
        for interval in workingTime.intervals {
            secondsByProject[interval.project, default: 0] += interval.seconds
        }
        let names = Self.namedProjects(in: statistics)
        let total = workingTime.total
        var projects = secondsByProject
            .filter { $0.value > 0 }
            .map { key, seconds in
                Project(id: key, name: Self.name(of: key, in: names), path: names[key]?.path, seconds: seconds,
                        share: total > 0 ? seconds / total : 0)
            }
            .sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : ($0.name, $0.id) < ($1.name, $1.id) }
        for index in projects.indices.prefix(Self.colorCount) {
            projects[index].color = index
        }
        self.projects = projects

        var lanes = projects.prefix(Self.colorCount).map { Lane(id: $0.id, name: $0.name, color: $0.color, projects: [$0.id]) }
        let rest = projects.dropFirst(Self.colorCount)
        if rest.count == 1, let only = rest.first {
            lanes.append(Lane(id: only.id, name: only.name, color: nil, projects: [only.id]))
        } else if !rest.isEmpty {
            lanes.append(Lane(id: "\u{1}remainder", name: remainderName, color: nil, projects: Set(rest.map(\.id))))
        }
        self.lanes = lanes
    }

    /// The card's rows: the first `limit` projects and one more that sums up
    /// the rest, named by `remainderName` with their number. A single project
    /// left over keeps its row, as in the projects card.
    func rows(limit: Int, remainderName: (Int) -> String) -> [Project] {
        guard projects.count > limit + 1 else { return projects }
        let rest = projects.dropFirst(limit)
        var remainder = Project(id: "\u{1}remainder", name: remainderName(rest.count), seconds: 0, share: 0, isRemainder: true)
        for project in rest {
            remainder.seconds += project.seconds
            remainder.share += project.share
        }
        return Array(projects.prefix(limit)) + [remainder]
    }

    /// The projects of the statistics by key, named as in the projects card,
    /// namesakes as in the window's menu with the folder they lie in.
    static func namedProjects(in statistics: TokenStatistics) -> [String: UsageShare] {
        var projects: [String: UsageShare] = [:]
        for project in statistics.projects {
            projects[project.id] = project
        }
        for option in ProjectFilter.options(in: statistics) {
            projects[option.id]?.name = option.title
        }
        return projects
    }

    /// A project the statistics don't know, as with answers only after
    /// their period, is named by its key.
    static func name(of key: String, in projects: [String: UsageShare]) -> String {
        projects[key]?.name ?? TokenStatistics.projectName(key: key, folder: nil)
    }
}

// MARK: - A day's course

/// One day's work on the clock, for the card "Arbeitszeit": per lane the
/// stretches when Claude Code worked on its projects, in the hours the clock
/// showed, so a day of 23 or 25 hours still fits between 0 and 24 o'clock.
struct WorkingDayCourse: Equatable, Sendable {
    /// From when to when on the clock, in hours since midnight.
    struct Bar: Equatable, Sendable {
        let start: Double
        let end: Double
    }

    struct Lane: Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        /// Index into the statistics' colors; nil for gray.
        let color: Int?
        /// In order, merged where they overlap or touch.
        let bars: [Bar]
        /// The lane's working time on the day. Parallel sessions count each
        /// on their own, so it can be more than its bars cover.
        let seconds: TimeInterval
    }

    /// Midnight of the day.
    let day: Date
    /// All lanes of the period, also those without work on the day, so each
    /// keeps its place from day to day.
    let lanes: [Lane]

    /// The day's working time, as in its bar.
    var seconds: TimeInterval { lanes.reduce(0) { $0 + $1.seconds } }

    /// The day of `workingTime` that starts at `day`; without such a day,
    /// the lanes stay empty.
    init(workingTime: WorkingTime, projects: ProjectWorkingTime, day: Date, calendar: Calendar) {
        let days = workingTime.daily.map(\.start)
        // Without the day, an empty span finds no work.
        var dayEnd = day
        if let index = days.firstIndex(of: day) {
            dayEnd = index + 1 < days.count ? days[index + 1] : workingTime.end
        }
        var laneOfProject: [String: String] = [:]
        for lane in projects.lanes {
            for project in lane.projects {
                laneOfProject[project] = lane.id
            }
        }

        var bars: [String: [Bar]] = [:]
        var seconds: [String: TimeInterval] = [:]
        for interval in workingTime.intervals where day < dayEnd && interval.start < dayEnd && interval.end > day {
            guard let lane = laneOfProject[interval.project] else { continue }
            let start = max(interval.start, day)
            let stop = min(interval.end, dayEnd)
            seconds[lane, default: 0] += stop.timeIntervalSince(start)
            bars[lane, default: []].append(contentsOf: Self.clockBars(from: start, to: stop, calendar: calendar))
        }
        self.day = day
        lanes = projects.lanes.map { lane in
            Lane(id: lane.id, name: lane.name, color: lane.color, bars: Self.merged(bars[lane.id] ?? []),
                 seconds: seconds[lane.id] ?? 0)
        }
    }

    /// The time from `start` to `stop` on the clock: one bar, or one more
    /// wherever the clock changes in between, so a stretch across the change
    /// to summer time doesn't fill the hour the clock skips, and one across
    /// the change back doesn't run backwards. Both lie within one day.
    static func clockBars(from start: Date, to stop: Date, calendar: Calendar) -> [Bar] {
        var bars: [Bar] = []
        var partStart = start
        while partStart < stop {
            // The clock runs evenly up to its next change.
            var partEnd = stop
            if let change = calendar.timeZone.nextDaylightSavingTimeTransition(after: partStart), change > partStart, change < stop {
                partEnd = change
            }
            let hour = clockHour(of: partStart, calendar: calendar)
            bars.append(Bar(start: hour, end: hour + partEnd.timeIntervalSince(partStart) / 3_600))
            partStart = partEnd
        }
        return bars
    }

    /// Hours since midnight on the calendar's clock.
    static func clockHour(of date: Date, calendar: Calendar) -> Double {
        let time = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let seconds = Double(time.minute ?? 0) * 60 + Double(time.second ?? 0) + Double(time.nanosecond ?? 0) / 1e9
        return Double(time.hour ?? 0) + seconds / 3_600
    }

    /// In order, with bars that overlap or touch as one; less than a second
    /// apart counts as touching, as the clock's hours round.
    static func merged(_ bars: [Bar]) -> [Bar] {
        let touching = 1.0 / 3_600
        var merged: [Bar] = []
        for bar in bars.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let last = merged.last, bar.start <= last.end + touching {
                merged[merged.count - 1] = Bar(start: last.start, end: max(last.end, bar.end))
            } else {
                merged.append(bar)
            }
        }
        return merged
    }
}

// MARK: - CSV

/// The working time per day and project as CSV for spreadsheets, to bill a
/// client: one line per day and project with ISO dates, the hours with two
/// decimals and the cost at API list prices, dot decimals whatever the
/// language and fields quoted where needed (RFC 4180), like the other exports.
enum WorkingTimeCSV {
    static let header = ["date", "project", "hours", "cost_usd"]

    /// A project's working time and cost on one day.
    struct Line: Equatable, Sendable {
        /// Midnight of the day.
        let day: Date
        /// The key of the project's transcripts folder; empty for answers without one.
        let project: String
        /// As in the card, namesakes with the folder they lie in.
        let name: String
        let seconds: TimeInterval
        /// US dollars at API list prices.
        let cost: Double
    }

    /// A line for each day and project with working time or cost, by day and
    /// then by name. The working time is split at midnight like the card's
    /// days, the cost is that of the day's answers.
    static func lines(workingTime: WorkingTime, statistics: TokenStatistics) -> [Line] {
        let days = workingTime.daily.map(\.start)
        let noTime = [TimeInterval](repeating: 0, count: days.count)
        var secondsByProject: [String: [TimeInterval]] = [:]
        for interval in workingTime.intervals {
            WorkingTime.add(interval.start..<interval.end, to: &secondsByProject[interval.project, default: noTime], days: days,
                            end: workingTime.end)
        }

        var sums: [DayProject: Sum] = [:]
        for (project, daily) in secondsByProject {
            for (day, seconds) in zip(days, daily) where seconds > 0 {
                sums[DayProject(day: day, project: project), default: Sum()].seconds += seconds
            }
        }
        // By project, the statistics' daily rows hold the key as their model.
        for row in statistics.dailyByProject where row.cost > 0 {
            sums[DayProject(day: row.day, project: row.model), default: Sum()].cost += row.cost
        }

        let names = ProjectWorkingTime.namedProjects(in: statistics)
        return sums
            .map { key, sum in
                Line(day: key.day, project: key.project, name: ProjectWorkingTime.name(of: key.project, in: names),
                     seconds: sum.seconds, cost: sum.cost)
            }
            .sorted { lhs, rhs in
                if lhs.day != rhs.day { return lhs.day < rhs.day }
                let order = lhs.name.localizedStandardCompare(rhs.name)
                return order != .orderedSame ? order == .orderedAscending : lhs.project < rhs.project
            }
    }

    /// The days are dated in the calendar's time zone, like the card's bars.
    static func make(_ lines: [Line], calendar: Calendar) -> String {
        let dateStyle = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
        var rows = [header.joined(separator: ",")]
        for line in lines {
            let fields = [line.day.formatted(dateStyle), line.name, hours(line.seconds), TokenUsageCSV.decimal(line.cost)]
            rows.append(fields.map(TokenUsageCSV.escape).joined(separator: ","))
        }
        return rows.map { $0 + "\r\n" }.joined()
    }

    /// Hours with two decimals after a dot, halves rounded up as on a bill.
    static func hours(_ seconds: TimeInterval) -> String {
        (max(0, seconds) / 3_600).formatted(
            .number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.fractionLength(2))
                .rounded(rule: .toNearestOrAwayFromZero)
        )
    }

    /// `claude-code-working-time-30-days-2026-11-30.csv`, for one project
    /// `claude-code-working-time-claude-ring-30-days-2026-11-30.csv`, like the
    /// daily rows' export.
    static func fileName(
        for date: Date, calendar: Calendar, project: String? = nil, dayCount: Int = TokenStatistics.dayCount
    ) -> String {
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
        let stem = project.flatMap(ProjectFilter.fileNamePart).map { "claude-code-working-time-\($0)" } ?? "claude-code-working-time"
        return "\(stem)-\(dayCount)-days-\(day).csv"
    }

    private struct DayProject: Hashable {
        let day: Date
        let project: String
    }

    private struct Sum {
        var seconds = 0.0
        var cost = 0.0
    }
}
