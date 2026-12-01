import SwiftUI

struct MenuBarSettingsView: View {
    @Bindable var settings: AppSettings
    let monitor: UsageMonitor
    let sessions: ClaudeSessionStore
    let installer: HookInstaller
    /// For the costs in the preview.
    var tokenUsage: TokenUsageStore?

    var body: some View {
        Form {
            Section {
                // Each minute, like the countdown in the menu bar itself.
                TimelineView(.everyMinute) { context in
                    MenuBarPreview(display: MenuBarDisplay.make(
                        monitor: monitor, settings: settings, activity: sessions.aggregate,
                        tokenUsage: tokenUsage, now: context.date
                    ))
                }
            }

            Section {
                Picker("Stil", selection: $settings.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                Picker("Limit", selection: $settings.menuBarLimit) {
                    ForEach(MenuBarLimit.allCases) { limit in
                        Text(limit.label).tag(limit)
                    }
                }
                .disabled(settings.menuBarStyle == .numbers)
                // A pop-up like the two above: seven segments wouldn't fit
                // beside the label.
                Picker("Wert", selection: $settings.menuBarValue) {
                    ForEach(MenuBarValue.allCases) { value in
                        Text(value.label).tag(value)
                    }
                }
                Toggle("Ring und Balken einfärben", isOn: $settings.colorsRing)
                    .disabled(settings.menuBarStyle == .numbers)
            } header: {
                Text("Darstellung")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Die Farben wechseln an den Schwellen aus dem Tab „Mitteilungen“.")
                    switch settings.menuBarValue {
                    case .costToday:
                        Text("„Kosten heute“ zeigt, was Claude Code heute auf diesem Mac zu API-Listenpreisen gekostet hätte. Dafür liest die App die Protokolle von Claude Code, nur die Zähler.")
                    case .sessionCost:
                        Text("„Kosten der Sitzung“ zeigt, was Claude Code seit Beginn der laufenden 5-Stunden-Sitzung auf diesem Mac zu API-Listenpreisen gekostet hätte; ohne laufende Sitzung steht dort, was übrig ist. Dafür liest die App die Protokolle von Claude Code, nur die Zähler.")
                    case .sessionReset:
                        Text("„Reset in“ zeigt Stunden und Minuten bis zum Reset der 5-Stunden-Sitzung. Ohne laufende Sitzung steht dort, was übrig ist.")
                    case .weeklyReset:
                        Text("„Reset der Woche in“ zeigt die Zeit bis zum Reset des Wochenlimits, unter einem Tag in Stunden und Minuten, sonst in Tagen und Stunden. Ohne bekannten Reset steht dort, was übrig ist.")
                    case .workingTimeToday:
                        Text("„Arbeitszeit heute“ zeigt in Stunden und Minuten, wie lange Claude Code heute auf diesem Mac gearbeitet hat, gemessen wie in der Statistik: die Zeit zwischen den Antworten einer Sitzung, ohne Pausen über \(Int(WorkingTime.pauseLimit / 60)) Minuten. Dafür liest die App die Protokolle von Claude Code, nur die Zeiten der Antworten.")
                    case .remaining, .used:
                        EmptyView()
                    }
                    if settings.menuBarStyle != .numbers, settings.menuBarValue != .remaining, settings.menuBarValue != .used {
                        Text("Ring und Balken zeigen dabei, was übrig ist.")
                    }
                }
                .foregroundStyle(.secondary)
            }

            StatusDotSection(settings: settings, installer: installer)
        }
        .formStyle(.grouped)
    }
}

/// The status dot works only once the hooks are set up, so until then the
/// switch shows off and the section offers the setup right here.
private struct StatusDotSection: View {
    @Bindable var settings: AppSettings
    let installer: HookInstaller

    private var isInstalled: Bool { installer.status == .installed }

    var body: some View {
        Section {
            Toggle("Claude-Code-Status anzeigen", isOn: isInstalled ? $settings.showsStatusDot : .constant(false))
                .disabled(!isInstalled)
            if !isInstalled {
                LabeledContent {
                    Button(installer.status == .needsUpdate ? "Aktualisieren" : "Einrichten") { installer.install() }
                } label: {
                    Text(installer.status == .needsUpdate
                         ? "Der Statuspunkt muss aktualisiert werden."
                         : "Der Statuspunkt ist noch nicht eingerichtet.")
                }
                if let error = installer.lastError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
        } footer: {
            if isInstalled {
                StatusLegend()
            } else {
                Text("Für den Punkt trägt Claude Ring ein kleines Skript als Hook in Claude Code ein; Details im Tab „Claude Code“.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The menu bar item as it currently looks, on a menu-bar-like capsule.
private struct MenuBarPreview: View {
    let display: MenuBarDisplay

    var body: some View {
        Image(nsImage: MenuBarIconRenderer.image(for: display))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(.quaternary, in: .capsule)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Vorschau: \(display.accessibilityLabel)"))
    }
}

private struct StatusLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                ForEach([ClaudeActivity.working, .waiting, .idle], id: \.self) { activity in
                    Label {
                        Text(activity.label)
                    } icon: {
                        Image(systemName: activity.distinctSymbolName)
                            .foregroundStyle(activity.color)
                            .imageScale(.small)
                    }
                }
            }
            Text("Der Punkt erscheint, sobald eine Claude-Code-Sitzung läuft.")
        }
        .foregroundStyle(.secondary)
    }
}
