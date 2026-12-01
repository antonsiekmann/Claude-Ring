import SwiftUI
import UserNotifications

/// Settings ▸ Kosten: budgets, expensive sessions and summaries of what
/// Claude Code costs at API list prices. All of them arrive as notifications,
/// so while those are off the groups stay dimmed like in the Mitteilungen
/// tab, and a note leads there.
struct CostSettingsView: View {
    @Bindable var settings: AppSettings
    /// Offers the projects for a budget; nil offers none.
    var tokenUsage: TokenUsageStore?
    /// Switches to the Mitteilungen tab, which has the switch for notifications.
    var openNotifications: () -> Void = {}
    /// Tells whether macOS lets the notifications through; nil leaves that out.
    var notifier: UsageNotifier?

    /// The daily budget is on while it has a value; switching it on starts at 100 dollars.
    private var budgetEnabled: Binding<Bool> {
        Binding(
            get: { settings.dailyBudget != nil },
            set: { settings.dailyBudget = $0 ? (settings.dailyBudget ?? 100) : nil }
        )
    }

    private var budget: Binding<Double> {
        Binding(
            get: { settings.dailyBudget ?? 100 },
            set: { settings.dailyBudget = BudgetAmount.clamped($0) }
        )
    }

    /// Like the daily budget; switching it on starts at 500 dollars.
    private var weeklyBudgetEnabled: Binding<Bool> {
        Binding(
            get: { settings.weeklyBudget != nil },
            set: { settings.weeklyBudget = $0 ? (settings.weeklyBudget ?? 500) : nil }
        )
    }

    private var weeklyBudget: Binding<Double> {
        Binding(
            get: { settings.weeklyBudget ?? 500 },
            set: { settings.weeklyBudget = BudgetAmount.clamped($0) }
        )
    }

    /// Like the budgets; switching it on starts at 50 dollars per session.
    private var expensiveSessionsEnabled: Binding<Bool> {
        Binding(
            get: { settings.expensiveSessionAmount != nil },
            set: { settings.expensiveSessionAmount = $0 ? (settings.expensiveSessionAmount ?? 50) : nil }
        )
    }

    private var expensiveSessionAmount: Binding<Double> {
        Binding(
            get: { settings.expensiveSessionAmount ?? 50 },
            set: { settings.expensiveSessionAmount = BudgetAmount.clamped($0) }
        )
    }

    var body: some View {
        Form {
            if !settings.notificationsEnabled {
                Section {
                    LabeledContent {
                        Button("Mitteilungen einschalten …", action: openNotifications)
                    } label: {
                        Label("Mitteilungen sind ausgeschaltet.", systemImage: "bell.slash")
                    }
                }
            } else if let notifier, notifier.authorization == .denied {
                // Like in the Mitteilungen tab: none of these would arrive.
                Section {
                    LabeledContent {
                        Button("Systemeinstellungen") { notifier.openSystemSettings() }
                    } label: {
                        Label("Mitteilungen sind für Claude Ring ausgeschaltet.", systemImage: "exclamationmark.triangle")
                    }
                }
            } else if let notifier, notifier.authorization == .notDetermined {
                Section {
                    LabeledContent {
                        Button("Erlauben …") {
                            Task {
                                await notifier.requestAuthorization()
                                // No new prompt came up: only System Settings is left.
                                if notifier.authorization == .notDetermined { notifier.openSystemSettings() }
                            }
                        }
                    } label: {
                        Label("Mitteilungen sind noch nicht erlaubt.", systemImage: "bell.slash")
                    }
                }
            }

            Section {
                Toggle("Tagesbudget überwachen", isOn: budgetEnabled)
                if settings.dailyBudget != nil {
                    BudgetAmountField(title: "Höchstens pro Tag", amount: budget)
                }
                Toggle("Wochenbudget überwachen", isOn: weeklyBudgetEnabled)
                if settings.weeklyBudget != nil {
                    BudgetAmountField(title: "Höchstens pro Woche", amount: weeklyBudget)
                }
                ProjectBudgetRows(settings: settings, tokenUsage: tokenUsage)
            } header: {
                Text("Budgets")
            } footer: {
                Text("Beträge zu API-Listenpreisen, nur Claude Code auf diesem Mac und nur aus den Zählern seiner Protokolle; das Tagesbudget meldet sich höchstens einmal am Tag, das Wochenbudget einmal pro Woche, gezählt ab dem letzten Reset des Wochenlimits. Ein Projekt mit Budget meldet sich einmal im Kalendermonat, sobald es seit dem Monatsersten mehr gekostet hat, nach einer Erhöhung erneut; ein Klick zeigt es in der Statistik, wo unter seinem Namen der Stand steht. Zur Auswahl stehen die Projekte der letzten 30 Tage.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Toggle("Teure Sitzungen melden", isOn: expensiveSessionsEnabled)
                if settings.expensiveSessionAmount != nil {
                    BudgetAmountField(title: "Teuer ab", amount: expensiveSessionAmount)
                }
            } header: {
                Text("Sitzungen")
            } footer: {
                Text("Eine laufende Sitzung meldet sich einmal, sobald sie samt Subagenten mehr als den eingestellten Betrag gekostet hat; ein Klick holt ihr Terminal nach vorn, nach ihrem Ende die Statistik. Braucht die Statusanzeige unter Claude Code.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Toggle("Tagesrückblick am Abend", isOn: $settings.notifiesDailyDigest)
                if settings.notifiesDailyDigest {
                    Picker("Uhrzeit", selection: $settings.dailyDigestHour) {
                        ForEach(DailyDigest.hours, id: \.self) { hour in
                            Text(DailyDigest.hourText(hour)).tag(hour)
                        }
                    }
                    // The quiet hours hold it past midnight; the morning brings the day before.
                    if DailyDigest.isHeldOvernight(hour: settings.dailyDigestHour, by: settings.quietHours) {
                        Label("Diese Uhrzeit liegt in der Ruhezeit, daher kommt der Tagesrückblick erst am nächsten Morgen.",
                              systemImage: "moon.zzz")
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Wochenrückblick nach dem Reset", isOn: $settings.notifiesWeeklyDigest)
                Toggle("Monatsrückblick am Monatsanfang", isOn: $settings.notifiesMonthlyDigest)
            } header: {
                Text("Rückblicke")
            } footer: {
                Text("Der Tagesrückblick kommt ab der gewählten Uhrzeit mit Kosten, Tokens und Arbeitszeit des Tages und, soweit bekannt, wie viel vom Wochenlimit heute genutzt wurde; hat Claude Code bis dahin nichts getan, kommt keiner. Der Wochenrückblick kommt nach dem Reset des Wochenlimits mit Höchststand, Tokens und Kosten der Woche, der Monatsrückblick am Monatsersten mit dem Vormonat im Vergleich zum Abo.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)
        }
        .formStyle(.grouped)
    }
}

/// What the amount fields keep: 1 to 1,000,000 US dollars. "∞" or "1e309"
/// typed into one parse as infinity, which the settings can't store.
enum BudgetAmount {
    static let range: ClosedRange<Double> = 1...1_000_000

    static func clamped(_ amount: Double) -> Double {
        // NaN would pass min and max unchanged.
        guard !amount.isNaN else { return range.lowerBound }
        return min(max(amount, range.lowerBound), range.upperBound)
    }
}

/// An amount in US dollars below its toggle: a budget, or from where a
/// session counts as expensive.
private struct BudgetAmountField: View {
    let title: LocalizedStringKey
    @Binding var amount: Double

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 12)
            TextField(title, value: $amount, format: .number.precision(.fractionLength(0...2)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
            Text("US-Dollar")
                .foregroundStyle(.secondary)
        }
    }
}

/// The projects' monthly budgets: a row with a menu to add one of the
/// projects of the last 30 days, named like in the statistics' project
/// menu, then a row per budget.
private struct ProjectBudgetRows: View {
    let settings: AppSettings
    let tokenUsage: TokenUsageStore?

    var body: some View {
        let options = tokenUsage.map { ProjectFilter.options(in: $0) } ?? []
        let budgeted = Set(settings.projectBudgets.map(\.project))
        let addable = options.filter { !budgeted.contains($0.id) }
        LabeledContent("Projektbudgets") {
            Menu("Projekt hinzufügen") {
                ForEach(addable) { option in
                    Button(option.title) { add(option) }
                }
            }
            .fixedSize()
            .disabled(addable.isEmpty)
        }
        .task(id: settings.notificationsEnabled) {
            // Nothing else may have read the transcripts yet, such as with
            // the token card switched off.
            guard settings.notificationsEnabled, let tokenUsage, tokenUsage.lastScan == nil else { return }
            await tokenUsage.scan()
        }
        ForEach(settings.projectBudgets) { budget in
            // The menu's title while the project has answers, which tells namesakes apart.
            ProjectBudgetRow(title: options.first { $0.id == budget.project }?.title ?? budget.name,
                             amount: amount(of: budget.project), remove: { remove(budget.project) })
        }
    }

    private func add(_ option: ProjectFilter.Option) {
        settings.projectBudgets.append(ProjectBudget(project: option.id, name: option.title, amount: ProjectBudget.defaultAmount))
    }

    private func remove(_ project: String) {
        settings.projectBudgets.removeAll { $0.project == project }
    }

    private func amount(of project: String) -> Binding<Double> {
        Binding(
            get: { settings.projectBudgets.first { $0.project == project }?.amount ?? ProjectBudget.defaultAmount },
            set: { amount in
                guard let index = settings.projectBudgets.firstIndex(where: { $0.project == project }) else { return }
                settings.projectBudgets[index].amount = BudgetAmount.clamped(amount)
            }
        )
    }
}

/// A project's monthly budget: the project, its amount and a button to
/// remove it.
private struct ProjectBudgetRow: View {
    let title: String
    @Binding var amount: Double
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: title)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(title)
            Spacer(minLength: 12)
            TextField("Monatsbudget für „\(title)“", value: $amount, format: .number.precision(.fractionLength(0...2)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
            Text("US-Dollar pro Monat")
                .foregroundStyle(.secondary)
            Button(action: remove) {
                Image(systemName: "minus.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Budget entfernen")
            .accessibilityLabel(Text("Budget für „\(title)“ entfernen"))
        }
    }
}
