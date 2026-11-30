import Foundation

/// Remembers the last successful usage data, so the app shows the last known
/// state right after launch and while the endpoint answers 429. Holds only
/// percentages, reset times and the plan name, never the token.
struct UsageSnapshotCache {
    struct Entry: Codable, Equatable {
        var snapshot: UsageSnapshot
        var fetchedAt: Date
    }

    private static let key = "lastUsage"
    private static let accountKey = "lastUsageAccount"
    let defaults: UserDefaults

    /// A fingerprint of the account the data and the usage history belong
    /// to: a hash, not the account's IDs.
    var account: String? {
        get { defaults.string(forKey: Self.accountKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.accountKey) }
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }

    func load() -> Entry? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    func save(_ snapshot: UsageSnapshot, fetchedAt: Date) {
        defaults.set(try? JSONEncoder().encode(Entry(snapshot: snapshot, fetchedAt: fetchedAt)), forKey: Self.key)
    }
}
