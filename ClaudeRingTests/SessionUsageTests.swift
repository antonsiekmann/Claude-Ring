import Foundation
import Synchronization
import Testing
@testable import ClaudeRing

private let now = Date(timeIntervalSince1970: 1_796_000_000)

private func record(
    _ session: String?, minutesAgo: Double = 1, model: String = "claude-opus-5-5", prompt: Int = 1_000,
    cost: Double = 1, isSidechain: Bool = false, isEstimate: Bool = false
) -> TokenUsageRecord {
    TokenUsageRecord(
        date: now.addingTimeInterval(-minutesAgo * 60), model: model,
        counts: TokenCounts(input: prompt / 4, output: 100, cacheWrite5m: prompt / 4, cacheRead: prompt - 2 * (prompt / 4)),
        cost: cost, isEstimate: isEstimate, sessionID: session, isSidechain: isSidechain
    )
}

struct SessionUsageTests {
    @Test func `Adds up the answers of each session, subagents included`() {
        let usage = SessionUsage.bySession([
            record("a", prompt: 1_000, cost: 1.5),
            record("a", prompt: 2_000, cost: 0.25, isSidechain: true),
            record("b", cost: 4),
            record("c", cost: 8),
            record(nil, cost: 16),
        ], sessionIDs: ["a", "b", "d"])

        #expect(Set(usage.keys) == ["a", "b"])
        #expect(usage["a"]?.cost == 1.75)
        #expect(usage["a"]?.counts.total == 3_200)
        #expect(usage["a"]?.counts.output == 200)
        #expect(usage["b"]?.cost == 4)
        #expect(SessionUsage.bySession([record("a")], sessionIDs: []).isEmpty)
    }

    /// Subagents have contexts of their own; the main conversation is what
    /// Claude Code compacts.
    @Test func `Takes the context from the latest answer of the main conversation`() throws {
        let usage = SessionUsage.bySession([
            record("a", minutesAgo: 2, prompt: 300_000),
            record("a", minutesAgo: 1, prompt: 900_000, isSidechain: true),
            // Out of order, and older than the one above.
            record("a", minutesAgo: 5, prompt: 100_000),
        ], sessionIDs: ["a"])

        let context = try #require(usage["a"]?.context)
        #expect(context.tokens == 300_000)
        #expect(context.window == 1_000_000)
        #expect(context.model == "claude-opus-5-5")
        #expect(context.percent == 30)
        #expect(!context.isNearlyFull)
    }

    @Test func `Measures the context against the model's window`() {
        let usage = SessionUsage.bySession([record("a", model: "claude-sonnet-4-5", prompt: 170_000)], sessionIDs: ["a"])

        #expect(usage["a"]?.context?.window == 200_000)
        #expect(usage["a"]?.context?.percent == 85)
        #expect(usage["a"]?.context?.isNearlyFull == true)
        #expect(usage["a"]?.context?.compactionPercent == 77)
    }

    /// The transcripts name the model without the 1M-token option, so a
    /// longer prompt is the only sign of it.
    @Test func `Assumes the 1M window for a prompt longer than the model's usual one`() {
        let usage = SessionUsage.bySession([record("a", model: "claude-sonnet-4-5", prompt: 450_000)], sessionIDs: ["a"])

        #expect(usage["a"]?.context?.window == 1_000_000)
        #expect(usage["a"]?.context?.percent == 45)
    }

    /// A million compacts at about 95 %, 200,000 tokens at about 77 %.
    @Test(arguments: [
        (1_000_000, 845_000, 85, true), (1_000_000, 844_999, 84, false), (1_000_000, 1_000_000, 100, true),
        (1_000_000, 1_300_000, 100, true), (200_000, 134_000, 67, true), (200_000, 132_000, 66, false),
    ])
    func `Counts a context as nearly full ten points before the compaction`(window: Int, tokens: Int, percent: Int, isNearlyFull: Bool) {
        let context = SessionUsage.Context(tokens: tokens, window: window, model: "claude-opus-5-5", date: now)

        #expect(context.percent == percent)
        #expect(context.isNearlyFull == isNearlyFull)
    }

    @Test func `Warns five points before the compaction`() {
        let big = { (tokens: Int) in SessionUsage.Context(tokens: tokens, window: 1_000_000, model: "claude-opus-5-5", date: now) }
        let small = { (tokens: Int) in SessionUsage.Context(tokens: tokens, window: 200_000, model: "claude-sonnet-4-5", date: now) }

        #expect(big(900_000).isAboutToCompact)
        #expect(!big(890_000).isAboutToCompact)
        #expect(small(144_000).isAboutToCompact)
        #expect(!small(142_000).isAboutToCompact)
    }

    @Test func `Has no context without a prompt of the main conversation`() {
        let usage = SessionUsage.bySession([
            record("a", cost: 1, isSidechain: true),
            // A lone web search sends no prompt.
            TokenUsageRecord(date: now, model: "claude-opus-5-5", counts: TokenCounts(), cost: 0.5, sessionID: "a"),
        ], sessionIDs: ["a"])

        #expect(usage["a"]?.cost == 1.5)
        #expect(usage["a"]?.context == nil)
    }

    /// It finds the session's transcript without a search; any answer
    /// tells, also a subagent's, whose transcripts lie in the same folder.
    @Test func `Keeps the folder of the session's transcripts`() {
        var subagent = record("a", minutesAgo: 2, isSidechain: true)
        subagent.projectKey = "-Users-me-app"

        let usage = SessionUsage.bySession([record("a", minutesAgo: 3), subagent, record("b")], sessionIDs: ["a", "b"])

        #expect(usage["a"]?.projectKey == "-Users-me-app")
        #expect(usage["b"] != nil)
        #expect(usage["b"]?.projectKey == nil)
    }

    @Test func `Notes estimated prices`() {
        let usage = SessionUsage.bySession([
            record("a"), record("a", model: "claude-opus-6", isEstimate: true), record("b"),
        ], sessionIDs: ["a", "b"])

        #expect(usage["a"]?.includesEstimates == true)
        #expect(usage["b"]?.includesEstimates == false)
    }
}

@MainActor
struct SessionUsageCacheTests {
    private let store = TokenUsageStore(directory: URL(filePath: "/nonexistent"))

    @Test func `Shows nothing before the transcripts were read`() {
        #expect(SessionUsageCache().usage(of: ["a"], in: store).isEmpty)
    }

    @Test func `Adds up again after a scan and for other sessions`() {
        let cache = SessionUsageCache()
        store.showPreview(records: [record("a", cost: 1), record("b", cost: 2)])
        #expect(cache.usage(of: ["a"], in: store).mapValues(\.cost) == ["a": 1])
        #expect(cache.usage(of: ["a", "b"], in: store).mapValues(\.cost) == ["a": 1, "b": 2])

        store.showPreview(records: [record("a", cost: 1), record("a", cost: 4)])
        #expect(cache.usage(of: ["a", "b"], in: store).mapValues(\.cost) == ["a": 5])
    }
}

/// The hook record's session id is what the transcripts carry too.
@MainActor
struct SessionIDTests {
    private struct AlwaysAlive: ProcessProbing {
        func isAlive(pid: Int32, recordedAt date: Date) -> Bool { true }
    }

    private let folder = TemporaryFolder("session-ids")

    @Test func `Keeps the session id of the hook record`() throws {
        let json = #"{"v":1,"pid":100,"event":"UserPromptSubmit","session":"0b7e5c1a-4f7e-4a59-9d55-2c1e4b6f9a10","cwd":"/Users/me/app"}"#
        try Data(json.utf8).write(to: folder.url.appending(path: "100-0b7e5c1a-4f7e-4a59-9d55-2c1e4b6f9a10.json"))
        let store = ClaudeSessionStore(directory: folder.url, processProbe: AlwaysAlive())
        store.reloadNow()

        #expect(store.sessions.map(\.sessionID) == ["0b7e5c1a-4f7e-4a59-9d55-2c1e4b6f9a10"])
    }
}

/// Clicking a session brings its terminal forward, but never an app that got
/// the pid of a session that ended meanwhile.
@MainActor
struct SessionHostTests {
    private final class RecordingProbe: ProcessProbing {
        private let calls = Mutex<[(pid: Int32, date: Date)]>([])

        var recorded: [(pid: Int32, date: Date)] { calls.withLock { $0 } }

        func isAlive(pid: Int32, recordedAt date: Date) -> Bool {
            calls.withLock { $0.append((pid, date)) }
            return false
        }
    }

    @Test func `Offers no app for a pid that a newer process got`() {
        let session = ClaudeSession(id: "1-s", pid: getpid(), projectName: "app", workingFolderName: nil,
                                    isBackground: false, activity: .waiting, since: now)
        let probe = RecordingProbe()

        #expect(HostApp.of(session, probe: probe) == nil)
        #expect(probe.recorded.map { $0.pid } == [getpid()])
        #expect(probe.recorded.map { $0.date } == [now])
    }
}
