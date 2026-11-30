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
