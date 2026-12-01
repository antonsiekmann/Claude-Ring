import AppKit
import SwiftUI

/// The built-in API list prices, in the popover of "Eingebaute Preise" below
/// the daily cost: every model the app knows with its rates per million
/// tokens, Haiku 5.5's long-prompt rates in a line of their own, and what
/// fast mode, US-only inference, web searches and unknown models cost.
struct PriceListView: View {
    let list: PriceList
    @Environment(\.locale) private var locale

    /// The popover's width; its height follows the content.
    nonisolated static let width: CGFloat = 540

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Eingebaute Preise")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("API-Listenpreise vom \(APIPricing.pricesAsOfText(locale: locale)), in US-Dollar pro Million Tokens")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            PriceTable(list: list)
            PriceNotes(list: list)
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
    }
}

/// The price table in its popover, which scrolls where the screen is lower
/// than the table: a popover doesn't shrink to fit by itself.
struct PriceListPopover: View {
    var maxHeight: CGFloat = Self.screenHeight

    /// The screen of the statistics window, less room for the menu bar and
    /// the popover's arrow.
    private static var screenHeight: CGFloat {
        max(320, (NSScreen.main?.visibleFrame.height ?? 800) - 80)
    }

    var body: some View {
        ScrollView {
            PriceListView(list: PriceList())
        }
        .frame(maxHeight: maxHeight)
    }
}

/// A row per model and a column per kind of token, the families between
/// dividers.
private struct PriceTable: View {
    let list: PriceList

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 4) {
            // The two durations of the cache writes under one heading.
            GridRow {
                ForEach(0..<3, id: \.self) { _ in
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                }
                Text("Cache schreiben")
                    .gridCellColumns(2)
                    .gridCellAnchor(.center)
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            GridRow {
                Text("Modell")
                    .gridColumnAlignment(.leading)
                Text("Eingabe")
                Text("Ausgabe")
                Text("5 Min.")
                Text("1 Std.")
                Text("Cache lesen")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            ForEach(list.families) { family in
                Divider()
                ForEach(family.rows) { row in
                    PriceRow(name: row.name, rates: row.pricing.standard)
                    if let longPrompt = row.pricing.longPrompt {
                        LongPromptRow(longPrompt: longPrompt)
                    }
                }
            }
        }
        .font(.callout)
        .monospacedDigit()
    }
}

/// A model's rates. A view of its own, as a view built by a method with an
/// opaque result crashed SwiftUI inside grid rows.
private struct PriceRow: View {
    let name: String
    let rates: TokenRates
    @Environment(\.locale) private var locale

    var body: some View {
        let texts = PriceList.rateTexts(rates, locale: locale)
        GridRow {
            Text(name)
                .fixedSize()
            ForEach(texts.indices, id: \.self) { index in
                Text(texts[index])
            }
        }
    }
}

/// The higher rates for a long prompt, below the model's own.
private struct LongPromptRow: View {
    let longPrompt: ModelPricing.LongPrompt
    @Environment(\.locale) private var locale

    var body: some View {
        let texts = PriceList.rateTexts(longPrompt.rates, locale: locale)
        GridRow {
            // As wide as it needs, like the names: the grid shares its width
            // out among the columns and would cut the label off.
            Text(PriceList.longPromptLabel(longPrompt, locale: locale))
                .font(.caption)
                .fixedSize()
                .padding(.leading, 10)
                .help(PriceList.longPromptHelp(longPrompt, locale: locale))
            ForEach(texts.indices, id: \.self) { index in
                Text(texts[index])
            }
        }
        .foregroundStyle(.secondary)
    }
}

/// What the prices are for, and what the table leaves out: fast mode,
/// US-only inference, web searches and models the app doesn't know.
private struct PriceNotes: View {
    let list: PriceList
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mit diesen Preisen rechnet die App aus, was die Tokens über die API gekostet hätten. Das ist nicht, was ein Claude-Abo kostet: Mit einem Abo zahlst du diese Preise nicht.")
            if let fastMode = list.fastModeNote(locale: locale) {
                Text(fastMode)
            }
            Text(PriceList.usInferenceNote(locale: locale))
            Text(PriceList.webSearchNote(locale: locale))
            Text(PriceList.estimateNote(locale: locale))
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
