import Foundation

/// Whether a usage window runs out before its reset at the pace of the
/// window so far. Pure, so it is easy to test.
enum UsageForecast: Equatable, Sendable {
    /// The limit is reached at about this time, before the window resets.
    case runsOut(at: Date)
    /// What is left lasts until the reset.
    case lastsUntilReset

    /// The samples must span at least this long; a few minutes of usage
    /// say nothing about the pace.
    static let minimumSpan: TimeInterval = 10 * 60
    /// For the week the readings must cover a day, with its night: a working
    /// morning says nothing about the pace over seven days.
    static let weeklyMinimumSpan: TimeInterval = 24 * 3_600

    /// How long the windows the history keeps last. Their start is the
    /// reset time minus this.
    static func duration(ofWindow id: String) -> TimeInterval? {
        switch id {
        case "session": 5 * 3_600
        case "weekly": 7 * 86_400
        default: nil
        }
    }

    /// Uses only the samples of the window that resets at `window.resetsAt`.
    /// Nil without a reset time ahead, for a used-up window, with fewer than
    /// two samples ten minutes apart, when the usage hasn't grown, and when
    /// the expected time has passed already, as with data that is hours old.
    init?(window: UsageWindowInfo, samples: [UsageSample], now: Date) {
        guard let pace = Self.pace(window: window, samples: samples, now: now) else { return nil }
        self.init(pace: pace, now: now)
    }

    /// The pace the forecast is made from, for the history chart as well. Nil
    /// in the same cases as the forecast, except for an expected time that
    /// has passed already: that is for the forecast to decide.
    static func pace(window: UsageWindowInfo, samples: [UsageSample], now: Date) -> Pace? {
        guard let resetsAt = window.resetsAt, resetsAt > now, window.usedPercent < 100,
              let duration = Self.duration(ofWindow: window.id)
        else { return nil }
        let start = resetsAt.addingTimeInterval(-duration)
        var points = samples.compactMap { sample -> Point? in
            guard sample.date >= start, sample.date <= now,
                  let reading = sample.reading(for: window.id), reading.isInWindow(resettingAt: resetsAt)
            else { return nil }
            return Point(date: sample.date, used: reading.usedPercent)
        }
        // Usage only grows within a window. Less means it started over, as
        // after an early reset or a change of plan; what came before is void.
        let drop = points.indices.dropFirst().last(where: { points[$0].used < points[$0 - 1].used - 1 })
        if let drop {
            points.removeFirst(drop)
        }
        let isWeekly = window.id == "weekly"
        let minimumSpan = isWeekly ? Self.weeklyMinimumSpan : Self.minimumSpan
        // Usage is 0 when a window starts. Readings of less than a day, as
        // after a weekend asleep or right after an update, would stretch a
        // few busy hours over the week; then what was used before the first
        // reading counts as spread evenly since the start. On the first day
        // of a week that still leaves too little to tell.
        if isWeekly, drop == nil, let first = points.first, let last = points.last,
           last.date.timeIntervalSince(first.date) < minimumSpan, first.date > start {
            points.insert(Point(date: start, used: 0), at: 0)
        }
        guard let first = points.first, let last = points.last,
              last.date.timeIntervalSince(first.date) >= minimumSpan,
              let slope = Self.slope(of: points), slope > 0
        else { return nil }
        return Pace(latest: last, slope: slope, resetsAt: resetsAt)
    }

    /// What the pace means for its window; nil when the expected time has
    /// passed already.
    init?(pace: Pace, now: Date) {
        // From the latest reading, which is what the popover shows.
        let runsOut = pace.limitTime
        if runsOut >= pace.resetsAt {
            self = .lastsUntilReset
        } else if runsOut > now {
            self = .runsOut(at: runsOut)
        } else {
            return nil
        }
    }

    struct Point: Equatable, Sendable {
        var date: Date
        /// Percent used.
        var used: Double
    }

    /// How fast a window fills up, from its latest reading on.
    struct Pace: Equatable, Sendable {
        /// The window's latest reading, where the forecast starts.
        let latest: Point
        /// Percent per second; more than zero when made from samples.
        let slope: Double
        let resetsAt: Date

        /// When the usage reaches 100 % at this pace.
        var limitTime: Date {
            latest.date.addingTimeInterval((100 - latest.used) / slope)
        }

        /// The usage expected at `date` at this pace, at most 100 %.
        func used(at date: Date) -> Double {
            min(100, latest.used + slope * date.timeIntervalSince(latest.date))
        }
    }

    /// The least-squares slope in percent per second of the usage curve
    /// through the points, read at even steps. Samples come once per request
    /// but a pause only as its start and end; read like this, an hour of
    /// pause weighs as much as an hour of work. Internal for tests.
    static func slope(of points: [Point], steps: Int = 120) -> Double? {
        guard let first = points.first, let last = points.last, points.count >= 2, steps >= 2 else { return nil }
        let span = last.date.timeIntervalSince(first.date)
        guard span > 0 else { return nil }

        var values: [(time: Double, used: Double)] = []
        values.reserveCapacity(steps)
        var index = 0
        for step in 0..<steps {
            let time = span * Double(step) / Double(steps - 1)
            let date = first.date.addingTimeInterval(time)
            while index < points.count - 2, points[index + 1].date <= date {
                index += 1
            }
            // Straight between two readings.
            let before = points[index], after = points[index + 1]
            let width = after.date.timeIntervalSince(before.date)
            let fraction = width > 0 ? min(max(date.timeIntervalSince(before.date) / width, 0), 1) : 1
            values.append((time, before.used + (after.used - before.used) * fraction))
        }

        let count = Double(values.count)
        let meanTime = values.map(\.time).reduce(0, +) / count
        let meanUsed = values.map(\.used).reduce(0, +) / count
        var covariance = 0.0
        var variance = 0.0
        for value in values {
            covariance += (value.time - meanTime) * (value.used - meanUsed)
            variance += (value.time - meanTime) * (value.time - meanTime)
        }
        return variance > 0 ? covariance / variance : nil
    }
}
