import Foundation

/// Prices in US dollars per million tokens.
struct TokenRates: Equatable, Sendable {
    var input: Double
    var output: Double
    var cacheWrite5m: Double
    var cacheWrite1h: Double
    var cacheRead: Double
}

/// What one model costs on the API.
struct ModelPricing: Equatable, Sendable {
    var standard: TokenRates
    /// Higher rates for a request whose prompt is longer than a threshold (Haiku 5.5).
    var longPrompt: LongPrompt?
    /// Rates in fast mode, for the models that offer it.
    var fast: TokenRates?

    struct LongPrompt: Equatable, Sendable {
        /// Prompt tokens (input, cache reads and cache writes) above which `rates` apply.
        var threshold: Int
        var rates: TokenRates
    }
}

/// API list prices of the Claude models, to show what Claude Code's tokens
/// would have cost on the API.
///
/// The numbers are those on the pricing page (`pageURL`) on the day of
/// `pricesAsOf`, the same as in Claude Code's own model catalog.
/// A model not listed here is priced like the newest model of its family and
/// marked as an estimate.
enum APIPricing {
    /// The day all prices below were taken from the pricing page, in the
    /// Gregorian calendar. Change it together with them: the statistics and
    /// the popover tell it, so nobody takes old prices for current ones.
    static let pricesAsOf = DateComponents(year: 2026, month: 11, day: 30)
    /// Anthropic's pricing page, which always has the current prices.
    static let pageURL = URL(string: "https://platform.claude.com/docs/en/about-claude/pricing")

    /// $10 per 1,000 web searches.
    static let webSearch = 0.01
    /// US-only inference (`inference_geo: "us"`) costs 1.1 times as much.
    static let usInferenceFactor = 1.1

    // Pricing tiers, named like in Claude Code's catalog.
    private static let haiku35 = TokenRates(input: 0.8, output: 4, cacheWrite5m: 1, cacheWrite1h: 1.6, cacheRead: 0.08)
    private static let haiku45 = TokenRates(input: 1, output: 5, cacheWrite5m: 1.25, cacheWrite1h: 2, cacheRead: 0.1)
    private static let haiku55 = TokenRates(input: 0.1, output: 0.5, cacheWrite5m: 0.125, cacheWrite1h: 0.2, cacheRead: 0.01)
    private static let haiku55Long = TokenRates(input: 0.5, output: 2.5, cacheWrite5m: 0.625, cacheWrite1h: 1, cacheRead: 0.05)
    private static let tier2_10 = TokenRates(input: 2, output: 10, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.2)
    private static let tier2_10Read010 = TokenRates(input: 2, output: 10, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.1)
    private static let tier3_15 = TokenRates(input: 3, output: 15, cacheWrite5m: 3.75, cacheWrite1h: 6, cacheRead: 0.3)
    private static let tier4_20Read020 = TokenRates(input: 4, output: 20, cacheWrite5m: 5, cacheWrite1h: 8, cacheRead: 0.2)
    private static let tier5_25 = TokenRates(input: 5, output: 25, cacheWrite5m: 6.25, cacheWrite1h: 10, cacheRead: 0.5)
    private static let tier8_40Read020 = TokenRates(input: 8, output: 40, cacheWrite5m: 10, cacheWrite1h: 16, cacheRead: 0.2)
    private static let tier10_50 = TokenRates(input: 10, output: 50, cacheWrite5m: 12.5, cacheWrite1h: 20, cacheRead: 1)
    private static let tier10_50Read025 = TokenRates(input: 10, output: 50, cacheWrite5m: 12.5, cacheWrite1h: 20, cacheRead: 0.25)
    private static let tier15_75 = TokenRates(input: 15, output: 75, cacheWrite5m: 18.75, cacheWrite1h: 30, cacheRead: 1.5)

    // Fast mode: the cache multipliers apply on top of the fast prices.
    private static let fastFable52 = TokenRates(input: 16, output: 80, cacheWrite5m: 20, cacheWrite1h: 32, cacheRead: 0.4)
    private static let fastOpus55 = TokenRates(input: 8, output: 40, cacheWrite5m: 10, cacheWrite1h: 16, cacheRead: 0.4)
    private static let fastOpus5 = TokenRates(input: 10, output: 50, cacheWrite5m: 12.5, cacheWrite1h: 20, cacheRead: 1)
    private static let fastOpus46 = TokenRates(input: 30, output: 150, cacheWrite5m: 37.5, cacheWrite1h: 60, cacheRead: 3)

    private static let fable52 = ModelPricing(standard: tier8_40Read020, fast: fastFable52)
    private static let opus55 = ModelPricing(standard: tier4_20Read020, fast: fastOpus55)
    private static let sonnet55 = ModelPricing(standard: tier2_10Read010)
    private static let haiku = ModelPricing(standard: haiku55, longPrompt: .init(threshold: longPromptThreshold, rates: haiku55Long))
    /// Above this many prompt tokens in one sampling round, Haiku 5.5 costs
    /// more. The only long-prompt threshold so far; the parser splits
    /// answers of several rounds along it.
    static let longPromptThreshold = 100_000

    /// Keyed by the model id without date, provider prefix or suffix.
    static let models: [String: ModelPricing] = [
        "claude-fable-5-2": fable52,
        "claude-mythos-5-2": fable52,
        "claude-fable-5-1": ModelPricing(standard: tier10_50Read025),
        "claude-mythos-5-1": ModelPricing(standard: tier10_50Read025),
        "claude-fable-5": ModelPricing(standard: tier10_50),
        "claude-mythos-5": ModelPricing(standard: tier10_50),
        "claude-opus-5-5": opus55,
        "claude-opus-5": ModelPricing(standard: tier5_25, fast: fastOpus5),
        "claude-opus-4-8": ModelPricing(standard: tier5_25, fast: fastOpus5),
        "claude-opus-4-7": ModelPricing(standard: tier5_25, fast: fastOpus46),
        "claude-opus-4-6": ModelPricing(standard: tier5_25, fast: fastOpus46),
        "claude-opus-4-5": ModelPricing(standard: tier5_25),
        "claude-opus-4-1": ModelPricing(standard: tier15_75),
        "claude-opus-4": ModelPricing(standard: tier15_75),
        "claude-sonnet-5-5": sonnet55,
        "claude-sonnet-5": ModelPricing(standard: tier2_10),
        "claude-sonnet-4-6": ModelPricing(standard: tier3_15),
        "claude-sonnet-4-5": ModelPricing(standard: tier3_15),
        "claude-sonnet-4": ModelPricing(standard: tier3_15),
        "claude-3-7-sonnet": ModelPricing(standard: tier3_15),
        "claude-3-5-sonnet": ModelPricing(standard: tier3_15),
        "claude-haiku-5-5": haiku,
        "claude-haiku-4-5": ModelPricing(standard: haiku45),
        "claude-3-5-haiku": ModelPricing(standard: haiku35),
    ]

    /// A family of models, recognized by a name in the model id.
    struct Family: Equatable, Sendable {
        /// Names in the id, such as `opus`; Fable and Mythos are one family.
        let names: [String]
        /// The listed model whose prices an unlisted one of the family gets:
        /// the newest of the family.
        let standIn: String
    }

    /// The most capable family first, which is also the order of the price
    /// table in the statistics.
    static let families = [
        Family(names: ["fable", "mythos"], standIn: "claude-fable-5-2"),
        Family(names: ["opus"], standIn: "claude-opus-5-5"),
        Family(names: ["sonnet"], standIn: "claude-sonnet-5-5"),
        Family(names: ["haiku"], standIn: "claude-haiku-5-5"),
    ]

    /// Claude Code's own default for a model of no known family.
    static let unknownFamily = ModelPricing(standard: tier5_25)

    /// The family a model id names, if any.
    static func family(of id: String) -> Family? {
        families.first { family in family.names.contains { id.contains($0) } }
    }

    /// The prices for a model id as Claude Code logs it. `isEstimate` when
    /// the model isn't listed and the newest model of its family stands in,
    /// or Claude Code's own default when not even the family is known.
    static func pricing(for model: String) -> (pricing: ModelPricing, isEstimate: Bool) {
        let id = canonicalID(model)
        if let pricing = models[id] {
            return (pricing, false)
        }
        if let standIn = family(of: id)?.standIn, let pricing = models[standIn] {
            return (pricing, true)
        }
        return (unknownFamily, true)
    }

    /// Models with a context window of 200,000 tokens; the newer ones have 1M.
    private static let smallContext: Set<String> = [
        "claude-haiku-4-5", "claude-sonnet-4-5", "claude-sonnet-4", "claude-opus-4-5", "claude-opus-4-1",
        "claude-opus-4", "claude-3-7-sonnet", "claude-3-5-sonnet", "claude-3-5-haiku",
    ]

    /// How many tokens fit into the model's context window.
    static func contextWindow(for model: String) -> Int {
        smallContext.contains(canonicalID(model)) ? 200_000 : 1_000_000
    }

    /// The model id without provider prefix, version suffix or date:
    /// `us.anthropic.claude-haiku-4-5-20251001-v1:0` becomes `claude-haiku-4-5`.
    static func canonicalID(_ model: String) -> String {
        var id = model.lowercased()
        if let bracket = id.firstIndex(of: "[") {
            id = String(id[..<bracket]) // "claude-opus-5-5[1m]"
        }
        if let start = id.range(of: "claude-") {
            id = String(id[start.lowerBound...])
        }
        id = id.replacing(/-v\d+(:\d+)?$/, with: "")
        id = id.replacing(/[@-]\d{8}$/, with: "")
        if id.hasSuffix("-4-0") {
            id.removeLast(2) // claude-opus-4-0 is claude-opus-4
        }
        return id
    }

    /// A short name for the model: "Opus 5.5", "Haiku 3.5". Falls back to the id.
    static func displayName(for model: String) -> String {
        let id = canonicalID(model)
        guard id.hasPrefix("claude-") else { return model }
        let parts = id.dropFirst("claude-".count).split(separator: "-").map(String.init)
        guard let familyIndex = parts.firstIndex(where: { $0.first?.isLetter == true }) else { return model }
        let family = parts[familyIndex].prefix(1).uppercased() + parts[familyIndex].dropFirst()
        let version = (parts[..<familyIndex] + parts[(familyIndex + 1)...]).filter { $0.allSatisfy(\.isNumber) }
        return version.isEmpty ? family : "\(family) \(version.joined(separator: "."))"
    }
}

// MARK: - Date of the prices

extension APIPricing {
    /// "Listenpreise vom 30. November 2026": which prices the amounts are at,
    /// for the statistics and the popover's tooltip.
    static func pricesAsOfNote(_ day: DateComponents = pricesAsOf, locale: Locale = .autoupdatingCurrent) -> String {
        String(localized: "Listenpreise vom \(pricesAsOfText(day, locale: locale))")
    }

    /// The day in the long date style of the locale and its calendar:
    /// "30. November 2026", "November 30, 2026". Taken as midnight UTC and
    /// written out in UTC, so no time zone turns it into the day before.
    static func pricesAsOfText(_ day: DateComponents = pricesAsOf, locale: Locale = .autoupdatingCurrent) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .gmt
        guard let date = gregorian.date(from: day) else { return "" }
        return date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale, calendar: locale.calendar, timeZone: .gmt))
    }
}
