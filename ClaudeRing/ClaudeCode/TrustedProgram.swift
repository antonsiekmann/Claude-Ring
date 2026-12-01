import Darwin
import Foundation

/// A file's owner and mode, as stat reports them.
struct FileStatus: Equatable, Sendable {
    let owner: uid_t
    let mode: mode_t

    /// Nil for a path that doesn't exist; follows symbolic links.
    static func of(_ path: String) -> FileStatus? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return FileStatus(owner: info.st_uid, mode: info.st_mode)
    }

    var type: mode_t { mode & S_IFMT }
    var isWritableByOthers: Bool { mode & (S_IWGRP | S_IWOTH) != 0 }

    /// Owned by root or `user`, and nobody else may write to it.
    func isGuarded(for user: uid_t) -> Bool {
        (owner == 0 || owner == user) && !isWritableByOthers
    }
}

/// Whether Claude Ring may run a program it didn't bring along, such as
/// tmux or Orca's CLI: only one that nobody but root and this user can have
/// put there or changed.
enum TrustedProgram {
    /// An executable file with the expected name, by its full path, which
    /// like the folders that hold it belongs to root or this user and can't
    /// be written by others. Missing statuses count as no.
    static func mayRun(_ program: String, named name: String, status: FileStatus?, folders: [FileStatus?], user: uid_t) -> Bool {
        guard program.hasPrefix("/"), (program as NSString).lastPathComponent == name,
              let status, status.type == S_IFREG, status.mode & 0o111 != 0, status.isGuarded(for: user),
              !folders.isEmpty
        else { return false }
        return folders.allSatisfy { folder in
            guard let folder else { return false }
            return folder.type == S_IFDIR && folder.isGuarded(for: user)
        }
    }

    /// `path` with its links resolved, so the file that was checked is the
    /// one that runs; nil if it doesn't exist.
    static func resolvedPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
