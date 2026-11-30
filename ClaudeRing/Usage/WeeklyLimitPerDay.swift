import Foundation

/// How much of the weekly limit each of the last days used, from the usage
/// history: for every calendar day, how far the weekly usage rose from the
/// last reading before the day to the day's last reading. A weekly reset
/// counts the new week from 0, so the day of a reset adds what the old week
/// still rose and the new week's percent.
///
/// The history only has readings from while the app ran and the Mac was
/// awake. A day without a reading has no value rather than 0, and what was
/// used meanwhile counts for the next day with a reading, the first to see
/// it. Days between two readings of the same week at the same usage are 0,
/// though: nothing was used on them, and the history keeps an unchanged
/// reading only as the start and the end of a pause, so a day without usage
/// often has no reading of its own. Pure, so it is easy to test.
struct WeeklyLimitPerDay: Equatable, Sendable {
    /// One calendar day.
    struct Day: Equatable, Sendable, Identifiable {
        /// Midnight in the calendar's time zone.
        let start: Date
        /// The next midnight: 23 or 25 hours on, on the days the clocks change.
        let end: Date
        /// Percent of the weekly limit used on the day; nil when that is
        /// unknown, as without a weekly reading in it.
        let used: Double?

        var id: Date { start }

        /// Where the day's bar and label go.
        var middle: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }
    }

    /// Usage only grows within a week. A dip of up to a point is noise and
    /// doesn't count again when the usage climbs back; a larger drop, as after
    /// a change of plan, starts over from there, like in the forecast.
    static let dropTolerance: Double = 1

    /// Oldest first; the last one is today, so far.
    let days: [Day]

    /// - Parameters:
    ///   - samples: The history's samples, in any order; those before the
    ///     first day only tell where it starts from.
    ///   - dayCount: Today and the days before it.
    ///   - now: Later readings don't count.
    init(samples: [UsageSample], dayCount: Int = 7, now: Date = .now, calendar: Calendar = .current) {
        // Each day from its own midnight to the next, so the days the clocks
        // change on keep their 23 or 25 hours.
        var intervals: [DateInterval] = []
        var date = now
        while intervals.count < dayCount, let day = calendar.dateInterval(of: .day, for: date) {
            intervals.append(day)
            date = day.start.addingTimeInterval(-1)
        }
        intervals.reverse()

        var used = [Double?](repeating: nil, count: intervals.count)
        var previous: (date: Date, reading: UsageSample.Reading)?
        // What the next rise counts from.
        var level = 0.0
        for sample in samples.sorted(by: { $0.date < $1.date }) {
            guard sample.date <= now else { break }
            guard let reading = sample.weekly else { continue }
            var rise = 0.0
            if let previous, Self.startsNewWeek(reading, at: sample.date, after: previous.reading) {
                rise = reading.usedPercent
                level = reading.usedPercent
            } else if let previous {
                let isUnchanged = reading.usedPercent <= level && level - reading.usedPercent <= Self.dropTolerance
                if isUnchanged {
                    // Nothing was used since the previous reading, so neither
                    // on the days in between.
                    for index in intervals.indices
                    where intervals[index].start > previous.date && intervals[index].end <= sample.date {
                        used[index] = 0
                    }
                } else {
                    rise = max(0, reading.usedPercent - level)
                    level = reading.usedPercent
                }
            } else {
                // What came before the first reading is unknown.
                level = reading.usedPercent
            }
            previous = (sample.date, reading)
            if let index = intervals.firstIndex(where: { $0.start <= sample.date && sample.date < $0.end }) {
                used[index] = (used[index] ?? 0) + rise
            }
        }
        days = zip(intervals, used).map { Day(start: $0.start, end: $0.end, used: $1) }
    }

    /// The most a day used; 0 without any reading.
    var highest: Double { days.compactMap(\.used).max() ?? 0 }

    /// No day has a value.
    var isEmpty: Bool { days.allSatisfy { $0.used == nil } }

    /// Whether `reading` belongs to a week that followed the one of
    /// `previous`: another reset time, after the earlier one passed or later
    /// than it. A reading without a reset time before then, or one whose
    /// reset time moves back, stays in the week rather than counting its
    /// whole percent again.
    private static func startsNewWeek(_ reading: UsageSample.Reading, at date: Date, after previous: UsageSample.Reading) -> Bool {
        guard !UsageSample.Reading.isSameWindow(previous, reading), let ended = previous.resetsAt else { return false }
        if ended <= date { return true }
        guard let resetsAt = reading.resetsAt else { return false }
        return resetsAt.timeIntervalSince(ended) > UsageSample.Reading.resetTolerance
    }
}
