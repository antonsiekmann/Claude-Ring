import SwiftUI

/// The statistics header's exports: the daily rows as CSV and the 30 days as
/// a PDF report. Two buttons side by side, or one menu with both where the
/// header is short of room, as at the window's minimum width.
struct StatisticsExportButtons: View {
    /// False without numbers to export.
    let isEnabled: Bool
    /// A project is chosen; the exports then cover only its answers.
    let isProject: Bool
    let exportCSV: () -> Void
    let exportReport: () -> Void
    var inMenu = false

    private var csvHelp: LocalizedStringKey {
        isProject
            ? "Tokens und Kosten dieses Projekts pro Tag und Modell als Tabelle sichern"
            : "Tokens und Kosten pro Tag und Modell als Tabelle sichern"
    }

    private var reportHelp: LocalizedStringKey {
        isProject
            ? "Die 30 Tage dieses Projekts als PDF-Bericht sichern, etwa um sie einem Kunden in Rechnung zu stellen"
            : "Die 30 Tage als PDF-Bericht sichern, mit Kosten, Modellen, Projekten und den teuersten Sitzungen, etwa für eine Spesenabrechnung"
    }

    var body: some View {
        if inMenu {
            Menu("Exportieren") {
                Button("Als CSV exportieren …", action: exportCSV)
                Button("Bericht als PDF sichern …", action: exportReport)
            }
            .fixedSize()
            .disabled(!isEnabled)
            .help("Die Tagesdaten als CSV-Tabelle oder die 30 Tage als PDF-Bericht sichern")
        } else {
            Button("Als CSV exportieren …", action: exportCSV)
                .disabled(!isEnabled)
                .help(csvHelp)
            Button("Bericht als PDF sichern …", action: exportReport)
                .disabled(!isEnabled)
                .help(reportHelp)
        }
    }
}
