import Foundation

extension UsageHistory {
    /// How often the session limit was used up in the days before `now`:
    /// session windows whose highest reading reached 100 %. Nil without any
    /// session reading in that time, where "never" would claim too much.
    nonisolated static func sessionLimitHits(in samples: [UsageSample], days: Int = 7, now: Date = .now) -> Int? {
        let start = now.addingTimeInterval(-Double(days) * 86_400)
        var hits = 0
        var hasReadings = false
        var window: Date?
        var isCounted = false
        for sample in samples.sorted(by: { $0.date < $1.date }) where sample.date >= start && sample.date <= now {
            guard let reading = sample.session, let reset = reading.resetsAt else { continue }
            hasReadings = true
            // Readings of one window carry reset times a few seconds apart.
            if let current = window, abs(reset.timeIntervalSince(current)) <= UsageSample.Reading.resetTolerance {
                window = reset
            } else {
                window = reset
                isCounted = false
            }
            if !isCounted, reading.usedPercent >= 99.5 {
                hits += 1
                isCounted = true
            }
        }
        return hasReadings ? hits : nil
    }
}

/// The limits' history as CSV: one line per reading with the session and
/// weekly values and their reset times, in local time with its offset.
enum UsageHistoryCSV {
    static let header = [
        "time", "session_used_percent", "session_resets_at", "weekly_used_percent", "weekly_resets_at",
    ]

    static func make(_ samples: [UsageSample], timeZone: TimeZone = .current) -> String {
        let time = Date.ISO8601FormatStyle(timeZone: timeZone)
        var lines = [header.joined(separator: ",")]
        for sample in samples.sorted(by: { $0.date < $1.date }) {
            let fields = [
                sample.date.formatted(time),
                sample.session.map { TokenUsageCSV.decimal($0.usedPercent) } ?? "",
                sample.session?.resetsAt?.formatted(time) ?? "",
                sample.weekly.map { TokenUsageCSV.decimal($0.usedPercent) } ?? "",
                sample.weekly?.resetsAt?.formatted(time) ?? "",
            ]
            lines.append(fields.joined(separator: ","))
        }
        return lines.map { $0 + "\r\n" }.joined()
    }

    /// `claude-limits-2026-11-30.csv`
    static func fileName(for date: Date, calendar: Calendar) -> String {
        "claude-limits-\(date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())).csv"
    }
}
