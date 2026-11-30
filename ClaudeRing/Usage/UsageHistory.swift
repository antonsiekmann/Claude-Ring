import Foundation
import Observation

/// One successful reading of the usage endpoint as the history keeps it: the
/// session and weekly percentages and their reset times, nothing else.
struct UsageSample: Codable, Equatable, Sendable {
    struct Reading: Codable, Equatable, Sendable {
        /// Percent used, 0...100.
        var usedPercent: Double
        var resetsAt: Date?

        // Short keys keep a week of samples at a few kilobytes.
        private enum CodingKeys: String, CodingKey {
            case usedPercent = "u"
            case resetsAt = "r"
        }
    }

    var date: Date
    var session: Reading?
    var weekly: Reading?

    private enum CodingKeys: String, CodingKey {
        case date = "d"
        case session = "s"
        case weekly = "w"
    }
}

extension UsageSample {
    /// The session and weekly windows of a snapshot. Times are kept to the
    /// second, which is all the API gives.
    init(snapshot: UsageSnapshot, date: Date) {
        self.date = date.wholeSeconds
        session = snapshot.session.map { Reading(usedPercent: $0.usedPercent, resetsAt: $0.resetsAt?.wholeSeconds) }
        weekly = snapshot.weekly.map { Reading(usedPercent: $0.usedPercent, resetsAt: $0.resetsAt?.wholeSeconds) }
    }

    /// The reading of a window by its ID; the history keeps only these two.
    func reading(for windowID: String) -> Reading? {
        switch windowID {
        case "session": session
        case "weekly": weekly
        default: nil
        }
    }

    /// Both readings belong to the same windows as the other sample's.
    func isInSameWindows(as other: UsageSample) -> Bool {
        Reading.isSameWindow(session, other.session) && Reading.isSameWindow(weekly, other.weekly)
    }

    /// Nothing changed but the time.
    func hasSameReadings(as other: UsageSample) -> Bool {
        session?.usedPercent == other.session?.usedPercent
            && weekly?.usedPercent == other.weekly?.usedPercent
            && isInSameWindows(as: other)
    }
}

extension UsageSample.Reading {
    /// The reset time moves by a second or so from one request to the next,
    /// while windows are hours apart.
    static let resetTolerance: TimeInterval = 5 * 60

    /// Whether the reading belongs to the window that resets at `date`.
    func isInWindow(resettingAt date: Date) -> Bool {
        guard let resetsAt else { return false }
        return abs(resetsAt.timeIntervalSince(date)) <= Self.resetTolerance
    }

    /// Two readings of the same window, or no reading on either side.
    static func isSameWindow(_ first: Self?, _ second: Self?) -> Bool {
        switch (first, second) {
        case (nil, nil):
            true
        case let (first?, second?):
            switch (first.resetsAt, second.resetsAt) {
            case (nil, nil): true
            case let (lhs?, rhs?): abs(lhs.timeIntervalSince(rhs)) <= resetTolerance
            default: false
            }
        default:
            false
        }
    }
}

private extension Date {
    /// Rounded down, so a sample never lies ahead of the clock that recorded it.
    var wholeSeconds: Date {
        Date(timeIntervalSinceReferenceDate: timeIntervalSinceReferenceDate.rounded(.down))
    }
}

/// The session and weekly usage of the last days, for the forecast in the
/// popover, the forecast notification and the history chart. Keeps one
/// sample per successful request: an unchanged reading only moves the end of
/// a pause, and older samples are thinned out, so eight days stay at a few
/// kilobytes in the user defaults.
@MainActor
@Observable
final class UsageHistory {
    /// Oldest first.
    private(set) var samples: [UsageSample] = []

    @ObservationIgnored private let defaults: UserDefaults?
    private static let key = "usageHistory"

    /// The weekly window and a day before it, so the chart of the last seven
    /// days starts with the end of the previous week.
    static let retention: TimeInterval = 8 * 86_400

    /// - Parameter defaults: Where the history is kept; nil keeps it in
    ///   memory only.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        // A few kilobytes, read once at launch.
        if let data = defaults?.data(forKey: Self.key),
           let stored = try? JSONDecoder().decode([UsageSample].self, from: data) {
            samples = stored.sorted { $0.date < $1.date }
        }
    }

    /// Adds the reading of a request that succeeded at `date`.
    func record(_ snapshot: UsageSnapshot, at date: Date) {
        let sample = UsageSample(snapshot: snapshot, date: date)
        guard sample.session != nil || sample.weekly != nil else { return }
        samples = Self.adding(sample, to: samples)
        defaults?.set(try? JSONEncoder().encode(samples), forKey: Self.key)
    }

    /// The samples belong to another account after a switch.
    func removeAll() {
        samples = []
        defaults?.removeObject(forKey: Self.key)
    }

    /// The forecast for the session or the weekly window.
    func forecast(for window: UsageWindowInfo, now: Date = .now) -> UsageForecast? {
        UsageForecast(window: window, samples: samples, now: now)
    }

    /// The samples with `sample` added. A reading equal to the two before it
    /// only moves the end of that pause forward: a long pause takes two
    /// samples, and the forecast still sees that the usage stood still.
    /// Internal for tests.
    static func adding(_ sample: UsageSample, to samples: [UsageSample]) -> [UsageSample] {
        // After the clock was set back, what lies ahead of it can't stay.
        var result = samples.filter { $0.date < sample.date }
        if result.count >= 2, sample.hasSameReadings(as: result[result.count - 1]),
           result[result.count - 1].hasSameReadings(as: result[result.count - 2]) {
            result[result.count - 1] = sample
        } else {
            result.append(sample)
        }
        return thinned(result, now: sample.date)
    }

    /// Every sample of the last six hours, which hold the session window of
    /// the forecast; one per ten minutes up to a day, which is plenty for
    /// the chart; one per hour beyond, for the weekly window. The first and
    /// the last sample of a window and the start of a pause always stay, so
    /// resets, peaks and pauses keep their place. Internal for tests.
    static func thinned(_ samples: [UsageSample], now: Date) -> [UsageSample] {
        var kept: [UsageSample] = []
        kept.reserveCapacity(samples.count)
        for (index, sample) in samples.enumerated() {
            let age = now.timeIntervalSince(sample.date)
            guard age <= retention else { continue }
            let next = samples.indices.contains(index + 1) ? samples[index + 1] : nil
            let isTurn = next.map { $0.hasSameReadings(as: sample) || !$0.isInSameWindows(as: sample) } ?? false
            if !isTurn, let previous = kept.last, sample.isInSameWindows(as: previous),
               sample.date.timeIntervalSince(previous.date) < spacing(forAge: age) {
                continue
            }
            kept.append(sample)
        }
        return kept
    }

    /// Internal for tests.
    static func spacing(forAge age: TimeInterval) -> TimeInterval {
        switch age {
        case ..<(6 * 3_600): 0
        case ..<(24 * 3_600): 10 * 60
        default: 60 * 60
        }
    }
}

extension UsageHistory {
    /// The app's history. Tests make their own.
    static let standard = UsageHistory(defaults: .standard)
}
