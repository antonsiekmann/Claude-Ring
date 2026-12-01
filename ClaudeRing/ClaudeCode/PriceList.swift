import Foundation

/// The built-in API list prices as a table, for the statistics: every listed
/// model with its rates in US dollars per million tokens, by family in the
/// order of `APIPricing.families` and the newest model first within each,
/// and the notes on what the table leaves out. Made from `APIPricing` alone,
/// so it shows the very prices the amounts are calculated with.
struct PriceList: Equatable, Sendable {
    /// One model and what it costs.
    struct Row: Equatable, Sendable, Identifiable {
        /// The model id, such as `claude-haiku-5-5`.
        let id: String
        /// As the models card names it: "Haiku 5.5".
        let name: String
        let pricing: ModelPricing
    }

    /// The listed models of one family, the newest first.
    struct FamilyRows: Equatable, Sendable, Identifiable {
        /// The family's names, such as `fable/mythos`; empty for the models
        /// of no known family.
        let id: String
        let rows: [Row]
    }

    /// In the order of `APIPricing.families`, models of no known family last.
    let families: [FamilyRows]

    /// All models in the table's order.
    var rows: [Row] { families.flatMap(\.rows) }

    init(models: [String: ModelPricing] = APIPricing.models) {
        let rows = models
            .map { Row(id: $0.key, name: APIPricing.displayName(for: $0.key), pricing: $0.value) }
            .sorted { Self.isNewer($0, than: $1) }
        var families = APIPricing.families.map { family in
            FamilyRows(id: family.names.joined(separator: "/"), rows: rows.filter { APIPricing.family(of: $0.id) == family })
        }
        families.append(FamilyRows(id: "", rows: rows.filter { APIPricing.family(of: $0.id) == nil }))
        self.families = families.filter { !$0.rows.isEmpty }
    }

    /// The newer model first, by the numbers in their ids; of one version,
    /// by name, which puts Fable 5.2 right before Mythos 5.2.
    private static func isNewer(_ lhs: Row, than rhs: Row) -> Bool {
        let left = version(of: lhs.id)
        let right = version(of: rhs.id)
        return left == right ? lhs.name < rhs.name : right.lexicographicallyPrecedes(left)
    }

    /// `claude-opus-4-1` is [4, 1], `claude-3-7-sonnet` [3, 7] and `claude-opus-4` [4].
    private static func version(of id: String) -> [Int] {
        id.split(separator: "-").compactMap { Int($0) }
    }

    /// How many times its standard rates a model costs in fast mode, nil
    /// where it has no fast mode. The note names only this factor, so the
    /// tests make sure every kind of token has it.
    static func fastFactor(of pricing: ModelPricing) -> Double? {
        guard let fast = pricing.fast, pricing.standard.input > 0 else { return nil }
        return fast.input / pricing.standard.input
    }
}

// MARK: - Texts

extension PriceList {
    /// A rate per million tokens as the table shows it: in US dollars with
    /// cents, and a third or fourth decimal only where the price has one,
    /// like "0,10 $", "3,75 $" or "0,125 $". The binary number's rounding
    /// noise doesn't show.
    static func rateText(_ rate: Double, locale: Locale = .current) -> String {
        rate.formatted(.currency(code: "USD").precision(.fractionLength(2...4)).locale(locale))
    }

    /// The rates in the table's columns: input, output, cache writes for 5
    /// minutes and for 1 hour, cache reads.
    static func rateTexts(_ rates: TokenRates, locale: Locale = .current) -> [String] {
        [rates.input, rates.output, rates.cacheWrite5m, rates.cacheWrite1h, rates.cacheRead].map { rateText($0, locale: locale) }
    }

    /// "über 100.000 Prompt-Tokens": when the long-prompt rates apply.
    static func longPromptLabel(_ longPrompt: ModelPricing.LongPrompt, locale: Locale = .current) -> String {
        String(localized: "über \(longPrompt.threshold.formatted(.number.locale(locale))) Prompt-Tokens")
    }

    /// Which part of an answer the long-prompt rates are for, as the cost of
    /// an answer prices it: each sampling round by its own prompt.
    static func longPromptHelp(_ longPrompt: ModelPricing.LongPrompt, locale: Locale = .current) -> String {
        let threshold = longPrompt.threshold.formatted(.number.locale(locale))
        return String(localized: "Gilt für jede Runde einer Antwort, deren Prompt mehr als \(threshold) Tokens hat, Cache eingerechnet.")
    }

    /// What fast mode costs, the models grouped by their factor in the
    /// table's order: "Fast-Modus: das 2-Fache bei Fable 5.2 und Opus 5.5;
    /// das 6-Fache bei Opus 4.6." Nil when no model has a fast mode.
    func fastModeNote(locale: Locale = .current) -> String? {
        var groups: [(factor: String, names: [String])] = []
        for row in rows {
            guard let factor = Self.fastFactor(of: row.pricing) else { continue }
            let text = factor.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
            if let index = groups.firstIndex(where: { $0.factor == text }) {
                groups[index].names.append(row.name)
            } else {
                groups.append((factor: text, names: [row.name]))
            }
        }
        guard !groups.isEmpty else { return nil }
        let parts = groups.map { group in
            String(localized: "das \(group.factor)-Fache bei \(group.names.formatted(.list(type: .and).locale(locale)))")
        }
        return String(localized: "Fast-Modus: \(parts.joined(separator: "; ")).")
    }

    /// "Mit US-Inferenz kosten alle Tokens das 1,1-Fache." Web searches
    /// don't, as in the cost of an answer.
    static func usInferenceNote(locale: Locale = .current) -> String {
        let factor = APIPricing.usInferenceFactor.formatted(.number.locale(locale))
        return String(localized: "Mit US-Inferenz kosten alle Tokens das \(factor)-Fache.")
    }

    /// "Websuchen kosten 10,00 $ pro 1.000 Suchen", like the pricing page puts it.
    static func webSearchNote(locale: Locale = .current) -> String {
        let searches = 1_000
        let price = rateText(APIPricing.webSearch * Double(searches), locale: locale)
        return String(localized: "Websuchen kosten \(price) pro \(searches.formatted(.number.locale(locale))) Suchen.")
    }

    /// How a model missing from the table is priced, as `APIPricing.pricing(for:)`
    /// does it: like the newest of its family, else at Claude Code's default.
    static func estimateNote(locale: Locale = .current) -> String {
        let standIns = APIPricing.families.map { family in
            // Named like a model without a version: "claude-mythos" is "Mythos".
            let names = family.names.map { APIPricing.displayName(for: "claude-\($0)") }
            let standIn = APIPricing.displayName(for: family.standIn)
            return String(localized: "\(names.formatted(.list(type: .and).locale(locale))) wie \(standIn)")
        }
        let families = standIns.formatted(.list(type: .and).locale(locale))
        let input = rateText(APIPricing.unknownFamily.standard.input, locale: locale)
        let output = rateText(APIPricing.unknownFamily.standard.output, locale: locale)
        return String(localized: "Fehlt ein Modell hier, rechnet die App mit den Preisen des neuesten seiner Familie: \(families). Ohne bekannte Familie nimmt sie wie Claude Code \(input) für die Eingabe und \(output) für die Ausgabe. Solche Beträge sind als „geschätzt“ markiert.")
    }
}
