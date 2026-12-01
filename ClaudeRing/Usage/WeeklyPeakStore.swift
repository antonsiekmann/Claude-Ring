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
        /// A week whose last reading came longer than this before its reset
        /// may have used more after it: the Mac slept or was off while other
        /// devices went on.
        static let endGap: TimeInterval = 12 * 3_600

        /// The reset that ended it.
        var end: Date
        /// The highest weekly usage seen in it, in percent.
        var peak: Double
        /// Whether the weekly limit was used up in it.
        var reachedLimit: Bool
        /// The plan of the week's days, so that only weeks measured against
        /// the same limit are compared; nil if unknown.
        var planName: String?
        /// When its last weekly reading was taken; nil where that isn't
        /// known, which counts as seen to the end.
        var lastReading: Date?
        /// Whether the plan changed during the week, so that its readings
        /// were measured against two limits.
        var hasMixedPlans = false

        init(end: Date, peak: Double, planName: String? = nil, lastReading: Date? = nil) {
            self.end = end
            self.peak = peak
            reachedLimit = peak >= Self.usedUpPercent
            self.planName = planName
            self.lastReading = lastReading
        }

        /// Whether Claude Ring saw the week up to shortly before its reset;
        /// otherwise its peak is only what it reached at least.
        var isSeenToTheEnd: Bool {
            lastReading.map { end.timeIntervalSince($0) <= Self.endGap } ?? true
        }

        private enum CodingKeys: String, CodingKey {
            case end, peak, reachedLimit, planName, lastReading, hasMixedPlans
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            end = try container.decode(Date.self, forKey: .end)
            peak = try container.decode(Double.self, forKey: .peak)
            reachedLimit = try container.decode(Bool.self, forKey: .reachedLimit)
            planName = try container.decodeIfPresent(String.self, forKey: .planName)
            lastReading = try container.decodeIfPresent(Date.self, forKey: .lastReading)
            hasMixedPlans = try container.decodeIfPresent(Bool.self, forKey: .hasMixedPlans) ?? false
        }
    }

    /// A plan the app showed from `since` on.
    struct PlanSighting: Codable, Equatable, Sendable {
        var planName: String
        var since: Date
    }

    /// Oldest first, each week once.
    private(set) var weeks: [Week] = []
    /// Each plan the app showed, from when it first did, oldest first: the
    /// plan when a week is recorded can be newer than that of its days.
    private(set) var plans: [PlanSighting] = []

    /// When the plan shown now replaced another; readings before that were
    /// measured against another limit. Nil before any change: the first
    /// plan seen was noted at a launch, not when it began.
    var currentPlanSince: Date? { plans.count > 1 ? plans.last?.since : nil }

    /// Plenty for the changes of a year.
    static let keptPlans = 20

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "weekly-peaks")

    /// A year and a week, so that a year of weeks can be looked back on.
    static let retention: TimeInterval = 53 * 7 * 86_400

    static let standard = WeeklyPeakStore(fileURL: AppEnvironment.isRunningTests
        ? nil : HookInstaller.Paths.standard.appSupport.appending(path: "weekly-peaks.json"))

    private struct Stored: Codable {
        var weeks: [Week]
        var plans: [PlanSighting]?
    }

    /// - Parameter fileURL: Where the weeks are kept; nil keeps them in
    ///   memory only. A missing or unreadable file starts empty, and the
    ///   next week recorded replaces it.
    init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            weeks = stored.weeks.sorted { $0.end < $1.end }
            plans = (stored.plans ?? []).sorted { $0.since < $1.since }
        }
    }

    /// Notes the plan the app shows; one other than the last starts `now`.
    /// An unknown plan, as while signed out, changes nothing.
    func notePlan(_ planName: String?, now: Date = .now) {
        guard let planName, plans.last?.planName != planName else { return }
        plans.append(PlanSighting(planName: planName, since: now))
        if plans.count > Self.keptPlans {
            plans.removeFirst(plans.count - Self.keptPlans)
        }
        save()
    }

    /// The plan of the days in `window`, and whether it changed during them.
    /// Nil for a window before the first plan seen.
    nonisolated static func plan(during window: Range<Date>, in plans: [PlanSighting]) -> (name: String?, isMixed: Bool) {
        let atStart = plans.last { $0.since <= window.lowerBound }?.planName
        let changes = plans.filter { window.contains($0.since) && $0.since > window.lowerBound }.map(\.planName)
        let names = Set([atStart].compactMap { $0 } + changes)
        return (atStart ?? changes.first, names.count > 1)
    }

    /// Takes in every week of the history whose reset has passed by `now`.
    /// A week known already stays a single one, with its highest value; one
    /// older than `retention` is forgotten.
    func recordEndedWeeks(in samples: [UsageSample], planName: String?, now: Date = .now) {
        notePlan(planName, now: now)
        var changed = false
        for var week in Self.endedWeeks(in: samples, now: now) {
            // The plan of the week's days; one before the first plan seen
            // gets the current one.
            let plan = Self.plan(during: week.end.addingTimeInterval(-WeeklyLimitPerWeek.weekLength)..<week.end, in: plans)
            week.planName = plan.name ?? planName
            week.hasMixedPlans = plan.isMixed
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
        plans = []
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
        return ends.compactMap { end in
            let readings = samples.filter { $0.weekly?.isInWindow(resettingAt: end) == true }
            guard let peak = readings.compactMap(\.weekly?.usedPercent).max() else { return nil }
            return Week(end: end, peak: peak, lastReading: readings.map(\.date).max())
        }
    }

    /// The week still running, so far: that of the newest weekly reading,
    /// while its reset lies ahead. Nil without one, as before the first
    /// reading after a reset or in a week without any use, which has no
    /// reset time yet. After a change of plan at `planSince`, only the
    /// readings from then on: the earlier ones were measured against the
    /// other plan's limit.
    nonisolated static func runningWeek(in samples: [UsageSample], now: Date, planSince: Date? = nil) -> Week? {
        let past = samples.filter { $0.date <= now }
        guard let latest = past.filter({ $0.weekly != nil }).max(by: { $0.date < $1.date })?.weekly,
              let end = latest.resetsAt, end > now
        else { return nil }
        let measured = planSince.map { since in past.filter { $0.date >= since } } ?? past
        return peak(endingAt: end, in: measured).map { Week(end: end, peak: $0) }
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
            known.lastReading = [known.lastReading, week.lastReading].compactMap { $0 }.max()
            known.hasMixedPlans = known.hasMixedPlans || week.hasMixedPlans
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
            try JSONEncoder().encode(Stored(weeks: weeks, plans: plans)).write(to: fileURL, options: .atomic)
        } catch {
            logger.error("Could not save the weekly peaks: \(error.localizedDescription, privacy: .public)")
        }
    }
}
