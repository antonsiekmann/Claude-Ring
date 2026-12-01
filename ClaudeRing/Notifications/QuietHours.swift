import Foundation

/// A time of day without notifications, such as the night. What comes up
/// meanwhile is held like during a pause: notifications that come once per
/// period stay due until it ends, the others are dropped. Start and end are
/// times on the clock, so the night summer or winter time begins is an hour
/// shorter or longer.
struct QuietHours: Equatable, Sendable {
    static let minutesPerDay = 24 * 60
    /// 22:00 to 7:00.
    static let standard = QuietHours(start: 22 * 60, end: 7 * 60)

    /// Minutes after midnight; later than `end` for quiet hours across midnight.
    var start: Int
    /// Minutes after midnight; the first minute that isn't quiet anymore.
    var end: Int

    /// The quiet hours `date` falls in, from their start to their end; nil
    /// outside them, and always while start and end are the same.
    func period(containing date: Date, calendar: Calendar) -> DateInterval? {
        guard start != end else { return nil }
        let today = calendar.startOfDay(for: date)
        // Quiet hours across midnight may have begun the day before.
        for offset in [0, -1] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let endDay = start < end ? day : calendar.date(byAdding: .day, value: 1, to: day),
                  let begin = Self.moment(start, on: day, calendar: calendar),
                  let finish = Self.moment(end, on: endDay, calendar: calendar),
                  begin <= date, date < finish
            else { continue }
            return DateInterval(start: begin, end: finish)
        }
        return nil
    }

    /// When the clock shows that minute on that day. A time skipped as
    /// summer time begins counts from the next one, a time that comes twice
    /// as it ends from the first.
    private static func moment(_ minute: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day,
                      matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
    }

    /// A minute of the day as a date for a time picker: that time on a fixed
    /// day, so a change of clocks doesn't shift it.
    static func pickerDate(minute: Int, calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: minute / 60, minute: minute % 60)) ?? .now
    }

    /// The minute of the day a time picker's date shows.
    static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return (time.hour ?? 0) * 60 + (time.minute ?? 0)
    }
}

/// What keeps notifications back at a moment, for the popover and the
/// status item's menu.
enum NotificationHold: Equatable {
    /// Paused from the menu, under a notification or with Shortcuts.
    case paused(until: Date)
    /// Within the quiet hours from Settings ▸ Mitteilungen.
    case quietHours(until: Date)
}

extension AppSettings {
    /// The quiet hours while they are switched on.
    var quietHours: QuietHours? {
        quietHoursEnabled ? QuietHours(start: quietHoursStart, end: quietHoursEnd) : nil
    }

    /// The quiet hours `now` falls in; nil outside them and while they are off.
    func quietPeriod(at now: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        quietHours?.period(containing: now, calendar: calendar)
    }

    /// What holds notifications back at `now`; where a pause and the quiet
    /// hours overlap, the one that lasts longer. Nil while notifications go
    /// out, and while they are switched off.
    func notificationHold(at now: Date = .now, calendar: Calendar = .current) -> NotificationHold? {
        guard notificationsEnabled else { return nil }
        let pauseEnd = notificationsPausedUntil.flatMap { $0 > now ? $0 : nil }
        let quietEnd = quietPeriod(at: now, calendar: calendar)?.end
        if let pauseEnd, pauseEnd >= quietEnd ?? pauseEnd {
            return .paused(until: pauseEnd)
        }
        return quietEnd.map { .quietHours(until: $0) }
    }
}
