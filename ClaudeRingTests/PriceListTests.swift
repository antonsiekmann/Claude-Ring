import Foundation
import Testing
@testable import ClaudeRing

/// The built-in list prices as the statistics show them in a table.
struct PriceListTests {
    private let german = Locale(identifier: "de_DE")

    @Test func `Lists every model the app knows with its rates`() {
        let rows: [PriceList.Row] = PriceList().rows
        #expect(rows.count == APIPricing.models.count)
        #expect(Set(rows.map(\.id)) == Set(APIPricing.models.keys))
        for row in rows {
            // Named like in the models card, priced like every answer.
            #expect(row.name == APIPricing.displayName(for: row.id))
            #expect(row.pricing == APIPricing.models[row.id], "\(row.id)")
        }
    }

    @Test func `Shows the rates in the columns of the table`() throws {
        let haiku: PriceList.Row = try #require(PriceList().rows.first { $0.id == "claude-haiku-5-5" })
        #expect(haiku.name == "Haiku 5.5")
        // Input, output, cache writes for 5 minutes and 1 hour, cache reads.
        let standard: [String] = PriceList.rateTexts(haiku.pricing.standard, locale: german)
        #expect(standard == ["0,10\u{A0}$", "0,50\u{A0}$", "0,125\u{A0}$", "0,20\u{A0}$", "0,01\u{A0}$"])

        // Above 100,000 prompt tokens, in a line of its own.
        let longPrompt: ModelPricing.LongPrompt = try #require(haiku.pricing.longPrompt)
        let long: [String] = PriceList.rateTexts(longPrompt.rates, locale: german)
        #expect(long == ["0,50\u{A0}$", "2,50\u{A0}$", "0,625\u{A0}$", "1,00\u{A0}$", "0,05\u{A0}$"])
        #expect(PriceList.longPromptLabel(longPrompt, locale: german) == "über 100.000 Prompt-Tokens")

        let opus: PriceList.Row = try #require(PriceList().rows.first { $0.id == "claude-opus-4-1" })
        #expect(opus.name == "Opus 4.1")
        let opusRates: [String] = PriceList.rateTexts(opus.pricing.standard, locale: Locale(identifier: "en_US"))
        #expect(opusRates == ["$15.00", "$75.00", "$18.75", "$30.00", "$1.50"])
    }

    @Test func `Rounds the rates to cents and keeps a third decimal`() {
        #expect(PriceList.rateText(0.1, locale: german) == "0,10\u{A0}$")
        #expect(PriceList.rateText(3.75, locale: german) == "3,75\u{A0}$")
        #expect(PriceList.rateText(15, locale: german) == "15,00\u{A0}$")
        #expect(PriceList.rateText(1.6, locale: german) == "1,60\u{A0}$")
        // Haiku 5.5's cache writes: not rounded to another price.
        #expect(PriceList.rateText(0.125, locale: german) == "0,125\u{A0}$")
        // The binary number's noise doesn't show: 0.1 + 0.2 is 0.30000000000000004.
        let noisy: Double = 0.1 + 0.2
        #expect(PriceList.rateText(noisy, locale: german) == "0,30\u{A0}$")
        let usOnly: Double = 8 * APIPricing.usInferenceFactor
        #expect(PriceList.rateText(usOnly, locale: german) == "8,80\u{A0}$")
        #expect(PriceList.rateText(0.625, locale: Locale(identifier: "en_US")) == "$0.625")
    }

    /// Fable and Mythos are one family; within a family the numbers in the
    /// id decide, Opus 4.1 above Opus 4; models of no known family come last,
    /// and a family without models leaves no gap.
    @Test func `Orders the models by family with the newest first`() {
        let rates = TokenRates(input: 1, output: 5, cacheWrite5m: 1.25, cacheWrite1h: 2, cacheRead: 0.1)
        let pricing = ModelPricing(standard: rates)
        let models: [String: ModelPricing] = [
            "claude-3-5-haiku": pricing, "claude-haiku-5-5": pricing, "claude-mythos-5-2": pricing,
            "claude-fable-5-2": pricing, "claude-opus-4": pricing, "claude-opus-4-1": pricing,
            "claude-opus-5": pricing, "gateway-model": pricing,
        ]
        let list = PriceList(models: models)

        #expect(list.families.map(\.id) == ["fable/mythos", "opus", "haiku", ""])
        let names: [String] = list.rows.map(\.name)
        #expect(names == ["Fable 5.2", "Mythos 5.2", "Opus 5", "Opus 4.1", "Opus 4", "Haiku 5.5", "Haiku 3.5", "gateway-model"])
    }

    @Test func `Orders the built-in models like the families`() {
        let families: [PriceList.FamilyRows] = PriceList().families
        #expect(families.map(\.id) == ["fable/mythos", "opus", "sonnet", "haiku"])
        let sonnets: [String] = families.first { $0.id == "sonnet" }?.rows.map(\.name) ?? []
        #expect(sonnets == ["Sonnet 5.5", "Sonnet 5", "Sonnet 4.6", "Sonnet 4.5", "Sonnet 4", "Sonnet 3.7", "Sonnet 3.5"])
        #expect(families.first?.rows.first?.name == "Fable 5.2")
    }

    /// The note names one factor per model, so its fast rates must be that
    /// multiple of its standard rates for every kind of token.
    @Test func `Charges one factor for every kind of token in fast mode`() throws {
        var checked = 0
        for (model, pricing) in APIPricing.models {
            guard let fast = pricing.fast else { continue }
            let factor: Double = try #require(PriceList.fastFactor(of: pricing))
            let standard: TokenRates = pricing.standard
            let pairs: [(fast: Double, standard: Double)] = [
                (fast.input, standard.input), (fast.output, standard.output), (fast.cacheWrite5m, standard.cacheWrite5m),
                (fast.cacheWrite1h, standard.cacheWrite1h), (fast.cacheRead, standard.cacheRead),
            ]
            for pair in pairs {
                #expect(abs(pair.fast - pair.standard * factor) < 1e-9, "\(model)")
            }
            checked += 1
        }
        #expect(checked > 0)
    }

    @Test func `Names the factor of fast mode for its models`() {
        let note: String? = PriceList().fastModeNote(locale: german)
        #expect(note == "Fast-Modus: das 2-Fache bei Fable 5.2, Mythos 5.2, Opus 5.5, Opus 5 und Opus 4.8; das 6-Fache bei Opus 4.7 und Opus 4.6.")

        let withoutFastMode = PriceList(models: ["claude-sonnet-5-5": ModelPricing(standard: TokenRates(
            input: 2, output: 10, cacheWrite5m: 2.5, cacheWrite1h: 4, cacheRead: 0.1
        ))])
        #expect(withoutFastMode.fastModeNote(locale: german) == nil)
    }

    @Test func `Notes US-only inference and web searches at their prices`() {
        #expect(PriceList.usInferenceNote(locale: german) == "Mit US-Inferenz kosten alle Tokens das 1,1-Fache.")
        #expect(PriceList.webSearchNote(locale: german) == "Websuchen kosten 10,00\u{A0}$ pro 1.000 Suchen.")
    }

    /// The note on unknown models says what `APIPricing.pricing(for:)` does.
    @Test func `Names the stand-ins unknown models are priced with`() throws {
        let note: String = PriceList.estimateNote(locale: german)
        #expect(note.contains(": Fable und Mythos wie Fable 5.2, Opus wie Opus 5.5, Sonnet wie Sonnet 5.5 und Haiku wie Haiku 5.5."))
        #expect(note.contains(" 5,00\u{A0}$ für die Eingabe und 25,00\u{A0}$ für die Ausgabe."))

        for family in APIPricing.families {
            let standIn: ModelPricing = try #require(APIPricing.models[family.standIn], "\(family.standIn) isn't listed")
            for name in family.names {
                let unlisted = APIPricing.pricing(for: "claude-\(name)-9")
                #expect(unlisted.isEstimate)
                #expect(unlisted.pricing == standIn, "\(name)")
            }
        }
        let unknown = APIPricing.pricing(for: "claude-lyric-1")
        #expect(unknown.isEstimate)
        #expect(unknown.pricing == APIPricing.unknownFamily)
    }
}
