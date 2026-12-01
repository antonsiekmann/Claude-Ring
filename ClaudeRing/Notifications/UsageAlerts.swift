import Foundation

/// Tells once when a session's context window is nearly full, so people can
/// wrap up or compact before Claude Code compacts on its own. A session whose
/// context shrank well below again, because it was compacted, can be told
/// once more later.
struct ContextAlert {
    /// This far below the compaction point after a notification, the
    /// session counts as compacted.
    static let rearmMargin = 30

    struct Due: Equatable {
        let sessionID: String
        let percent: Int
    }

    private var announced: Set<String> = []
    private var isPrimed = false

    /// The sessions that just passed the mark, from their current contexts.
    /// The first call only takes note: sessions that were already that full
    /// when the app started don't get a notification at every launch.
    mutating func due(_ contexts: [String: SessionUsage.Context]) -> [Due] {
        var due: [Due] = []
        for (id, context) in contexts {
            if context.isAboutToCompact {
                if announced.insert(id).inserted, isPrimed {
                    due.append(Due(sessionID: id, percent: context.percent))
                }
            } else if context.percent < context.compactionPercent - Self.rearmMargin {
                announced.remove(id)
            }
        }
        announced.formIntersection(contexts.keys)
        isPrimed = true
        return due.sorted { $0.sessionID < $1.sessionID }
    }
}

/// Tells once a day when Claude Code's cost at API list prices passes the
/// daily budget set in the settings.
struct BudgetAlert {
    struct Alert: Equatable {
        let title: String
        let body: String
    }

    static let notificationID = "daily-budget"
    /// The day last announced, so the notification comes once a day, also
    /// across launches.
    static let announcedKey = "budgetAlertDay"

    static func alert(todayCost: Double, budget: Double?, now: Date, calendar: Calendar, defaults: UserDefaults) -> Alert? {
        guard let budget, budget > 0, todayCost >= budget else { return nil }
        let day = calendar.dateComponents([.year, .month, .day], from: now)
        let key = "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
        guard defaults.string(forKey: announcedKey) != key else { return nil }
        defaults.set(key, forKey: announcedKey)
        let cost = todayCost.formatted(.currency(code: "USD"))
        let limit = budget.formatted(.currency(code: "USD"))
        return Alert(
            title: String(localized: "Heute schon \(cost) zu API-Preisen"),
            body: String(localized: "Mehr als dein Tagesbudget von \(limit). Gezählt wird Claude Code auf diesem Mac.")
        )
    }
}

/// Tells once per week when Claude Code's cost at API list prices passes the
/// weekly budget set in the settings. The week is the weekly limit's window,
/// as in the token card's "Woche" row; `checkedWeek` says which week counts
/// while no reading of it is at hand.
struct WeeklyBudgetAlert {
    /// The span the cost is counted over.
    struct Week: Equatable {
        let start: Date
        /// The weekly limit's window; false for the last 7 days.
        let isLimitWindow: Bool
    }

    static let notificationID = "weekly-budget"
    /// When the budget was last announced. A week that holds this moment
    /// counts as announced, also across launches, whether it was counted as
    /// the limit's window or as the last 7 days; an early reset starts a
    /// new one.
    static let announcedKey = "weeklyBudgetAlertDate"

    /// The week as the token card counts it: from 7 days before the weekly
    /// reset while that lies ahead. A reset in the past is an outdated
    /// reading, so then it's the last 7 days.
    static func week(weeklyReset: Date?, now: Date) -> Week {
        if let weeklyReset, weeklyReset > now {
            return Week(start: weeklyReset.addingTimeInterval(-7 * 86_400), isLimitWindow: true)
        }
        return Week(start: now.addingTimeInterval(-7 * 86_400), isLimitWindow: false)
    }

    /// The week to check the budget against now, or nil to wait: while a
    /// weekly reset lies ahead, the limit's window. Without one, such as
    /// between a reset and the next reading while the screen is locked, the
    /// Mac sleeps or the app was quit across the reset, the week that began
    /// with the reset seen last (`WeeklyDigest.lastResetKey`), counted on in
    /// steps of 7 days after a longer time without a reading. The last 7 days
    /// would then mostly be the week before and could use up the new week's
    /// notification; they stand in only when no weekly reset was ever seen.
    static func checkedWeek(weeklyReset: Date?, lastReset: Date?, now: Date) -> Week? {
        if let weeklyReset, weeklyReset > now {
            return week(weeklyReset: weeklyReset, now: now)
        }
        guard let lastReset else { return week(weeklyReset: nil, now: now) }
        // No reset ahead in the reading, although the one seen last still is:
        // the limit started over early and its new week is still unused, or
        // another account wasn't read yet. Its week would be the one before.
        guard lastReset <= now else { return nil }
        let length: TimeInterval = 7 * 86_400
        let passed = (now.timeIntervalSince(lastReset) / length).rounded(.down)
        return Week(start: lastReset.addingTimeInterval(passed * length), isLimitWindow: true)
    }

    /// Call only while the notification can go out: the week counts as
    /// announced from here on.
    static func alert(cost: Double, budget: Double?, week: Week, now: Date, defaults: UserDefaults) -> BudgetAlert.Alert? {
        guard let budget, budget > 0, cost >= budget else { return nil }
        if let announced = defaults.object(forKey: announcedKey) as? Date, announced >= week.start {
            return nil
        }
        defaults.set(now, forKey: announcedKey)
        let spent = cost.formatted(.currency(code: "USD"))
        let limit = budget.formatted(.currency(code: "USD"))
        return BudgetAlert.Alert(
            title: week.isLimitWindow
                ? String(localized: "Diese Woche schon \(spent) zu API-Preisen")
                : String(localized: "In den letzten 7 Tagen schon \(spent) zu API-Preisen"),
            body: String(localized: "Mehr als dein Wochenbudget von \(limit). Gezählt wird Claude Code auf diesem Mac.")
        )
    }
}

/// After the weekly limit started over: a short look back at the week that
/// ended, with the highest weekly usage the history saw, and Claude Code's
/// tokens and cost at API prices in that week.
struct WeeklyDigest {
    struct Summary: Equatable {
        /// The week's end: the reset of the weekly limit.
        let end: Date
        let peakPercent: Int?
        let tokens: Int
        let cost: Double
    }

    static let notificationID = "weekly-digest"
    /// The end of the week last reported, so each week comes once.
    static let reportedKey = "weeklyDigestEnd"
    /// The end of the week that ended last, until its summary went out: a
    /// pause, the quiet hours or missing permission keep it for later.
    static let pendingKey = "weeklyDigestPending"
    /// The weekly reset seen last, so a week that ended while the app wasn't
    /// running is still reported at the next launch within `maximumDelay`.
    static let lastResetKey = "weeklyDigestLastReset"
    /// Until the next week ends, as 1.3.0 reported a week at the next launch;
    /// later, the next week's summary takes its place.
    static let maximumDelay: TimeInterval = 7 * 86_400

    /// Call with every new weekly reset time. Keeps the end of a week that
    /// just ended and wasn't reported yet for `due`, and returns it.
    @discardableResult
    static func endedWeek(newReset: Date?, now: Date = .now, defaults: UserDefaults) -> Date? {
        guard let newReset else { return nil }
        let previous = defaults.object(forKey: lastResetKey) as? Date
        // Always, as the weekly budget counts from it.
        defaults.set(newReset, forKey: lastResetKey)
        // The same window reports times a few seconds apart.
        guard let previous, newReset.timeIntervalSince(previous) > 86_400, previous <= now,
              !isReported(previous, defaults: defaults)
        else { return nil }
        defaults.set(previous, forKey: pendingKey)
        return previous
    }

    /// The end of the week that ended last, once, while that was at most a
    /// week ago; nil otherwise.
    ///
    /// Call only while the notification can go out: the week counts as
    /// reported from here on.
    static func due(now: Date, defaults: UserDefaults) -> Date? {
        guard let end = defaults.object(forKey: pendingKey) as? Date, end <= now,
              now.timeIntervalSince(end) <= maximumDelay, !isReported(end, defaults: defaults)
        else { return nil }
        defaults.set(end, forKey: reportedKey)
        return end
    }

    private static func isReported(_ end: Date, defaults: UserDefaults) -> Bool {
        guard let reported = defaults.object(forKey: reportedKey) as? Date else { return false }
        return abs(reported.timeIntervalSince(end)) <= UsageSample.Reading.resetTolerance
    }

    /// The summary of the week that ended at `end`.
    static func summary(end: Date, samples: [UsageSample], records: [TokenUsageRecord]) -> Summary {
        let start = end.addingTimeInterval(-7 * 86_400)
        let peak = samples.compactMap(\.weekly)
            .filter { reading in
                reading.resetsAt.map { abs($0.timeIntervalSince(end)) <= UsageSample.Reading.resetTolerance } ?? false
            }
            .map(\.usedPercent)
            .max()
        let totals = TokenUsageTotals(records: records.filter { $0.date >= start && $0.date < end })
        return Summary(end: end, peakPercent: peak.map { Int($0.rounded()) }, tokens: totals.counts.total, cost: totals.cost)
    }

    static func text(for summary: Summary) -> (title: String, body: String) {
        let cost = summary.cost.formatted(.currency(code: "USD"))
        let tokens = summary.tokens.formatted(.number.notation(.compactName))
        var parts = [String(localized: "\(cost) zu API-Preisen, \(tokens) Tokens")]
        if let peak = summary.peakPercent {
            parts.append(String(localized: "Wochenlimit höchstens zu \(peak) % genutzt"))
        }
        return (String(localized: "Deine Woche mit Claude Code"), parts.joined(separator: " · "))
    }
}
