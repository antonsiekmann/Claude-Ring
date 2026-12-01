import SwiftUI
import UserNotifications

struct NotificationSettingsView: View {
    @Bindable var settings: AppSettings
    let notifier: UsageNotifier

    private static let warningOptions = [50, 60, 70, 75, 80, 85, 90]
    fileprivate static let criticalOptions = [80, 85, 90, 95, 98]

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

            QuietHoursSection(settings: settings)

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

/// A daily time without notifications, such as the night, from–to on the
/// clock; it may span midnight.
private struct QuietHoursSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            Toggle("Keine Mitteilungen in der Ruhezeit", isOn: $settings.quietHoursEnabled)
            LabeledContent("Täglich") {
                HStack(spacing: 6) {
                    DatePicker("Von", selection: time(\.quietHoursStart), displayedComponents: .hourAndMinute)
                    Text("bis")
                    DatePicker("Bis", selection: time(\.quietHoursEnd), displayedComponents: .hourAndMinute)
                }
                .labelsHidden()
            }
            .disabled(!settings.quietHoursEnabled)
        } header: {
            Text("Ruhezeiten")
        } footer: {
            Text("Wie in einer Pause kommen Budgets, teure Sitzungen sowie Tages- und Monatsrückblick danach, wenn sie dann noch gelten; die übrigen Mitteilungen entfallen. Währenddessen nennen Popover und Rechtsklick-Menü das Ende der Ruhezeit.")
                .foregroundStyle(.secondary)
        }
        .disabled(!settings.notificationsEnabled)
    }

    /// One of the times, in minutes after midnight, as the date a picker shows.
    private func time(_ minutes: ReferenceWritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: { QuietHours.pickerDate(minute: settings[keyPath: minutes]) },
            set: { settings[keyPath: minutes] = QuietHours.minute(of: $0) }
        )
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
