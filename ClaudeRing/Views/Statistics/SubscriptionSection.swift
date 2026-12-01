import SwiftUI

/// The 30 days at API prices next to the monthly price of the plan. Without
/// a price of their own, Pro and Max use their list price. The plan is paid
/// by the month, so the card stays on 30 days while the window shows 7.
struct SubscriptionSection: View {
    @Bindable var settings: AppSettings
    /// Read here rather than by the window, so a new plan redraws only this card.
    let monitor: UsageMonitor
    /// The last 30 days at API list prices, in US dollars, whatever the window's period.
    let apiValue: Double
    /// The period of the window's other cards; the caption tells when it isn't this card's.
    var windowPeriod: StatisticsPeriod = .thirtyDays

    private var planName: String? { monitor.planName }

    private var suggestion: Double? {
        SubscriptionValue.suggestedMonthlyPrice(forPlan: planName)
    }

    /// Zero or less means no price, like an empty field.
    private var price: Binding<Double?> {
        Binding(
            get: { settings.monthlyPlanPrice },
            set: { settings.monthlyPlanPrice = $0.flatMap { $0 > 0 ? $0 : nil } }
        )
    }

    var body: some View {
        StatisticsCard(.subscription) {
            HStack(spacing: 8) {
                Text("Monatspreis deines Abos")
                Spacer(minLength: 12)
                TextField(
                    "Monatspreis deines Abos",
                    value: price,
                    format: .number.precision(.fractionLength(0...2)),
                    prompt: suggestion.map { Text($0, format: .number) } ?? Text("Betrag")
                )
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
                Text("US-Dollar")
                    .foregroundStyle(.secondary)
            }

            if let multiple = SubscriptionValue.multiple(of: apiValue, monthlyPrice: settings.monthlyPlanPrice ?? suggestion) {
                comparison(multiple)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Trag den Monatspreis ein, um ihn mit den API-Preisen zu vergleichen.")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                if windowPeriod == .sevenDays {
                    Text("Auch bei „7 Tage“ vergleicht diese Karte die letzten 30 Tage mit dem Monatspreis.")
                }
                if settings.monthlyPlanPrice == nil, let suggestion, let planName {
                    Text("Ohne Eintrag gilt der Listenpreis von \(planName): \(suggestion, format: .currency(code: "USD").precision(.fractionLength(0))) im Monat.")
                }
                Text("Ein Vergleichswert: Mit dem Abo zahlst du diese Beträge nicht, und Chats auf claude.ai sind nicht mitgezählt.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "das 9-Fache" from three times on, one decimal below, a percentage
    /// below the price itself.
    private func comparison(_ multiple: Double) -> Text {
        let value = apiValue.formatted(.currency(code: "USD").precision(.fractionLength(0)))
        guard multiple >= 1 else {
            let percent = multiple.formatted(.percent.precision(.fractionLength(0)))
            return Text("30 Tage zu API-Preisen: \(value) – \(percent) deines Abos")
        }
        let factor = multiple.formatted(.number.precision(.fractionLength(multiple < 3 ? 1 : 0)))
        return Text("30 Tage zu API-Preisen: \(value) – das \(factor)-Fache deines Abos")
    }
}
