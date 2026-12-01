import AppKit
import Darwin
import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

/// The pane most tests ask about, on the default socket of user 501.
func tmuxTestPane(_ id: String = "%5", socket: String = "/private/tmp/tmux-501/default", server: pid_t = 4_242) throws -> TmuxPane {
    try #require(TmuxPane(socket: socket, serverPID: server, id: id))
}

/// Answers for tmux with canned output and records each call: tests never
/// run tmux.
final class RecordingTmuxRunner: TmuxRunning, @unchecked Sendable {
    struct Call: Equatable {
        let arguments: [String]
        let server: TmuxServer
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let panes: String?
    private let clients: String?
    private let selects: Bool

    /// - Parameters:
    ///   - panes: What `list-panes` prints; nil as for a server that's gone.
    ///   - clients: What `list-clients` prints.
    ///   - selects: Whether switching the client works.
    init(panes: String? = nil, clients: String? = nil, selects: Bool = true) {
        self.panes = panes
        self.clients = clients
        self.selects = selects
    }

    var calls: [Call] { lock.withLock { recorded } }

    func run(_ arguments: [String], on server: TmuxServer, timeout: Duration) async -> String? {
        lock.withLock { recorded.append(Call(arguments: arguments, server: server)) }
        switch arguments.first {
        case "list-panes": return panes
        case "list-clients": return clients
        case "switch-client": return selects ? "" : nil
        default: return nil
        }
    }
}

/// Holds every answer of tmux until the test lets it come.
final class HeldTmuxRunner: TmuxRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var held: [CheckedContinuation<String?, Never>] = []

    var waiting: Int { lock.withLock { held.count } }

    func run(_ arguments: [String], on server: TmuxServer, timeout: Duration) async -> String? {
        await withCheckedContinuation { continuation in
            lock.withLock { held.append(continuation) }
        }
    }

    func finish(with result: String?) {
        let continuations = lock.withLock {
            defer { held = [] }
            return held
        }
        for continuation in continuations {
            continuation.resume(returning: result)
        }
    }
}

/// A KERN_PROCARGS2 record laid out as the kernel does.
private func record(
    argc: Int32? = nil, path: String = "/Users/anton/.local/bin/claude", padding: Int = 3,
    arguments: [String], environment: [String], dyld: [String] = ["ptr_munge=", "executable_file=0x1a01000002,0x5c3"]
) -> [UInt8] {
    var bytes = withUnsafeBytes(of: argc ?? Int32(arguments.count)) { Array($0) }
    bytes += Array(path.utf8) + [0]
    bytes += [UInt8](repeating: 0, count: padding)
    for string in arguments + environment {
        bytes += Array(string.utf8) + [0]
    }
    bytes.append(0)
    for string in dyld {
        bytes += Array(string.utf8) + [0]
    }
    return bytes
}

struct ProcessEnvironmentTests {
    @Test func `Reads only the variables asked for, after the arguments`() {
        let bytes = record(arguments: ["claude", "--resume", ""], environment: [
            "HOME=/Users/anton", "TMUX=/private/tmp/tmux-501/default,4242,0", "TMUX_PANE=%5", "ANTHROPIC_API_KEY=secret",
        ])

        #expect(ProcessEnvironment.values(["TMUX", "TMUX_PANE"], in: bytes)
            == ["TMUX": "/private/tmp/tmux-501/default,4242,0", "TMUX_PANE": "%5"])
    }

    @Test func `Stops at the empty string before the strings for dyld`() {
        let bytes = record(arguments: ["claude"], environment: ["TERM=xterm-256color"], dyld: ["TMUX_PANE=%9"])

        #expect(ProcessEnvironment.environment(in: bytes) == ["TERM=xterm-256color"])
        #expect(ProcessEnvironment.values(["TMUX_PANE"], in: bytes).isEmpty)
    }

    @Test func `Takes the first of a variable set twice, and values with equals signs`() {
        let bytes = record(arguments: ["claude"], environment: ["TMUX_PANE=%1", "TMUX_PANE=%2", "OPTIONS=a=b", "NO_SIGN"])

        #expect(ProcessEnvironment.values(["TMUX_PANE", "OPTIONS", "NO_SIGN"], in: bytes) == ["TMUX_PANE": "%1", "OPTIONS": "a=b"])
    }

    @Test func `Counts an argument that looks like a variable as an argument`() {
        let bytes = record(arguments: ["env", "TMUX_PANE=%7", "claude"], environment: ["TMUX_PANE=%5"])

        #expect(ProcessEnvironment.values(["TMUX_PANE"], in: bytes) == ["TMUX_PANE": "%5"])
    }

    @Test func `Skips the padding after the executable's path, however long`() {
        for padding in [0, 1, 7] {
            let bytes = record(padding: padding, arguments: ["claude"], environment: ["TMUX_PANE=%5"])
            #expect(ProcessEnvironment.values(["TMUX_PANE"], in: bytes) == ["TMUX_PANE": "%5"], "\(padding)")
        }
    }

    @Test func `Reads no environment from a record that ends before it`() {
        let bytes = record(arguments: ["claude", "--resume"], environment: ["TMUX_PANE=%5"])

        #expect(ProcessEnvironment.environment(in: []) == nil)
        #expect(ProcessEnvironment.environment(in: [2, 0, 0]) == nil)
        // Cut within the executable's path.
        #expect(ProcessEnvironment.environment(in: Array(bytes.prefix(10))) == nil)
        // More arguments than the record holds.
        #expect(ProcessEnvironment.environment(in: record(argc: 5, arguments: ["claude"], environment: [], dyld: [])) == nil)
        #expect(ProcessEnvironment.environment(in: record(argc: -1, arguments: ["claude"], environment: ["TMUX_PANE=%5"])) == nil)
    }

    @Test func `Leaves out a variable that was cut off`() {
        let bytes = record(arguments: ["claude"], environment: ["TERM=xterm-256color", "TMUX_PANE=%5"], dyld: [])

        // Without the empty string, the last NUL and the 5.
        #expect(ProcessEnvironment.environment(in: Array(bytes.dropLast(3))) == ["TERM=xterm-256color"])
    }

    /// The only process the tests look at is their own.
    @Test func `Reads the environment the test process started with`() {
        let names = ProcessEnvironment.names(ofPID: getpid())

        #expect(!names.intersection(["HOME", "PATH", "XCTestConfigurationFilePath"]).isEmpty)
        #expect(!names.contains { $0.contains("=") })
        #expect(ProcessEnvironment.names(ofPID: 0).isEmpty)
        // Those of the allowed variables the tests started with, if any, come back as they are.
        for (name, value) in ProcessEnvironment.values(ProcessEnvironment.allowList, ofPID: getpid()) {
            #expect(ProcessInfo.processInfo.environment[name] == value, "\(name)")
        }
    }

    /// Orca gives its agents tokens and pairing codes next to the variables
    /// Claude Ring reads.
    @Test func `Reads no variable outside the allow-list, not even of its own process`() {
        #expect(ProcessEnvironment.allowList == ["TMUX", "TMUX_PANE", "ORCA_TERMINAL_HANDLE", "ORCA_PANE_KEY", "ORCA_AGENT_SESSION_ID"])
        #expect(ProcessEnvironment.values(["HOME", "PATH", "XCTestConfigurationFilePath", "ORCA_GITEA_TOKEN"], ofPID: getpid()).isEmpty)
    }
}

struct TmuxPaneTests {
    private let folder = TemporaryFolder("t")

    @Test func `Reads socket, server and pane from tmux's variables`() {
        let pane = TmuxPane.parse(tmux: "/private/tmp/tmux-501/default,4242,0", pane: "%5")

        #expect(pane?.server == TmuxServer(socket: "/private/tmp/tmux-501/default", pid: 4_242))
        #expect(pane?.id == "%5")
        // A socket named with -S may hold commas; outside a session the index is -1.
        #expect(TmuxPane.parse(tmux: "/Users/anton/tmux,work,777,-1", pane: "%12")?.server
            == TmuxServer(socket: "/Users/anton/tmux,work", pid: 777))
    }

    @Test func `Ignores variables tmux didn't write`() {
        let socket = "/private/tmp/tmux-501/default"
        let cases: [(tmux: String?, pane: String?)] = [
            (nil, "%5"), ("\(socket),4242,0", nil),
            // A socket relative to the folder tmux started in.
            ("tmux-socket,4242,0", "%5"), (",4242,0", "%5"),
            ("\(socket),4242", "%5"), ("\(socket),abc,0", "%5"), ("\(socket),1,0", "%5"), ("\(socket),-7,0", "%5"),
            ("\(socket),4242,x", "%5"),
            ("\(socket),4242,0", "5"), ("\(socket),4242,0", "%"), ("\(socket),4242,0", "%5;"), ("\(socket),4242,0", "%٥"),
        ]
        for (tmux, pane) in cases {
            #expect(TmuxPane.parse(tmux: tmux, pane: pane) == nil, "\(tmux ?? "nil") \(pane ?? "nil")")
        }
    }

    /// claude 300 → zsh 200 → tmux server 100 → launchd.
    @Test func `Counts a process as in tmux only below the server`() {
        let parents: [pid_t: pid_t] = [300: 200, 200: 100]
        let parent: (pid_t) -> pid_t? = { parents[$0] }

        #expect(TmuxPane.runs(300, under: 100, parent: parent))
        #expect(TmuxPane.runs(200, under: 100, parent: parent))
        // The variables came along, as into an editor started from tmux.
        #expect(!TmuxPane.runs(300, under: 999, parent: parent))
        #expect(!TmuxPane.runs(100, under: 100, parent: parent))
    }

    @Test func `Gives up on a chain of parents without end`() {
        let loop: [pid_t: pid_t] = [10: 11, 11: 10]

        #expect(!TmuxPane.runs(10, under: 99, parent: { loop[$0] }))
        #expect(TmuxPane.runs(10, under: 25, parent: { $0 + 1 }))
        #expect(!TmuxPane.runs(10, under: 100, parent: { $0 + 1 }))
    }

    @Test func `Reads owner and type of a socket, a file and a folder`() throws {
        let path = folder.url.appending(path: "s").path
        let descriptor = try bindSocket(at: path)
        defer { close(descriptor) }
        let file = folder.url.appending(path: "f")
        try Data().write(to: file)

        #expect(FileStatus.of(path)?.type == S_IFSOCK)
        #expect(FileStatus.of(path)?.owner == getuid())
        #expect(FileStatus.of(file.path)?.type == S_IFREG)
        #expect(FileStatus.of(folder.url.path)?.type == S_IFDIR)
        #expect(FileStatus.of(folder.url.appending(path: "missing").path) == nil)
        // A socket in this folder passes the check, given a server.
        let server = TmuxServerCheck.ServerProcess(owner: getuid(), name: "tmux", start: .distantPast)
        #expect(TmuxServerCheck.allows(socket: FileStatus.of(path), folder: FileStatus.of(folder.url.path), process: server,
                                       user: getuid(), startedBy: .now))
    }

    private func bindSocket(at path: String) throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        try #require(descriptor >= 0)
        var address = sockaddr_un()
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        try #require(bytes.count < MemoryLayout.size(ofValue: address.sun_path))
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        try #require(bound == 0)
        return descriptor
    }
}

struct TmuxQueryTests {
    @Test func `Finds a pane's window and every session that holds it`() throws {
        let output = """
            4242 $0 @0 %0
            4242 $1 @3 %4
            4242 $1 @3 %5
            4242 $2 @3 %5
            4242 $2 @7 %50

            """

        #expect(TmuxQuery.place(of: try tmuxTestPane(), inPanes: output) == TmuxPanePlace(window: "@3", sessions: ["$1", "$2"]))
    }

    @Test func `Finds no pane that is gone or belongs to another server`() throws {
        let pane = try tmuxTestPane()

        #expect(TmuxQuery.place(of: pane, inPanes: "4242 $1 @3 %4\n4242 $1 @3 %50") == nil)
        #expect(TmuxQuery.place(of: pane, inPanes: "") == nil)
        // A server started anew on the same socket counts its panes from %0 again.
        #expect(TmuxQuery.place(of: pane, inPanes: "5151 $0 @0 %5") == nil)
    }

    @Test func `Skips pane lines it can't read`() throws {
        let output = "4242 $1 @3\n4242 1 @3 %5\n4242 $1 3 %5\n4242 $1 @3 %5 more\r\n4242 $2 @3 %5\r\n"

        #expect(TmuxQuery.place(of: try tmuxTestPane(), inPanes: output) == TmuxPanePlace(window: "@3", sessions: ["$2"]))
    }

    @Test func `Reads the clients with their terminals`() {
        let output = """
            812 1764590000 $1 0 /dev/ttys004
            913 1764590100 $2 1 /dev/ttys007

            """

        #expect(TmuxQuery.clients(in: output) == [
            TmuxClient(pid: 812, activity: 1_764_590_000, session: "$1", isControlMode: false, tty: "/dev/ttys004"),
            TmuxClient(pid: 913, activity: 1_764_590_100, session: "$2", isControlMode: true, tty: "/dev/ttys007"),
        ])
    }

    /// An older tmux without control mode leaves its field empty.
    @Test func `Skips client lines it can't read`() {
        let output = """
            812 1764590000 $1 0 /dev/ttys004 more
            1 1764590000 $1 0 /dev/ttys004
            x 1764590000 $1 0 /dev/ttys004
            812 soon $1 0 /dev/ttys004
            812 1764590000 1 0 /dev/ttys004
            812 1764590000 $1 0 /dev/console
            812 1764590000 $1 0
            914 1764590200 $3  /dev/ttys009
            """

        #expect(TmuxQuery.clients(in: output) == [
            TmuxClient(pid: 914, activity: 1_764_590_200, session: "$3", isControlMode: false, tty: "/dev/ttys009"),
        ])
    }

    @Test func `Prefers the client people used last among those whose session holds the pane`() {
        let place = TmuxPanePlace(window: "@3", sessions: ["$1", "$2"])
        let older = TmuxClient(pid: 812, activity: 100, session: "$1", isControlMode: false, tty: "/dev/ttys004")
        let newer = TmuxClient(pid: 913, activity: 200, session: "$2", isControlMode: false, tty: "/dev/ttys007")
        let sameTime = TmuxClient(pid: 914, activity: 200, session: "$1", isControlMode: false, tty: "/dev/ttys001")
        let elsewhere = TmuxClient(pid: 915, activity: 300, session: "$9", isControlMode: false, tty: "/dev/ttys002")

        #expect(TmuxClient.candidates(for: place, among: [older, newer, elsewhere, sameTime]) == [sameTime, newer, older])
    }

    @Test func `Switches the client, then selects window and pane, in one call`() throws {
        let selection = TmuxSelection(pane: try tmuxTestPane(), window: "@3", session: "$1", clientTTY: "/dev/ttys004")

        #expect(selection.arguments == [
            "switch-client", "-c", "/dev/ttys004", "-t", "$1", ";", "select-window", "-t", "$1:@3", ";", "select-pane", "-t", "%5",
        ])
    }

    /// The runner adds the server's socket; nothing here may pick a server.
    @Test func `Asks with formats and names no server itself`() {
        #expect(TmuxQuery.panes == ["list-panes", "-a", "-F", "#{pid} #{session_id} #{window_id} #{pane_id}"])
        #expect(TmuxQuery.clients
            == ["list-clients", "-F", "#{client_pid} #{client_activity} #{session_id} #{client_control_mode} #{client_tty}"])
        for arguments in [TmuxQuery.panes, TmuxQuery.clients] {
            #expect(!arguments.contains("-L") && !arguments.contains("-S"))
        }
    }

    @Test func `Accepts only tmux's ids`() {
        #expect(TmuxID.isValid("$0", prefix: "$"))
        #expect(TmuxID.isValid("@123", prefix: "@"))
        #expect(TmuxID.isValid("%5", prefix: "%"))
        for id in ["", "$", "5", "%5", "$-1", "$1 ", "$1;", "$１", "$12345678901"] {
            #expect(!TmuxID.isValid(id, prefix: "$"), "\(id)")
        }
    }

}

/// Who may have put the program Claude Ring runs, and the server it asks.
struct TmuxTrustTests {
    private let user: uid_t = 501
    private let other: uid_t = 502
    private let nix = "/nix/store/abc-tmux-3.5a/bin/tmux"

    @Test func `Runs the server's own tmux first, then the usual places`() {
        #expect(TmuxBinary.candidates(serverProgram: nil, serverOwner: nil, user: user) == TmuxBinary.knownPaths)
        #expect(TmuxBinary.candidates(serverProgram: nix, serverOwner: user, user: user) == [nix] + TmuxBinary.knownPaths)
        #expect(TmuxBinary.candidates(serverProgram: "/usr/local/bin/tmux", serverOwner: user, user: user)
            == ["/usr/local/bin/tmux", "/opt/homebrew/bin/tmux", "/usr/bin/tmux", "/opt/local/bin/tmux"])
    }

    /// Another user's process got the pid, or the server runs something else.
    @Test func `Ignores the program of a server that isn't this user's tmux`() {
        #expect(TmuxBinary.candidates(serverProgram: nix, serverOwner: other, user: user) == TmuxBinary.knownPaths)
        #expect(TmuxBinary.candidates(serverProgram: nix, serverOwner: 0, user: user) == TmuxBinary.knownPaths)
        #expect(TmuxBinary.candidates(serverProgram: nix, serverOwner: nil, user: user) == TmuxBinary.knownPaths)
        for program in ["/bin/zsh", "/usr/local/bin/tmux-3.5a", "/tmp/tmux/evil", "tmux"] {
            #expect(TmuxBinary.candidates(serverProgram: program, serverOwner: user, user: user) == TmuxBinary.knownPaths, "\(program)")
        }
    }

    private func file(_ mode: mode_t, owner: uid_t = 0) -> FileStatus {
        FileStatus(owner: owner, mode: S_IFREG | mode)
    }

    private func folder(_ mode: mode_t, owner: uid_t = 0) -> FileStatus {
        FileStatus(owner: owner, mode: S_IFDIR | mode)
    }

    @Test func `Runs a tmux of root or this user that nobody else can change`() {
        // MacPorts: root's.
        #expect(TmuxBinary.mayRun("/opt/local/bin/tmux", status: file(0o755), folders: [folder(0o755)], user: user))
        // Homebrew: this user's, the link's folder and the program's.
        #expect(TmuxBinary.mayRun("/opt/homebrew/Cellar/tmux/3.5a/bin/tmux", status: file(0o555, owner: user),
                                  folders: [folder(0o755, owner: user), folder(0o755, owner: user)], user: user))
    }

    @Test func `Runs no tmux that someone else could have changed`() {
        let path = "/opt/homebrew/bin/tmux"
        let cases: [(status: FileStatus?, folders: [FileStatus?])] = [
            (file(0o755, owner: other), [folder(0o755)]),
            (file(0o775), [folder(0o755)]),
            (file(0o757), [folder(0o755)]),
            (file(0o755), [folder(0o755, owner: other)]),
            (file(0o755), [folder(0o775)]),
            (file(0o755), [folder(0o757)]),
            // Sticky and open to all, as /tmp.
            (file(0o755), [folder(0o1777)]),
            // The link's folder is open to others, the program's isn't.
            (file(0o755), [folder(0o755), folder(0o777)]),
            (file(0o755), [folder(0o755), nil]),
            (file(0o755), []),
            (nil, [folder(0o755)]),
            // Not executable, or no file at all.
            (file(0o644), [folder(0o755)]),
            (folder(0o755), [folder(0o755)]),
        ]
        for (status, folders) in cases {
            #expect(!TmuxBinary.mayRun(path, status: status, folders: folders, user: user),
                    "\(String(describing: status)) \(folders)")
        }
    }

    @Test func `Runs only a program called tmux, by its full path`() {
        #expect(!TmuxBinary.mayRun("/bin/rm", status: file(0o755), folders: [folder(0o755)], user: user))
        #expect(!TmuxBinary.mayRun("/opt/homebrew/bin/tmux-wrapper", status: file(0o755), folders: [folder(0o755)], user: user))
        #expect(!TmuxBinary.mayRun("bin/tmux", status: file(0o755), folders: [folder(0o755)], user: user))
    }

    private let delivered = Date(timeIntervalSince1970: 2_000_000)
    private var socket: FileStatus { FileStatus(owner: user, mode: S_IFSOCK | 0o700) }
    private var socketFolder: FileStatus { FileStatus(owner: user, mode: S_IFDIR | 0o700) }

    private func server(owner: uid_t? = nil, name: String = "tmux", startedBefore seconds: TimeInterval = 3_600) -> TmuxServerCheck.ServerProcess {
        TmuxServerCheck.ServerProcess(owner: owner ?? user, name: name, start: delivered.addingTimeInterval(-seconds))
    }

    @Test func `Asks a server of this user through its own socket in its own folder`() {
        #expect(TmuxServerCheck.allows(socket: socket, folder: socketFolder, process: server(), user: user, startedBy: delivered))
        // A second of leeway, as for the sessions.
        #expect(TmuxServerCheck.allows(socket: socket, folder: socketFolder, process: server(startedBefore: -0.5), user: user,
                                       startedBy: delivered))
    }

    @Test func `Asks no server whose socket someone else could have put there`() {
        let sockets: [FileStatus?] = [
            nil, FileStatus(owner: other, mode: S_IFSOCK | 0o700), FileStatus(owner: user, mode: S_IFREG | 0o600),
        ]
        for socket in sockets {
            #expect(!TmuxServerCheck.allows(socket: socket, folder: socketFolder, process: server(), user: user, startedBy: delivered),
                    "\(String(describing: socket))")
        }
        let folders: [FileStatus?] = [
            nil, folder(0o700, owner: other), folder(0o700, owner: 0), folder(0o770, owner: user), folder(0o1777, owner: user),
            FileStatus(owner: user, mode: S_IFREG | 0o700),
        ]
        for folder in folders {
            #expect(!TmuxServerCheck.allows(socket: socket, folder: folder, process: server(), user: user, startedBy: delivered),
                    "\(String(describing: folder))")
        }
    }

    /// The server ended and macOS gave its pid to another program, maybe
    /// one of another user, which started after the notification.
    @Test func `Asks no server whose pid now belongs to another process`() {
        let processes: [TmuxServerCheck.ServerProcess?] = [
            nil, server(owner: other), server(owner: 0), server(name: "zsh"), server(startedBefore: -60),
        ]
        for process in processes {
            #expect(!TmuxServerCheck.allows(socket: socket, folder: socketFolder, process: process, user: user, startedBy: delivered),
                    "\(String(describing: process))")
        }
    }

    /// Tests never look at a real server, so the real check says no.
    @Test func `Says no to any server while testing`() throws {
        #expect(!TmuxServerCheck.allows(try tmuxTestPane().server, startedBy: .now))
    }
}

@MainActor
struct TmuxLocatorTests {
    private func locator(
        _ runner: any TmuxRunning, apps: [pid_t: AppTarget] = [812: iTermTarget], alive: Bool = true, pane: TmuxPane? = nil,
        allowsServer: Bool = true
    ) -> SessionLocator {
        var locator = SessionLocator()
        locator.isAlive = { _, _ in alive }
        locator.hostApp = { apps[$0] }
        locator.terminal = { _ in nil }
        locator.runningApp = { _ in nil }
        locator.isHeld = { _, _ in true }
        locator.tmuxPane = { _ in pane }
        locator.allowsServer = { _, _ in allowsServer }
        locator.tmux = TmuxLookup(runner: runner)
        return locator
    }

    /// A socket or server that fails `TmuxServerCheck`: tmux isn't asked.
    @Test func `Asks no server that fails the check`() async throws {
        let pane = try tmuxTestPane()
        let runner = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004")
        let date = Date(timeIntervalSince1970: 2_000_000)
        let refused = locator(runner, pane: pane, allowsServer: false)

        #expect(await refused.locate(pane) == nil)
        #expect(refused.tmuxPane(of: SessionNotificationInfo(pid: 15_014, tmuxPane: pane), deliveredAt: date) == nil)
        #expect(refused.tmuxPane(of: SessionNotificationInfo(pid: 15_014), deliveredAt: date) == nil)
        let session = ClaudeSession(id: "15014-a", pid: 15_014, projectName: "claude-ring", workingFolderName: nil,
                                    isBackground: false, activity: .working, since: date)
        #expect(await refused.locateInTmux(session) == nil)
        #expect(runner.calls.isEmpty)
    }

    /// A server must have run when the notification came, the session's
    /// since its record.
    @Test func `Checks the server against the time the notification came or the session's record`() async throws {
        let pane = try tmuxTestPane()
        let delivered = Date(timeIntervalSince1970: 2_000_000)
        let since = Date(timeIntervalSince1970: 1_999_000)
        var asked: [(server: TmuxServer, date: Date)] = []
        var locator = locator(RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004"), pane: pane)
        locator.allowsServer = { server, date in
            asked.append((server, date))
            return true
        }
        let session = ClaudeSession(id: "15014-a", pid: 15_014, projectName: "claude-ring", workingFolderName: nil,
                                    isBackground: false, activity: .working, since: since)

        _ = locator.tmuxPane(of: SessionNotificationInfo(pid: 15_014, tmuxPane: pane), deliveredAt: delivered)
        _ = await locator.locate(pane, startedBy: delivered)
        _ = await locator.locateInTmux(session)

        #expect(asked.map { $0.server } == [pane.server, pane.server, pane.server])
        #expect(asked.map { $0.date } == [delivered, delivered, since])
    }

    @Test func `Leads to the terminal whose client shows the pane, with its tab and what tmux is to select`() async throws {
        let pane = try tmuxTestPane()
        let runner = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 1764590000 $1 0 /dev/ttys004")

        let found = await locator(runner).locate(pane)

        #expect(found == SessionLocation(app: iTermTarget, tty: "/dev/ttys004",
                                         tmux: TmuxSelection(pane: pane, window: "@3", session: "$1", clientTTY: "/dev/ttys004")))
        // Always the session's own server.
        #expect(runner.calls == [.init(arguments: TmuxQuery.panes, server: pane.server), .init(arguments: TmuxQuery.clients, server: pane.server)])
    }

    /// The newest client runs over ssh, in no app here.
    @Test func `Takes the client people used last whose terminal runs here`() async throws {
        let runner = RecordingTmuxRunner(panes: "4242 $1 @3 %5\n4242 $2 @3 %5", clients: """
            812 100 $1 0 /dev/ttys004
            913 300 $2 0 /dev/ttys009
            700 200 $2 0 /dev/ttys002
            999 400 $7 0 /dev/ttys011
            """)

        let found = await locator(runner, apps: [812: iTermTarget, 700: terminalTarget, 999: ghosttyTarget]).locate(try tmuxTestPane())

        #expect(found?.app == terminalTarget)
        #expect(found?.tty == "/dev/ttys002")
        #expect(found?.tmux?.session == "$2")
    }

    @Test func `Brings iTerm2 forward without a tab for its tmux integration`() async throws {
        let runner = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 1 /dev/ttys004")

        let found = await locator(runner).locate(try tmuxTestPane())

        #expect(found?.app == iTermTarget)
        #expect(found?.tty == nil)
        #expect(found?.tmux?.clientTTY == "/dev/ttys004")
    }

    @Test func `Finds nothing for a detached session, a pane that's gone or a server that doesn't answer`() async throws {
        let pane = try tmuxTestPane()
        let gone = RecordingTmuxRunner(panes: "4242 $1 @3 %4", clients: "812 100 $1 0 /dev/ttys004")

        #expect(await locator(RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "")).locate(pane) == nil)
        #expect(await locator(RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $9 0 /dev/ttys004")).locate(pane) == nil)
        #expect(await locator(gone).locate(pane) == nil)
        #expect(await locator(RecordingTmuxRunner()).locate(pane) == nil)
        // The clients only matter once the pane is found.
        #expect(gone.calls.count == 1)
    }

    @Test func `Takes the pane a notification stored, or for an older one the running process's`() throws {
        let stored = try tmuxTestPane("%5")
        let running = try tmuxTestPane("%8")
        let date = Date(timeIntervalSince1970: 2_000_000)
        let alive = locator(RecordingTmuxRunner(), pane: running)

        #expect(alive.tmuxPane(of: SessionNotificationInfo(pid: 15_014, tmuxPane: stored), deliveredAt: date) == stored)
        #expect(alive.tmuxPane(of: SessionNotificationInfo(pid: 15_014), deliveredAt: date) == running)
        #expect(alive.tmuxPane(of: SessionNotificationInfo(), deliveredAt: date) == nil)
        // Another program has the pid by now.
        #expect(locator(RecordingTmuxRunner(), alive: false, pane: running)
            .tmuxPane(of: SessionNotificationInfo(pid: 15_014), deliveredAt: date) == nil)
    }

    @Test func `Looks up a session of the popover in tmux only while it runs, and no background session`() async throws {
        let pane = try tmuxTestPane()
        let runner = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004")
        let session = ClaudeSession(id: "15014-a", pid: 15_014, projectName: "claude-ring", workingFolderName: nil,
                                    isBackground: false, activity: .working, since: .now)
        let background = ClaudeSession(id: "15015-b", pid: 15_015, projectName: "claude-ring", workingFolderName: nil,
                                       isBackground: true, activity: .working, since: .now)

        #expect(await locator(runner, pane: pane).locateInTmux(session)?.app == iTermTarget)
        #expect(await locator(runner, alive: false, pane: pane).locateInTmux(session) == nil)
        #expect(await locator(runner, pane: pane).locateInTmux(background) == nil)
        #expect(await locator(runner, pane: nil).locateInTmux(session) == nil)
    }
}

@MainActor
struct TmuxFocusTests {
    private let activator = RecordingActivator()
    private let script = RecordingScriptRunner()
    private let opener = RecordingPageOpener()
    private let center = NotificationCenter()
    private let clock = FocusClock()

    private func makeFocus(_ tmux: any TmuxRunning = RecordingTmuxRunner()) -> NotificationFocus {
        let clock = clock
        return NotificationFocus(activator: activator, runner: script, tmux: TmuxLookup(runner: tmux), opener: opener, center: center,
                                 now: { clock.now })
    }

    private func location() throws -> SessionLocation {
        SessionLocation(app: iTermTarget, tty: "/dev/ttys004",
                        tmux: TmuxSelection(pane: try tmuxTestPane(), window: "@3", session: "$1", clientTTY: "/dev/ttys004"))
    }

    @Test func `Has the terminal's client show the pane, with the terminal and its tab in front`() async throws {
        let tmux = RecordingTmuxRunner()
        let focus = makeFocus(tmux)
        let location = try location()

        focus.showTerminal(location)
        await focus.paneTask?.value
        await focus.scriptTask?.value

        let selection = try #require(location.tmux)
        #expect(tmux.calls == [.init(arguments: selection.arguments, server: selection.pane.server)])
        #expect(script.calls.map(\.arguments) == [["/dev/ttys004"]])
        #expect(activator.handOvers == [iTermTarget])
    }

    @Test func `Has the client show the pane for a click in the popover too`() async throws {
        let tmux = RecordingTmuxRunner()
        let focus = makeFocus(tmux)

        focus.showSession(try location())
        await focus.paneTask?.value

        #expect(tmux.calls.map(\.arguments.first) == ["switch-client"])
        #expect(activator.handOvers == [iTermTarget])
    }

    @Test func `Runs nothing in tmux for a session outside it`() async {
        let tmux = RecordingTmuxRunner()
        let focus = makeFocus(tmux)

        focus.showTerminal(SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
        await focus.scriptTask?.value

        #expect(tmux.calls.isEmpty)
        #expect(focus.paneTask == nil)
    }

    @Test func `Shows the terminal the lookup found`() async throws {
        let focus = makeFocus()
        let location = try location()
        var fellBack = false

        focus.showTerminal(lookingUp: { location }, otherwise: { fellBack = true })
        await focus.lookupTask?.value

        #expect(activator.handOvers == [iTermTarget])
        #expect(!fellBack)
    }

    @Test func `Falls back when the lookup finds no terminal`() async {
        let focus = makeFocus()
        var fellBack = false

        focus.showTerminal(lookingUp: { nil }, otherwise: { fellBack = true })
        await focus.lookupTask?.value

        #expect(fellBack)
        #expect(activator.handOvers.isEmpty)
    }

    /// The lookup runs after this, on the main actor: by then a window of
    /// Claude Ring has opened.
    @Test func `Drops a lookup that a window of Claude Ring overtook`() async throws {
        let focus = makeFocus()
        let location = try location()
        var fellBack = false

        focus.showTerminal(lookingUp: { location }, otherwise: { fellBack = true })
        focus.cancelPendingHandOver()
        await focus.lookupTask?.value

        #expect(activator.handOvers.isEmpty)
        #expect(!fellBack)
    }

    @Test func `Follows only the latest lookup`() async throws {
        let focus = makeFocus()
        let first = SessionLocation(app: ghosttyTarget, tty: nil)
        let second = try location()

        focus.showTerminal(lookingUp: { first }, otherwise: {})
        focus.showSession(lookingUp: { second })
        await focus.lookupTask?.value

        #expect(activator.handOvers == [iTermTarget])
    }

    /// usernoted brought Claude Ring forward while tmux was asked: nothing is
    /// left to wait for.
    @Test func `Counts usernoted's bring-front during the lookup as before the response`() async throws {
        let focus = makeFocus()
        // No tab, so no script that would hand over once more.
        let location = SessionLocation(app: iTermTarget, tty: nil, tmux: try location().tmux)

        focus.showTerminal(lookingUp: { location }, otherwise: {})
        focus.history.noteActivation(of: AppTarget(processIdentifier: getpid(), bundleIdentifier: nil), isOwn: true, at: clock.now)
        activator.isActive = true
        await focus.lookupTask?.value
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)

        #expect(activator.handOvers == [iTermTarget])
    }
}

@MainActor
struct TmuxNotificationTests {
    private let store = TestDefaults()
    private let activator = RecordingActivator()
    private let script = RecordingScriptRunner()
    private let opener = RecordingPageOpener()
    private let center = NotificationCenter()
    private let clock = FocusClock()
    private let collected = Collected()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    /// A notifier whose lookups and clicks go to recorders: no tmux, no
    /// process lookups, no app activated.
    private func makeNotifier(
        _ tmux: any TmuxRunning, apps: [pid_t: AppTarget] = [812: iTermTarget], running: [String: AppTarget] = [:],
        allowsServer: Bool = true
    ) async -> UsageNotifier {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = collected
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, waitingDelay: .zero,
                                     authorizationStatus: { .authorized }, deliver: { collected.requests.append($0) })
        let clock = clock
        notifier.focus = NotificationFocus(activator: activator, runner: script, tmux: TmuxLookup(runner: tmux), opener: opener,
                                           center: center, now: { clock.now })
        var locator = SessionLocator()
        locator.isAlive = { _, _ in true }
        locator.hostApp = { apps[$0] }
        locator.terminal = { _ in nil }
        locator.runningApp = { running[$0] }
        locator.isHeld = { _, _ in true }
        locator.tmuxPane = { _ in nil }
        locator.allowsServer = { _, _ in allowsServer }
        locator.tmux = TmuxLookup(runner: tmux)
        notifier.locator = locator
        notifier.withdrawDelivered = { _ in }
        await notifier.refreshAuthorization()
        return notifier
    }

    /// The stored socket or server fails the check: as without tmux, what
    /// the notification stored leads to the terminal, and tmux isn't asked.
    @Test func `Ignores a stored pane whose server fails the check`() async throws {
        let tmux = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004")
        let notifier = await makeNotifier(tmux, apps: [:], running: [TerminalTab.iTermBundleID: iTermTarget], allowsServer: false)
        let stored = SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys004", hostBundleID: TerminalTab.iTermBundleID,
                                             tmuxPane: try tmuxTestPane())

        notifier.handle(UsageNotifier.Click(identifier: "done-15014-a", session: stored, deliveredAt: clock.now))
        try await waitForFocus { !script.calls.isEmpty }

        #expect(activator.handOvers.first == iTermTarget)
        #expect(script.calls.map(\.arguments) == [["/dev/ttys004"]])
        #expect(tmux.calls.isEmpty)
    }

    @Test func `Opens the popover for a stored pane whose server fails the check and nothing else stored`() async throws {
        let tmux = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004")
        let notifier = await makeNotifier(tmux, allowsServer: false)
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }

        notifier.handle(UsageNotifier.Click(identifier: "waiting-15014-a",
                                            session: SessionNotificationInfo(pid: 15_014, tmuxPane: try tmuxTestPane()),
                                            deliveredAt: clock.now))

        #expect(openedPopover)
        #expect(activator.handOvers.isEmpty)
        #expect(tmux.calls.isEmpty)
    }

    /// The pane was found a moment ago, but its server fails the check now:
    /// the notification goes out without a terminal.
    @Test func `Stores no terminal for a pane whose server fails the check`() async throws {
        let pane = try tmuxTestPane()
        let tmux = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004")
        let notifier = await makeNotifier(tmux, allowsServer: false)
        notifier.sessionInfo = { SessionNotificationInfo(pid: $0.pid, tmuxPane: pane) }

        notifier.sessionsChanged([session(.waiting)])
        try await waitForFocus { !collected.requests.isEmpty }

        let request = try #require(collected.requests.first)
        #expect(SessionNotificationInfo(userInfo: request.content.userInfo) == SessionNotificationInfo(pid: 15_014, tmuxPane: pane))
        #expect(tmux.calls.isEmpty)
    }

    /// Made after the notifier, which counts waits and turns from its start.
    private func session(_ activity: ClaudeActivity, since: Date = .now) -> ClaudeSession {
        ClaudeSession(id: "15014-a", pid: 15_014, projectName: "claude-ring", workingFolderName: nil,
                      isBackground: false, activity: activity, since: since, sessionID: "a")
    }

    private func context(_ percent: Int) -> SessionUsage {
        SessionUsage(context: SessionUsage.Context(tokens: 10_000 * percent, window: 1_000_000, model: "claude-opus-5-5", date: .now))
    }

    @Test func `Stores the pane and the terminal that shows it with a session's notification`() async throws {
        let pane = try tmuxTestPane()
        let notifier = await makeNotifier(RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004"))
        notifier.sessionInfo = { SessionNotificationInfo(pid: $0.pid, tmuxPane: pane) }

        notifier.contextChanged(sessions: [session(.working)], usage: ["a": context(40)])
        notifier.contextChanged(sessions: [session(.working)], usage: ["a": context(92)])
        try await waitForFocus { !collected.requests.isEmpty }

        let request = try #require(collected.requests.first)
        #expect(collected.requests.count == 1)
        #expect(request.content.title == "Kontext fast voll")
        #expect(SessionNotificationInfo(userInfo: request.content.userInfo)
            == SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys004", hostBundleID: TerminalTab.iTermBundleID, tmuxPane: pane))
    }

    /// No terminal is attached: the click asks tmux again.
    @Test func `Stores the pane alone while no terminal shows it`() async throws {
        let pane = try tmuxTestPane()
        let notifier = await makeNotifier(RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: ""))
        notifier.sessionInfo = { SessionNotificationInfo(pid: $0.pid, tmuxPane: pane) }

        notifier.sessionsChanged([session(.waiting)])
        try await waitForFocus { !collected.requests.isEmpty }

        let request = try #require(collected.requests.first)
        #expect(request.identifier == "waiting-15014-a")
        #expect(SessionNotificationInfo(userInfo: request.content.userInfo) == SessionNotificationInfo(pid: 15_014, tmuxPane: pane))
    }

    /// The session went on while tmux was asked: the announcement is out of
    /// date before it went out.
    @Test func `Sends no done notification for a session that went on while tmux was asked`() async throws {
        let tmux = HeldTmuxRunner()
        let notifier = await makeNotifier(tmux)
        let pane = try tmuxTestPane()
        notifier.sessionInfo = { SessionNotificationInfo(pid: $0.pid, tmuxPane: pane) }
        notifier.turnEnding = { _ in .finished }
        notifier.isInFront = { _ in false }
        notifier.doneDelay = .zero
        let begin = Date.now.addingTimeInterval(1)

        notifier.sessionsChanged([session(.working, since: begin)])
        notifier.sessionsChanged([session(.idle, since: begin.addingTimeInterval(120))])
        try await waitForFocus { tmux.waiting == 1 }
        notifier.sessionsChanged([session(.working, since: begin.addingTimeInterval(130))])
        tmux.finish(with: nil)
        try await Task.sleep(for: .milliseconds(50))

        #expect(collected.requests.isEmpty)
    }

    @Test func `Sends the done notification once tmux answered while the session is still done`() async throws {
        let tmux = HeldTmuxRunner()
        let notifier = await makeNotifier(tmux)
        let pane = try tmuxTestPane()
        notifier.sessionInfo = { SessionNotificationInfo(pid: $0.pid, tmuxPane: pane) }
        notifier.turnEnding = { _ in .finished }
        notifier.isInFront = { _ in false }
        notifier.doneDelay = .zero
        let begin = Date.now.addingTimeInterval(1)

        notifier.sessionsChanged([session(.working, since: begin)])
        notifier.sessionsChanged([session(.idle, since: begin.addingTimeInterval(120))])
        try await waitForFocus { tmux.waiting == 1 }
        tmux.finish(with: nil)
        try await waitForFocus { !collected.requests.isEmpty }

        #expect(collected.requests.map(\.identifier) == ["done-15014-a"])
    }

    @Test func `Brings the terminal that shows the pane forward with its tab, and has tmux show the pane`() async throws {
        let pane = try tmuxTestPane()
        let tmux = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004")
        let notifier = await makeNotifier(tmux)
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }

        notifier.handle(UsageNotifier.Click(identifier: "done-15014-a", session: SessionNotificationInfo(pid: 15_014, tmuxPane: pane),
                                            deliveredAt: clock.now))
        try await waitForFocus { !script.calls.isEmpty && tmux.calls.count == 3 }

        #expect(activator.handOvers.first == iTermTarget)
        #expect(script.calls.map(\.arguments) == [["/dev/ttys004"]])
        #expect(tmux.calls.last?.arguments
            == TmuxSelection(pane: pane, window: "@3", session: "$1", clientTTY: "/dev/ttys004").arguments)
        #expect(!openedPopover)
    }

    @Test func `Finds the tab of a closed pane by the terminal the notification stored`() async throws {
        let tmux = RecordingTmuxRunner(panes: "4242 $1 @3 %4", clients: "")
        let notifier = await makeNotifier(tmux, apps: [:], running: [TerminalTab.iTermBundleID: iTermTarget])
        let stored = SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys004", hostBundleID: TerminalTab.iTermBundleID,
                                             tmuxPane: try tmuxTestPane())

        notifier.handle(UsageNotifier.Click(identifier: "waiting-15014-a", session: stored, deliveredAt: clock.now))
        try await waitForFocus { !script.calls.isEmpty }

        #expect(activator.handOvers == [iTermTarget])
        #expect(script.calls.map(\.arguments) == [["/dev/ttys004"]])
        // Nothing left to select.
        #expect(tmux.calls.map(\.arguments) == [TmuxQuery.panes])
    }

    @Test func `Opens the popover when no terminal shows the pane and none was stored`() async throws {
        let notifier = await makeNotifier(RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: ""))
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }

        notifier.handle(UsageNotifier.Click(identifier: "context-15014-a",
                                            session: SessionNotificationInfo(pid: 15_014, tmuxPane: try tmuxTestPane()),
                                            deliveredAt: clock.now))
        try await waitForFocus { openedPopover }

        #expect(openedPopover)
        #expect(activator.handOvers.isEmpty)
    }

    /// A notification from 1.3.1 stored no pane; the session still runs in tmux.
    @Test func `Asks tmux for a running session whose notification stored no pane`() async throws {
        let tmux = RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004")
        let notifier = await makeNotifier(tmux)
        let pane = try tmuxTestPane()
        notifier.locator.tmuxPane = { $0 == 15_014 ? pane : nil }

        notifier.handle(UsageNotifier.Click(identifier: "waiting-15014-a", session: SessionNotificationInfo(pid: 15_014),
                                            deliveredAt: clock.now))
        try await waitForFocus { !script.calls.isEmpty }

        #expect(activator.handOvers.first == iTermTarget)
        #expect(script.calls.map(\.arguments) == [["/dev/ttys004"]])
    }
}

struct TmuxNotificationInfoTests {
    @Test func `Keeps the pane in the notification's user info`() throws {
        let info = SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys004", hostBundleID: TerminalTab.iTermBundleID,
                                           tmuxPane: try tmuxTestPane())

        #expect(info.userInfo["tmuxSocket"] as? String == "/private/tmp/tmux-501/default")
        #expect(info.userInfo["tmuxServer"] as? Int == 4_242)
        #expect(info.userInfo["tmuxPane"] as? String == "%5")
        #expect(SessionNotificationInfo(userInfo: info.userInfo) == info)
    }

    @Test func `Ignores a pane stored incompletely or with odd values`() {
        let complete: [String: Any] = ["pid": 15_014, "tmuxSocket": "/private/tmp/tmux-501/default", "tmuxServer": 4_242, "tmuxPane": "%5"]
        #expect(SessionNotificationInfo(userInfo: complete).tmuxPane != nil)

        for key in ["tmuxSocket", "tmuxServer", "tmuxPane"] {
            var userInfo = complete
            userInfo[key] = nil
            #expect(SessionNotificationInfo(userInfo: userInfo).tmuxPane == nil, "\(key)")
        }
        let odd: [(String, Any)] = [
            ("tmuxSocket", "tmux-501/default"), ("tmuxServer", 1), ("tmuxServer", 5_000_000_000), ("tmuxServer", "4242"),
            ("tmuxPane", "%5; kill-server"),
        ]
        for (key, value) in odd {
            var userInfo = complete
            userInfo[key] = value
            #expect(SessionNotificationInfo(userInfo: userInfo).tmuxPane == nil, "\(key)")
        }
    }

    @Test func `Takes the terminal that shows the pane, if tmux named one`() throws {
        let info = SessionNotificationInfo(pid: 15_014, tmuxPane: try tmuxTestPane())

        #expect(info.showing(nil) == info)
        #expect(info.showing(SessionLocation(app: iTermTarget, tty: "/dev/ttys004"))
            == SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys004", hostBundleID: TerminalTab.iTermBundleID, tmuxPane: info.tmuxPane))
    }
}

/// The child processes behind osascript and tmux, with programs that do
/// nothing else.
struct ChildProcessTests {
    private let folder = TemporaryFolder("ChildProcess")

    @Test func `Returns what the program printed, without the line break`() async {
        let output = await ChildProcess(executable: URL(filePath: "/bin/echo"), arguments: ["found"]).run(timeout: .seconds(30))

        #expect(output == "found")
    }

    @Test func `Returns nothing for a program that failed or doesn't exist`() async {
        #expect(await ChildProcess(executable: URL(filePath: "/usr/bin/false"), arguments: []).run(timeout: .seconds(30)) == nil)
        #expect(await ChildProcess(executable: folder.url.appending(path: "missing"), arguments: []).run(timeout: .seconds(30)) == nil)
    }

    /// More than a pipe holds: the program never waits for it to drain.
    @Test func `Reads long output while the program runs`() async throws {
        let file = folder.url.appending(path: "long.txt")
        let text = String(repeating: "4242 $1 @3 %5\n", count: 20_000)
        try Data(text.utf8).write(to: file)

        let output = await ChildProcess(executable: URL(filePath: "/bin/cat"), arguments: [file.path]).run(timeout: .seconds(60))

        #expect(output?.count == text.count - 1)
    }

    /// sleep that ran to its end would print nothing and succeed: "".
    @Test func `Stops a program that takes longer than the timeout`() async {
        let output = await ChildProcess(executable: URL(filePath: "/bin/sleep"), arguments: ["30"]).run(timeout: .milliseconds(200))

        #expect(output == nil)
    }

    @Test func `Stops the program when the task is cancelled`() async {
        let task = Task {
            await ChildProcess(executable: URL(filePath: "/bin/sleep"), arguments: ["30"]).run(timeout: .seconds(60))
        }
        try? await Task.sleep(for: .milliseconds(200))
        task.cancel()

        #expect(await task.value == nil)
    }

    @Test func `Passes the environment it is given`() async {
        let output = await ChildProcess(executable: URL(filePath: "/usr/bin/env"), arguments: [], environment: ["ONLY": "this"])
            .run(timeout: .seconds(30))

        #expect(output == "ONLY=this")
    }
}
