import Foundation

/// The weekly limit's daily allowance for the popover: what is left of the
/// limit, spread evenly over the days until its reset. The time left counts
/// in days with their fractions, but as one day at least, so the last hours
/// before the reset don't inflate the share beyond what is left.
///
/// With today's use so far from the usage history, it also tells whether
/// today used more than an even spread gave it. That share is the one the
/// day began with, what was left at midnight over the days from then on:
/// one worked out from now shrinks with every use, so a day that used
/// exactly its share by the afternoon would already count as more.
/// Pure, so it is easy to test.
struct DailyAllowance: Equatable, Sendable {
    /// Percent of the weekly limit per day from now on.
    let percent: Double
    /// Percent of the weekly limit today is known to have used so far; nil
    /// where the history doesn't know. On the day of a reset only what the
    /// new week used.
    let usedToday: Double?
    /// Percent an even spread gave today as it began: what was left at
    /// midnight, or when the week began if that was later, over the days
    /// from then to the reset. Nil without `usedToday`.
    let todaysShare: Double?

    /// Nil for a limit used up, without a reset ahead and for the session.
    /// - Parameter usedToday: Percent of the limit used since midnight.
    init?(window: UsageWindowInfo, usedToday: Double?, now: Date, calendar: Calendar) {
        guard window.id.hasPrefix("weekly"), let resetsAt = window.resetsAt, resetsAt > now,
              window.remainingPercent > 0
        else { return nil }
        let remaining = window.remainingPercent
        percent = remaining / Self.days(from: now, to: resetsAt)

        guard let usedToday else {
            self.usedToday = nil
            todaysShare = nil
            return
        }
        // On the day of a reset the history also counts what the week
        // before still used; this week can't have used more than it shows.
        let used = min(max(0, usedToday), window.usedPercent)
        var dayStart = calendar.startOfDay(for: now)
        if let duration = window.duration {
            dayStart = max(dayStart, resetsAt.addingTimeInterval(-duration))
        }
        self.usedToday = used
        todaysShare = (remaining + used) / Self.days(from: dayStart, to: resetsAt)
    }

    /// With today's use from the usage history, as the daily digest takes
    /// it: like today's bar in "Wochenlimit pro Tag", but without the rise
    /// since the last reading before midnight, which after a night with the
    /// screen locked may have been used the evening before; what was left
    /// at midnight then counts it as used. The history keeps only the weekly
    /// limit of all models.
    init?(window: UsageWindowInfo, samples: [UsageSample], now: Date, calendar: Calendar) {
        let usedToday = window.id == "weekly" ? DailyDigest.weeklyPoints(in: samples, now: now, calendar: calendar) : nil
        self.init(window: window, usedToday: usedToday, now: now, calendar: calendar)
    }

    /// The days from `start` to the reset with their fractions, but one at
    /// least: on the last day, all that is left is the day's.
    static func days(from start: Date, to resetsAt: Date) -> Double {
        max(1, resetsAt.timeIntervalSince(start) / 86_400)
    }

    /// Today used more than an even spread gave it, at least a percent as
    /// rounded, so the line never reads "0 %".
    var isExceeded: Bool {
        guard let usedToday, let todaysShare else { return false }
        return usedToday > todaysShare && usedToday >= 0.5
    }

    /// What today's share leaves after today's use; nil where today's use
    /// isn't known.
    var leftToday: Double? {
        guard let usedToday, let todaysShare else { return nil }
        return max(0, todaysShare - usedToday)
    }

    /// The weekly card's line: "Gleichmäßig verteilt: heute noch etwa 9 %"
    /// from today's share less today's use, "Heute schon 12 % genutzt, mehr
    /// als gleichmäßig verteilt", or without today's use the rate from now
    /// on, "Gleichmäßig verteilt: etwa 9 % pro Tag": that rate is no
    /// "heute noch", a day that used its share would still read it.
    var text: String {
        if isExceeded, let usedToday {
            return String(localized: "Heute schon \(Int(usedToday.rounded())) % genutzt, mehr als gleichmäßig verteilt")
        }
        if let leftToday {
            let rounded = Int(leftToday.rounded())
            return rounded >= 1
                ? String(localized: "Gleichmäßig verteilt: heute noch etwa \(rounded) %")
                : String(localized: "Gleichmäßig verteilt: heute noch unter 1 %")
        }
        let rounded = Int(percent.rounded())
        return rounded >= 1
            ? String(localized: "Gleichmäßig verteilt: etwa \(rounded) % pro Tag")
            : String(localized: "Gleichmäßig verteilt: unter 1 % pro Tag")
    }
}

extension UsageHistory {
    /// The weekly limit's daily allowance, with today's use from the history.
    func dailyAllowance(for window: UsageWindowInfo, now: Date = .now, calendar: Calendar = .current) -> DailyAllowance? {
        DailyAllowance(window: window, samples: samples, now: now, calendar: calendar)
    }
}
