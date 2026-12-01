import Foundation
import Observation

/// Claude Ring's line in Claude Code's status line: the switch, the script
/// that prints the line, the file the app keeps current for it, and the
/// entry in Claude Code's settings. The entry is added and removed only when
/// the switch is flipped (or on request after a failure), with the hooks'
/// backup, atomic writes and refusal to touch invalid JSON.
@MainActor
@Observable
final class StatusLineInstaller {
    enum State: Equatable {
        /// No status line in Claude Code's settings.
        case notSetUp
        /// Ours.
        case installed
        /// One that someone else set up; it stays, and the snippet adds our
        /// line to it.
        case foreign
        /// Claude Code's settings can't be read, for example because they
        /// aren't valid JSON.
        case unreadable
    }

    private(set) var state: State = .notSetUp
    private(set) var lastError: String?
    /// The line last written for the script; nil while there is none.
    private(set) var line: String?

    @ObservationIgnored let paths: HookInstaller.Paths
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let settingsFile: ClaudeSettingsFile
    @ObservationIgnored private let fileManager = FileManager.default
    @ObservationIgnored private var lastWrite: (line: String, date: Date)?

    /// A line that hasn't changed is written again only after this long.
    private static let minimumRewriteInterval: TimeInterval = 60

    init(settings: AppSettings, paths: HookInstaller.Paths = .standard) {
        self.settings = settings
        self.paths = paths
        settingsFile = ClaudeSettingsFile(paths: paths)
        refresh()
    }

    /// Two-way projection for the switch.
    var isOn: Bool {
        get { settings.showsLimitsInStatusLine }
        set { setEnabled(newValue) }
    }

    /// Switching on sets up the script and adds our status line unless
    /// Claude Code has one; switching off takes out ours, the script and
    /// the line.
    func setEnabled(_ enabled: Bool) {
        settings.showsLimitsInStatusLine = enabled
        if enabled {
            install()
        } else {
            uninstall()
        }
    }

    func refresh() {
        do {
            state = switch StatusLineSettingsMerger.state(in: try settingsFile.read()) {
            case .none: .notSetUp
            case .ours: .installed
            case .foreign: .foreign
            }
        } catch {
            state = .unreadable
        }
    }

    /// Sets up the script and adds our status line where Claude Code has
    /// none, leaving someone else's alone. Also for a second try once the
    /// settings can be read again or after ours was taken out by hand.
    func install() {
        perform {
            try installScript()
            try settingsFile.update { StatusLineSettingsMerger.installing(into: $0) }
        }
    }

    private func uninstall() {
        perform {
            removeLine()
            try? fileManager.removeItem(at: paths.statusLineScript)
            try settingsFile.update { StatusLineSettingsMerger.removing(from: $0) }
        }
    }

    /// Keeps the script working after an app update while the switch is
    /// on. Never touches Claude Code's settings.
    func repairScriptIfNeeded() {
        guard isOn, !isScriptCurrent else { return }
        try? installScript()
    }

    // MARK: - The line

    /// Writes the line for the script, atomically, so it never reads half
    /// of it. Writes nothing while the switch is off, and an unchanged line
    /// only after a minute: written again now and then, the file stays
    /// fresh for the script's ten minutes. After the clock was set back, the
    /// last write lies ahead and the script takes the file for one from the
    /// future, so an unchanged line is written again at once.
    func publish(_ text: String, now: Date = .now) {
        guard isOn else { return }
        if let lastWrite, lastWrite.line == text, fileManager.fileExists(atPath: paths.statusLineFile.path),
           (0..<Self.minimumRewriteInterval).contains(now.timeIntervalSince(lastWrite.date)) {
            return
        }
        do {
            try fileManager.createDirectory(at: paths.appSupport, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try ClaudeSettingsFile.writeAtomically(Data((text + "\n").utf8), to: paths.statusLineFile, permissions: 0o600)
            lastWrite = (text, now)
            if line != text {
                line = text
            }
        } catch {
            // Without the file the status line stays empty; nothing to fix here.
            lastWrite = nil
        }
    }

    private func removeLine() {
        try? fileManager.removeItem(at: paths.statusLineFile)
        lastWrite = nil
        line = nil
    }

    // MARK: - Script

    private var isScriptCurrent: Bool {
        (try? String(contentsOf: paths.statusLineScript, encoding: .utf8)) == StatusLineScript.contents
            && fileManager.isExecutableFile(atPath: paths.statusLineScript.path)
    }

    private func installScript() throws {
        try fileManager.createDirectory(at: paths.appSupport, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(StatusLineScript.contents.utf8).write(to: paths.statusLineScript, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.statusLineScript.path)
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
