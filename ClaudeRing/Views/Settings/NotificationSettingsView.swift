import SwiftUI
import UserNotifications

struct NotificationSettingsView: View {
    @Bindable var settings: AppSettings
    let notifier: UsageNotifier
    /// Offers the projects for a budget; nil offers none.
    var tokenUsage: TokenUsageStore?

    private static let warningOptions = [50, 60, 70, 75, 80, 85, 90]
    fileprivate static let criticalOptions = [80, 85, 90, 95, 98]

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
            set: { settings.dailyBudget = max(1, $0) }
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
            set: { settings.weeklyBudget = max(1, $0) }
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
            set: { settings.expensiveSessionAmount = max(1, $0) }
        )
    }

    var body: some View {
        Form {
            Section {
                Toggle("Mitteilungen senden", isOn: $settings.notificationsEnabled)
                if let until = settings.notificationsPausedUntil, until > .now {
                    LabeledContent("Pausiert bis \(StatusItemController.pauseEndText(until))") {
                        Button("Fortsetzen") { settings.notificationsPausedUntil = nil }
                    }
                }
                if settings.notificationsEnabled && notifier.authorization == .denied {
                    LabeledContent {
                        Button("Systemeinstellungen") { notifier.openSystemSettings() }
                    } label: {
                        Label("Mitteilungen sind für Claude Ring ausgeschaltet.", systemImage: "exclamationmark.triangle")
                    }
                } else if settings.notificationsEnabled && notifier.authorization == .notDetermined {
                    // The permission prompt of macOS was dismissed or is still
                    // open; until it is answered, nothing gets delivered.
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
                Picker("Warnung", selection: $settings.warningThreshold) {
                    ForEach(Self.warningOptions, id: \.self) { percent in
                        ThresholdLabel(usedPercent: percent, value: settings.menuBarValue).tag(percent)
                    }
                }
                Picker("Kritisch", selection: $settings.criticalThreshold) {
                    ForEach(Self.criticalOptions.filter { $0 > settings.warningThreshold }, id: \.self) { percent in
                        ThresholdLabel(usedPercent: percent, value: settings.menuBarValue).tag(percent)
                    }
                }
            } header: {
                Text("Schwellen")
            } footer: {
                Text("Ring und Balken färben sich an diesen Schwellen orange und rot; mit eingeschalteten Mitteilungen kommt dann jeweils eine Meldung.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Auch für die Wochenlimits", isOn: $settings.notifiesForWeekly)
                Toggle("Melden, wenn die Sitzung zurückgesetzt wurde", isOn: $settings.notifiesOnSessionReset)
            } footer: {
                Text("Jede Schwelle meldet sich höchstens einmal pro Zeitraum. Die Reset-Meldung kommt nur, wenn vorher die Warnschwelle erreicht war.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Toggle("Melden, bevor das Sitzungslimit erreicht ist", isOn: $settings.notifiesBeforeSessionLimit)
                Toggle("Melden, bevor das Wochenlimit erreicht ist", isOn: $settings.notifiesBeforeWeeklyLimit)
            } header: {
                Text("Vorhersage")
            } footer: {
                Text("Kommt etwa 30 Minuten vorher, wenn die Sitzung beim bisherigen Tempo vor dem Reset aufgebraucht ist, und höchstens einmal pro Sitzung; fürs Wochenlimit bis zu einen Tag vorher und einmal pro Woche. Die Vorhersage steht auch im Popover.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Toggle("Melden, wenn Claude Code auf dich wartet", isOn: $settings.notifiesWhenWaiting)
            } header: {
                Text("Claude Code")
            } footer: {
                Text("Kommt, wenn eine Sitzung 10 Sekunden lang auf eine Antwort oder Freigabe wartet, und verschwindet, sobald sie weiterläuft. Ein Klick holt das Terminal nach vorn. Braucht die Statusanzeige unter Claude Code.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Toggle("Melden, wenn Claude Code fertig ist", isOn: $settings.notifiesWhenDone)
                Picker("Nach mindestens", selection: $settings.doneAlertMinimum) {
                    ForEach(DoneAlertMinimum.allCases) { minimum in
                        Text(minimum.label).tag(minimum)
                    }
                }
                .disabled(!settings.notifiesWhenDone)
            } footer: {
                Text("Kommt, wenn eine Sitzung im Terminal fertig ist, nachdem sie mindestens so lange gearbeitet hat, mit Projektordner und Dauer; nicht, solange ihr Terminal vorn ist, und nicht nach einem Abbruch mit Esc. Ein Klick holt das Terminal nach vorn. Braucht die Statusanzeige unter Claude Code.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Toggle("Melden, wenn der Kontext einer Sitzung fast voll ist", isOn: $settings.notifiesWhenContextFull)
            } footer: {
                Text("Kommt einmal, kurz bevor Claude Code die Unterhaltung einer Sitzung von selbst komprimiert: bei einem Kontextfenster von 1 Mio. Tokens ab 90 %, bei 200.000 ab 72 %. Braucht den Token-Verbrauch unter Einstellungen ▸ Popover.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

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
                Toggle("Teure Sitzungen melden", isOn: expensiveSessionsEnabled)
                if settings.expensiveSessionAmount != nil {
                    BudgetAmountField(title: "Teuer ab", amount: expensiveSessionAmount)
                }
                Toggle("Tagesrückblick am Abend", isOn: $settings.notifiesDailyDigest)
                if settings.notifiesDailyDigest {
                    Picker("Uhrzeit", selection: $settings.dailyDigestHour) {
                        ForEach(DailyDigest.hours, id: \.self) { hour in
                            Text(DailyDigest.hourText(hour)).tag(hour)
                        }
                    }
                }
                Toggle("Wochenrückblick nach dem Reset", isOn: $settings.notifiesWeeklyDigest)
                Toggle("Monatsrückblick am Monatsanfang", isOn: $settings.notifiesMonthlyDigest)
            } header: {
                Text("Kosten")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Beträge zu API-Listenpreisen, nur Claude Code auf diesem Mac; dafür liest die App die Protokolle von Claude Code, nur die Zähler. Das Tagesbudget meldet sich höchstens einmal am Tag, das Wochenbudget einmal pro Woche, gezählt ab dem letzten Reset des Wochenlimits. Eine laufende Claude-Code-Sitzung meldet sich einmal, sobald sie samt Subagenten mehr als den eingestellten Betrag gekostet hat (braucht die Statusanzeige unter Claude Code); ein Klick holt ihr Terminal nach vorn, nach ihrem Ende die Statistik. Der Wochenrückblick kommt nach dem Reset des Wochenlimits, mit seinem Höchststand, den Tokens und den Kosten der Woche; der Monatsrückblick am Monatsersten, mit dem Vormonat im Vergleich zum Abo.")
                    Text("Der Tagesrückblick kommt einmal am Tag ab der gewählten Uhrzeit: Kosten, Tokens und Arbeitszeit des Tages und, soweit der Verlauf es kennt, wie viel vom Wochenlimit heute genutzt wurde. Hat Claude Code bis dahin nichts getan, kommt keiner.")
                    Text("Ein Projekt mit Budget meldet sich einmal im Kalendermonat, sobald es seit dem Monatsersten mehr als den eingestellten Betrag gekostet hat, nach einer Erhöhung auch erneut; ein Klick zeigt es in der Statistik, wo der Tooltip seiner Zeile unter „Projekte“ den Stand nennt. Zur Auswahl stehen die Projekte, in denen Claude Code in den letzten 30 Tagen gearbeitet hat.")
                }
                .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Toggle("Störungen bei Claude anzeigen", isOn: $settings.checksAnthropicStatus)
                Toggle("Bei einer neuen Störung melden", isOn: $settings.notifiesAboutIncidents)
                    .disabled(!settings.notificationsEnabled || !settings.checksAnthropicStatus)
            } header: {
                Text("Claude-Status")
            } footer: {
                Text("Fragt alle 10 Minuten und beim Öffnen des Popovers die öffentliche Statusseite status.claude.com ab, ohne Daten über dich. Bei einer Störung zeigt das Popover einen Hinweis; die Mitteilung kommt einmal pro Störung und noch einmal, wenn sie behoben ist. Die Statistik zeigt die Störungen der letzten 30 Tage und fragt dafür beim Öffnen, höchstens einmal pro Stunde.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Melden, wenn eine neue Version verfügbar ist", isOn: $settings.notifiesAboutUpdates)
            } header: {
                Text("Updates")
            } footer: {
                Text("Einmal pro Version. Ein Klick auf die Mitteilung öffnet die Einstellungen mit dem Update.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!settings.notificationsEnabled)

            Section {
                Button("Test-Mitteilung senden") { notifier.sendTest() }
                    .disabled(!settings.notificationsEnabled || notifier.authorization != .authorized)
            }
        }
        .formStyle(.grouped)
        .task { await notifier.refreshAuthorization() }
        .notificationPermissionRequest(settings: settings, notifier: notifier)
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

/// The projects' monthly budgets in the cost section: a row with a menu to
/// add one of the projects of the last 30 days, named like in the
/// statistics' project menu, then a row per budget.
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
                settings.projectBudgets[index].amount = max(1, amount)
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

/// A threshold in the unit the menu bar shows: "20 % übrig" or "80 % genutzt".
private struct ThresholdLabel: View {
    let usedPercent: Int
    let value: MenuBarValue

    var body: some View {
        switch value {
        case .remaining, .costToday, .sessionCost, .sessionReset, .weeklyReset, .workingTimeToday: Text("ab \(100 - usedPercent) % übrig")
        case .used: Text("ab \(usedPercent) % genutzt")
        }
    }
}

/// Asks for permission when notifications get switched on. Kept apart so that
/// only this modifier re-runs when the toggle changes.
private struct NotificationPermissionRequest: ViewModifier {
    let settings: AppSettings
    let notifier: UsageNotifier

    func body(content: Content) -> some View {
        content
            .onChange(of: settings.notificationsEnabled) { _, isEnabled in
                guard isEnabled else { return }
                Task { await notifier.requestAuthorization() }
            }
            .onChange(of: settings.warningThreshold) { _, warning in
                if settings.criticalThreshold <= warning {
                    settings.criticalThreshold = NotificationSettingsView.criticalOptions.first { $0 > warning } ?? 98
                }
            }
    }
}

private extension View {
    func notificationPermissionRequest(settings: AppSettings, notifier: UsageNotifier) -> some View {
        modifier(NotificationPermissionRequest(settings: settings, notifier: notifier))
    }
}
