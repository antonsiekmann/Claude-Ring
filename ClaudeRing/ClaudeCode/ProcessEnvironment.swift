import Darwin
import Foundation

/// The environment a process started with, which the kernel keeps next to
/// its arguments (KERN_PROCARGS2) and hands out for the processes of the
/// same user, as for `ps -E`. Claude Ring reads only the variables on its
/// allow-list: the rest may hold secrets, such as the tokens and pairing
/// codes Orca gives its agents.
enum ProcessEnvironment {
    /// Where tmux and Orca run a session, and nothing else.
    static let allowList: Set<String> = ["TMUX", "TMUX_PANE", "ORCA_TERMINAL_HANDLE", "ORCA_PANE_KEY", "ORCA_AGENT_SESSION_ID"]

    /// The values of `names` in the environment `pid` started with, for the
    /// names on the allow-list. Empty for a process of another user, one
    /// that is gone, or one without them.
    static func values(_ names: Set<String>, ofPID pid: pid_t) -> [String: String] {
        let allowed = names.intersection(allowList)
        // Tests read no environment but their own.
        guard !allowed.isEmpty, !AppEnvironment.isRunningTests || pid == getpid(), let record = record(of: pid) else { return [:] }
        return values(allowed, in: record)
    }

    /// Internal for tests.
    static func values(_ names: Set<String>, in record: [UInt8]) -> [String: String] {
        var found: [String: String] = [:]
        for entry in environment(in: record) ?? [] {
            guard let separator = entry.firstIndex(of: "=") else { continue }
            let name = String(entry[..<separator])
            // The first one counts, as for getenv.
            if names.contains(name), found[name] == nil {
                found[name] = String(entry[entry.index(after: separator)...])
            }
        }
        return found
    }

    /// The "NAME=value" strings of a KERN_PROCARGS2 record: argc as a 32-bit
    /// integer, the executable's path, NUL bytes up to the arguments, argc
    /// arguments, the environment, an empty string, then strings the kernel
    /// adds for dyld. Each string ends with a NUL. Nil when the record ends
    /// before the environment. Internal for tests.
    ///
    /// The padding is skipped as `ps` does, so an empty first argument would
    /// be taken for padding; no shell starts a program that way.
    static func environment(in record: [UInt8]) -> [String]? {
        guard record.count >= 4 else { return nil }
        let argc = record.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        // Each argument takes at least its NUL.
        guard argc >= 0, Int(argc) < record.count else { return nil }
        guard let pathEnd = record[4...].firstIndex(of: 0) else { return nil }
        var index = pathEnd + 1
        while index < record.count, record[index] == 0 {
            index += 1
        }
        for _ in 0..<argc {
            guard index < record.count, let end = record[index...].firstIndex(of: 0) else { return nil }
            index = end + 1
        }
        var environment: [String] = []
        while index < record.count, record[index] != 0 {
            // A last string without its NUL was cut off.
            guard let end = record[index...].firstIndex(of: 0) else { break }
            environment.append(String(decoding: record[index..<end], as: UTF8.self))
            index = end + 1
        }
        return environment
    }

    /// The names in the environment `pid` started with, without a value:
    /// tests check the kernel's record of their own process with it.
    static func names(ofPID pid: pid_t) -> Set<String> {
        guard !AppEnvironment.isRunningTests || pid == getpid(), let record = record(of: pid) else { return [] }
        return Set((environment(in: record) ?? []).compactMap { entry in
            entry.firstIndex(of: "=").map { String(entry[..<$0]) }
        })
    }

    /// Nil for a process of another user, one that is gone, and pid 0.
    private static func record(of pid: pid_t) -> [UInt8]? {
        guard pid > 0 else { return nil }
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        // Arguments and environment together are at most ARG_MAX, 1 MB.
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0, size <= 4 << 20 else { return nil }
        var record = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, UInt32(mib.count), &record, &size, nil, 0) == 0 else { return nil }
        return Array(record.prefix(size))
    }
}
