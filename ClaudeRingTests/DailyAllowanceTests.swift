import Foundation
import Testing
@testable import ClaudeRing

/// The popover in Berlin, where the days start at local midnight.
private enum Berlin {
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

/// The weekly limit at `used` percent, resetting `hours` after now.
private func weekly(_ used: Double, resetsIn hours: Double?, id: String = "weekly") -> UsageWindowInfo {
    let resetsAt: Date? = hours.map { Berlin.now.addingTimeInterval($0 * 3_600) }
    return UsageWindowInfo(id: id, usedPercent: used, resetsAt: resetsAt)
}

private func allowance(_ window: UsageWindowInfo, usedToday: Double? = nil) -> DailyAllowance? {
    DailyAllowance(window: window, usedToday: usedToday, now: Berlin.now, calendar: Berlin.calendar)
}

/// A weekly reading at `date`, of the week that resets at `reset`.
private func reading(_ date: Date, _ used: Double, resetsAt reset: Date) -> UsageSample {
    UsageSample(date: date, session: nil, weekly: .init(usedPercent: used, resetsAt: reset))
}

struct DailyAllowanceTests {
    @Test func `Spreads what is left over the days until the reset, with their fractions`() throws {
        // Four and a half days: Saturday, 03:00.
        let halfDays = try #require(allowance(weekly(55, resetsIn: 108)))
        // 80 hours are three and a third days.
        let thirds = try #require(allowance(weekly(64, resetsIn: 80)))

        #expect(halfDays.percent == 10)
        // Without today's use, the rate from now on: no "heute noch".
        #expect(halfDays.text == "Gleichmäßig verteilt: etwa 10 % pro Tag")
        #expect(abs(thirds.percent - 10.8) < 0.000_1)
        #expect(thirds.text == "Gleichmäßig verteilt: etwa 11 % pro Tag")
        #expect(halfDays.usedToday == nil)
        #expect(!halfDays.isExceeded)
    }

    @Test func `Counts the last day as a whole one, so its last hours don't inflate the share`() {
        #expect(allowance(weekly(70, resetsIn: 6))?.percent == 30)
        #expect(allowance(weekly(70, resetsIn: 24))?.percent == 30)
        #expect(allowance(weekly(70, resetsIn: 36))?.percent == 20)
        #expect(allowance(weekly(70, resetsIn: 6))?.text == "Gleichmäßig verteilt: etwa 30 % pro Tag")
    }

    @Test func `Leaves the line out for a limit used up or a reset passed or unknown`() {
        #expect(allowance(weekly(100, resetsIn: 48)) == nil)
        #expect(allowance(weekly(100, resetsIn: 48), usedToday: 20) == nil)
        #expect(allowance(weekly(40, resetsIn: 0)) == nil)
        #expect(allowance(weekly(40, resetsIn: -2)) == nil)
        #expect(allowance(weekly(40, resetsIn: nil)) == nil)
        // The session's five hours have no days to spread over.
        #expect(allowance(weekly(40, resetsIn: 3, id: "session")) == nil)
    }

    @Test func `Writes less than a percent instead of none`() {
        let almostUsedUp: UsageWindowInfo = weekly(99.8, resetsIn: 72)
        // Today used more than the little the day began with, but not even a percent.
        let little = allowance(weekly(99.9, resetsIn: 96), usedToday: 0.3)

        #expect(allowance(almostUsedUp)?.text == "Gleichmäßig verteilt: unter 1 % pro Tag")
        #expect(little?.isExceeded == false)
        #expect(little?.text == "Gleichmäßig verteilt: heute noch unter 1 %")
    }

    // MARK: Today's use

    @Test func `Says so when today used more than an even spread gave it`() throws {
        // From midnight to Saturday, 03:00, are five days and three hours:
        // the day began with 59 points left, 11.5 of them its share.
        let more = try #require(allowance(weekly(55, resetsIn: 108), usedToday: 14))
        // 53 points left at midnight, 10.3 of them today's.
        let less = try #require(allowance(weekly(55, resetsIn: 108), usedToday: 8))

        #expect(more.isExceeded)
        #expect(more.usedToday == 14)
        #expect(abs((more.todaysShare ?? 0) - 59 / 5.125) < 0.000_1)
        #expect(more.text == "Heute schon 14 % genutzt, mehr als gleichmäßig verteilt")
        #expect(!less.isExceeded)
        // Of its 10.3 points, the day used 8.
        #expect(less.text == "Gleichmäßig verteilt: heute noch etwa 2 %")
    }

    /// At midnight 60 points were left for the five days to Saturday's
    /// reset, 12 a day. Taken from now, what is left would give only 11 a
    /// day after today's 12 points.
    @Test func `Takes today's share as the day began, so a day that used exactly its share counts as even`() throws {
        let exactly = try #require(allowance(weekly(52, resetsIn: 105), usedToday: 12))
        let more = try #require(allowance(weekly(52.5, resetsIn: 105), usedToday: 12.5))

        #expect(exactly.todaysShare == 12)
        #expect(!exactly.isExceeded)
        // Its share is used: nothing is left for today, not the 11 a day from now on.
        #expect(exactly.leftToday == 0)
        #expect(exactly.text == "Gleichmäßig verteilt: heute noch unter 1 %")
        #expect(more.isExceeded)
        #expect(more.text == "Heute schon 13 % genutzt, mehr als gleichmäßig verteilt")
    }

    @Test func `Gives the last day all that was left as it began`() throws {
        // The reset at 22:00 today: 25 points were left at midnight, all today's.
        let lastDay = try #require(allowance(weekly(90, resetsIn: 7), usedToday: 15))

        #expect(lastDay.todaysShare == 25)
        #expect(!lastDay.isExceeded)
        #expect(lastDay.text == "Gleichmäßig verteilt: heute noch etwa 10 %")
    }

    /// The week began at 10:00 today; the history's 16 points for the day
    /// hold 10 the week before still used.
    @Test func `Counts only what the new week used on the day of a reset`() throws {
        let fresh = try #require(allowance(weekly(6, resetsIn: 163), usedToday: 16))
        let busy = try #require(allowance(weekly(20, resetsIn: 163), usedToday: 30))

        #expect(fresh.usedToday == 6)
        // The week's whole limit over its seven days.
        #expect(abs((fresh.todaysShare ?? 0) - 100.0 / 7) < 0.000_1)
        #expect(!fresh.isExceeded)
        #expect(busy.usedToday == 20)
        #expect(busy.text == "Heute schon 20 % genutzt, mehr als gleichmäßig verteilt")
    }

    // MARK: From the history

    /// The week resets on Saturday at 03:00.
    private static let reset: Date = Berlin.date(month: 12, day: 5, hour: 3)

    @Test func `Takes today's use from the history like the weekly limit per day`() throws {
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 29, hour: 20), 30, resetsAt: Self.reset),
            reading(Berlin.date(day: 29, hour: 22), 32, resetsAt: Self.reset),
            reading(Berlin.date(day: 30, hour: 8), 32, resetsAt: Self.reset),
            reading(Berlin.date(day: 30, hour: 9), 40, resetsAt: Self.reset),
            reading(Berlin.date(day: 30, hour: 14, minute: 30), 46, resetsAt: Self.reset),
        ]
        let window = UsageWindowInfo(id: "weekly", usedPercent: 46, resetsAt: Self.reset)

        let result = try #require(DailyAllowance(window: window, samples: samples, now: Berlin.now, calendar: Berlin.calendar))
        let perDay: WeeklyLimitPerDay = WeeklyLimitPerDay(samples: samples, now: Berlin.now, calendar: Berlin.calendar)

        #expect(result.usedToday == 14)
        #expect(perDay.days.last?.used == 14)
        #expect(result.percent == 12)
        #expect(result.text == "Heute schon 14 % genutzt, mehr als gleichmäßig verteilt")
    }

    /// The screen was locked from 17:55 on Monday to 08:05 on Tuesday, while
    /// 20 points were used on the phone in the evening. At midnight 40 points
    /// were left for the 3 days and 3 hours to Friday's reset.
    @Test func `Leaves the rise over a night without readings out of today's use`() throws {
        let friday: Date = Berlin.date(month: 12, day: 4, hour: 3)
        let evening: [UsageSample] = [
            reading(Berlin.date(day: 30, hour: 9), 30, resetsAt: friday),
            reading(Berlin.date(day: 30, hour: 17, minute: 55), 40, resetsAt: friday),
            reading(Berlin.date(month: 12, day: 1, hour: 8, minute: 5), 60, resetsAt: friday),
        ]
        let morning: Date = Berlin.date(month: 12, day: 1, hour: 8, minute: 6)
        let window = UsageWindowInfo(id: "weekly", usedPercent: 60, resetsAt: friday)

        let result = try #require(DailyAllowance(window: window, samples: evening, now: morning, calendar: Berlin.calendar))

        #expect(result.usedToday == 0)
        #expect(abs((result.todaysShare ?? 0) - 12.8) < 0.000_1)
        #expect(!result.isExceeded)
        #expect(result.text == "Gleichmäßig verteilt: heute noch etwa 13 %")

        // What the day uses itself counts, as after any reading of the day.
        let busy: [UsageSample] = evening + [reading(Berlin.date(month: 12, day: 1, hour: 11), 66, resetsAt: friday)]
        let later: Date = Berlin.date(month: 12, day: 1, hour: 11, minute: 1)
        let used = UsageWindowInfo(id: "weekly", usedPercent: 66, resetsAt: friday)
        let afterUse = try #require(DailyAllowance(window: used, samples: busy, now: later, calendar: Berlin.calendar))
        #expect(afterUse.usedToday == 6)
        #expect(afterUse.text == "Gleichmäßig verteilt: heute noch etwa 7 %")
    }

    /// Off from Friday evening to Monday morning: what grew meanwhile counts
    /// for the weekend, what Monday used since then for today.
    @Test func `Takes only today's own use after days without readings`() throws {
        let afterGap: [UsageSample] = [
            reading(Berlin.date(day: 26, hour: 20), 10, resetsAt: Self.reset),
            reading(Berlin.date(day: 27, hour: 20), 20, resetsAt: Self.reset),
            reading(Berlin.date(day: 30, hour: 9), 40, resetsAt: Self.reset),
            reading(Berlin.date(day: 30, hour: 14), 46, resetsAt: Self.reset),
        ]
        let window = UsageWindowInfo(id: "weekly", usedPercent: 46, resetsAt: Self.reset)

        let result = try #require(DailyAllowance(window: window, samples: afterGap, now: Berlin.now, calendar: Berlin.calendar))

        #expect(result.usedToday == 6)
        // 60 points at midnight over the 5 days and 3 hours to Saturday's reset.
        #expect(abs((result.todaysShare ?? 0) - 60 / 5.125) < 0.000_1)
        #expect(result.text == "Gleichmäßig verteilt: heute noch etwa 6 %")
    }

    @Test func `Knows nothing of today on the history's first day`() throws {
        let firstDay: [UsageSample] = [
            reading(Berlin.date(day: 30, hour: 9), 40, resetsAt: Self.reset),
            reading(Berlin.date(day: 30, hour: 14), 46, resetsAt: Self.reset),
        ]
        let window = UsageWindowInfo(id: "weekly", usedPercent: 46, resetsAt: Self.reset)

        for samples in [firstDay, []] {
            let result = try #require(DailyAllowance(window: window, samples: samples, now: Berlin.now, calendar: Berlin.calendar))
            #expect(result.usedToday == nil)
            #expect(result.text == "Gleichmäßig verteilt: etwa 12 % pro Tag")
        }
    }

    @Test func `Leaves a model's weekly limit without today's use, which the history doesn't keep`() throws {
        let samples: [UsageSample] = [
            reading(Berlin.date(day: 29, hour: 22), 10, resetsAt: Self.reset),
            reading(Berlin.date(day: 30, hour: 14), 40, resetsAt: Self.reset),
        ]
        let model = UsageWindowInfo(id: "weekly_scoped_fable", modelName: "Fable", usedPercent: 46, resetsAt: Self.reset)

        let result = try #require(DailyAllowance(window: model, samples: samples, now: Berlin.now, calendar: Berlin.calendar))

        #expect(result.usedToday == nil)
        #expect(result.percent == 12)
    }

    @MainActor
    @Test func `Reads the samples of the usage history`() throws {
        let history = UsageHistory(defaults: nil)
        let readings: [(Date, Double)] = [
            (Berlin.date(day: 29, hour: 22), 32), (Berlin.date(day: 30, hour: 8), 32), (Berlin.date(day: 30, hour: 14), 36),
        ]
        for (date, used) in readings {
            let window = UsageWindowInfo(id: "weekly", usedPercent: used, resetsAt: Self.reset)
            history.record(UsageSnapshot(session: nil, weekly: window, scopedWeekly: [], breakdown: [], planName: nil), at: date)
        }
        let window = UsageWindowInfo(id: "weekly", usedPercent: 36, resetsAt: Self.reset)

        let result = try #require(history.dailyAllowance(for: window, now: Berlin.now, calendar: Berlin.calendar))

        #expect(result.usedToday == 4)
        #expect(result.percent == 64 / 4.5)
    }
}
