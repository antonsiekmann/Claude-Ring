import AppKit
import SwiftUI

struct ClaudeCodeSettingsView: View {
    let settings: AppSettings
    let monitor: UsageMonitor
    let installer: HookInstaller
    let sessions: ClaudeSessionStore
    let statusLine: StatusLineInstaller

    var body: some View {
        Form {
            HookSection(installer: installer, lastEventDate: sessions.lastEventDate)
            StatusLineSection(statusLine: statusLine)
            TranscriptFoldersSection(settings: settings)
            CredentialSection(planName: monitor.planName, tokenExpiry: monitor.tokenExpiry)
        }
        .formStyle(.grouped)
        .onAppear {
            installer.refresh()
            statusLine.refresh()
        }
        // Setting up the status line can write the one backup, which the
        // hooks' section shows in the Finder.
        .onChange(of: statusLine.state) { installer.refresh() }
    }
}

/// Claude Ring's line under Claude Code's prompt: the switch, what Claude
/// Code's settings hold, the line itself and, next to a status line of
/// one's own, the lines that add Claude Ring's to it. Internal for tests.
struct StatusLineSection: View {
    @Bindable var statusLine: StatusLineInstaller

    var body: some View {
        Section {
            Toggle("Limits in der Statuszeile zeigen", isOn: $statusLine.isOn)
            if statusLine.isOn {
                LabeledContent("Status") {
                    HStack(spacing: 12) {
                        StatusLineStateLabel(state: statusLine.state)
                        switch statusLine.state {
                        case .notSetUp:
                            Button("Eintragen") { statusLine.install() }
                        case .unreadable:
                            Button("Erneut versuchen") { statusLine.install() }
                        case .installed, .foreign:
                            EmptyView()
                        }
                    }
                }
                if let line = statusLine.line, !line.isEmpty {
                    CurrentStatusLine(line: line)
                }
                if statusLine.state == .foreign {
                    OwnStatusLineNote()
                }
            }
            if let error = statusLine.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Statuszeile von Claude Code")
        } footer: {
            Text("Claude Code zeigt dann unter der Eingabe Sitzung und Woche, übrig oder genutzt wie in der Menüleiste, und die Kosten von heute, wenn die App die Protokolle liest. Steht in „~/.claude/settings.json“ noch keine Statuszeile, trägt die App dort ein kleines Skript ein und sichert die Datei vor der ersten Änderung einmal; eine eigene Statuszeile bleibt unverändert. Das Skript liest nur die Zeile, die Claude Ring bereitlegt, und bleibt leer, wenn die App seit zehn Minuten nicht läuft.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct StatusLineStateLabel: View {
    let state: StatusLineInstaller.State

    var body: some View {
        HStack(spacing: 6) {
            switch state {
            case .installed:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Eingerichtet")
            case .foreign:
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text("Eigene Statuszeile vorhanden")
            case .unreadable:
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Datei nicht lesbar")
            case .notSetUp:
                Image(systemName: "circle.dashed")
                    .foregroundStyle(.secondary)
                Text("Nicht eingetragen")
            }
        }
    }
}

/// The line as the script prints it, in a terminal's monospaced type.
private struct CurrentStatusLine: View {
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Aktuelle Zeile")
            Text(verbatim: line)
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Claude Code shows a status line of someone's own, which the app leaves
/// alone: the lines that add Claude Ring's line below it, to copy into its
/// script.
private struct OwnStatusLineNote: View {
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Claude Code zeigt schon deine eigene Statuszeile, deshalb ändert Claude Ring daran nichts. Füge diese Zeilen am Ende deines Skripts ein (sh, bash oder zsh), dann steht Claude Rings Zeile darunter:")
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: StatusLineScript.snippet)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: .rect(cornerRadius: 6))
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(StatusLineScript.snippet, forType: .string)
                copied = true
            } label: {
                if copied {
                    Text("Kopiert")
                } else {
                    Text("Befehl kopieren")
                }
            }
        }
        .task(id: copied) {
            // Back to the button's name after a moment, for another copy.
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

/// The config folders of further Claude Code profiles, whose transcripts
/// count along with those in `~/.claude/projects`: a row per folder, then a
/// button that adds folders chosen in an open panel. Internal for tests.
struct TranscriptFoldersSection: View {
    let settings: AppSettings

    var body: some View {
        Section {
            ForEach(settings.extraTranscriptFolders, id: \.self) { folder in
                // Looked at with every redraw: a profile's first session
                // creates its projects folder only later.
                TranscriptFolderRow(folder: folder, status: TranscriptFolders.status(of: folder), remove: { remove(folder) })
            }
            LabeledContent {
                Button("Ordner hinzufügen …", action: chooseFolders)
            } label: {
                if settings.extraTranscriptFolders.isEmpty {
                    Text("Keine weiteren Ordner")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Weitere Protokollordner")
        } footer: {
            // The paths as they are: in the key, Markdown would take the two
            // tildes for a strikethrough.
            Text("Claude Ring liest immer „\(Text(verbatim: "~/.claude/projects"))“. Nutzt du Claude Code mit einem weiteren Profil, etwa mit „\(Text(verbatim: "CLAUDE_CONFIG_DIR=~/.claude-work"))“, füge dessen Ordner hinzu; die Protokolle liegen in seinem Unterordner „projects“. Popover, Statistik, Mitteilungen und Kurzbefehle zählen alle Ordner zusammen: Dasselbe Projekt in zwei Profilen gilt als ein Projekt, und eine Antwort, die in zwei Ordnern liegt, zählt nur einmal.")
                .foregroundStyle(.secondary)
        }
    }

    private func remove(_ folder: URL) {
        settings.extraTranscriptFolders.removeAll { $0 == folder }
    }

    /// Asks for folders in a sheet on the settings window, starting in the
    /// home folder, where profiles' folders usually are.
    private func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        // A profile's folder starts with a dot, like ~/.claude-work.
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.prompt = String(localized: "Hinzufügen")
        panel.message = String(localized: "Wähle den Ordner eines weiteren Claude-Code-Profils, etwa „~/.claude-work“. Claude Ring liest die Protokolle in seinem Unterordner „projects“.")
        let settings = settings
        Task {
            let response = if let window = NSApp.keyWindow {
                await panel.beginSheetModal(for: window)
            } else {
                await panel.begin()
            }
            guard response == .OK else { return }
            settings.extraTranscriptFolders = TranscriptFolders.adding(panel.urls, to: settings.extraTranscriptFolders)
        }
    }
}

/// One added folder: its path, a warning while Claude Ring finds no
/// transcripts in it, and a button to remove it.
private struct TranscriptFolderRow: View {
    let folder: URL
    let status: TranscriptFolders.Status
    let remove: () -> Void

    var body: some View {
        let path = TranscriptFolders.displayPath(of: folder)
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder.path)
                switch status {
                case .ready:
                    EmptyView()
                case .withoutProjects:
                    Label("Kein Unterordner „projects“: Hier findet Claude Ring keine Protokolle.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                case .missing:
                    Label("Ordner nicht gefunden", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 12)
            Button(action: remove) {
                Image(systemName: "minus.circle.fill")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Ordner entfernen")
            .accessibilityLabel(Text("„\(path)“ entfernen"))
        }
    }
}

private struct HookSection: View {
    let installer: HookInstaller
    let lastEventDate: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Section {
            LabeledContent("Status") {
                HookStatusLabel(status: installer.status)
            }
            if let lastEventDate {
                LabeledContent("Letztes Ereignis") {
                    Text(lastEventDate, format: .relative(presentation: .named))
                }
            }
            LabeledContent {
                if installer.status == .installed {
                    Button("Entfernen", role: .destructive) { run(installer.uninstall) }
                } else {
                    Button(installer.status == .needsUpdate ? "Aktualisieren" : "Einrichten") { run(installer.install) }
                        .buttonStyle(.borderedProminent)
                }
            } label: {
                if let backup = installer.lastBackup {
                    Button("Sicherung im Finder zeigen") {
                        NSWorkspace.shared.activateFileViewerSelecting([backup])
                    }
                    .buttonStyle(.link)
                }
            }
            if let error = installer.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Statusanzeige")
        } footer: {
            Text("Für den Punkt in der Menüleiste trägt die App ein kleines Skript als Hook in „~/.claude/settings.json“ ein und sichert die Datei vor der ersten Änderung einmal. Andere Hooks bleiben unverändert. Das Skript merkt sich nur Ereignis, Sitzung, Projektordner und Werkzeugname, keine Eingaben oder Inhalte. Neue Claude-Code-Sitzungen melden sich sofort.")
                .foregroundStyle(.secondary)
        }
    }

    private func run(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .default) { action() }
    }
}

private struct HookStatusLabel: View {
    let status: HookInstaller.Status

    var body: some View {
        HStack(spacing: 6) {
            switch status {
            case .installed:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .transition(.symbolEffect(.drawOn))
                Text("Eingerichtet")
            case .needsUpdate:
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                Text("Veraltet")
            case .notInstalled:
                Image(systemName: "circle.dashed")
                    .foregroundStyle(.secondary)
                Text("Nicht eingerichtet")
            }
        }
    }
}

private struct CredentialSection: View {
    let planName: String?
    let tokenExpiry: Date?

    var body: some View {
        Section {
            // The value: overload shows its text verbatim, so it would stay German.
            LabeledContent("Quelle") { Text("Schlüsselbund von Claude Code") }
            LabeledContent("Plan", value: planName ?? "–")
            LabeledContent("Token gültig bis") {
                if let tokenExpiry {
                    Text(tokenExpiry, format: .dateTime.weekday().day().month().hour().minute())
                } else {
                    Text(verbatim: "–")
                }
            }
        } header: {
            Text("Anmeldung")
        } footer: {
            Text("Die App liest das Token über „/usr/bin/security“, ohne Passwortabfrage, und hält es nur im Arbeitsspeicher. Sie speichert, ändert oder erneuert es nie; das übernimmt Claude Code.")
                .foregroundStyle(.secondary)
        }
    }
}
