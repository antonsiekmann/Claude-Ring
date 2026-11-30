import Foundation

/// What the tokens of a period would have cost if every answer had used one
/// model instead of the models Claude Code actually used: the same tokens at
/// that model's API list prices, next to the actual cost. With another model
/// the answers would have turned out differently, so this compares prices,
/// not results.
///
/// One pass over the answers that sums their tokens and prices the sums once
/// per model. A long prompt costs the higher rates of a model that has them
/// (Haiku 5.5), judged by the whole answer like `CacheSavings` does. The
/// records keep neither fast mode nor US-only inference, so the amounts leave
/// those surcharges out; the actual cost includes them, and web searches.
struct ModelComparison: Equatable, Sendable {
    /// The newest model of each family, the most capable first.
    static let models = ["claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]

    /// One model's price for all the tokens of the period.
    struct Alternative: Equatable, Sendable, Identifiable {
        /// The model id, such as `claude-haiku-5-5`.
        let id: String
        /// Such as "Haiku 5.5".
        let name: String
        /// US dollars at the model's list prices.
        let cost: Double
        /// `cost` minus the actual cost: below zero where the model would have been cheaper.
        let difference: Double
    }

    /// What the answers cost with the models actually used, in US dollars at
    /// API list prices, as everywhere else in the statistics.
    let actualCost: Double
    /// In the order of the models asked for.
    let alternatives: [Alternative]

    /// The largest amount, the actual one included: a full bar.
    var highestCost: Double {
        alternatives.map(\.cost).reduce(actualCost, max)
    }

    /// Prices the answers within `period` as each of `models`.
    init(records: some Sequence<TokenUsageRecord>, period: Range<Date>, models: [String] = Self.models) {
        let pricing = models.map { APIPricing.pricing(for: $0).pricing }
        // Token sums below and above every long-prompt threshold, as the
        // prompt length decides the rates of a whole answer.
        let thresholds = Set(pricing.compactMap { $0.longPrompt?.threshold }).sorted()
        var all = TokenCounts()
        var short = Array(repeating: TokenCounts(), count: thresholds.count)
        var long = short
        var actualCost = 0.0

        for record in records where period.contains(record.date) {
            all += record.counts
            actualCost += record.cost
            let promptTokens = record.promptTokens
            for (index, threshold) in thresholds.enumerated() {
                if promptTokens > threshold {
                    long[index] += record.counts
                } else {
                    short[index] += record.counts
                }
            }
        }

        self.actualCost = actualCost
        alternatives = zip(models, pricing).map { model, modelPricing in
            let cost: Double
            if let longPrompt = modelPricing.longPrompt, let index = thresholds.firstIndex(of: longPrompt.threshold) {
                cost = Self.cost(of: short[index], at: modelPricing.standard) + Self.cost(of: long[index], at: longPrompt.rates)
            } else {
                cost = Self.cost(of: all, at: modelPricing.standard)
            }
            return Alternative(id: model, name: APIPricing.displayName(for: model), cost: cost, difference: cost - actualCost)
        }
    }

    /// The answers the statistics cover, so the actual cost is theirs.
    init(records: some Sequence<TokenUsageRecord>, statistics: TokenStatistics, models: [String] = Self.models) {
        let start = min(statistics.days.first ?? statistics.end, statistics.end)
        self.init(records: records, period: start..<statistics.end, models: models)
    }

    // MARK: - Texts

    /// A difference with its sign, like "+240,00 $" or "−812,00 $", and none
    /// where it rounds to zero. Many locales write a hyphen for minus; the
    /// minus sign is as wide as the plus, so the column lines up.
    static func signedCost(_ value: Double, locale: Locale = .current) -> String {
        value.formatted(.currency(code: "USD").sign(strategy: .always(showZero: false)).locale(locale))
            .replacing("-", with: "\u{2212}")
    }

    /// How an amount compares with the actual cost, for a tooltip: "97 %
    /// weniger als tatsächlich", "2,5-mal so viel wie tatsächlich". Nil when
    /// nothing was spent.
    static func relation(of cost: Double, toActual actual: Double, locale: Locale = .current) -> String? {
        guard actual > 0, cost.isFinite else { return nil }
        let ratio = cost / actual
        // Rounded here, half away from zero, so the text never says "0 % weniger".
        let percent = (abs(ratio - 1) * 100).rounded()
        if percent == 0 {
            return String(localized: "Genauso viel wie tatsächlich")
        }
        let change = (percent / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
        if ratio < 1 {
            return String(localized: "\(change) weniger als tatsächlich")
        }
        if ratio < 2 {
            return String(localized: "\(change) mehr als tatsächlich")
        }
        // One decimal below three times, judged after rounding: 2.96 reads "3", not "3,0".
        let digits = (ratio * 10).rounded() < 30 ? 1 : 0
        let factor = ratio.formatted(.number.precision(.fractionLength(digits)).locale(locale))
        return String(localized: "\(factor)-mal so viel wie tatsächlich")
    }

    /// US dollars for the tokens at rates per million.
    private static func cost(of counts: TokenCounts, at rates: TokenRates) -> Double {
        (Double(counts.input) * rates.input
            + Double(counts.output) * rates.output
            + Double(counts.cacheWrite5m) * rates.cacheWrite5m
            + Double(counts.cacheWrite1h) * rates.cacheWrite1h
            + Double(counts.cacheRead) * rates.cacheRead) / 1_000_000
    }
}
