import SwiftUI

struct PopoverSettingsView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Modell-Wochenlimits", isOn: $settings.showsModelLimits)
                Toggle("Wochennutzung nach Bereich", isOn: $settings.showsBreakdown)
                Toggle("Claude-Code-Sitzungen", isOn: $settings.showsClaudeSessions)
                Toggle("Token-Verbrauch und API-Kosten", isOn: $settings.showsTokenUsage)
            } header: {
                Text("Abschnitte im Popover")
            } footer: {
                Text("Die aktuelle Sitzung und das Wochenlimit für alle Modelle sind immer zu sehen. Den Token-Verbrauch liest die App aus den Protokollen von Claude Code auf diesem Mac, nur die Zähler, nie die Inhalte.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Marke für gleichmäßiges Tempo", isOn: $settings.showsPaceMarks)
            } footer: {
                Text("Ein Strich an Ring und Balken zeigt, wie viel bei gleichmäßigem Verbrauch bis zum Reset noch übrig wäre. Endet der Balken davor, verbrauchst du schneller.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
