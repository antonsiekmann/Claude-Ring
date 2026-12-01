import Foundation

/// Claude Code's `~/.claude/settings.json` as this app edits it, for the
/// hooks and the status line alike: read as ordered JSON, changed by a
/// transform, backed up once before the first change and written
/// atomically. A file that isn't valid JSON is never written.
///
/// The text keeps the file's key order, the spelling of its numbers and its
/// layout: the indentation (any number of spaces, or tabs), LF or CRLF line
/// breaks, a file on a single line, the spacing around colons and commas and
/// the line break at the end. Anything else that a hand-formatted file has,
/// such as blank lines or a short array on one line, comes out the way
/// Claude Code writes the file.
struct ClaudeSettingsFile: Sendable {
    let paths: HookInstaller.Paths

    private var fileManager: FileManager { .default }

    /// A symlinked settings file (for example from a dotfiles repository) is
    /// edited at its destination instead of being replaced by a copy.
    private var url: URL { paths.claudeSettings.resolvingSymlinksInPath() }

    /// The one backup, once it exists.
    var backup: URL? {
        fileManager.fileExists(atPath: paths.backup.path) ? paths.backup : nil
    }

    /// The settings, or an empty object while there is no file.
    func read() throws -> OrderedJSON {
        guard fileManager.fileExists(atPath: url.path) else { return .object([]) }
        do {
            return try OrderedJSON(parsing: Data(contentsOf: url))
        } catch is OrderedJSON.ParseError {
            throw HookInstallerError.invalidSettings
        }
    }

    /// Writes what `transform` makes of the settings, unless that changes
    /// nothing. Backs up the file first if it has no backup yet.
    func update(_ transform: (OrderedJSON) -> OrderedJSON) throws {
        let url = url
        let original = try readIfPresent(url)
        let permissions = original == nil ? 0o600
            : (try fileManager.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? 0o600

        let current: OrderedJSON
        do {
            current = try original.map { try OrderedJSON(parsing: $0) } ?? .object([])
        } catch {
            throw HookInstallerError.invalidSettings
        }
        let updated = transform(current)
        guard updated != current else { return }
        // Resolving leaves a link with a missing destination (or a loop) as
        // it is, and renaming onto it would replace the user's link with a file.
        if (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw HookInstallerError.danglingSettingsLink
        }

        if let original {
            try ensureBackup(of: original)
        } else {
            try fileManager.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        }

        let layout = original.map(OrderedJSON.Layout.init(of:)) ?? .claudeCode
        var text = updated.serialized(layout)
        if layout.endsWithNewline {
            text += layout.newline
        }
        // Claude Code may have written the file since it was read.
        guard try readIfPresent(url) == original else {
            throw HookInstallerError.settingsChanged
        }
        try Self.writeAtomically(Data(text.utf8), to: url, permissions: permissions)
    }

    private func readIfPresent(_ url: URL) throws -> Data? {
        fileManager.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
    }

    /// Writes a temporary file that has its final permissions from the start
    /// (the settings may contain secrets) and renames it into place, so a
    /// reader sees either the old or the new file, never a part.
    static func writeAtomically(_ data: Data, to url: URL, permissions: Int) throws {
        let temporary = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, mode_t(permissions & 0o777))
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            guard rename(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        } catch {
            unlink(temporary.path)
            throw error
        }
    }

    // MARK: - Backup

    /// Writes the one backup unless it exists. It is never replaced, so
    /// setting up and removing the hooks or the status line again adds no
    /// files.
    private func ensureBackup(of original: Data) throws {
        consolidateBackups()
        guard !fileManager.fileExists(atPath: paths.backup.path) else { return }
        try fileManager.createDirectory(at: paths.backups, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Self.writeAtomically(original, to: paths.backup, permissions: 0o600)
    }

    /// Earlier versions wrote a new timestamped backup before every change.
    /// Keeps the oldest of them as the one backup and deletes the rest.
    func consolidateBackups() {
        let earlier = ((try? fileManager.contentsOfDirectory(at: paths.backups, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("settings-") && $0.lastPathComponent != paths.backup.lastPathComponent }
            .sorted { lhs, rhs in
                let left = (try? lhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let right = (try? rhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return (left, lhs.lastPathComponent) < (right, rhs.lastPathComponent)
            }
        guard let oldest = earlier.first else { return }
        if !fileManager.fileExists(atPath: paths.backup.path) {
            try? fileManager.moveItem(at: oldest, to: paths.backup)
        }
        for url in earlier where fileManager.fileExists(atPath: url.path) {
            try? fileManager.removeItem(at: url)
        }
    }
}
