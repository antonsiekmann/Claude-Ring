import Foundation

/// Finds the transcript Claude Code writes for a session,
/// `~/.claude/projects/<project key>/<session id>.jsonl`, to show it in
/// Finder. Looks at names only: a transcript is never opened here.
enum SessionTranscript {
    /// The transcript of the session `sessionID` in the projects folder
    /// `projects`; nil when there is none, such as before the session's first
    /// prompt or after Claude Code deleted old transcripts. With the project
    /// key only that project's folder counts; without it, any project's.
    static func url(ofSession sessionID: String, projectKey: String?, in projects: URL) -> URL? {
        guard isPlainName(sessionID) else { return nil }
        let name = "\(sessionID).jsonl"
        // Resolved like the scanner does: the projects folder may be a link
        // to another disk.
        let projects = projects.resolvingSymlinksInPath()
        if let projectKey, isPlainName(projectKey) {
            let url = projects.appending(path: projectKey, directoryHint: .isDirectory).appending(path: name, directoryHint: .notDirectory)
            return isFile(url) ? url : nil
        }
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: projects, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        // In a fixed order, so the same file comes back every time.
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let url = folder.appending(path: name, directoryHint: .notDirectory)
            if isFile(url) { return url }
        }
        return nil
    }

    /// One path component, so an odd id can't lead out of the projects folder.
    private static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/")
    }

    private static func isFile(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }
}

/// Keeps the transcripts found for the popover's sessions between its
/// redraws, which come with their hook events. A transcript stays where it
/// is once written; one not found yet, such as before the first prompt, is
/// looked for again at the next redraw.
@MainActor
final class SessionTranscriptCache {
    private var found: [String: URL] = [:]

    /// The existing transcripts of `sessions`, by session id.
    func transcripts(of sessions: [(id: String, projectKey: String?)], in projects: URL) -> [String: URL] {
        var transcripts: [String: URL] = [:]
        for session in sessions {
            transcripts[session.id] = found[session.id]
                ?? SessionTranscript.url(ofSession: session.id, projectKey: session.projectKey, in: projects)
        }
        // Only the sessions shown: the app runs for weeks.
        found = transcripts
        return transcripts
    }
}
