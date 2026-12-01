import Foundation
import Testing
@testable import ClaudeRing

/// Readings in Berlin, where the days start at local midnight.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(month: Int = 11, day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Monday, 30 November 2026, 15:00; the seven days start on Tuesday the 24th.
    static let now = date(day: 30, hour: 15)
}

/// A weekly reading at `date`, of the week that resets at `reset`.
private func reading(_ date: Date, _ used: Double, resetsAt reset: Date?) -> UsageSample {
    UsageSample(date: date, session: nil, weekly: .init(usedPercent: used, resetsAt: reset))
}

private func perDay(_ samples: [UsageSample], now: Date = Berlin.now, calendar: Calendar = Berlin.calendar) -> WeeklyLimitPerDay {
    WeeklyLimitPerDay(samples: samples, now: now, calendar: calendar)
}

struct WeeklyLimitPerDayTests {
    /// The week from Monday the 23rd, 20:00, to Monday the 30th, 20:00.
    private static let week = Berlin.date(day: 30, hour: 20)

    /// A reading on each of the seven days and one the evening before them.
    private static let steadyWeek: [UsageSample] = [
        reading(Berlin.date(day: 23, hour: 22), 2, resetsAt: week),
        reading(Berlin.date(day: 24, hour: 10), 5, resetsAt: week),
        reading(Berlin.date(day: 24, hour: 18), 9, resetsAt: week),
        // Midnight belongs to the day it starts.
        reading(Berlin.date(day: 25, hour: 0), 10, resetsAt: week),
        reading(Berlin.date(day: 25, hour: 20), 21, resetsAt: week),
        reading(Berlin.date(day: 26, hour: 9), 21, resetsAt: week),
        reading(Berlin.date(day: 27, hour: 15), 30, resetsAt: week),
        reading(Berlin.date(day: 28, hour: 12), 34, resetsAt: week),
        reading(Berlin.date(day: 29, hour: 12), 35, resetsAt: week),
        reading(Berlin.date(day: 30, hour: 9), 38, resetsAt: week),
        reading(Berlin.date(day: 30, hour: 14, minute: 30), 45, resetsAt: week),
        // After now.
        reading(Berlin.date(day: 30, hour: 15, minute: 30), 60, resetsAt: week),
    ]

    @Test func `Takes each day's rise from the last reading before it to its last reading`() {
        let result = perDay(Self.steadyWeek)

        #expect(result.days.map(\.used) == [7, 12, 0, 9, 4, 1, 10])
        #expect(result.days.first?.start == Berlin.date(day: 24, hour: 0))
        #expect(result.days.last?.start == Berlin.date(day: 30, hour: 0))
        #expect(result.days.last?.end == Berlin.date(month: 12, day: 1, hour: 0))
        #expect(result.highest == 12)
        #expect(!result.isEmpty)
    }

    @Test func `Gives the same days for samples out of order`() {
        #expect(perDay(Array(Self.steadyWeek.reversed())) == perDay(Self.steadyWeek))
    }

    @Test func `Counts the new week from zero after a reset during the day`() {
        let oldWeek: Date = Berlin.date(day: 26, hour: 10)
        let newWeek: Date = Berlin.date(month: 12, day: 3, hour: 10)
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 25, hour: 20), 80, resetsAt: oldWeek),
            reading(Berlin.date(day: 26, hour: 8), 86, resetsAt: oldWeek),
            reading(Berlin.date(day: 26, hour: 9, minute: 50), 90, resetsAt: oldWeek),
            reading(Berlin.date(day: 26, hour: 10, minute: 5), 1, resetsAt: newWeek),
            reading(Berlin.date(day: 26, hour: 18), 6, resetsAt: newWeek),
            reading(Berlin.date(day: 27, hour: 12), 9, resetsAt: newWeek),
        ]

        // Thursday: 10 points of the old week until the reset, 6 of the new one. Wednesday
        // had the first reading, so what it used before is unknown.
        #expect(perDay(samples).days.map(\.used) == [nil, nil, 16, 3, nil, nil, nil])
    }

    @Test func `Counts the new week from zero after a reset between two readings`() {
        let oldWeek: Date = Berlin.date(day: 26, hour: 3)
        let newWeek: Date = Berlin.date(month: 12, day: 3, hour: 3)
        // Asleep over the reset, then the new week's first reading: 4 %, not 4 % less than 95 %.
        let overnight: [UsageSample] = [
            reading(Berlin.date(day: 25, hour: 22), 95, resetsAt: oldWeek),
            reading(Berlin.date(day: 26, hour: 9), 4, resetsAt: newWeek),
        ]
        // A week that has started over shows no reset time until it is used.
        let unused: [UsageSample] = [
            reading(Berlin.date(day: 25, hour: 22), 95, resetsAt: oldWeek),
            reading(Berlin.date(day: 26, hour: 9), 0, resetsAt: nil),
            reading(Berlin.date(day: 26, hour: 14), 4, resetsAt: newWeek),
        ]

        #expect(perDay(overnight).days.map(\.used) == [nil, nil, 4, nil, nil, nil, nil])
        #expect(perDay(unused).days.map(\.used) == [nil, nil, 4, nil, nil, nil, nil])
    }

    @Test func `Shows no value for days without readings and gives their usage to the next day with one`() {
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 23, hour: 22), 10, resetsAt: Self.week),
            reading(Berlin.date(day: 24, hour: 18), 14, resetsAt: Self.week),
            // Nothing recorded on Wednesday and Thursday, while 16 points were used.
            reading(Berlin.date(day: 27, hour: 9), 30, resetsAt: Self.week),
            reading(Berlin.date(day: 27, hour: 18), 33, resetsAt: Self.week),
            // A session reading is no weekly one.
            UsageSample(date: Berlin.date(day: 28, hour: 12), session: .init(usedPercent: 20, resetsAt: nil), weekly: nil),
        ]

        let result = perDay(samples)

        // Friday sees all from Tuesday's last reading on.
        #expect(result.days.map(\.used) == [4, nil, nil, 19, nil, nil, nil])
    }

    @Test func `Takes the days between two readings of the same usage for days without usage`() {
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 24, hour: 18), 20, resetsAt: Self.week),
            // The end of the pause, the morning before the usage goes on.
            reading(Berlin.date(day: 27, hour: 8, minute: 30), 20, resetsAt: Self.week),
            reading(Berlin.date(day: 27, hour: 9), 22, resetsAt: Self.week),
            // A dip of noise is no usage either.
            reading(Berlin.date(day: 30, hour: 10), 21.5, resetsAt: Self.week),
        ]

        #expect(perDay(samples).days.map(\.used) == [nil, 0, 0, 2, 0, 0, 0])
    }

    @Test func `Leaves the days between two readings unknown across a reset`() {
        let oldWeek: Date = Berlin.date(day: 26, hour: 3)
        // The old week may have risen before its reset; the new one is unused.
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 24, hour: 22), 70, resetsAt: oldWeek),
            reading(Berlin.date(day: 27, hour: 9), 0, resetsAt: nil),
        ]

        #expect(perDay(samples).days.map(\.used) == [nil, nil, nil, 0, nil, nil, nil])
    }

    /// The history keeps an unchanged reading only as the start and the end
    /// of a pause, so a day the app ran without usage keeps no reading.
    @MainActor
    @Test func `Sees a day without usage in a history that keeps only the ends of the pause`() {
        var samples: [UsageSample] = []
        var used: Double = 10
        var date: Date = Berlin.date(day: 23, hour: 8)
        while date <= Berlin.now {
            let hour: Int = Berlin.calendar.component(.hour, from: date)
            let day: Int = Berlin.calendar.component(.day, from: date)
            if (8..<23).contains(hour) {
                // Usage from 9 to 5, except on Thursday.
                if (9..<17).contains(hour) && day != 26 {
                    used += 0.5
                }
                samples = UsageHistory.adding(reading(date, used, resetsAt: Self.week), to: samples)
            }
            date.addTimeInterval(1_800)
        }
        let thursday: DateInterval = DateInterval(start: Berlin.date(day: 26, hour: 0), end: Berlin.date(day: 27, hour: 0))

        #expect(!samples.contains { thursday.contains($0.date) })
        // Today until three o'clock.
        #expect(perDay(samples).days.map(\.used) == [8, 8, 0, 8, 8, 8, 6.5])
    }

    /// Installed, the account switched or the data deleted at 22:00 after a
    /// day that used 20 points: that day mustn't read 0 %.
    @Test func `Knows nothing of the day of the first reading, as what came before is unknown`() {
        let first: [UsageSample] = [reading(Berlin.date(day: 29, hour: 22), 40, resetsAt: Self.week)]
        let more: [UsageSample] = first + [
            reading(Berlin.date(day: 29, hour: 23), 43, resetsAt: Self.week),
            reading(Berlin.date(day: 30, hour: 14), 47, resetsAt: Self.week),
        ]

        #expect(perDay(first).days.map(\.used) == [nil, nil, nil, nil, nil, nil, nil])
        #expect(perDay(more).days.map(\.used) == [nil, nil, nil, nil, nil, nil, 4])
        #expect(perDay([]).isEmpty)
        #expect(perDay([]).highest == 0)
        #expect(perDay([]).days.count == 7)
    }

    @Test func `Takes a drop without a reset for no usage, not for a new week`() {
        let week: Date = Berlin.date(month: 12, day: 3, hour: 10)
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 28, hour: 20), 40, resetsAt: week),
            reading(Berlin.date(day: 29, hour: 10), 46, resetsAt: week),
            // The same week at a lower percent, as after a change of plan.
            reading(Berlin.date(day: 29, hour: 12), 20, resetsAt: week),
            reading(Berlin.date(day: 29, hour: 18), 25, resetsAt: week),
            // A dip of half a point is noise and doesn't count twice.
            reading(Berlin.date(day: 30, hour: 9), 24.5, resetsAt: week),
            reading(Berlin.date(day: 30, hour: 10), 26, resetsAt: week),
        ]

        // Sunday: 6 points before the drop and 5 after it, not 25 − 40 or 25 from 0.
        #expect(perDay(samples).days.map(\.used) == [nil, nil, nil, nil, nil, 11, 1])
    }

    @Test func `Starts no new week from a reset time that is missing or moves back`() {
        let week: Date = Berlin.date(month: 12, day: 3, hour: 10)
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 29, hour: 22), 30, resetsAt: week),
            reading(Berlin.date(day: 30, hour: 9), 30, resetsAt: week),
            reading(Berlin.date(day: 30, hour: 10), 30, resetsAt: nil),
            reading(Berlin.date(day: 30, hour: 11), 31, resetsAt: week),
            reading(Berlin.date(day: 30, hour: 12), 32, resetsAt: week.addingTimeInterval(-86_400)),
        ]

        #expect(perDay(samples).days.map(\.used) == [nil, nil, nil, nil, nil, nil, 2])
    }

    /// A reading without a reset time on Saturday evening, then the Mac
    /// slept across Sunday's reset.
    @Test func `Keeps the reset time across a reading without one`() {
        let reset: Date = Berlin.date(day: 29, hour: 3)
        let nextReset: Date = Berlin.date(month: 12, day: 6, hour: 3)
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 27, hour: 20), 90, resetsAt: reset),
            reading(Berlin.date(day: 28, hour: 10), 95, resetsAt: reset),
            reading(Berlin.date(day: 28, hour: 20), 95, resetsAt: nil),
            reading(Berlin.date(day: 29, hour: 9), 5, resetsAt: nextReset),
            reading(Berlin.date(day: 29, hour: 12), 8, resetsAt: nextReset),
        ]

        #expect(perDay(samples).days.map(\.used) == [nil, nil, nil, nil, 5, 8, nil])
    }

    /// The screen was locked from Sunday evening to Monday morning, while 20
    /// points were used on another device: in the evening, most likely.
    @Test func `Leaves the rise over a night without readings out of what the day is known to have used`() {
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 28, hour: 22), 30, resetsAt: Self.week),
            reading(Berlin.date(day: 29, hour: 9), 30, resetsAt: Self.week),
            reading(Berlin.date(day: 29, hour: 17, minute: 55), 40, resetsAt: Self.week),
            reading(Berlin.date(day: 30, hour: 8, minute: 5), 60, resetsAt: Self.week),
            reading(Berlin.date(day: 30, hour: 12), 64, resetsAt: Self.week),
        ]

        let days: [WeeklyLimitPerDay.Day] = perDay(samples).days

        // The bar counts the rise for the day of the reading that saw it.
        #expect(days.map(\.used) == [nil, nil, nil, nil, nil, 10, 24])
        #expect(days.map(\.usedWithinDay) == [nil, nil, nil, nil, nil, 10, 4])
    }

    /// Off from Friday evening to Monday: what grew meanwhile may have been
    /// used on another device on the days without readings.
    @Test func `Leaves a rise after days without readings out of what the day is known to have used`() {
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 26, hour: 20), 10, resetsAt: Self.week),
            reading(Berlin.date(day: 27, hour: 20), 20, resetsAt: Self.week),
            reading(Berlin.date(day: 30, hour: 9), 30, resetsAt: Self.week),
            reading(Berlin.date(day: 30, hour: 12), 34, resetsAt: Self.week),
        ]
        let unchanged: [UsageSample] = [
            reading(Berlin.date(day: 26, hour: 20), 10, resetsAt: Self.week),
            reading(Berlin.date(day: 27, hour: 20), 20, resetsAt: Self.week),
            reading(Berlin.date(day: 30, hour: 9), 20, resetsAt: Self.week),
            reading(Berlin.date(day: 30, hour: 12), 24, resetsAt: Self.week),
        ]

        let days: [WeeklyLimitPerDay.Day] = perDay(samples).days
        #expect(days.map(\.used) == [nil, nil, nil, 10, nil, nil, 14])
        // Friday's only reading saw a rise since Thursday evening, too.
        #expect(days.map(\.usedWithinDay) == [nil, nil, nil, 0, nil, nil, 4])
        // The same usage after the gap: nothing was used on the days without readings.
        let known: [WeeklyLimitPerDay.Day] = perDay(unchanged).days
        #expect(known.map(\.used) == [nil, nil, nil, 10, 0, 0, 4])
        #expect(known.map(\.usedWithinDay) == [nil, nil, nil, 0, 0, 0, 4])
    }

    /// Readings up to Sunday evening of the week that resets at `reset`, then
    /// none until the new week's on Monday morning.
    private static func asleepOverReset(_ reset: Date) -> [UsageSample] {
        let next: Date = reset.addingTimeInterval(7 * 86_400)
        return [
            reading(Berlin.date(day: 28, hour: 20), 90, resetsAt: reset),
            reading(Berlin.date(day: 29, hour: 9), 90, resetsAt: reset),
            reading(Berlin.date(day: 29, hour: 18), 95, resetsAt: reset),
            reading(Berlin.date(day: 30, hour: 9), 4, resetsAt: next),
            reading(Berlin.date(day: 30, hour: 12), 6, resetsAt: next),
        ]
    }

    /// A week that began after midnight was used on that day only.
    @Test func `Counts a week that began after midnight whole in what the day is known to have used`() {
        let afterMidnight: [WeeklyLimitPerDay.Day] = perDay(Self.asleepOverReset(Berlin.date(day: 30, hour: 3))).days
        let beforeMidnight: [WeeklyLimitPerDay.Day] = perDay(Self.asleepOverReset(Berlin.date(day: 29, hour: 22))).days

        #expect(afterMidnight.map(\.used) == [nil, nil, nil, nil, nil, 5, 6])
        #expect(afterMidnight.map(\.usedWithinDay) == [nil, nil, nil, nil, nil, 5, 6])
        // A week that began at 22:00 on Sunday may have been used that evening.
        #expect(beforeMidnight.map(\.used) == [nil, nil, nil, nil, nil, 5, 6])
        #expect(beforeMidnight.map(\.usedWithinDay) == [nil, nil, nil, nil, nil, 5, 2])
    }

    @Test func `Dates the days in the calendar's time zone`() throws {
        let week: Date = Berlin.date(month: 12, day: 3, hour: 10)
        // 03:00 on Monday in Berlin is 21:00 on Sunday in New York.
        let samples: [UsageSample] = [
            // A day earlier, so the first reading's unknown day is out of the way.
            reading(Berlin.date(day: 28, hour: 20), 10, resetsAt: week),
            reading(Berlin.date(day: 29, hour: 20), 10, resetsAt: week),
            reading(Berlin.date(day: 30, hour: 3), 15, resetsAt: week),
            reading(Berlin.date(day: 30, hour: 10), 18, resetsAt: week),
        ]
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))

        let inBerlin = perDay(samples)
        let inNewYork = perDay(samples, calendar: newYork)

        #expect(inBerlin.days.suffix(2).map(\.used) == [0, 8])
        #expect(inNewYork.days.suffix(2).map(\.used) == [5, 3])
        #expect(inNewYork.days.last?.start == newYork.date(from: DateComponents(year: 2026, month: 11, day: 30)))
    }

    @Test func `Keeps a day of 23 or 25 hours whole when the clocks change`() {
        // Summer time starts on Sunday, 29 March 2026, and ends on Sunday, 25 October.
        for (month, sunday) in [(3, 29), (10, 25)] {
            let week: Date = Berlin.date(month: month, day: sunday + 2, hour: 10)
            let samples: [UsageSample] = [
                reading(Berlin.date(month: month, day: sunday - 1, hour: 23, minute: 30), 10, resetsAt: week),
                reading(Berlin.date(month: month, day: sunday, hour: 0, minute: 30), 12, resetsAt: week),
                reading(Berlin.date(month: month, day: sunday, hour: 23, minute: 30), 20, resetsAt: week),
                reading(Berlin.date(month: month, day: sunday + 1, hour: 0, minute: 30), 21, resetsAt: week),
            ]

            let result = perDay(samples, now: Berlin.date(month: month, day: sunday + 1, hour: 12))

            let days = result.days.suffix(2)
            #expect(days.map(\.used) == [10, 1], "\(month)/\(sunday)")
            #expect(days.first?.start == Berlin.date(month: month, day: sunday, hour: 0))
            #expect(days.first?.end == Berlin.date(month: month, day: sunday + 1, hour: 0))
            let hours: Double = month == 3 ? 23 : 25
            #expect(days.first.map { $0.end.timeIntervalSince($0.start) } == hours * 3_600)
        }
    }

    @Test func `Puts the chart's lines at even percents with room for the values`() {
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 0) == [0, 5])
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 4) == [0, 5])
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 12) == [0, 5, 10, 15])
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 13) == [0, 10, 20])
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 30) == [0, 20, 40])
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 60) == [0, 25, 50, 75])
        // A reset day can add up to more than a week.
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 100) == [0, 50, 100, 150])
        #expect(WeeklyLimitPerDayChart.axisPercents(highest: 140) == [0, 100, 200])
    }
}
