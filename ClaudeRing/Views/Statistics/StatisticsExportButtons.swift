import SwiftUI

/// The statistics header's exports: the daily rows and the working time per
/// day and project as CSV, and the period as a PDF report. Buttons side by
/// side, or one menu with all of them where the header is short of room, as
/// at the window's minimum width.
struct StatisticsExportButtons: View {
    /// False without numbers to export.
    let isEnabled: Bool
    /// A project is chosen; the exports then cover only its answers.
    let isProject: Bool
    let exportCSV: () -> Void
    let exportReport: () -> Void
    /// Saves the working time per day and project with its cost, for billing.
    var exportWorkingTime: () -> Void = {}
    var inMenu = false
    /// The days of the window's period, which the exports cover.
    var dayCount = TokenStatistics.dayCount

    private var csvHelp: LocalizedStringKey {
        isProject
            ? "Tokens und Kosten dieses Projekts pro Tag und Modell als Tabelle sichern"
            : "Tokens und Kosten pro Tag und Modell als Tabelle sichern"
    }

    private var workingTimeHelp: LocalizedStringKey {
        isProject
            ? "Die Arbeitszeit dieses Projekts pro Tag mit ihren Kosten als Tabelle sichern, etwa um sie einem Kunden in Rechnung zu stellen"
            : "Die Arbeitszeit pro Tag und Projekt mit ihren Kosten als Tabelle sichern, etwa um sie einem Kunden in Rechnung zu stellen"
    }

    private var reportHelp: LocalizedStringKey {
        isProject
            ? "Die \(dayCount) Tage dieses Projekts als PDF-Bericht sichern, etwa um sie einem Kunden in Rechnung zu stellen"
            : "Die \(dayCount) Tage als PDF-Bericht sichern, mit Kosten, Modellen, Projekten und den teuersten Sitzungen, etwa für eine Spesenabrechnung"
    }

    private var menuHelp: LocalizedStringKey {
        "Die Tagesdaten oder die Arbeitszeit als CSV-Tabelle oder die \(dayCount) Tage als PDF-Bericht sichern"
    }

    var body: some View {
        if inMenu {
            Menu("Exportieren") {
                Button("Als CSV exportieren …", action: exportCSV)
                Button("Arbeitszeit als CSV exportieren …", action: exportWorkingTime)
                Button("Bericht als PDF sichern …", action: exportReport)
            }
            .fixedSize()
            .disabled(!isEnabled)
            .help(menuHelp)
        } else {
            Button("Als CSV exportieren …", action: exportCSV)
                .disabled(!isEnabled)
                .help(csvHelp)
            Button("Arbeitszeit als CSV exportieren …", action: exportWorkingTime)
                .disabled(!isEnabled)
                .help(workingTimeHelp)
            Button("Bericht als PDF sichern …", action: exportReport)
                .disabled(!isEnabled)
                .help(reportHelp)
        }
    }
}
