import Foundation

/// How long Claude Code worked on each day of the statistics' period,
/// measured from the times of its answers in the transcripts.
///
/// Each session's answers are put in order, and the gaps between one answer
/// and the next add up as long as a gap is no longer than `pauseLimit`; a
/// longer one is a pause and counts nothing. A session's subagents share its
/// timeline, so subagents running side by side don't count twice, and they
/// bridge the main conversation's wait for them. Separate sessions running
/// at the same time count each on their own, like two people working.
/// Answers without a session form one timeline per project.
///
/// Nothing is added for the start of a burst: when its prompt came isn't
/// part of the answers, and a fixed amount would only be a guess. A burst
/// of a single answer therefore counts nothing. A gap across midnight is
/// split between both days, in the calendar's time zone like the days.
/// The stretches of work are kept with their project, for the working time
/// by project and a day's course.
struct WorkingTime: Equatable, Sendable {
    /// A longer gap between two answers of a session is a pause.
    static let pauseLimit: TimeInterval = 5 * 60

    /// The work of one day.
    struct Day: Equatable, Sendable, Identifiable {
        /// Midnight of the day.
        let start: Date
        let seconds: TimeInterval

        var id: Date { start }
    }

    /// A stretch of work: from an answer of a timeline to the last one before
    /// its next pause. Each gap counts for the project of the answer that
    /// ends it, so a stretch also ends where a timeline's answers change
    /// project; a session's answers normally all have its project.
    struct Interval: Equatable, Sendable {
        let start: Date
        let end: Date
        /// The key of the project's transcripts folder; empty for answers without one.
        let project: String

        var seconds: TimeInterval { end.timeIntervalSince(start) }
    }

    /// Every day of the period, oldest first; the last one is today.
    let daily: [Day]
    /// Midnight after today, where the period ends.
    let end: Date
    /// Seconds of work in the whole period.
    let total: TimeInterval
    /// What the period's answers cost, in US dollars at API list prices.
    let cost: Double
    /// The stretches of work within the period, by start; their seconds add
    /// up to `total`. Several can run at the same time, one per timeline.
    let intervals: [Interval]

    var today: TimeInterval { daily.last?.seconds ?? 0 }

    /// Days with any work.
    var workingDays: Int { daily.count(where: { $0.seconds > 0 }) }

    /// Nil without a day of work.
    var averagePerWorkingDay: TimeInterval? {
        workingDays > 0 ? total / Double(workingDays) : nil
    }

    /// US dollars per hour of work; nil without any work.
    var costPerHour: Double? {
        total > 0 ? cost / (total / 3_600) : nil
    }

    var isEmpty: Bool { total <= 0 }

    /// Measures the answers within the period from the first of `days`, each
    /// a midnight, up to `end`.
    init(records: some Sequence<TokenUsageRecord>, days: [Date], end: Date, pauseLimit: TimeInterval = Self.pauseLimit) {
        let start = days.first ?? end
        // An answer further back can't reach into the period without a pause.
        let earliest = start.addingTimeInterval(-pauseLimit)
        var timelines: [Timeline: [Answer]] = [:]
        var cost = 0.0
        for record in records where record.date >= earliest {
            if record.date >= start, record.date < end {
                cost += record.cost
            }
            let project = record.projectKey ?? ""
            let timeline = record.sessionID.map(Timeline.session) ?? .project(project)
            timelines[timeline, default: []].append(Answer(date: record.date, project: project))
        }

        var intervals: [Interval] = []
        for var answers in timelines.values {
            // Quick for the store's answers, which come in order already.
            answers.sort { $0.date != $1.date ? $0.date < $1.date : $0.project < $1.project }
            Self.appendStretches(of: answers, to: &intervals, from: start, to: end, pauseLimit: pauseLimit)
        }
        // A fixed order, so the sums don't depend on the order of the timelines.
        intervals.sort { ($0.start, $0.end, $0.project) < ($1.start, $1.end, $1.project) }

        var seconds = [TimeInterval](repeating: 0, count: days.count)
        for interval in intervals {
            Self.add(interval.start..<interval.end, to: &seconds, days: days, end: end)
        }

        daily = zip(days, seconds).map { Day(start: $0, seconds: $1) }
        self.end = end
        total = seconds.reduce(0, +)
        self.cost = cost
        self.intervals = intervals
    }

    /// The same days as the statistics, so the cost per hour uses their cost.
    init(records: some Sequence<TokenUsageRecord>, statistics: TokenStatistics, pauseLimit: TimeInterval = Self.pauseLimit) {
        self.init(records: records, days: statistics.days, end: statistics.end, pauseLimit: pauseLimit)
    }

    /// Seconds of work within `interval`, measured like a day of the
    /// statistics, such as today's for the popover. Only answers within a
    /// pause of the interval can reach into it, so the others aren't sorted
    /// into timelines at all; the interval is then the period's only day.
    static func seconds(
        in interval: DateInterval, records: some Sequence<TokenUsageRecord>, pauseLimit: TimeInterval = Self.pauseLimit
    ) -> TimeInterval {
        let earliest = interval.start.addingTimeInterval(-pauseLimit)
        let latest = interval.end.addingTimeInterval(pauseLimit)
        let nearby = records.lazy.filter { $0.date >= earliest && $0.date <= latest }
        return WorkingTime(records: nearby, days: [interval.start], end: interval.end, pauseLimit: pauseLimit).total
    }

    // MARK: - Texts

    /// "3 Std., 12 Min." like other durations in the app, whole hours from
    /// ten hours on, where the minutes only make a figure wider. Never days:
    /// a day of work isn't 24 hours.
    static func text(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        let units = seconds >= 10 * 3_600 ? 1 : 2
        return Duration.seconds(max(0, seconds)).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: units).locale(locale)
        )
    }

    /// "28 $", with cents below ten dollars, where whole dollars are too coarse.
    static func hourlyCostText(_ dollars: Double, locale: Locale = .current) -> String {
        let digits = (dollars * 100).rounded() < 1_000 ? 2 : 0
        return dollars.formatted(.currency(code: "USD").precision(.fractionLength(digits)).locale(locale))
    }

    // MARK: - Measuring

    /// The answers measured together: a session with its subagents, or a
    /// project's answers without a session.
    private enum Timeline: Hashable {
        case session(String)
        /// Answers without a session, by their project's key.
        case project(String)
    }

    /// An answer in its timeline.
    private struct Answer {
        let date: Date
        /// The project's key, empty without one.
        let project: String
    }

    /// Adds a timeline's stretches within the period, `answers` in order:
    /// answers up to `pauseLimit` apart belong to one stretch, which ends
    /// early where the next answer has another project.
    private static func appendStretches(
        of answers: [Answer], to intervals: inout [Interval], from start: Date, to end: Date, pauseLimit: TimeInterval
    ) {
        var stretch: Interval?
        for (earlier, later) in zip(answers, answers.dropFirst()) {
            guard later.date.timeIntervalSince(earlier.date) <= pauseLimit else {
                if let stretch { append(stretch, to: &intervals, from: start, to: end) }
                stretch = nil
                continue
            }
            if let current = stretch, current.project == later.project {
                stretch = Interval(start: current.start, end: later.date, project: current.project)
            } else {
                if let stretch { append(stretch, to: &intervals, from: start, to: end) }
                stretch = Interval(start: earlier.date, end: later.date, project: later.project)
            }
        }
        if let stretch { append(stretch, to: &intervals, from: start, to: end) }
    }

    /// Adds the part of `stretch` within the period, if there is one.
    private static func append(_ stretch: Interval, to intervals: inout [Interval], from start: Date, to end: Date) {
        let begin = max(stretch.start, start)
        let stop = min(stretch.end, end)
        guard begin < stop else { return }
        intervals.append(Interval(start: begin, end: stop, project: stretch.project))
    }

    /// Adds the part of `interval` within the period to the days it falls on.
    static func add(_ interval: Range<Date>, to seconds: inout [TimeInterval], days: [Date], end: Date) {
        guard let first = days.first else { return }
        var start = max(interval.lowerBound, first)
        let stop = min(interval.upperBound, end)
        guard start < stop else { return }
        var index = dayIndex(of: start, in: days)
        while start < stop, index < days.count {
            let dayEnd = index + 1 < days.count ? days[index + 1] : end
            let partEnd = min(stop, dayEnd)
            seconds[index] += partEnd.timeIntervalSince(start)
            start = partEnd
            index += 1
        }
    }

    /// The index of the last day starting at or before `date`, by binary
    /// search; `date` is not before the first day.
    private static func dayIndex(of date: Date, in days: [Date]) -> Int {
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
}
