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
enum DailyDigest {
    struct Summary: Equatable {
        /// Midnight of the day.
        let day: Date
        let cost: Double
        let tokens: Int
        /// Seconds of work so far, measured like the statistics' working time.
        let workingTime: TimeInterval
        /// Percentage points the weekly limit grew today, within its current
        /// window; nil where the history doesn't know.
        let weeklyPoints: Double?
    }

    static let notificationID = "daily-digest"
    /// The day last reported, so each comes once, also across launches.
    static let reportedKey = "dailyDigestDay"
    /// The hours the settings offer: evening hours, when the day is mostly done.
    static let hours = 16...23
    static let defaultHour = 20
    /// Less work than this isn't worth a mention.
    static let minimumWorkingTime: TimeInterval = 60
    /// A reading from longer before midnight leaves the weekly limit's value
    /// then open: the Mac slept or was off, and other devices may have used
    /// the limit meanwhile.
    static let midnightReadingAge: TimeInterval = 24 * 3_600

    /// Today's summary from `hour` on, once a day; nil before that hour, on
    /// a day already reported and on a day without answers.
    ///
    /// Call only while the notification can go out: the day counts as
    /// reported from here on.
    static func due(
        hour: Int, records: [TokenUsageRecord], samples: [UsageSample], now: Date, calendar: Calendar, defaults: UserDefaults
    ) -> Summary? {
        guard calendar.component(.hour, from: now) >= hour else { return nil }
        let key = CostLedger.key(for: now, calendar: calendar)
        guard defaults.string(forKey: reportedKey) != key else { return nil }
        defaults.set(key, forKey: reportedKey)
        return summary(records: records, samples: samples, now: now, calendar: calendar)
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
                       weeklyPoints: weeklyPoints(in: samples, since: dayStart, now: now))
    }

    /// How many percentage points the weekly limit grew from `dayStart` to
    /// `now`, in the window of the latest reading with a reset time; nil
    /// where the history doesn't know.
    ///
    /// Counted from the last reading at or before `dayStart` when it's at
    /// most `midnightReadingAge` old or the first reading of the day shows
    /// no growth since, and from zero for a window that began during the
    /// day. Otherwise, as after a weekend with the Mac off or on the first
    /// day with the app, what grew before the day's first reading may
    /// belong to the days before.
    ///
    /// A reading below the one before, as after a change of plan, counts on
    /// from there: usage only grows within a window, and treating the drop
    /// as a fresh start could count the same work twice.
    static func weeklyPoints(in samples: [UsageSample], since dayStart: Date, now: Date) -> Double? {
        let sorted = samples.filter { $0.date <= now }.sorted { $0.date < $1.date }
        guard let resetsAt = sorted.last(where: { $0.weekly?.resetsAt != nil })?.weekly?.resetsAt else { return nil }
        var before: (date: Date, used: Double)?
        var since: [Double] = []
        for sample in sorted {
            guard let reading = sample.weekly, reading.isInWindow(resettingAt: resetsAt) else { continue }
            if sample.date <= dayStart {
                before = (sample.date, reading.usedPercent)
            } else {
                since.append(reading.usedPercent)
            }
        }
        guard let first = since.first else { return nil }
        var previous: Double
        if let before {
            let isRecent = dayStart.timeIntervalSince(before.date) <= midnightReadingAge
            guard isRecent || first <= before.used else { return nil }
            previous = before.used
        } else if resetsAt.addingTimeInterval(-7 * 86_400) >= dayStart {
            // A window starts at zero.
            previous = 0
        } else {
            return nil
        }
        var points = 0.0
        for used in since {
            points += max(0, used - previous)
            previous = used
        }
        return points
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
        return (String(localized: "Dein Tag mit Claude Code"), parts.joined(separator: " · "))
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
