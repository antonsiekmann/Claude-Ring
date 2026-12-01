import Foundation
import Observation

enum HookInstallerError: LocalizedError {
    case invalidSettings
    case danglingSettingsLink
    case settingsChanged

    var errorDescription: String? {
        switch self {
        case .invalidSettings:
            String(localized: "„~/.claude/settings.json“ ist kein gültiges JSON. Die App ändert die Datei deshalb nicht.")
        case .danglingSettingsLink:
            String(localized: "„~/.claude/settings.json“ verweist auf eine Datei, die es nicht gibt. Die App ändert den Verweis deshalb nicht.")
        case .settingsChanged:
            String(localized: "Claude Code hat seine Einstellungen gerade geändert. Bitte noch einmal versuchen.")
        }
    }
}

/// Installs the hook script and registers it in Claude Code's settings, on
/// request only. Before its first change it backs up the settings file once.
@MainActor
@Observable
final class HookInstaller {
    enum Status: Equatable {
        case notInstalled
        case installed
        /// Our entries exist, but the script or the registrations are outdated.
        case needsUpdate
    }

    struct Paths: Sendable {
        let appSupport: URL
        let script: URL
        let sessions: URL
        let backups: URL
        /// The one backup: Claude Code's settings before this app first changed them.
        let backup: URL
        let claudeSettings: URL
        /// Prints Claude Ring's line in Claude Code's status line.
        let statusLineScript: URL
        /// The line the status line script prints, kept current by the app.
        let statusLineFile: URL

        init(home: URL) {
            appSupport = home.appending(path: "Library/Application Support/ClaudeRing", directoryHint: .isDirectory)
            script = appSupport.appending(path: "claude-ring-hook.sh")
            sessions = appSupport.appending(path: "Sessions", directoryHint: .isDirectory)
            backups = appSupport.appending(path: "Backups", directoryHint: .isDirectory)
            backup = backups.appending(path: "settings-original.json")
            claudeSettings = home.appending(path: ".claude/settings.json")
            statusLineScript = appSupport.appending(path: "claude-ring-statusline.sh")
            statusLineFile = appSupport.appending(path: "statusline.txt")
        }

        static var standard: Paths { Paths(home: FileManager.default.homeDirectoryForCurrentUser) }
    }

    private(set) var status: Status = .notInstalled
    private(set) var lastError: String?
    private(set) var lastBackup: URL?

    @ObservationIgnored let paths: Paths
    @ObservationIgnored private let fileManager = FileManager.default
    @ObservationIgnored private let settingsFile: ClaudeSettingsFile

    init(paths: Paths = .standard) {
        self.paths = paths
        settingsFile = ClaudeSettingsFile(paths: paths)
        refresh()
    }

    func refresh() {
        lastBackup = settingsFile.backup
        guard let settings = try? settingsFile.read() else {
            status = .notInstalled
            return
        }
        if HookSettingsMerger.isInstalled(in: settings) && isScriptCurrent {
            status = .installed
        } else if HookSettingsMerger.containsOurs(in: settings) {
            status = .needsUpdate
        } else {
            status = .notInstalled
        }
    }

    func install() {
        perform {
            try installScript()
            try settingsFile.update { HookSettingsMerger.installing(into: $0) }
        }
    }

    func uninstall() {
        perform {
            try settingsFile.update { HookSettingsMerger.removing(from: $0) }
            try? fileManager.removeItem(at: paths.script)
            try? fileManager.removeItem(at: paths.sessions)
        }
    }

    /// Takes all of our entries out of Claude Code's settings, the hooks and
    /// the status line, in one write, and reports failures to the caller
    /// instead of showing them. Used by the complete removal.
    func removeEntriesFromSettings() throws {
        defer { refresh() }
        try settingsFile.update { StatusLineSettingsMerger.removing(from: HookSettingsMerger.removing(from: $0)) }
    }

    /// Keeps an existing installation working after an app update by
    /// rewriting an outdated script. Never touches Claude Code's settings.
    func repairScriptIfNeeded() {
        guard let settings = try? settingsFile.read(), HookSettingsMerger.containsOurs(in: settings), !isScriptCurrent else { return }
        perform { try installScript() }
    }

    // MARK: - Script

    private var isScriptCurrent: Bool {
        (try? String(contentsOf: paths.script, encoding: .utf8)) == HookScript.contents
            && fileManager.isExecutableFile(atPath: paths.script.path)
    }

    private func installScript() throws {
        for directory in [paths.appSupport, paths.sessions] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try Data(HookScript.contents.utf8).write(to: paths.script, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.script.path)
    }

    // MARK: - Backup

    /// Earlier versions wrote a new timestamped backup before every change.
    /// Keeps the oldest of them as the one backup and deletes the rest.
    func consolidateBackups() {
        settingsFile.consolidateBackups()
        refresh()
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }
}
