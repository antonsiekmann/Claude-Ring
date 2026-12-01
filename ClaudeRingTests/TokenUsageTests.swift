import Foundation
import Testing
@testable import ClaudeRing

// MARK: - Prices

struct APIPricingTests {
    @Test(arguments: [
        ("claude-opus-5-5", "claude-opus-5-5"),
        ("claude-haiku-4-5-20251001", "claude-haiku-4-5"),
        ("us.anthropic.claude-haiku-4-5-20251001-v1:0", "claude-haiku-4-5"),
        ("claude-opus-4-5@20251101", "claude-opus-4-5"),
        ("claude-opus-5-5[1m]", "claude-opus-5-5"),
        ("claude-sonnet-4-0", "claude-sonnet-4"),
        ("claude-opus-4-20250514", "claude-opus-4"),
        ("Claude-Fable-5-2", "claude-fable-5-2"),
    ])
    func `Reduces a logged model id to the model`(logged: String, expected: String) {
        #expect(APIPricing.canonicalID(logged) == expected)
    }

    @Test func `Knows the prices of the current models`() {
        let opus = APIPricing.pricing(for: "claude-opus-5-5")
        #expect(!opus.isEstimate)
        #expect(opus.pricing.standard == TokenRates(input: 4, output: 20, cacheWrite5m: 5, cacheWrite1h: 8, cacheRead: 0.2))
        #expect(opus.pricing.fast?.input == 8)

        let fable = APIPricing.pricing(for: "claude-fable-5-2").pricing
        #expect(fable.standard.cacheRead == 0.2)
        #expect(fable.fast?.output == 80)
        #expect(APIPricing.pricing(for: "claude-sonnet-5-5").pricing.standard.cacheRead == 0.1)
        #expect(APIPricing.pricing(for: "claude-sonnet-5").pricing.standard.cacheRead == 0.2)
        #expect(APIPricing.pricing(for: "claude-haiku-5-5").pricing.longPrompt?.threshold == 100_000)
        #expect(APIPricing.pricing(for: "claude-3-5-haiku-20241022").pricing.standard.input == 0.8)
        #expect(APIPricing.pricing(for: "claude-opus-4-1-20250805").pricing.standard.output == 75)
    }

    @Test func `Knows the context window of each model`() {
        #expect(APIPricing.contextWindow(for: "claude-opus-5-5") == 1_000_000)
        #expect(APIPricing.contextWindow(for: "claude-haiku-4-5-20251001") == 200_000)
        #expect(APIPricing.contextWindow(for: "claude-sonnet-4-5-20250929") == 200_000)
        #expect(APIPricing.contextWindow(for: "claude-fable-6") == 1_000_000)
    }

    @Test func `Estimates unknown models from their family`() {
        let future = APIPricing.pricing(for: "claude-opus-6")
        #expect(future.isEstimate)
        #expect(future.pricing == APIPricing.pricing(for: "claude-opus-5-5").pricing)

        let other = APIPricing.pricing(for: "some-gateway-model")
        #expect(other.isEstimate)
        #expect(other.pricing.standard.input == 5)
    }

    @Test(arguments: [
        ("claude-opus-5-5", "Opus 5.5"),
        ("claude-fable-5-2", "Fable 5.2"),
        ("claude-3-5-haiku-20241022", "Haiku 3.5"),
        ("claude-sonnet-4-20250514", "Sonnet 4"),
        ("claude-sonnet-5", "Sonnet 5"),
    ])
    func `Names models briefly`(id: String, expected: String) {
        #expect(APIPricing.displayName(for: id) == expected)
    }
}

// MARK: - Cost of an answer

struct TokenCostTests {
    private let opus = APIPricing.pricing(for: "claude-opus-5-5").pricing
    private let haiku = APIPricing.pricing(for: "claude-haiku-5-5").pricing

    private func usage(_ json: String) throws -> APIUsage {
        try JSONDecoder().decode(APIUsage.self, from: Data(json.utf8))
    }

    @Test func `Prices every kind of token at its own rate`() throws {
        let usage = try usage("""
        { "input_tokens": 1000000, "output_tokens": 1000000, "cache_read_input_tokens": 1000000,
          "cache_creation_input_tokens": 2000000,
          "cache_creation": { "ephemeral_1h_input_tokens": 1000000, "ephemeral_5m_input_tokens": 1000000 } }
        """)

        // 4 input + 20 output + 0.20 read + 8 one-hour write + 5 five-minute write
        #expect(abs(usage.cost(with: opus) - 37.2) < 1e-9)
        #expect(usage.counts == TokenCounts(input: 1_000_000, output: 1_000_000, cacheWrite5m: 1_000_000, cacheWrite1h: 1_000_000, cacheRead: 1_000_000))
    }

    @Test func `Prices cache writes without a split at the five-minute rate`() throws {
        let usage = try usage(#"{ "cache_creation_input_tokens": 1000000 }"#)

        #expect(abs(usage.cost(with: opus) - 5) < 1e-9)
        #expect(usage.counts.cacheWrite5m == 1_000_000)
    }

    @Test func `Uses the fast-mode rates for fast answers`() throws {
        let usage = try usage(#"{ "input_tokens": 1000000, "output_tokens": 1000000, "cache_read_input_tokens": 1000000, "speed": "fast" }"#)

        #expect(abs(usage.cost(with: opus) - (8 + 40 + 0.4)) < 1e-9)
    }

    @Test func `Charges more for US-only inference and adds web searches`() throws {
        let usage = try usage(#"{ "output_tokens": 1000000, "inference_geo": "us", "server_tool_use": { "web_search_requests": 3 } }"#)

        #expect(abs(usage.cost(with: opus) - (20 * 1.1 + 0.03)) < 1e-9)
    }

    @Test func `Prices long Haiku prompts at the higher rates`() throws {
        let short = try usage(#"{ "input_tokens": 100000, "output_tokens": 1000 }"#)
        let long = try usage(#"{ "input_tokens": 50000, "cache_read_input_tokens": 50001, "output_tokens": 1000 }"#)

        #expect(abs(short.cost(with: haiku) - (0.1 * 0.1 + 0.001 * 0.5)) < 1e-12)
        #expect(abs(long.cost(with: haiku) - (0.05 * 0.5 + 0.050001 * 0.05 + 0.001 * 2.5)) < 1e-12)
    }

    @Test func `Prices each sampling round of Haiku by its own prompt length`() throws {
        // Two rounds: the first short, the second over 100,000 prompt tokens.
        let usage = try usage("""
        { "input_tokens": 150000, "output_tokens": 2000,
          "iterations": [
            { "type": "message", "input_tokens": 40000, "output_tokens": 1000, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0 },
            { "type": "message", "input_tokens": 110000, "output_tokens": 1000, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0 }
          ] }
        """)

        let expected = (0.04 * 0.1 + 0.001 * 0.5) + (0.11 * 0.5 + 0.001 * 2.5)
        #expect(abs(usage.cost(with: haiku) - expected) < 1e-12)
    }

    @Test func `Keeps the tokens of the long rounds of an answer`() throws {
        let mixed = try usage("""
        { "input_tokens": 150000, "output_tokens": 2000,
          "iterations": [
            { "type": "message", "input_tokens": 40000, "output_tokens": 1000, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0 },
            { "type": "message", "input_tokens": 110000, "output_tokens": 1000, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0 }
          ] }
        """)
        // Two rounds of 60,000 each: the answer's 120,000 is no long prompt.
        let twoShort = try usage("""
        { "input_tokens": 2000, "cache_read_input_tokens": 118000, "output_tokens": 2000,
          "iterations": [
            { "type": "message", "input_tokens": 1000, "output_tokens": 1000, "cache_read_input_tokens": 59000, "cache_creation_input_tokens": 0 },
            { "type": "message", "input_tokens": 1000, "output_tokens": 1000, "cache_read_input_tokens": 59000, "cache_creation_input_tokens": 0 }
          ] }
        """)
        let single = try usage(#"{ "input_tokens": 120000, "output_tokens": 1000 }"#)

        #expect(mixed.longRoundCounts(above: 100_000) == TokenCounts(input: 110_000, output: 1_000))
        #expect(twoShort.longRoundCounts(above: 100_000) == TokenCounts())
        #expect(single.longRoundCounts(above: 100_000) == nil)

        // A single round falls back to the whole answer's prompt.
        let record = TokenUsageRecord(date: .now, model: "claude-haiku-5-5", counts: TokenCounts(input: 120_000), cost: 0)
        #expect(record.longPromptCounts == TokenCounts(input: 120_000))
    }

    @Test func `Prices the whole answer when its rounds don't add up`() throws {
        let usage = try usage("""
        { "input_tokens": 150000, "output_tokens": 2000,
          "iterations": [ { "type": "message", "input_tokens": 40000, "output_tokens": 1000, "cache_read_input_tokens": 0, "cache_creation_input_tokens": 0 } ] }
        """)

        #expect(abs(usage.cost(with: haiku) - (0.15 * 0.5 + 0.002 * 2.5)) < 1e-12)
    }

    @Test func `Reads fields of an unexpected type as missing`() throws {
        let usage = try usage(#"{ "input_tokens": "many", "output_tokens": 10, "cache_creation": 5, "iterations": "x" }"#)

        #expect(usage.counts == TokenCounts(input: 0, output: 10))
        #expect(usage.iterations == nil)
    }
}

// MARK: - Transcript lines

/// One answer line as Claude Code writes it, with a placeholder text. A
/// `branch` goes into `gitBranch` as it is, so it may be any JSON value.
private func answerLine(
    id: String, request: String = "req_1", model: String = "claude-opus-5-5", date: Date,
    input: Int = 10, output: Int = 20, cacheRead: Int = 0, cacheCreation: Int = 0, oneHour: Int = 0,
    session: String = "s1", cwd: String = "/Users/me/app/src", branch: String? = nil, sidechain: Bool = false
) -> String {
    let timestamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
    let branchField = branch.map { #""gitBranch":\#($0),"# } ?? ""
    return #"{"parentUuid":"p","isSidechain":\#(sidechain),"sessionId":"\#(session)","cwd":"\#(cwd)",\#(branchField)"type":"assistant","message":{"model":"\#(model)","id":"\#(id)","type":"message","role":"assistant","content":[{"type":"text","text":"some answer"}],"usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(cacheCreation),"cache_read_input_tokens":\#(cacheRead),"output_tokens":\#(output),"cache_creation":{"ephemeral_1h_input_tokens":\#(oneHour),"ephemeral_5m_input_tokens":\#(cacheCreation - oneHour)},"service_tier":"standard","inference_geo":"global","speed":"standard"}},"requestId":"\#(request)","timestamp":"\#(timestamp)","uuid":"u"}"#
}

struct TranscriptLineTests {
    private let date = Date(timeIntervalSince1970: 1_796_000_000)

    private func parse(_ line: String) -> TranscriptLine.Usage? {
        TranscriptLine.usage(from: Data(line.utf8), decoder: JSONDecoder())
    }

    @Test func `Reads the usage of an answer`() throws {
        let usage = try #require(parse(answerLine(id: "msg_1", date: date, input: 5, output: 7, cacheRead: 100, cacheCreation: 30, oneHour: 20)))

        #expect(usage.key == "msg_1:req_1")
        #expect(usage.record.model == "claude-opus-5-5")
        #expect(usage.record.date == date)
        #expect(usage.record.counts == TokenCounts(input: 5, output: 7, cacheWrite5m: 10, cacheWrite1h: 20, cacheRead: 100))
        #expect(!usage.record.isEstimate)
        #expect(usage.record.sessionID == "s1")
        #expect(usage.record.cwd == "/Users/me/app/src")
        #expect(!usage.record.isSidechain)
        #expect(usage.record.promptTokens == 135)
    }

    @Test func `Reads times with and without fractions or zone as UTC`() {
        let precise = TranscriptLine.parseDate("2026-11-30T15:05:40.197Z")?.timeIntervalSince1970 ?? 0
        #expect(abs(precise - 1_796_051_140.197) < 0.001)
        #expect(TranscriptLine.parseDate("2026-11-30T15:05:40Z") == Date(timeIntervalSince1970: 1_796_051_140))
        #expect(TranscriptLine.parseDate("2026-11-30T15:05:40") == Date(timeIntervalSince1970: 1_796_051_140))
        #expect(TranscriptLine.parseDate("gestern") == nil)
    }

    @Test func `Skips everything that isn't a priced answer`() {
        #expect(parse(#"{"type":"user","message":{"role":"user","content":"what does usage cost? assistant"},"timestamp":"2026-11-30T10:00:00Z"}"#) == nil)
        #expect(parse(answerLine(id: "msg_1", model: "<synthetic>", date: date)) == nil)
        #expect(parse(answerLine(id: "msg_1", date: date, input: 0, output: 0)) == nil)
        #expect(parse(#"{"type":"assistant","message":{"usage":"#) == nil)
        #expect(parse(#"{"type":"assistant","message":{"model":"claude-opus-5-5","usage":{"output_tokens":1}}}"#) == nil)
    }

    @Test func `Reads the git branch Claude Code saw`() throws {
        let usage = try #require(parse(answerLine(id: "msg_1", date: date, branch: #""feature/branch-costs""#)))

        #expect(usage.record.gitBranch == "feature/branch-costs")
    }

    /// Empty outside a repository and in older versions, missing before
    /// Claude Code wrote it, "HEAD" on a detached HEAD, and odd values.
    @Test(arguments: [#""""#, nil, #""HEAD""#, "null", "42"] as [String?])
    func `Reads no branch where Claude Code names none, and the answer all the same`(branch: String?) throws {
        let usage = try #require(parse(answerLine(id: "msg_1", date: date, output: 7, branch: branch)))

        #expect(usage.record.gitBranch == nil)
        #expect(usage.record.counts.output == 7)
        #expect(usage.record.sessionID == "s1")
    }

    /// The scanner, the store and their sorting each hold every answer of
    /// the last 32 days, often more than 100,000: a record stays small, and
    /// the tokens of long rounds, which few answers have, are kept apart.
    @Test func `Keeps a record small and the tokens of long rounds apart`() throws {
        #expect(MemoryLayout<TokenUsageRecord>.stride <= 160)

        // Haiku 5.5 in two rounds, the second over 100,000 prompt tokens.
        let rounds = #"[{"type":"message","input_tokens":40000,"output_tokens":1000,"cache_read_input_tokens":0,"cache_creation_input_tokens":0},{"type":"message","input_tokens":110000,"output_tokens":1000,"cache_read_input_tokens":0,"cache_creation_input_tokens":0}]"#
        let line = #"{"type":"assistant","sessionId":"s1","timestamp":"2026-11-30T00:53:20Z","requestId":"req_1","message":{"model":"claude-haiku-5-5","id":"msg_1","usage":{"input_tokens":150000,"output_tokens":2000,"iterations":\#(rounds)}}}"#
        let record = try #require(parse(line)).record
        let long = TokenCounts(input: 110_000, output: 1_000)

        #expect(record.longRoundCounts == long)
        #expect(record.longPromptCounts == long)
        // Priced again from the tokens kept, the answer costs what it cost.
        let period: Range<Date> = date.addingTimeInterval(-60)..<date.addingTimeInterval(60)
        let comparison = ModelComparison(records: [record], period: period, models: ["claude-haiku-5-5"])
        let haiku = try #require(comparison.alternatives.first)
        #expect(record.cost > 0)
        #expect(abs(haiku.difference) < 1e-12)
        // Records are equal by their tokens, wherever those are kept.
        var copy = record
        copy.longRoundCounts = TokenCounts(input: 110_000, output: 1_000)
        #expect(copy == record)
        copy.longRoundCounts = TokenCounts()
        #expect(copy != record)
        copy.longRoundCounts = nil
        #expect(copy.longPromptCounts == record.counts)
    }
}

// MARK: - Scanning the transcripts

struct TranscriptScannerTests {
    private let folder = TemporaryFolder("ClaudeRingTranscripts")
    private let now = Date.now

    private func write(_ lines: [String], to path: String, terminated: Bool = true) throws {
        let url = folder.url.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((lines.joined(separator: "\n") + (terminated ? "\n" : "")).utf8).write(to: url)
    }

    private func append(_ text: String, to path: String) throws {
        let handle = try FileHandle(forWritingTo: folder.url.appending(path: path))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    @Test func `Counts each answer once across sessions and subagents`() async throws {
        let answer = answerLine(id: "msg_1", date: now.addingTimeInterval(-60))
        // Claude Code repeats an answer per content block and in resumed sessions.
        try write([answer, answer, answerLine(id: "msg_2", date: now.addingTimeInterval(-30))], to: "-Users-me-app/s1.jsonl")
        try write([answer, answerLine(id: "msg_3", request: "req_3", date: now)], to: "-Users-me-app/s1/subagents/workflows/wf_1/agent-a.jsonl")

        let records = await TranscriptScanner(directory: folder.url).scan(since: now.addingTimeInterval(-86_400))

        #expect(records.count == 3)
        #expect(Set(records.compactMap(\.projectKey)) == ["-Users-me-app"])
        #expect(records.map(\.date) == records.map(\.date).sorted())
    }

    @Test func `Reads only what was appended, and a line only once it is complete`() async throws {
        let scanner = TranscriptScanner(directory: folder.url)
        try write([answerLine(id: "msg_1", date: now)], to: "p/s.jsonl")
        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 1)

        let second = answerLine(id: "msg_2", date: now)
        try append(String(second.prefix(40)), to: "p/s.jsonl")
        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 1)

        try append(String(second.dropFirst(40)) + "\n", to: "p/s.jsonl")
        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 2)
    }

    @Test func `Reads a replaced file again without counting twice`() async throws {
        let scanner = TranscriptScanner(directory: folder.url)
        try write([answerLine(id: "msg_1", date: now), answerLine(id: "msg_2", date: now)], to: "p/s.jsonl")
        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 2)

        try write([answerLine(id: "msg_3", date: now)], to: "p/s.jsonl")
        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 3)
    }

    @Test func `Keeps only answers within the period`() async throws {
        try write([answerLine(id: "old", date: now.addingTimeInterval(-7_200)), answerLine(id: "new", date: now)], to: "p/s.jsonl")
        try write([answerLine(id: "ancient", date: now.addingTimeInterval(-90_000))], to: "p/old.jsonl")
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-90_000)], ofItemAtPath: folder.url.appending(path: "p/old.jsonl").path
        )

        let records = await TranscriptScanner(directory: folder.url).scan(since: now.addingTimeInterval(-3_600))

        #expect(records.count == 1)
        #expect(records.first?.date.timeIntervalSince(now) ?? -1 > -1)
    }

    @Test func `Reads lines across and longer than the read buffer`() async throws {
        // 3,000 answers span several 1 MB reads; one answer holds 2.5 MB of text.
        var lines = (0..<3_000).map { answerLine(id: "msg_\($0)", date: now) }
        let long = answerLine(id: "long", date: now).replacingOccurrences(
            of: "some answer", with: String(repeating: "x", count: 2_500_000)
        )
        lines.insert(long, at: 1_500)
        try write(lines, to: "p/s.jsonl")

        let records = await TranscriptScanner(directory: folder.url).scan(since: now.addingTimeInterval(-3_600))

        #expect(records.count == 3_001)
    }

    @Test func `Follows a projects folder that is a symbolic link`() async throws {
        try write([answerLine(id: "msg_1", date: now)], to: "elsewhere/p/s.jsonl")
        let link = folder.url.appending(path: "projects")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.url.appending(path: "elsewhere"))

        let records = await TranscriptScanner(directory: link).scan(since: now.addingTimeInterval(-3_600))

        #expect(records.count == 1)
    }

    /// Where a string keeps its bytes: the same address for strings that
    /// share one copy. Only for strings over 15 bytes, which aren't kept inline.
    private func storage(of string: String?) -> UInt? {
        string?.utf8.withContiguousStorageIfAvailable { UInt(bitPattern: $0.baseAddress) }
    }

    @Test func `Keeps one copy of a branch name for all answers on it, across files and scans`() async throws {
        let branch = #""feature/statistics-branches""#
        let scanner = TranscriptScanner(directory: folder.url)
        try write([answerLine(id: "msg_1", date: now, branch: branch), answerLine(id: "msg_2", date: now, branch: branch)],
                  to: "p/s.jsonl")
        try write([answerLine(id: "msg_3", date: now, branch: branch, sidechain: true)], to: "p/s/subagents/agent-a.jsonl")
        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 3)

        try append(answerLine(id: "msg_4", date: now, branch: branch) + "\n", to: "p/s.jsonl")
        let records = await scanner.scan(since: now.addingTimeInterval(-3_600))

        #expect(records.count == 4)
        #expect(records.allSatisfy { $0.gitBranch == "feature/statistics-branches" })
        let copies = records.map { storage(of: $0.gitBranch) }
        #expect(copies.allSatisfy { $0 != nil })
        #expect(Set(copies).count == 1)
        // Each line decodes a copy of its own, which the scanner lets go.
        let line = answerLine(id: "msg_5", date: now, branch: branch)
        let decoded: [String?] = [line, line].map { TranscriptLine.usage(from: Data($0.utf8), decoder: JSONDecoder())?.record.gitBranch }
        #expect(Set(decoded.map { storage(of: $0) }).count == 2)
    }

    @Test func `Keeps one copy of a branch name per file while reading it`() throws {
        let branch = #""feature/statistics-branches""#
        let answer = answerLine(id: "msg_1", date: now, branch: branch)
        // Claude Code writes an answer once per content block.
        try write([answer, answer, answerLine(id: "msg_2", date: now, branch: branch)], to: "p/s.jsonl")

        let (_, usages) = TranscriptScanner.read(folder.url.appending(path: "p/s.jsonl"), from: 0, projectKey: "p")

        // The first scan holds the answers of every file until it keeps them:
        // one copy of the name per file then, rather than one per line.
        let copies: [UInt?] = usages.map { storage(of: $0.record.gitBranch) }
        #expect(usages.count == 3)
        #expect(copies.allSatisfy { $0 != nil })
        #expect(Set(copies).count == 1)
    }

    @Test func `Lets go of a branch name once its answers left the period`() async throws {
        let scanner = TranscriptScanner(directory: folder.url)
        try write([answerLine(id: "old", date: now.addingTimeInterval(-7_200), branch: #""release/1.3.0""#),
                   answerLine(id: "new", date: now, branch: #""main""#)], to: "p/s.jsonl")
        #expect(await scanner.scan(since: now.addingTimeInterval(-10_800)).count == 2)
        #expect(await scanner.branchNameCount == 2)

        let records = await scanner.scan(since: now.addingTimeInterval(-3_600))

        #expect(records.map(\.gitBranch) == ["main"])
        #expect(await scanner.branchNameCount == 1)
    }

    @Test func `Finds nothing without transcripts`() async {
        let records = await TranscriptScanner(directory: folder.url.appending(path: "missing")).scan(since: .distantPast)
        #expect(records.isEmpty)
    }

    /// The actor is reentrant while the files are read. A scan asked for
    /// meanwhile, such as the store's when the reading is switched off and
    /// on again, must not get the answers read so far: in the first scan none.
    @Test func `A scan asked for while one runs waits for its answers`() async throws {
        for file in 0..<4 {
            let lines: [String] = (0..<1_000).map { (index: Int) -> String in answerLine(id: "msg_\(file)_\(index)", date: now) }
            try write(lines, to: "p/s\(file).jsonl")
        }
        let scanner = TranscriptScanner(directory: folder.url)
        let cutoff = now.addingTimeInterval(-3_600)

        async let first = scanner.scan(since: cutoff)
        async let second = scanner.scan(since: cutoff)
        let firstCount = await first.count
        let secondCount = await second.count

        #expect(firstCount == 4_000)
        #expect(secondCount == 4_000)
    }
}

// MARK: - The store's scans

@MainActor
struct TokenUsageStoreScanTests {
    private let folder = TemporaryFolder("ClaudeRingStoreScans")
    private let now = Date.now

    /// Like the token card switched off and on again while the app reads
    /// the transcripts for the first time after launch.
    @Test func `Keeps the answers of a scan running while the reading stops and starts again`() async throws {
        // Enough lines that the first scan is still reading meanwhile.
        for session in 0..<4 {
            let url = folder.url.appending(path: "-Users-me-app/s\(session).jsonl")
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let lines: [String] = (0..<500).map { (index: Int) -> String in
                answerLine(id: "msg_\(session)_\(index)", date: now.addingTimeInterval(-Double(index)), session: "s\(session)")
            }
            try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
        }
        let store = TokenUsageStore(directory: folder.url)

        let first = Task { await store.scan() }
        // The first scan begins, then the reading stops.
        await Task.yield()
        store.stop()
        // Started again, the reading waits for that scan rather than taking
        // the answers it has read so far.
        await store.scan()
        #expect(store.records.count == 2_000)
        #expect(store.lastScan != nil)

        await first.value
        #expect(store.records.count == 2_000)
    }
}

// MARK: - Windows

@MainActor
struct TokenUsageWindowTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func record(minutesAgo: Double, cost: Double, model: String = "claude-opus-5-5") -> TokenUsageRecord {
        TokenUsageRecord(date: now.addingTimeInterval(-minutesAgo * 60), model: model, counts: TokenCounts(output: 1_000), cost: cost)
    }

    private func store() -> TokenUsageStore {
        let store = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        store.showPreview(records: [
            record(minutesAgo: 10, cost: 1),
            record(minutesAgo: 200, cost: 2, model: "claude-fable-5-2"),
            record(minutesAgo: 60 * 30, cost: 4),
            record(minutesAgo: 60 * 24 * 5, cost: 8),
            record(minutesAgo: 60 * 24 * 20, cost: 16),
        ])
        return store
    }

    private func snapshot(sessionResetsIn: TimeInterval, weeklyResetsIn: TimeInterval) -> UsageSnapshot {
        UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 10, resetsAt: now.addingTimeInterval(sessionResetsIn)),
            weekly: UsageWindowInfo(id: "weekly", usedPercent: 10, resetsAt: now.addingTimeInterval(weeklyResetsIn)),
            scopedWeekly: [], breakdown: [], planName: nil
        )
    }

    @Test func `Follows the reset times of the session and the week`() {
        // The session started 4 h ago, the week 6 days ago; in UTC the day
        // started 53 minutes ago.
        let data = snapshot(sessionResetsIn: 3_600, weeklyResetsIn: 86_400)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        let windows = store().windows(for: data, now: now, calendar: calendar)

        #expect(windows.map(\.id) == [.session, .today, .week, .month, .thirtyDays])
        #expect(windows.map(\.totals.cost) == [3, 1, 15, 31, 31])
        #expect(windows[0].totals.models.map(\.model) == ["claude-fable-5-2", "claude-opus-5-5"])
        #expect(windows[0].totals.counts.output == 2_000)
    }

    @Test func `Uses the last seven days without usage data`() {
        let windows = store().windows(for: nil, now: now)

        #expect(windows.map(\.id) == [.today, .sevenDays, .month, .thirtyDays])
        #expect(windows[1].totals.cost == 15)
    }

    @Test func `Skips a session that already ended`() {
        let windows = store().windows(for: snapshot(sessionResetsIn: -60, weeklyResetsIn: -60), now: now)

        #expect(windows.map(\.id) == [.today, .sevenDays, .month, .thirtyDays])
    }

    @Test func `Counts the calendar month so far`() {
        // 30 Nov 2026, 00:53 UTC; on 1 Dec, the month starts over.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        let november = store().windows(for: nil, now: now, calendar: calendar).first { $0.id == .month }
        let december = store().windows(for: nil, now: now.addingTimeInterval(86_400), calendar: calendar).first { $0.id == .month }

        #expect(november?.totals.cost == 31)
        #expect(december?.totals.cost == 0)
    }

    @Test func `Counts an answer at the window's start`() {
        let store = store()
        #expect(store.totals(since: now.addingTimeInterval(-600)).cost == 1)
        #expect(store.totals(since: now.addingTimeInterval(-599)).cost == 0)
        #expect(store.totals(since: .distantPast).cost == 31)
    }
}
