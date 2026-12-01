import Foundation

/// How close each of the last weeks came to the weekly limit, for the
/// statistics: the weeks Claude Ring recorded at their reset, the running
/// one so far from the usage history, and a place without a value for each
/// week in between that it didn't record, so a gap doesn't pass for a quiet
/// week. Pure, so it is easy to test.
struct WeeklyLimitPerWeek: Equatable, Sendable {
    /// One week of the weekly limit, up to its reset.
    struct Week: Equatable, Sendable, Identifiable {
        /// The reset that ends it; for a week not recorded, about when it ended.
        let end: Date
        /// The highest weekly usage in percent; nil for a week Claude Ring
        /// didn't record.
        let peak: Double?
        /// Whether the weekly limit was used up in it.
        var reachedLimit = false
        /// The week still running, with its peak so far.
        var isRunning = false
        /// The plan of the week's days; nil if unknown.
        var planName: String?
        /// False when Claude Ring didn't see the week's last hours: its peak
        /// is then only what it reached at least.
        var isSeenToTheEnd = true
        /// The plan changed during the week.
        var hasMixedPlans = false

        var id: Date { end }

        /// Recorded and over.
        var isComplete: Bool { peak != nil && !isRunning }

        /// Whether the peak is only what the week reached at least: its last
        /// hours went unseen. A used-up limit can't have been more.
        var isAtLeast: Bool { !isSeenToTheEnd && !reachedLimit }
    }

    /// A quarter of a year.
    static let limit = 12
    /// The weekly limit's window.
    static let weekLength: TimeInterval = 7 * 86_400

    /// Oldest first; the running week, if known, is the last.
    let weeks: [Week]

    /// - Parameters:
    ///   - recorded: The ended weeks the store keeps, in any order.
    ///   - samples: The usage history, for the running week.
    ///   - now: Weeks ending later haven't ended yet.
    ///   - limit: How many weeks at most, the latest.
    ///   - planSince: When the current plan was first seen, for the running week.
    init(recorded: [WeeklyPeakStore.Week], samples: [UsageSample], now: Date = .now, limit: Int = Self.limit,
         planSince: Date? = nil) {
        var newestFirst: [Week] = []
        if let running = WeeklyPeakStore.runningWeek(in: samples, now: now, planSince: planSince) {
            newestFirst.append(Week(end: running.end, peak: running.peak, reachedLimit: running.reachedLimit, isRunning: true))
        }
        for week in recorded.filter({ $0.end <= now }).sorted(by: { $0.end > $1.end }) {
            if let newer = newestFirst.last {
                // Weeks follow each other at their resets; a week Claude Ring
                // didn't see at all leaves a gap of a whole week. An early
                // reset brings the next one closer, which isn't a gap.
                let missing = Int((newer.end.timeIntervalSince(week.end) / Self.weekLength).rounded()) - 1
                for index in stride(from: 1, through: missing, by: 1) where newestFirst.count < limit {
                    newestFirst.append(Week(end: newer.end.addingTimeInterval(-Double(index) * Self.weekLength), peak: nil))
                }
            }
            guard newestFirst.count < limit else { break }
            newestFirst.append(Week(end: week.end, peak: week.peak, reachedLimit: week.reachedLimit, planName: week.planName,
                                    isSeenToTheEnd: week.isSeenToTheEnd, hasMixedPlans: week.hasMixedPlans))
        }
        weeks = newestFirst.reversed()
    }
}

/// A rough hint at another plan from the weekly limit alone, where the
/// complete weeks the statistics show clearly suggest one: a smaller plan
/// whose whole weekly limit each of them stayed within, or a larger one
/// after the limit was used up again and again. Weeks on another plan, or
/// with a change of plan, were measured against another limit and don't
/// count; a week whose last hours Claude Ring didn't see may have used more,
/// so it can't vouch for a smaller plan.
enum WeeklyLimitPlanHint: Equatable, Sendable {
    /// Every week stayed within the weekly limit of the smaller `plan`; the
    /// busiest used `highestPercent` of the current plan's.
    case smallerPlanWouldDo(SubscriptionPlan, highestPercent: Int)
    /// The weekly limit was used up in `reached` of the last `weeks` weeks;
    /// the larger `plan` has about `factor` times as much.
    case largerPlanHasMore(SubscriptionPlan, factor: Int, reached: Int, weeks: Int)

    /// Fewer weeks say too little.
    static let minimumWeeks = 4
    /// A single used-up week can be an exception.
    static let minimumReached = 2

    /// - Parameter planName: The current plan; other plans than Pro, Max 5x
    ///   and Max 20x, or none, give no hint.
    init?(perWeek: WeeklyLimitPerWeek, planName: String?) {
        guard let plan = SubscriptionPlan(planName: planName) else { return nil }
        // A week recorded without a known plan counts for the current one.
        let weeks = perWeek.weeks.filter { week in
            guard week.isComplete, !week.hasMixedPlans else { return false }
            return week.planName.map { SubscriptionPlan(planName: $0) == plan } ?? true
        }
        guard weeks.count >= Self.minimumWeeks else { return nil }
        // Rounded like the bars' values, so that the hint agrees with them.
        let highest = weeks.compactMap(\.peak).map { Int($0.rounded()) }.max() ?? 0
        let reached = weeks.filter(\.reachedLimit).count
        // The smaller plan's whole weekly limit is 25 % of Max 20x's for
        // Max 5x and 20 % of Max 5x's for Pro. Only weeks seen to their end
        // vouch for it: one seen in part may have used more than its bar
        // shows, and "höchstens" would no longer hold.
        if let smaller = plan.smaller, weeks.allSatisfy(\.isSeenToTheEnd),
           highest * plan.weeklyLimit < 100 * smaller.weeklyLimit {
            self = .smallerPlanWouldDo(smaller, highestPercent: highest)
        } else if let larger = plan.larger, reached >= Self.minimumReached {
            self = .largerPlanHasMore(larger, factor: larger.weeklyLimit / plan.weeklyLimit, reached: reached, weeks: weeks.count)
        } else {
            return nil
        }
    }

    /// The hint as a sentence for the statistics.
    var text: String {
        switch self {
        case let .smallerPlanWouldDo(plan, highestPercent):
            String(localized: "\(plan.name) hätte in diesen Wochen wohl gereicht: höchstens \(highestPercent) % deines Wochenlimits")
        case let .largerPlanHasMore(plan, factor, reached, weeks):
            String(localized: "Wochenlimit in \(reached) der letzten \(weeks) Wochen erreicht; \(plan.name) hat etwa das \(factor)-Fache")
        }
    }
}
