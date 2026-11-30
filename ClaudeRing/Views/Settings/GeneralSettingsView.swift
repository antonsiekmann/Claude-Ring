import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var settings: AppSettings
    let launchAtLogin: LaunchAtLogin
    let uninstaller: AppUninstaller
    let updater: AppUpdater
    var openWelcome: () -> Void = {}
    /// Whether the global shortcut could be registered.
    var hotKey: GlobalHotKey?
    /// Deletes the limits' history and the daily totals, after the row asked.
    var eraseCollectedData: () -> Void = {}

    var body: some View {
        Form {
            Section("Start") {
                LaunchAtLoginRow(launchAtLogin: launchAtLogin)
                LabeledContent("Einrichtung") {
                    Button("Willkommensfenster öffnen …", action: openWelcome)
                }
            }

            HotKeySection(settings: settings, hotKey: hotKey)

            Section {
                Picker("Nutzung abrufen", selection: $settings.refreshInterval) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.label).tag(interval)
                    }
                }
            } header: {
                Text("Aktualisierung")
            } footer: {
                Text("Anthropic begrenzt die Abfragen der Nutzung streng; seltener abzurufen vermeidet Sperren. Beim Öffnen des Popovers wird zusätzlich aktualisiert, wenn die Daten älter als 2 Minuten sind. Im Ruhezustand und bei gesperrtem Bildschirm pausiert der Abruf, nach Fehlern wird er seltener.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Automatisch nach Updates suchen", isOn: $settings.checksForUpdates)
                UpdateRows(updater: updater)
            } header: {
                Text("Updates")
            } footer: {
                Text("Die App fragt kurz nach dem Start und dann einmal am Tag bei GitHub nach einer neuen Version. Geladen wird erst nach einem Klick auf „Installieren“. Die App prüft den Download gegen die Prüfsumme auf GitHub, ersetzt sich und startet neu; die Einstellungen bleiben erhalten.")
                    .foregroundStyle(.secondary)
            }

            Section {
                EraseCollectedDataRow(erase: eraseCollectedData)
            } header: {
                Text("Daten")
            } footer: {
                Text("Für die Vorhersage und den Verlauf merkt sich Claude Ring den Stand der Limits der letzten 8 Tage, für die Monate in der Statistik gut ein Jahr lang die Kosten und Tokens jedes Tages. Beides bleibt auf diesem Mac.")
                    .foregroundStyle(.secondary)
            }

            Section {
                UninstallRow(uninstaller: uninstaller)
            } header: {
                Text("Entfernen")
            } footer: {
                Text("Entfernt die App und alles, was sie angelegt hat, einschließlich der Hooks in Claude Code. Claude Code selbst bleibt unverändert.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { launchAtLogin.refresh() }
    }
}

/// The global shortcut for the popover: which combination is active, and
/// why not when another app or macOS has it.
private struct HotKeySection: View {
    @Bindable var settings: AppSettings
    let hotKey: GlobalHotKey?

    var body: some View {
        Section {
            Toggle("Tastenkürzel zum Öffnen", isOn: $settings.opensWithHotKey)
                // The other app may have quit since.
                .onAppear { hotKey?.retry() }
            Picker("Kombination", selection: $settings.hotKey) {
                ForEach(HotKeyCombination.allCases) { combination in
                    Text(verbatim: combination.title).tag(combination)
                }
            }
            .disabled(!settings.opensWithHotKey)
            if settings.opensWithHotKey, let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Tastenkürzel")
        } footer: {
            Group {
                if settings.opensWithHotKey, case .active(let combination) = hotKey?.status {
                    Text("Aktiv: \(combination.title) öffnet und schließt das Popover aus jeder App heraus. Im Popover aktualisiert ⌘R die Daten, ⌘, öffnet die Einstellungen und Esc schließt es.")
                } else {
                    Text("Öffnet und schließt das Popover aus jeder App heraus. Solange das Kürzel aktiv ist, erhalten andere Apps diese Kombination nicht.")
                }
            }
            .foregroundStyle(.secondary)
        }
    }

    private var problem: String? {
        switch hotKey?.status {
        case .taken(let combination):
            String(localized: "Eine andere App verwendet \(combination.title) schon. Wähle eine andere Kombination oder beende die App.")
        case .reservedBySystem(let combination):
            String(localized: "macOS verwendet \(combination.title) schon selbst, siehe Systemeinstellungen ▸ Tastatur ▸ Tastaturkurzbefehle.")
        case .failed(let combination):
            String(localized: "\(combination.title) ließ sich nicht einrichten.")
        case .off, .active, nil:
            nil
        }
    }
}

private struct UpdateRows: View {
    let updater: AppUpdater

    var body: some View {
        LabeledContent("Installierte Version", value: updater.currentVersion?.description ?? "–")
        if let release = updater.availableRelease {
            LabeledContent {
                if updater.isInstalling {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button(updater.canInstall ? "Installieren und neu starten" : "Herunterladen …") { updater.install() }
                        .buttonStyle(.borderedProminent)
                }
            } label: {
                if updater.isInstalling {
                    Text("Version \(release.version.description) wird installiert …")
                } else {
                    Text("Version \(release.version.description) ist verfügbar")
                }
                Link("Was ist neu?", destination: release.pageURL)
            }
            if !updater.canInstall {
                Text("Selbst ersetzen kann sich nur eine App im Ordner „Programme“, in dem du schreiben darfst. „Herunterladen …“ öffnet die Seite der neuen Version.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            LabeledContent {
                Button("Jetzt suchen") { updater.checkNow() }
                    .disabled(updater.isChecking)
            } label: {
                if updater.isChecking {
                    Text("Suche nach Updates …")
                } else if let lastChecked = updater.lastChecked {
                    Text("Claude Ring ist aktuell")
                    Text("Geprüft \(lastChecked, format: .relative(presentation: .named))")
                } else {
                    Text("Noch nicht geprüft")
                }
            }
        }
        if let error = updater.lastError {
            Label(error, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
    }
}

/// Deletes what Claude Ring collected over time, after asking: the limits'
/// history and the daily totals behind the months. Settings, the hooks, the
/// sign-in and Claude Code's own files stay.
private struct EraseCollectedDataRow: View {
    let erase: () -> Void
    @State private var isConfirming = false

    var body: some View {
        LabeledContent("Verlauf der Limits und Tagessummen") {
            Button("Gesammelte Daten löschen …") { isConfirming = true }
        }
        .confirmationDialog("Gesammelte Daten löschen?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Löschen", role: .destructive, action: erase)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Löscht den Verlauf der Limits und die Tagessummen für die Monatsübersicht. Einstellungen, Hooks, Anmeldung und die Protokolle von Claude Code bleiben erhalten.")
        }
    }
}

private struct UninstallRow: View {
    let uninstaller: AppUninstaller
    @State private var isConfirming = false

    var body: some View {
        LabeledContent("Claude Ring vollständig entfernen") {
            Button("Entfernen …", role: .destructive) { isConfirming = true }
        }
        .alert("Claude Ring vollständig entfernen?", isPresented: $isConfirming) {
            Button("Entfernen und beenden", role: .destructive) { uninstaller.uninstall() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(uninstaller.summary)
        }
        if let error = uninstaller.lastError {
            Label(error, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
    }
}

private struct LaunchAtLoginRow: View {
    @Bindable var launchAtLogin: LaunchAtLogin

    var body: some View {
        Toggle("Bei der Anmeldung öffnen", isOn: $launchAtLogin.isOn)
            .disabled(!launchAtLogin.isAvailable)
        if !launchAtLogin.isAvailable {
            Text("Verfügbar, sobald die App im Ordner „Programme“ liegt.")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if launchAtLogin.requiresApproval {
            LabeledContent("Wartet auf deine Freigabe in den Systemeinstellungen.") {
                Button("Öffnen") { launchAtLogin.openSystemSettings() }
            }
            .font(.callout)
        } else if let error = launchAtLogin.lastError {
            Text(error)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

extension LaunchAtLogin {
    /// Two-way projection for the toggle.
    var isOn: Bool {
        get { isEnabled || requiresApproval }
        set { setEnabled(newValue) }
    }
}
