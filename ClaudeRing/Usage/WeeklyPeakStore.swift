import Foundation
import Observation
import OSLog

/// How close each week came to the weekly limit, kept for about a year
/// where the usage history holds eight days: for every week that ended, its
/// reset, the highest weekly usage the history saw in it, whether the limit
/// was used up, and the plan at the time. Filled from the history whenever
/// the weekly reset changes, so a week that ended while Claude Ring wasn't
/// running still counts as long as the history has its readings.
@MainActor
@Observable
final class WeeklyPeakStore {
    /// One week of the weekly limit, up to its reset.
    struct Week: Codable, Equatable, Sendable {
        /// From here a reading rounds to 100 %, like the session limit's
        /// hits in the statistics.
        static let usedUpPercent = 99.5

        /// The reset that ended it.
        var end: Date
        /// The highest weekly usage seen in it, in percent.
        var peak: Double
        /// Whether the weekly limit was used up in it.
        var reachedLimit: Bool
        /// The plan when the week was recorded, so that only weeks measured
        /// against the same limit are compared; nil if unknown.
        var planName: String?

        init(end: Date, peak: Double, planName: String? = nil) {
            self.end = end
            self.peak = peak
            reachedLimit = peak >= Self.usedUpPercent
            self.planName = planName
        }
    }

    /// Oldest first, each week once.
    private(set) var weeks: [Week] = []

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "weekly-peaks")

    /// A year and a week, so that a year of weeks can be looked back on.
    static let retention: TimeInterval = 53 * 7 * 86_400

    static let standard = WeeklyPeakStore(fileURL: AppEnvironment.isRunningTests
        ? nil : HookInstaller.Paths.standard.appSupport.appending(path: "weekly-peaks.json"))

    private struct Stored: Codable {
        var weeks: [Week]
    }

    /// - Parameter fileURL: Where the weeks are kept; nil keeps them in
    ///   memory only. A missing or unreadable file starts empty, and the
    ///   next week recorded replaces it.
    init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            weeks = stored.weeks.sorted { $0.end < $1.end }
        }
    }

    /// Takes in every week of the history whose reset has passed by `now`.
    /// A week known already stays a single one, with its highest value; one
    /// older than `retention` is forgotten.
    func recordEndedWeeks(in samples: [UsageSample], planName: String?, now: Date = .now) {
        var changed = false
        for var week in Self.endedWeeks(in: samples, now: now) {
            week.planName = planName
            if record(week) {
                changed = true
            }
        }
        let oldest = now.addingTimeInterval(-Self.retention)
        if weeks.contains(where: { $0.end < oldest }) {
            weeks.removeAll { $0.end < oldest }
            changed = true
        }
        if changed {
            save()
        }
    }

    /// Forgets every week and deletes the file; nothing else in its folder
    /// changes (the hook script lives there too).
    func removeAll() {
        weeks = []
        guard let fileURL else { return }
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Nothing was recorded yet.
        } catch {
            logger.error("Could not delete the weekly peaks: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The weeks of the samples whose reset has passed by `now`, oldest
    /// first, each with the highest weekly usage of its readings.
    nonisolated static func endedWeeks(in samples: [UsageSample], now: Date) -> [Week] {
        var ends: [Date] = []
        // The readings of one week carry reset times a few seconds apart.
        for reset in samples.compactMap(\.weekly?.resetsAt).sorted() where reset <= now {
            if let last = ends.last, reset.timeIntervalSince(last) <= UsageSample.Reading.resetTolerance { continue }
            ends.append(reset)
        }
        return ends.compactMap { end in peak(endingAt: end, in: samples).map { Week(end: end, peak: $0) } }
    }

    /// The week still running, so far: that of the newest weekly reading,
    /// while its reset lies ahead. Nil without one, as before the first
    /// reading after a reset or in a week without any use, which has no
    /// reset time yet.
    nonisolated static func runningWeek(in samples: [UsageSample], now: Date) -> Week? {
        let past = samples.filter { $0.date <= now }
        guard let latest = past.filter({ $0.weekly != nil }).max(by: { $0.date < $1.date })?.weekly,
              let end = latest.resetsAt, end > now
        else { return nil }
        return peak(endingAt: end, in: past).map { Week(end: end, peak: $0) }
    }

    /// The highest usage of the weekly readings that belong to the week
    /// ending at `end`.
    nonisolated static func peak(endingAt end: Date, in samples: [UsageSample]) -> Double? {
        samples.compactMap(\.weekly).filter { $0.isInWindow(resettingAt: end) }.map(\.usedPercent).max()
    }

    /// Adds the week, or raises the one with the same reset to its values.
    /// Returns whether anything changed.
    private func record(_ week: Week) -> Bool {
        if let index = weeks.firstIndex(where: { abs($0.end.timeIntervalSince(week.end)) <= UsageSample.Reading.resetTolerance }) {
            var known = weeks[index]
            known.peak = max(known.peak, week.peak)
            known.reachedLimit = known.reachedLimit || week.reachedLimit
            known.planName = known.planName ?? week.planName
            guard known != weeks[index] else { return false }
            weeks[index] = known
            return true
        }
        weeks.insert(week, at: weeks.firstIndex { $0.end > week.end } ?? weeks.endIndex)
        return true
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Stored(weeks: weeks)).write(to: fileURL, options: .atomic)
        } catch {
            logger.error("Could not save the weekly peaks: \(error.localizedDescription, privacy: .public)")
        }
    }
}
