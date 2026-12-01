import Foundation

/// In the evening, once a day: what Claude Code did on this Mac today, at
/// API prices, with its working time and how much of the weekly limit the
/// day used where the history knows it.
///
/// The day is looked at with the first scan of the transcripts from the
/// hour in the settings on, so a Mac that slept through that hour reports
/// when it wakes later that day. A day without answers by then counts as
/// reported without a notification: answers later that evening shouldn't
/// bring a summary of a few minutes in the middle of the work.
///
/// A day that a pause, the quiet hours or the Mac asleep held past midnight
/// comes the next morning, until noon, as the whole day before.
enum DailyDigest {
    struct Summary: Equatable {
        /// Midnight of the day.
        let day: Date
        let cost: Double
        let tokens: Int
        /// Seconds of work so far, measured like the statistics' working time.
        let workingTime: TimeInterval
        /// Percentage points of the weekly limit the day used, as its bar in
        /// "Wochenlimit pro Tag" shows; nil where the history doesn't know.
        let weeklyPoints: Double?
        /// The whole day before, reported the next morning; its title says so.
        var isYesterday = false
    }

    static let notificationID = "daily-digest"
    /// The day last reported, so each comes once, also across launches.
    static let reportedKey = "dailyDigestDay"
    /// The hours the settings offer: evening hours, when the day is mostly done.
    static let hours = 16...23
    static let defaultHour = 20
    /// Until then the next morning, a day held past midnight still comes;
    /// later it would be old news.
    static let morningEndHour = 12
    /// Less work than this isn't worth a mention.
    static let minimumWorkingTime: TimeInterval = 60

    /// Today's summary from `hour` on, once a day; nil before that hour, on
    /// a day already reported and on a day without answers. Until noon, the
    /// day before instead, if nothing reported it: a pause, the quiet hours
    /// or the Mac asleep held it past midnight.
    ///
    /// Call only while the notification can go out: the day counts as
    /// reported from here on.
    static func due(
        hour: Int, records: [TokenUsageRecord], samples: [UsageSample], now: Date, calendar: Calendar, defaults: UserDefaults
    ) -> Summary? {
        let today = CostLedger.key(for: now, calendar: calendar)
        let reported = defaults.string(forKey: reportedKey)
        guard reported != today else { return nil }
        let clockHour = calendar.component(.hour, from: now)
        if clockHour >= hour {
            defaults.set(today, forKey: reportedKey)
            return summary(records: records, samples: samples, now: now, calendar: calendar)
        }
        guard clockHour < morningEndHour,
              let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))
        else { return nil }
        let key = CostLedger.key(for: dayBefore, calendar: calendar)
        guard reported != key else { return nil }
        // A day before without answers is only marked, like today's.
        defaults.set(key, forKey: reportedKey)
        return summary(ofDayBefore: now, records: records, samples: samples, calendar: calendar)
    }

    /// What Claude Code did from midnight up to `now`; nil without answers.
    static func summary(records: [TokenUsageRecord], samples: [UsageSample], now: Date, calendar: Calendar) -> Summary? {
        let dayStart = calendar.startOfDay(for: now)
        let today = records.filter { $0.date >= dayStart && $0.date <= now }
        guard !today.isEmpty else { return nil }
        let totals = TokenUsageTotals(records: today)
        // All answers: a short gap before midnight still reaches into the day.
        let work = WorkingTime(records: records, days: [dayStart], end: now)
        return Summary(day: dayStart, cost: totals.cost, tokens: totals.counts.total, workingTime: work.today,
                       weeklyPoints: weeklyPoints(in: samples, now: now, calendar: calendar))
    }

    /// What Claude Code did on the whole day before `now`'s, from midnight
    /// to midnight; nil without answers.
    static func summary(ofDayBefore now: Date, records: [TokenUsageRecord], samples: [UsageSample], calendar: Calendar) -> Summary? {
        let midnight = calendar.startOfDay(for: now)
        guard let dayStart = calendar.date(byAdding: .day, value: -1, to: midnight) else { return nil }
        let answers = records.filter { $0.date >= dayStart && $0.date < midnight }
        guard !answers.isEmpty else { return nil }
        let totals = TokenUsageTotals(records: answers)
        // Only up to midnight: the rest of a gap across it belongs to today.
        let work = WorkingTime(records: records, days: [dayStart], end: midnight)
        return Summary(day: dayStart, cost: totals.cost, tokens: totals.counts.total, workingTime: work.today,
                       weeklyPoints: weeklyPoints(in: samples, now: now, calendar: calendar, daysBack: 1), isYesterday: true)
    }

    /// How many percentage points of the weekly limit the day of `now` used
    /// so far, the same as its bar in "Wochenlimit pro Tag"; nil where the
    /// history doesn't know. Also nil when the day's first rise came after
    /// more than a day without readings: what grew meanwhile may have been
    /// used on the days before, on another device, and the notification has
    /// no caption to say so like the chart.
    /// - Parameter daysBack: 1 for the day before, as its bar shows it now.
    static func weeklyPoints(in samples: [UsageSample], now: Date, calendar: Calendar, daysBack: Int = 0) -> Double? {
        guard let day = WeeklyLimitPerDay(samples: samples, dayCount: daysBack + 1, now: now, calendar: calendar).days.first,
              !day.mayIncludeEarlierDays
        else { return nil }
        return day.used
    }

    /// Whether quiet hours hold the digest of `hour` past midnight, so that
    /// its day comes the next morning: they cover that hour and end only on
    /// the next day. Quiet hours that end the same evening just delay it.
    static func isHeldOvernight(hour: Int, by quietHours: QuietHours?, calendar: Calendar = .current) -> Bool {
        // A fixed day, so a change of clocks doesn't shift the hours.
        guard let quietHours,
              let moment = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: hour)),
              let period = quietHours.period(containing: moment, calendar: calendar)
        else { return false }
        return !calendar.isDate(period.end, inSameDayAs: moment)
    }

    static func text(for summary: Summary) -> (title: String, body: String) {
        let cost = summary.cost.formatted(.currency(code: "USD"))
        let tokens = summary.tokens.formatted(.number.notation(.compactName))
        var parts = [String(localized: "\(cost) zu API-Preisen, \(tokens) Tokens")]
        if summary.workingTime >= minimumWorkingTime {
            parts.append(String(localized: "\(WorkingTime.text(summary.workingTime)) Arbeitszeit"))
        }
        if let points = summary.weeklyPoints {
            let rounded = Int(points.rounded())
            parts.append(rounded >= 1
                ? String(localized: "\(rounded) % des Wochenlimits genutzt")
                : String(localized: "unter 1 % des Wochenlimits genutzt"))
        }
        let title = summary.isYesterday
            ? String(localized: "Dein gestriger Tag mit Claude Code")
            : String(localized: "Dein Tag mit Claude Code")
        return (title, parts.joined(separator: " · "))
    }

    /// An hour of the settings as a time: "20:00", or "8:00 PM" with a
    /// 12-hour clock.
    static func hourText(_ hour: Int, calendar: Calendar = .current, locale: Locale = .current) -> String {
        // A fixed day, so a change of clocks doesn't skip an hour.
        let date = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: hour)) ?? .now
        var style = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}
