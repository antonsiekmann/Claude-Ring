import Foundation

/// Tells once when a running Claude Code session has cost more than the
/// amount from the settings at API list prices, subagents included.
///
/// Only running sessions are watched: the notification is there to step in
/// while that still helps, such as to stop or compact a session that runs
/// up costs, and a click brings its terminal forward. A session that passed
/// the amount with its last answers and ended before the next scan is done
/// with; the statistics show what it cost. Watching every session of the
/// transcripts' 30 days would also bring up old sessions as soon as the
/// setting is switched on.
///
/// The announced sessions are kept in the defaults instead of being noted
/// at launch like `ContextAlert` does: a relaunch, such as after an update,
/// doesn't repeat them, and a session that passed the amount while the app
/// wasn't running is still told while it runs.
enum SessionCostAlert {
    /// A session that just passed the amount, with what it cost so far.
    struct Due: Equatable {
        let sessionID: String
        let cost: Double
    }

    /// Followed by the session's id: each session has a notification of its own.
    static let notificationPrefix = "session-cost-"
    /// The announced sessions, each with the amount it passed and its cost then.
    static let announcedKey = "sessionCostAlertAnnounced"
    /// How many announcements are kept, the newest first; far more than
    /// sessions run at the same time.
    static let rememberedCount = 200

    private struct Announcement: Codable {
        let amount: Double
        /// What the session had cost then: an amount raised to no more than
        /// that is no news about it.
        let cost: Double
        let date: Date
    }

    /// The sessions in `costs` (US dollars by session id) that passed
    /// `amount` and weren't told at that amount or a higher one, or with a
    /// cost of at least that much, yet. After the amount was raised above what
    /// a session had cost when it was told, it can pass it anew; a lowered
    /// amount doesn't tell a session again.
    ///
    /// Call only while the notification can go out: the sessions returned
    /// count as announced from here on.
    static func due(costs: [String: Double], amount: Double?, now: Date, defaults: UserDefaults) -> [Due] {
        guard let amount, amount > 0 else { return [] }
        var announced = load(from: defaults)
        var due: [Due] = []
        for (id, cost) in costs where cost >= amount {
            if let previous = announced[id], max(previous.amount, previous.cost) >= amount { continue }
            announced[id] = Announcement(amount: amount, cost: cost, date: now)
            due.append(Due(sessionID: id, cost: cost))
        }
        guard !due.isEmpty else { return [] }
        save(announced, to: defaults)
        return due.sorted { $0.sessionID < $1.sessionID }
    }

    private static func load(from defaults: UserDefaults) -> [String: Announcement] {
        guard let data = defaults.data(forKey: announcedKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Announcement].self, from: data)) ?? [:]
    }

    /// Only the newest announcements, so the list doesn't grow with every
    /// expensive session for good.
    private static func save(_ announced: [String: Announcement], to defaults: UserDefaults) {
        let newest = announced
            .sorted { $0.value.date != $1.value.date ? $0.value.date > $1.value.date : $0.key < $1.key }
            .prefix(rememberedCount)
        let kept = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        defaults.set(try? JSONEncoder().encode(kept), forKey: announcedKey)
    }
}
