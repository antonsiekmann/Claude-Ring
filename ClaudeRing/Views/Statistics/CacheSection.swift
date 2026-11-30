import SwiftUI

/// How much of the prompts came from the cache and what that saved.
struct CacheSection: View {
    let cache: CacheSavings

    var body: some View {
        let readShare = cache.readShare ?? 0
        StatisticsCard("Prompt-Cache") {
            HStack(alignment: .firstTextBaseline, spacing: 28) {
                StatFigure(
                    value: Text(readShare, format: .percent.precision(.fractionLength(0))),
                    label: "der Prompt-Tokens aus dem Cache"
                )
                StatFigure(value: Text(cache.savedByReads, format: .currency(code: "USD")), label: "durch Cache-Lesen gespart")
                Spacer(minLength: 0)
            }
            ShareBar(fraction: readShare, color: StatisticsPalette.accent, height: 8)
            VStack(alignment: .leading, spacing: 4) {
                Text("Cache lesen \(Self.tokens(cache.cacheRead)) · Cache schreiben \(Self.tokens(cache.cacheWrite)) · Eingabe ohne Cache \(Self.tokens(cache.input))")
                    .monospacedDigit()
                Text(summary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        let surcharge = cache.writeSurcharge.formatted(.currency(code: "USD"))
        let net = abs(cache.netSavings).formatted(.currency(code: "USD"))
        return cache.netSavings >= 0
            ? String(localized: "Aus dem Cache gelesene Tokens kosten nur einen Bruchteil der normalen Eingabe. Das Schreiben in den Cache kostete \(surcharge) mehr; unterm Strich hat der Cache \(net) gespart.")
            : String(localized: "Aus dem Cache gelesene Tokens kosten nur einen Bruchteil der normalen Eingabe. Das Schreiben in den Cache kostete \(surcharge) mehr; unterm Strich hat der Cache \(net) mehr gekostet.")
    }

    private static func tokens(_ value: Int) -> String {
        value.formatted(.number.notation(.compactName))
    }
}
