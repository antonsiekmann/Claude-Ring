import Darwin
import Foundation

/// A tmux server, always asked through its own socket: never the default
/// server, nor the one Claude Ring may have been started from.
struct TmuxServer: Equatable, Sendable {
    /// An absolute path, such as "/private/tmp/tmux-501/default".
    let socket: String
    let pid: pid_t
}

/// A pane of a tmux server, where a Claude Code session in tmux runs. Its
/// shell runs under the server, a child of launchd, so the parent walk of
/// `HostApp` finds no terminal for it; tmux knows which terminals show it.
struct TmuxPane: Equatable, Sendable {
    let server: TmuxServer
    /// "%5"; no other pane of the server gets it while the server runs.
    let id: String

    /// Nil unless the socket is an absolute path, the pid could be a
    /// server's and the id is a pane's, as anything stored must be.
    init?(socket: String, serverPID: pid_t, id: String) {
        guard socket.hasPrefix("/"), serverPID > 1, TmuxID.isValid(id, prefix: "%") else { return nil }
        server = TmuxServer(socket: socket, pid: serverPID)
        self.id = id
    }
}

extension TmuxPane {
    /// The pane `pid` runs in, from the variables tmux gives the shells of
    /// its panes: TMUX ("socket,server pid,session") and TMUX_PANE ("%5").
    /// Nil outside tmux, also when the variables only came along, as into an
    /// editor started from a shell in tmux: the server must be among the
    /// process's parents, and pass `TmuxServerCheck`.
    static func of(pid: pid_t) -> TmuxPane? {
        let variables = ProcessEnvironment.values(["TMUX", "TMUX_PANE"], ofPID: pid)
        guard let pane = parse(tmux: variables["TMUX"], pane: variables["TMUX_PANE"]),
              runs(pid, under: pane.server.pid, parent: HostApp.parentPID(of:)),
              TmuxServerCheck.allows(pane.server, startedBy: .now)
        else { return nil }
        return pane
    }

    /// Internal for tests.
    static func parse(tmux: String?, pane: String?) -> TmuxPane? {
        guard let tmux, let pane else { return nil }
        // From the end, as the socket's path may hold commas itself.
        let fields = tmux.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count >= 3, Int(fields[fields.count - 1]) != nil, let pid = pid_t(fields[fields.count - 2]) else { return nil }
        return TmuxPane(socket: fields.dropLast(2).joined(separator: ","), serverPID: pid, id: pane)
    }

    /// Whether `pid` descends from `ancestor`: its shell is the server's
    /// child, often with a wrapper such as npx between. Internal for tests.
    static func runs(_ pid: pid_t, under ancestor: pid_t, parent: (pid_t) -> pid_t?) -> Bool {
        var current = pid
        for _ in 0..<16 {
            guard let next = parent(current) else { return false }
            if next == ancestor { return true }
            current = next
        }
        return false
    }
}

/// tmux's ids: "$1" for a session, "@3" for a window, "%5" for a pane.
/// They reach tmux only after this check.
enum TmuxID {
    static func isValid(_ id: some StringProtocol, prefix: Character) -> Bool {
        guard id.first == prefix else { return false }
        let digits = id.dropFirst()
        return (1...10).contains(digits.count) && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

/// A tmux client: a terminal tab or window that shows a session.
struct TmuxClient: Equatable, Sendable {
    let pid: pid_t
    /// When people last typed in it, in seconds since 1970.
    let activity: Int
    /// The session it shows, "$1".
    let session: String
    /// iTerm2's tmux integration (tmux -CC): its tty is the tab that started
    /// it, not the window that shows the pane.
    let isControlMode: Bool
    /// "/dev/ttys004": tmux's name for the client, the terminal's for its tab.
    let tty: String
}

extension TmuxClient {
    /// The clients that can show `place`, as their session holds its window;
    /// the one people used last first, equal ones by tty.
    static func candidates(for place: TmuxPanePlace, among clients: [TmuxClient]) -> [TmuxClient] {
        clients
            .filter { place.sessions.contains($0.session) }
            .sorted { $0.activity == $1.activity ? $0.tty < $1.tty : $0.activity > $1.activity }
    }
}

/// Where a pane is: its window and the sessions that hold the window,
/// several when sessions share their windows in a group or one window is
/// linked into another session.
struct TmuxPanePlace: Equatable, Sendable {
    let window: String
    let sessions: Set<String>
}

/// What a click on a session in tmux selects: its pane, in the window and
/// session that the terminal's client then shows.
struct TmuxSelection: Equatable, Sendable {
    let pane: TmuxPane
    let window: String
    let session: String
    let clientTTY: String

    /// One call of tmux: the client to the session, there the window, in it
    /// the pane. tmux stops at the first that fails, as for a client gone.
    var arguments: [String] {
        [
            "switch-client", "-c", clientTTY, "-t", session, ";",
            "select-window", "-t", "\(session):\(window)", ";",
            "select-pane", "-t", pane.id,
        ]
    }
}

/// What Claude Ring asks tmux, and how it reads the answers.
enum TmuxQuery {
    /// Every pane, a linked window's once per session, with the server's
    /// pid: a server started anew on the same socket counts from %0 again.
    static let panes = ["list-panes", "-a", "-F", "#{pid} #{session_id} #{window_id} #{pane_id}"]
    /// Every client, the tty last.
    static let clients = ["list-clients", "-F", "#{client_pid} #{client_activity} #{session_id} #{client_control_mode} #{client_tty}"]

    /// Nil when the server doesn't have the pane, also when another server
    /// took over its socket.
    static func place(of pane: TmuxPane, inPanes output: String) -> TmuxPanePlace? {
        var window: String?
        var sessions: Set<String> = []
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", omittingEmptySubsequences: false)
            guard fields.count == 4, fields[3] == pane.id else { continue }
            guard pid_t(fields[0]) == pane.server.pid else { return nil }
            guard TmuxID.isValid(fields[1], prefix: "$"), TmuxID.isValid(fields[2], prefix: "@") else { continue }
            window = String(fields[2])
            sessions.insert(String(fields[1]))
        }
        return window.map { TmuxPanePlace(window: $0, sessions: sessions) }
    }

    /// The lines that make sense. A tmux too old for control mode leaves its
    /// field empty.
    static func clients(in output: String) -> [TmuxClient] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let fields = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: false)
            guard fields.count == 5, let pid = pid_t(fields[0]), pid > 1, let activity = Int(fields[1]),
                  TmuxID.isValid(fields[2], prefix: "$"), TerminalDevice.isTerminalPath(String(fields[4]))
            else { return nil }
            return TmuxClient(pid: pid, activity: activity, session: String(fields[2]), isControlMode: fields[3] == "1",
                              tty: String(fields[4]))
        }
    }
}

/// The place of a pane and the clients that can show it.
struct TmuxCandidates: Equatable, Sendable {
    let place: TmuxPanePlace
    /// The one people used last first.
    let clients: [TmuxClient]
}

/// Asks a tmux server about a pane, and has a client show it.
struct TmuxLookup: Sendable {
    var runner: any TmuxRunning = SystemTmuxRunner()
    /// tmux answers within milliseconds; one that hangs mustn't hold a click.
    static let timeout: Duration = .seconds(1)

    /// Nil when the server doesn't have the pane (anymore) or doesn't answer.
    func candidates(for pane: TmuxPane) async -> TmuxCandidates? {
        guard let panes = await runner.run(TmuxQuery.panes, on: pane.server, timeout: Self.timeout),
              let place = TmuxQuery.place(of: pane, inPanes: panes),
              let clients = await runner.run(TmuxQuery.clients, on: pane.server, timeout: Self.timeout)
        else { return nil }
        return TmuxCandidates(place: place, clients: TmuxClient.candidates(for: place, among: TmuxQuery.clients(in: clients)))
    }

    /// False when tmux refused, as for a client that went away.
    @discardableResult
    func select(_ selection: TmuxSelection) async -> Bool {
        await runner.run(selection.arguments, on: selection.pane.server, timeout: Self.timeout) != nil
    }
}

/// Runs tmux commands against one server; tests answer for tmux instead.
protocol TmuxRunning: Sendable {
    /// What tmux printed; nil when it failed, took longer than `timeout` or
    /// isn't installed.
    func run(_ arguments: [String], on server: TmuxServer, timeout: Duration) async -> String?
}

/// Runs tmux as a child process with the server's socket.
struct SystemTmuxRunner: TmuxRunning {
    func run(_ arguments: [String], on server: TmuxServer, timeout: Duration) async -> String? {
        // Tests never run tmux. Socket and server are checked once more right
        // before each run, as they may have changed since the pane was found.
        guard !AppEnvironment.isRunningTests, !Task.isCancelled, TmuxServerCheck.allows(server, startedBy: .now),
              let tmux = TmuxBinary.find(serverPID: server.pid)
        else { return nil }
        var environment = ProcessInfo.processInfo.environment
        // From Claude Ring started in tmux: nothing may fall back to that pane.
        environment["TMUX"] = nil
        environment["TMUX_PANE"] = nil
        return await ChildProcess(executable: tmux, arguments: ["-S", server.socket] + arguments, environment: environment)
            .run(timeout: timeout)
    }
}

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

/// Whether Claude Ring may ask a tmux server: its socket is a socket of this
/// user in a folder only this user can write to, and its pid is still a
/// tmux process of this user that started by the time the pane was found.
/// A pane a notification stored may name a server that's gone, and macOS
/// reuses pids.
enum TmuxServerCheck {
    /// What the kernel says about the process with the server's pid.
    struct ServerProcess: Equatable, Sendable {
        let owner: uid_t
        let name: String
        let start: Date

        static func of(_ pid: pid_t) -> ServerProcess? {
            guard pid > 1, let info = KernelProcess.info(of: pid) else { return nil }
            return ServerProcess(owner: info.kp_eproc.e_ucred.cr_uid, name: KernelProcess.name(of: info),
                                 start: KernelProcess.startDate(of: info))
        }
    }

    static func allows(_ server: TmuxServer, startedBy date: Date) -> Bool {
        // Tests look at no real server.
        guard !AppEnvironment.isRunningTests else { return false }
        return allows(
            socket: FileStatus.of(server.socket), folder: FileStatus.of((server.socket as NSString).deletingLastPathComponent),
            process: ServerProcess.of(server.pid), user: getuid(), startedBy: date
        )
    }

    /// Internal for tests.
    static func allows(socket: FileStatus?, folder: FileStatus?, process: ServerProcess?, user: uid_t, startedBy date: Date) -> Bool {
        guard let socket, let folder, let process else { return false }
        return socket.type == S_IFSOCK && socket.owner == user
            && folder.type == S_IFDIR && folder.owner == user && !folder.isWritableByOthers
            // A second of leeway, like `SystemProcessProbe`.
            && process.owner == user && process.name == "tmux" && process.start <= date.addingTimeInterval(1)
    }
}

/// Which tmux runs the commands: the server's own program first, as a
/// client must speak the server's protocol and other installs such as Nix
/// are covered that way, then where Homebrew, macOS and MacPorts put it.
/// Each only if nobody but root and this user can have put it there.
enum TmuxBinary {
    static let knownPaths = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux", "/opt/local/bin/tmux"]

    /// The resolved path of a tmux that may run; nil without one.
    static func find(serverPID: pid_t) -> URL? {
        let user = getuid()
        let owner = TmuxServerCheck.ServerProcess.of(serverPID)?.owner
        let serverProgram = owner == user ? programPath(of: serverPID) : nil
        for path in candidates(serverProgram: serverProgram, serverOwner: owner, user: user) {
            if let program = runnableProgram(at: path, user: user) { return URL(filePath: program) }
        }
        return nil
    }

    /// The server's program first, only if the server is this user's process
    /// and the program is called tmux. Internal for tests.
    static func candidates(serverProgram: String?, serverOwner: uid_t?, user: uid_t) -> [String] {
        guard let serverProgram, serverOwner == user, serverProgram.hasPrefix("/"),
              (serverProgram as NSString).lastPathComponent == "tmux"
        else { return knownPaths }
        return [serverProgram] + knownPaths.filter { $0 != serverProgram }
    }

    /// Whether a program may run: an executable file called tmux, which like
    /// the folders that hold it and its link belongs to root or this user and
    /// can't be written by others. Missing statuses count as no. Internal for
    /// tests.
    static func mayRun(_ program: String, status: FileStatus?, folders: [FileStatus?], user: uid_t) -> Bool {
        guard program.hasPrefix("/"), (program as NSString).lastPathComponent == "tmux",
              let status, status.type == S_IFREG, status.mode & 0o111 != 0, status.isGuarded(for: user),
              !folders.isEmpty
        else { return false }
        return folders.allSatisfy { folder in
            guard let folder else { return false }
            return folder.type == S_IFDIR && folder.isGuarded(for: user)
        }
    }

    /// The program at `path` with its links resolved, so the file that was
    /// checked is the one that runs; nil if it may not run.
    private static func runnableProgram(at path: String, user: uid_t) -> String? {
        guard let resolved = resolvedPath(path) else { return nil }
        let folders = Set([path, resolved].map { ($0 as NSString).deletingLastPathComponent })
        guard mayRun(resolved, status: FileStatus.of(resolved), folders: folders.map(FileStatus.of), user: user) else { return nil }
        return resolved
    }

    private static func resolvedPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The program a process runs, as the kernel knows it.
    private static func programPath(of pid: pid_t) -> String? {
        guard pid > 1 else { return nil }
        // PROC_PIDPATHINFO_MAXSIZE, which Swift doesn't import.
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
