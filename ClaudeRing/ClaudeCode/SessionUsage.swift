import Foundation

/// What one Claude Code session has used so far, added up from the answers
/// in its transcripts. Subagents count towards the tokens and the cost, but
/// not towards the context: each of them has a context of its own.
struct SessionUsage: Equatable, Sendable {
    var counts = TokenCounts()
    /// US dollars at API list prices.
    var cost = 0.0
    /// Some answers came from models whose prices were estimated.
    var includesEstimates = false
    /// The main conversation's context at its latest answer; nil before the
    /// first one.
    var context: Context?

    /// How full the context window was at one answer.
    struct Context: Equatable, Sendable {
        /// What the request sent, which is everything in the context then.
        var tokens: Int
        /// How many tokens fit into the window.
        var window: Int
        var model: String
        var date: Date

        /// From here on, Claude Code will compact the conversation soon.
        static let nearlyFullPercent = 80

        /// Rounded as shown, so the color changes together with the number.
        var percent: Int {
            min(100, Int((Double(tokens) / Double(max(window, 1)) * 100).rounded()))
        }

        var isNearlyFull: Bool { percent >= Self.nearlyFullPercent }
    }

    /// Adds one answer of the session.
    mutating func add(_ record: TokenUsageRecord) {
        counts += record.counts
        cost += record.cost
        includesEstimates = includesEstimates || record.isEstimate
        // An answer without a prompt, such as a lone web search, says nothing
        // about the context.
        guard !record.isSidechain, record.promptTokens > 0 else { return }
        if let context, context.date > record.date { return }
        context = Context(tokens: record.promptTokens, window: Self.window(for: record), model: record.model, date: record.date)
    }

    /// The model's context window. A longer prompt means the session runs
    /// with the 1M-token context that some models offer as an option, which
    /// the model id in the transcript doesn't show.
    static func window(for record: TokenUsageRecord) -> Int {
        let window = APIPricing.contextWindow(for: record.model)
        return record.promptTokens > window ? max(window, 1_000_000) : window
    }

    /// The usage of each session in `sessionIDs` that has answers.
    static func bySession(_ records: some Sequence<TokenUsageRecord>, sessionIDs: Set<String>) -> [String: SessionUsage] {
        var usage: [String: SessionUsage] = [:]
        guard !sessionIDs.isEmpty else { return usage }
        for record in records {
            guard let id = record.sessionID, sessionIDs.contains(id) else { continue }
            usage[id, default: SessionUsage()].add(record)
        }
        return usage
    }
}

/// Keeps the sessions' usage between redraws of the popover. The token store
/// holds the answers of 30 days, and the sessions card redraws with every
/// hook event; adding up again is only needed after a scan or when other
/// sessions run.
@MainActor
final class SessionUsageCache {
    private struct Key: Equatable {
        var scan: Date
        var sessionIDs: Set<String>
    }

    private var key: Key?
    private var usage: [String: SessionUsage] = [:]

    /// Empty until the transcripts were read once.
    func usage(of sessionIDs: Set<String>, in store: TokenUsageStore) -> [String: SessionUsage] {
        guard let scan = store.lastScan else { return [:] }
        let key = Key(scan: scan, sessionIDs: sessionIDs)
        if key != self.key {
            usage = SessionUsage.bySession(store.records, sessionIDs: sessionIDs)
            self.key = key
        }
        return usage
    }
}
