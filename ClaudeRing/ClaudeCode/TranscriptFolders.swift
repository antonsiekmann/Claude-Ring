import Foundation

/// Where Claude Code keeps its transcripts: in the `projects` folder of its
/// config folder, `~/.claude` by default. A second profile, started with
/// `CLAUDE_CONFIG_DIR=~/.claude-work`, writes to that folder's `projects`
/// instead. Claude Ring reads the standard folder and the config folders
/// added under Einstellungen ▸ Claude Code.
enum TranscriptFolders {
    /// What a folder added under Einstellungen ▸ Claude Code holds.
    enum Status: Equatable, Sendable {
        /// A `projects` subfolder, where Claude Code writes the transcripts.
        case ready
        /// No `projects` subfolder: not a config folder, or the folder of a
        /// profile that hasn't been used yet.
        case withoutProjects
        /// Not there, such as on a disk that isn't connected.
        case missing
    }

    /// Claude Code's own config folder, `~/.claude`.
    static var standardConfigFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude", directoryHint: .isDirectory)
    }

    /// `~/.claude/projects`, which Claude Ring always reads.
    static var standardProjects: URL { projects(in: standardConfigFolder) }

    /// The folder of a config folder's transcripts.
    static func projects(in configFolder: URL) -> URL {
        configFolder.appending(path: "projects", directoryHint: .isDirectory)
    }

    /// The projects folders to read: `standardProjects` first, then those of
    /// `extraConfigFolders` in their order. A folder listed twice, or linked
    /// to one listed before, comes once, so it is read once.
    static func projectsFolders(standardProjects: URL, extraConfigFolders: [URL]) -> [URL] {
        var seen: Set<String> = []
        return ([standardProjects] + extraConfigFolders.map(projects(in:))).filter {
            seen.insert($0.resolvingSymlinksInPath().path).inserted
        }
    }

    /// Whether Claude Code writes transcripts into `configFolder`. Looked at
    /// whenever the settings show it: a profile's first session creates its
    /// `projects` folder later.
    static func status(of configFolder: URL, fileManager: FileManager = .default) -> Status {
        guard isFolder(configFolder, fileManager: fileManager) else { return .missing }
        return isFolder(projects(in: configFolder), fileManager: fileManager) ? .ready : .withoutProjects
    }

    /// The list after adding the folders chosen in the open panel: each folder
    /// once, and without the standard folder, which is read in any case.
    static func adding(_ chosen: [URL], to folders: [URL], standardConfigFolder: URL = TranscriptFolders.standardConfigFolder) -> [URL] {
        // Compared with links resolved, so "/private/var" and "/var" count as one.
        let key = { (url: URL) in url.resolvingSymlinksInPath().path }
        var seen = Set(folders.map(key) + [key(standardConfigFolder)])
        var result = folders
        for url in chosen where seen.insert(key(url)).inserted {
            // Without the panel's trailing slash, as the settings read it back.
            result.append(URL(filePath: url.path, directoryHint: .isDirectory))
        }
        return result
    }

    /// `~/.claude-work` instead of the full path, for the settings.
    static func displayPath(of folder: URL) -> String {
        (folder.path as NSString).abbreviatingWithTildeInPath
    }

    /// A folder, or a link to one, such as a profile moved to another disk.
    private static func isFolder(_ url: URL, fileManager: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
