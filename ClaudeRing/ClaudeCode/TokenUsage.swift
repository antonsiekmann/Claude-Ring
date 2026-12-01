import Foundation

/// Tokens of one or more API requests, by kind.
struct TokenCounts: Equatable, Sendable {
    var input = 0
    var output = 0
    var cacheWrite5m = 0
    var cacheWrite1h = 0
    var cacheRead = 0

    var cacheWrite: Int { cacheWrite5m + cacheWrite1h }
    var total: Int { input + output + cacheWrite + cacheRead }

    /// What is left of `lhs` without `rhs`, never below zero.
    static func - (lhs: TokenCounts, rhs: TokenCounts) -> TokenCounts {
        TokenCounts(
            input: max(0, lhs.input - rhs.input), output: max(0, lhs.output - rhs.output),
            cacheWrite5m: max(0, lhs.cacheWrite5m - rhs.cacheWrite5m), cacheWrite1h: max(0, lhs.cacheWrite1h - rhs.cacheWrite1h),
            cacheRead: max(0, lhs.cacheRead - rhs.cacheRead)
        )
    }

    static func += (lhs: inout TokenCounts, rhs: TokenCounts) {
        lhs.input += rhs.input
        lhs.output += rhs.output
        lhs.cacheWrite5m += rhs.cacheWrite5m
        lhs.cacheWrite1h += rhs.cacheWrite1h
        lhs.cacheRead += rhs.cacheRead
    }
}

/// One answer of the API, as Claude Code logged it: when, which model, how
/// many tokens and what they cost at API list prices.
struct TokenUsageRecord: Equatable, Sendable {
    var date: Date
    /// Model id without date or provider prefix, such as `claude-opus-5-5`.
    var model: String
    var counts: TokenCounts
    /// US dollars.
    var cost: Double
    /// The model's prices aren't known and were estimated from its family.
    var isEstimate = false
    /// Answered for a subagent, which has a context of its own. Next to the
    /// other flag, as each alone would take up 8 bytes with its padding.
    var isSidechain = false
    /// The Claude Code session the answer belongs to.
    var sessionID: String?
    /// The folder of the session's transcripts under `~/.claude/projects`,
    /// which stands for the folder the session was started in. The same
    /// name in the projects folder of another profile is the same project.
    var projectKey: String?
    /// The working folder at the time of the answer.
    var cwd: String?
    /// The git branch Claude Code saw when it answered; nil where it saw
    /// none. The scanner keeps one copy per name for all answers on it.
    var gitBranch: String?
    /// For an answer of several sampling rounds: the tokens of the rounds
    /// whose own prompt is longer than `APIPricing.longPromptThreshold`.
    /// Nil for a single round, where the whole answer's prompt decides.
    var longRoundCounts: TokenCounts? {
        get { longRounds?.counts }
        set { longRounds = newValue.map(LongRounds.init) }
    }
    /// Kept apart, as almost every answer has a single round: inline, the
    /// optional counts made each of the many records 48 bytes larger.
    private var longRounds: LongRounds?

    init(
        date: Date, model: String, counts: TokenCounts, cost: Double, isEstimate: Bool = false, sessionID: String? = nil,
        projectKey: String? = nil, cwd: String? = nil, gitBranch: String? = nil, isSidechain: Bool = false,
        longRoundCounts: TokenCounts? = nil
    ) {
        self.date = date
        self.model = model
        self.counts = counts
        self.cost = cost
        self.isEstimate = isEstimate
        self.sessionID = sessionID
        self.projectKey = projectKey
        self.cwd = cwd
        self.gitBranch = gitBranch
        self.isSidechain = isSidechain
        longRounds = longRoundCounts.map(LongRounds.init)
    }

    /// The tokens priced at long-prompt rates where a model has them.
    var longPromptCounts: TokenCounts {
        longRoundCounts ?? (promptTokens > APIPricing.longPromptThreshold ? counts : TokenCounts())
    }

    /// Tokens the request sent: what filled the context window at that point.
    var promptTokens: Int { counts.input + counts.cacheRead + counts.cacheWrite }

    /// Never changed once made, so copies of a record share it. Equal by its
    /// tokens, so records compare as they did with the counts inline.
    private final class LongRounds: Equatable, Sendable {
        let counts: TokenCounts

        init(_ counts: TokenCounts) {
            self.counts = counts
        }

        static func == (lhs: LongRounds, rhs: LongRounds) -> Bool {
            lhs.counts == rhs.counts
        }
    }
}

/// The tokens and costs of a time window.
struct TokenUsageTotals: Equatable, Sendable {
    var counts = TokenCounts()
    var cost = 0.0
    /// Cost per model, most expensive first.
    var models: [ModelShare] = []
    var includesEstimates = false

    struct ModelShare: Equatable, Sendable {
        var model: String
        var cost: Double
    }

    init(records: some Sequence<TokenUsageRecord>) {
        var costByModel: [String: Double] = [:]
        for record in records {
            counts += record.counts
            cost += record.cost
            costByModel[record.model, default: 0] += record.cost
            includesEstimates = includesEstimates || record.isEstimate
        }
        models = costByModel
            .map { ModelShare(model: $0.key, cost: $0.value) }
            .sorted { $0.cost == $1.cost ? $0.model < $1.model : $0.cost > $1.cost }
    }
}

// MARK: - Usage of one answer

/// `message.usage` of an answer in Claude Code's transcripts, the usage the
/// API reported. Fields of an unexpected type count as missing.
struct APIUsage: Decodable, Equatable, Sendable {
    var inputTokens = 0
    var outputTokens = 0
    var cacheReadInputTokens = 0
    var cacheCreationInputTokens = 0
    var ephemeral5mInputTokens: Int?
    var ephemeral1hInputTokens: Int?
    /// `standard` or `fast`.
    var speed: String?
    /// `global` or `us`.
    var inferenceGeo: String?
    var webSearchRequests = 0
    /// Sampling rounds within the answer. Only priced one by one where the
    /// price depends on the prompt length.
    var iterations: [Iteration]?

    struct Iteration: Decodable, Equatable, Sendable {
        var type: String?
        var inputTokens: Int?
        var outputTokens: Int?
        var cacheReadInputTokens: Int?
        var cacheCreationInputTokens: Int?
        var ephemeral5mInputTokens: Int?
        var ephemeral1hInputTokens: Int?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = container.lenient(String.self, .type)
            inputTokens = container.lenient(Int.self, .inputTokens)
            outputTokens = container.lenient(Int.self, .outputTokens)
            cacheReadInputTokens = container.lenient(Int.self, .cacheReadInputTokens)
            cacheCreationInputTokens = container.lenient(Int.self, .cacheCreationInputTokens)
            let cacheCreation = try? container.nestedContainer(keyedBy: CacheCreationKeys.self, forKey: .cacheCreation)
            ephemeral5mInputTokens = cacheCreation?.lenient(Int.self, .ephemeral5mInputTokens)
            ephemeral1hInputTokens = cacheCreation?.lenient(Int.self, .ephemeral1hInputTokens)
        }

        init(type: String?, input: Int?, output: Int?, cacheRead: Int?, cacheCreation: Int?, ephemeral5m: Int? = nil, ephemeral1h: Int? = nil) {
            self.type = type
            inputTokens = input
            outputTokens = output
            cacheReadInputTokens = cacheRead
            cacheCreationInputTokens = cacheCreation
            ephemeral5mInputTokens = ephemeral5m
            ephemeral1hInputTokens = ephemeral1h
        }

        private enum CodingKeys: String, CodingKey {
            case type
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
            case cacheReadInputTokens = "cache_read_input_tokens"
            case cacheCreationInputTokens = "cache_creation_input_tokens"
            case cacheCreation = "cache_creation"
        }
    }

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = container.lenient(Int.self, .inputTokens) ?? 0
        outputTokens = container.lenient(Int.self, .outputTokens) ?? 0
        cacheReadInputTokens = container.lenient(Int.self, .cacheReadInputTokens) ?? 0
        cacheCreationInputTokens = container.lenient(Int.self, .cacheCreationInputTokens) ?? 0
        let cacheCreation = try? container.nestedContainer(keyedBy: CacheCreationKeys.self, forKey: .cacheCreation)
        ephemeral5mInputTokens = cacheCreation?.lenient(Int.self, .ephemeral5mInputTokens)
        ephemeral1hInputTokens = cacheCreation?.lenient(Int.self, .ephemeral1hInputTokens)
        speed = container.lenient(String.self, .speed)
        inferenceGeo = container.lenient(String.self, .inferenceGeo)
        let serverTools = try? container.nestedContainer(keyedBy: ServerToolKeys.self, forKey: .serverToolUse)
        webSearchRequests = serverTools?.lenient(Int.self, .webSearchRequests) ?? 0
        iterations = (try? container.decodeIfPresent([Iteration].self, forKey: .iterations)) ?? nil
    }

    private enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
        case cacheCreation = "cache_creation"
        case speed
        case inferenceGeo = "inference_geo"
        case serverToolUse = "server_tool_use"
        case iterations
    }

    private enum ServerToolKeys: String, CodingKey {
        case webSearchRequests = "web_search_requests"
    }

    fileprivate enum CacheCreationKeys: String, CodingKey {
        case ephemeral5mInputTokens = "ephemeral_5m_input_tokens"
        case ephemeral1hInputTokens = "ephemeral_1h_input_tokens"
    }

    /// The cache writes at the 1-hour rate, as reported; everything else
    /// written to the cache counts at the 5-minute rate, like Claude Code does.
    var cacheWrite1h: Int { Self.clamp(ephemeral1hInputTokens ?? 0, upTo: cacheCreationInputTokens) }

    var counts: TokenCounts {
        TokenCounts(
            input: inputTokens,
            output: outputTokens,
            cacheWrite5m: cacheCreationInputTokens - cacheWrite1h,
            cacheWrite1h: cacheWrite1h,
            cacheRead: cacheReadInputTokens
        )
    }

    /// What the answer costs at API list prices, in US dollars. Follows
    /// Claude Code's own calculation for `/cost`: fast-mode rates when the
    /// answer ran fast, Haiku 5.5's long-prompt rates per sampling round,
    /// 1.1 times for US-only inference, plus web searches.
    func cost(with pricing: ModelPricing) -> Double {
        let isFast = speed == "fast"
        let rates = isFast ? pricing.fast ?? pricing.standard : pricing.standard
        let longPrompt = isFast ? nil : pricing.longPrompt
        let parts = longPrompt == nil ? [Part(self)] : rounds()
        var tokenCost = 0.0
        for part in parts {
            let partRates = longPrompt.map { part.promptTokens > $0.threshold ? $0.rates : rates } ?? rates
            tokenCost += Double(part.input) * partRates.input
                + Double(part.output) * partRates.output
                + Double(part.cacheRead) * partRates.cacheRead
                + Double(part.cacheWrite1h) * partRates.cacheWrite1h
                + Double(part.cacheCreation - part.cacheWrite1h) * partRates.cacheWrite5m
        }
        let geoFactor = inferenceGeo == "us" ? APIPricing.usInferenceFactor : 1
        return tokenCost / 1_000_000 * geoFactor + Double(webSearchRequests) * APIPricing.webSearch
    }

    /// For an answer of several sampling rounds, the tokens of those whose
    /// own prompt is longer than `threshold`; nil for a single round.
    func longRoundCounts(above threshold: Int) -> TokenCounts? {
        let parts = rounds()
        guard parts.count > 1 else { return nil }
        var long = TokenCounts()
        for part in parts where part.promptTokens > threshold {
            long += TokenCounts(input: part.input, output: part.output, cacheWrite5m: part.cacheCreation - part.cacheWrite1h,
                                cacheWrite1h: part.cacheWrite1h, cacheRead: part.cacheRead)
        }
        return long
    }

    /// The tokens of one priced unit: the whole answer or one sampling round.
    private struct Part {
        var input: Int
        var output: Int
        var cacheRead: Int
        var cacheCreation: Int
        var cacheWrite1h: Int

        var promptTokens: Int { input + cacheRead + cacheCreation }

        init(_ usage: APIUsage) {
            self.init(
                input: usage.inputTokens, output: usage.outputTokens, cacheRead: usage.cacheReadInputTokens,
                cacheCreation: usage.cacheCreationInputTokens, cacheWrite1h: usage.cacheWrite1h
            )
        }

        init(input: Int, output: Int, cacheRead: Int, cacheCreation: Int, cacheWrite1h: Int) {
            self.input = input
            self.output = output
            self.cacheRead = cacheRead
            self.cacheCreation = cacheCreation
            self.cacheWrite1h = cacheWrite1h
        }
    }

    /// The answer's sampling rounds when they add up to the answer's totals,
    /// otherwise the answer as a whole. 1-hour cache writes the rounds don't
    /// account for go to the rounds' unassigned cache writes, in order.
    private func rounds() -> [Part] {
        let messages = (iterations ?? []).filter { $0.type == "message" }
        guard !messages.isEmpty,
              let inputs = Self.sum(messages.map(\.inputTokens)), inputs == inputTokens,
              let outputs = Self.sum(messages.map(\.outputTokens)), outputs == outputTokens,
              let reads = Self.sum(messages.map(\.cacheReadInputTokens)), reads == cacheReadInputTokens,
              let writes = Self.sum(messages.map(\.cacheCreationInputTokens)), writes == cacheCreationInputTokens
        else { return [Part(self)] }

        var unassigned1h = max(0, cacheWrite1h - messages.reduce(0) { $0 + Self.split($1).oneHour })
        return messages.map { round in
            let creation = round.cacheCreationInputTokens ?? 0
            let (fiveMinute, oneHour) = Self.split(round)
            let extra = min(unassigned1h, creation - fiveMinute - oneHour)
            unassigned1h -= extra
            return Part(
                input: round.inputTokens ?? 0, output: round.outputTokens ?? 0, cacheRead: round.cacheReadInputTokens ?? 0,
                cacheCreation: creation, cacheWrite1h: oneHour + extra
            )
        }
    }

    private static func split(_ round: Iteration) -> (fiveMinute: Int, oneHour: Int) {
        let creation = round.cacheCreationInputTokens ?? 0
        let oneHour = clamp(round.ephemeral1hInputTokens ?? 0, upTo: creation)
        return (clamp(round.ephemeral5mInputTokens ?? 0, upTo: creation - oneHour), oneHour)
    }

    private static func sum(_ values: [Int?]) -> Int? {
        values.reduce(Optional(0)) { total, value in
            guard let total, let value else { return nil }
            return total + value
        }
    }

    private static func clamp(_ value: Int, upTo limit: Int) -> Int {
        max(0, min(value, limit))
    }
}

// MARK: - Transcript lines

/// Reads the usage out of one line of a Claude Code transcript
/// (`~/.claude/projects/<project>/<session>.jsonl`). Only answers of the API
/// count; prompts, tool results and everything else are skipped unread.
enum TranscriptLine {
    struct Usage: Equatable, Sendable {
        /// `message.id` and `requestId`. Claude Code writes an answer once
        /// per content block, and resumed sessions repeat earlier answers,
        /// so the same key shows up many times with the same usage.
        var key: String?
        var record: TokenUsageRecord
    }

    static func usage(from line: Data, decoder: JSONDecoder) -> Usage? {
        guard let entry = try? decoder.decode(Entry.self, from: line),
              entry.type == "assistant",
              let message = entry.message,
              let usage = message.usage,
              let model = message.model, !model.hasPrefix("<"), // "<synthetic>" answers cost nothing
              let date = entry.timestamp.flatMap(parseDate)
        else { return nil }

        let counts = usage.counts
        guard counts.total > 0 || usage.webSearchRequests > 0 else { return nil }
        let (pricing, isEstimate) = APIPricing.pricing(for: model)
        let record = TokenUsageRecord(
            date: date, model: APIPricing.canonicalID(model), counts: counts,
            cost: usage.cost(with: pricing), isEstimate: isEstimate,
            sessionID: entry.sessionId, cwd: entry.cwd, gitBranch: branch(entry.gitBranch), isSidechain: entry.isSidechain ?? false,
            longRoundCounts: usage.longRoundCounts(above: APIPricing.longPromptThreshold)
        )
        return Usage(key: message.id.map { "\($0):\(entry.requestId ?? "")" }, record: record)
    }

    /// The branch Claude Code wrote, or nil where it names none: an empty or
    /// missing field outside a repository and from older versions, and
    /// "HEAD", which it writes on a detached HEAD and, in recent versions,
    /// also outside a repository. Git allows no branch of that name.
    private static func branch(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value != "HEAD" else { return nil }
        return value
    }

    /// Claude Code writes UTC times like `2026-11-30T15:05:40.197Z`. A time
    /// without a zone is taken as UTC.
    static func parseDate(_ text: String) -> Date? {
        for candidate in [text, text + "Z"] {
            if let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(candidate))
                ?? (try? Date.ISO8601FormatStyle().parse(candidate)) {
                return date
            }
        }
        return nil
    }

    private struct Entry: Decodable {
        var type: String?
        var timestamp: String?
        var requestId: String?
        var sessionId: String?
        var cwd: String?
        var gitBranch: String?
        var isSidechain: Bool?
        var message: Message?

        private enum CodingKeys: String, CodingKey {
            case type, timestamp, requestId, sessionId, cwd, gitBranch, isSidechain, message
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = container.lenient(String.self, .type)
            timestamp = container.lenient(String.self, .timestamp)
            requestId = container.lenient(String.self, .requestId)
            sessionId = container.lenient(String.self, .sessionId)
            cwd = container.lenient(String.self, .cwd)
            gitBranch = container.lenient(String.self, .gitBranch)
            isSidechain = container.lenient(Bool.self, .isSidechain)
            message = try? container.decodeIfPresent(Message.self, forKey: .message)
        }
    }

    private struct Message: Decodable {
        var id: String?
        var model: String?
        var usage: APIUsage?

        private enum CodingKeys: String, CodingKey {
            case id, model, usage
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = container.lenient(String.self, .id)
            model = container.lenient(String.self, .model)
            usage = try? container.decodeIfPresent(APIUsage.self, forKey: .usage)
        }
    }
}

private extension KeyedDecodingContainer {
    /// The value, or nil when it is missing, null or of another type.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
