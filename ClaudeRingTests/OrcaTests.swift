import AppKit
import Darwin
import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

let orcaBundle = URL(filePath: "/Applications/Orca.app", directoryHint: .isDirectory)
let orcaTarget = AppTarget(processIdentifier: 61_862, bundleIdentifier: OrcaApp.bundleID, bundleURL: orcaBundle)

/// Ids shaped as Orca writes them.
enum OrcaSample {
    static let handle = "term_3f9c2a71b0d84e6f"
    static let newHandle = "term_7d1e0b5c9a2f4e83"
    static let tab = "tab-5f1c2b9e"
    static let leaf = "9b2d6c1e-4f3a-4b7d-8e2f-1a6c5d4b3e2f"
    static var pane: String { "\(tab):\(leaf)" }
    static let session = "3540ecf3-47c3-4876-b825-81bf5d6b3595"
    static let worktree = "repo-123::/Users/me/orca/fix-login"

    static func agent(terminal: String? = handle, pane: String? = Self.pane, session: String? = nil) throws -> OrcaAgent {
        try #require(OrcaAgent(terminal: terminal, pane: pane, session: session))
    }

    static func chat() throws -> OrcaAgent {
        try agent(terminal: nil, pane: nil, session: session)
    }
}

/// Orca's answers as its CLI prints them with --json.
enum OrcaAnswer {
    static func switched(_ handle: String = OrcaSample.handle, navigated: Bool? = true) -> String {
        let navigation = navigated.map { ", \"navigated\": \($0)" } ?? ""
        return """
            {"id": "f1e2", "ok": true, "result": {"focus": {"handle": "\(handle)"\(navigation)}}, "_meta": {"runtimeId": "a1b2"}}
            """
    }

    /// The terminals of two worktrees; the session's pane holds `handle`.
    static func terminals(handle: String = OrcaSample.newHandle, pane: String = OrcaSample.pane) -> String {
        let parts = pane.split(separator: ":")
        return """
            {
              "id": "f1e3",
              "ok": true,
              "result": {
                "terminals": [
                  {"handle": "term_0a1b2c3d", "tabId": "tab-other", "leafId": "\(OrcaSample.leaf)", "title": "zsh",
                   "connected": true, "worktreeId": "repo-123::/Users/me/orca/other", "worktreePath": "/Users/me/orca/other"},
                  {"handle": "\(handle)", "tabId": "\(parts[0])", "leafId": "\(parts[1])", "title": "claude",
                   "connected": true, "worktreeId": "\(OrcaSample.worktree)", "worktreePath": "/Users/me/orca/fix-login"}
                ],
                "hostScope": {"hostIds": ["local"], "omittedHostIds": []},
                "totalCount": 2,
                "truncated": false
              },
              "_meta": {"runtimeId": "a1b2"}
            }
            """
    }

    static func place(kind: String, worktree: String = OrcaSample.worktree, pane: String = OrcaSample.pane) -> String {
        """
        {"orcaSessionId": "\(OrcaSample.session)", "kind": "\(kind)", "agent": "claude", "state": "done",
         "worktreeId": "\(worktree)", "workspace": "fix-login", "repo": "orca", "hostId": "local",
         "paneKey": "\(pane)", "title": "Fix the login", "lastAssistantMessage": "Done.", "updatedAt": 1764590000000}
        """
    }

    static func shown(_ places: [String]) -> String {
        """
        {"id": "f1e4", "ok": true, "result": {"orcaSessionId": "\(OrcaSample.session)", "kind": "chat",
         "places": [\(places.joined(separator: ", "))]}, "_meta": {"runtimeId": "a1b2"}}
        """
    }

    static func activated(hostWindow: String? = "requested") -> String {
        let window = hostWindow.map { ", \"hostWindow\": \"\($0)\"" } ?? ""
        return """
            {"id": "f1e5", "ok": true, "result": {"worktreeId": "\(OrcaSample.worktree)"\(window)}, "_meta": {"runtimeId": "a1b2"}}
            """
    }
}

/// Answers for Orca's CLI and records each call: tests never run it.
final class RecordingOrcaRunner: OrcaRunning, @unchecked Sendable {
    struct Call: Equatable {
        let arguments: [String]
        let bundle: URL
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let answer: @Sendable ([String]) -> String?

    /// - Parameter answer: What the CLI prints for the arguments; nil as for
    ///   a command Orca refused.
    init(_ answer: @escaping @Sendable ([String]) -> String? = { _ in nil }) {
        self.answer = answer
    }

    var calls: [Call] { lock.withLock { recorded } }
    var commands: [[String]] { calls.map(\.arguments) }

    func run(_ arguments: [String], inApp bundle: URL, timeout: Duration) async -> String? {
        lock.withLock { recorded.append(Call(arguments: arguments, bundle: bundle)) }
        return answer(arguments)
    }
}

struct OrcaAgentTests {
    @Test func `Takes the ids as Orca writes them`() throws {
        let agent = try #require(OrcaAgent(terminal: OrcaSample.handle, pane: OrcaSample.pane, session: OrcaSample.session.uppercased()))

        #expect(agent.terminal == OrcaSample.handle)
        #expect(agent.pane == OrcaSample.pane)
        // Lowercase, as Orca prints and matches it.
        #expect(agent.session == OrcaSample.session)
        #expect(OrcaAgent(terminal: "term_a-B_9", pane: nil, session: nil)?.terminal == "term_a-B_9")
        #expect(OrcaAgent(terminal: "term_" + String(repeating: "x", count: 123), pane: nil, session: nil) != nil)
    }

    @Test func `Leaves out values Orca didn't write`() throws {
        let handles = [
            "", "term_", "TERM_abc", "x_term_abc", "term_a b", "term_a;b", "term_a/b", "term_ä", "term_a\n", "--terminal",
            "term_" + String(repeating: "x", count: 124), "orca_session_id:\(OrcaSample.session)",
        ]
        for handle in handles {
            #expect(OrcaAgent(terminal: handle, pane: nil, session: nil) == nil, "\(handle)")
        }
        let panes = [
            "", OrcaSample.leaf, ":\(OrcaSample.leaf)", "\(OrcaSample.tab):", "\(OrcaSample.tab):12", "a:b:\(OrcaSample.leaf)",
            "tab one:\(OrcaSample.leaf)", "tab\t1:\(OrcaSample.leaf)", "\(OrcaSample.tab):\(OrcaSample.leaf)x",
            String(repeating: "t", count: 513) + ":\(OrcaSample.leaf)", "tab-ä:\(OrcaSample.leaf)",
        ]
        for pane in panes {
            #expect(OrcaAgent(terminal: nil, pane: pane, session: nil) == nil, "\(pane)")
        }
        let sessions = [
            "", "orca_session_id:\(OrcaSample.session)", "3540ecf347c34876b82581bf5d6b3595", "\(OrcaSample.session) ",
            "3540ecf3-47c3-4876-b825-81bf5d6b359", "3540ecf3-47c3-4876-b825-81bf5d6b359g", "３540ecf3-47c3-4876-b825-81bf5d6b3595",
        ]
        for session in sessions {
            #expect(OrcaAgent(terminal: nil, pane: nil, session: session) == nil, "\(session)")
        }
    }

    /// One valid id is enough; the rest are dropped rather than kept as they came.
    @Test func `Keeps only the ids that pass`() throws {
        let agent = try #require(OrcaAgent(terminal: "term_a;b", pane: OrcaSample.pane, session: "nope"))

        #expect(agent.terminal == nil)
        #expect(agent.pane == OrcaSample.pane)
        #expect(agent.session == nil)
    }

    /// Tests read no environment but their own.
    @Test func `Reads nothing of another process while testing`() {
        #expect(OrcaAgent.of(pid: 1) == nil)
        #expect(OrcaAgent.of(pid: getppid()) == nil)
        #expect(OrcaAgent.of(pid: 99_999) == nil)
    }

    @Test func `Accepts only worktree ids without line breaks`() {
        #expect(OrcaID.isWorktreeID(OrcaSample.worktree))
        #expect(OrcaID.isWorktreeID("repo-123::/Users/me/My Projects/fix (2)"))
        for id in ["", "repo-123", "repo-123::/a\nb", "repo-123::/a\u{0}", "repo::" + String(repeating: "a", count: 4_096)] {
            #expect(!OrcaID.isWorktreeID(id), "\(id.prefix(40))")
        }
    }
}

struct OrcaQueryTests {
    /// The runner picks the program; nothing here may pick another Orca.
    @Test func `Asks with JSON answers and only the ids it is given`() {
        #expect(OrcaQuery.switchTerminal(OrcaSample.handle) == ["terminal", "switch", "--terminal", OrcaSample.handle, "--json"])
        #expect(OrcaQuery.terminals == ["terminal", "list", "--json"])
        #expect(OrcaQuery.showAgent(OrcaSample.session) == ["agent", "show", "orca_session_id:\(OrcaSample.session)", "--json"])
        #expect(OrcaQuery.activateWorktree(OrcaSample.worktree)
            == ["worktree", "activate", "--worktree", "id:\(OrcaSample.worktree)", "--json"])
        let all = [OrcaQuery.switchTerminal(OrcaSample.handle), OrcaQuery.terminals, OrcaQuery.showAgent(OrcaSample.session),
                   OrcaQuery.activateWorktree(OrcaSample.worktree)]
        for arguments in all {
            #expect(!arguments.contains("--environment") && !arguments.contains("--pairing-code"))
        }
    }

    @Test func `Reads whether a window showed the terminal`() {
        #expect(OrcaQuery.switched(in: OrcaAnswer.switched()) == true)
        // An older Orca doesn't say.
        #expect(OrcaQuery.switched(in: OrcaAnswer.switched(navigated: nil)) == true)
        #expect(OrcaQuery.switched(in: OrcaAnswer.switched(navigated: false)) == false)
        for refused in ["", "Requested focus for terminal term_x.", "{\"ok\": false, \"error\": {\"code\": \"terminal_handle_stale\"}}", "[]"] {
            #expect(OrcaQuery.switched(in: refused) == nil, "\(refused)")
        }
    }

    @Test func `Reads where an agent is open`() {
        let output = OrcaAnswer.shown([
            OrcaAnswer.place(kind: "chat"),
            OrcaAnswer.place(kind: "terminal", pane: "tab-9:\(OrcaSample.leaf)"),
            OrcaAnswer.place(kind: "browser"),
            "\"not a place\"",
        ])

        #expect(OrcaQuery.places(in: output) == [
            OrcaPlace(kind: .chat, worktree: OrcaSample.worktree, pane: OrcaSample.pane),
            OrcaPlace(kind: .terminal, worktree: OrcaSample.worktree, pane: "tab-9:\(OrcaSample.leaf)"),
        ])
        #expect(OrcaQuery.places(in: OrcaAnswer.shown([])).isEmpty)
        #expect(OrcaQuery.places(in: "{\"ok\": false}").isEmpty)
    }

    @Test func `Leaves out a place's ids that don't look like Orca's`() {
        let output = OrcaAnswer.shown([OrcaAnswer.place(kind: "chat", worktree: "repo-123", pane: "no pane")])

        #expect(OrcaQuery.places(in: output) == [OrcaPlace(kind: .chat, worktree: nil, pane: nil)])
    }

    @Test func `Finds the terminal in a pane by its tab and leaf`() {
        #expect(OrcaQuery.handle(ofPane: OrcaSample.pane, inTerminals: OrcaAnswer.terminals()) == OrcaSample.newHandle)
        #expect(OrcaQuery.handle(ofPane: "tab-gone:\(OrcaSample.leaf)", inTerminals: OrcaAnswer.terminals()) == nil)
        #expect(OrcaQuery.handle(ofPane: OrcaSample.pane, inTerminals: OrcaAnswer.terminals(handle: "term_a;b")) == nil)
        #expect(OrcaQuery.handle(ofPane: OrcaSample.pane, inTerminals: "{\"ok\": false}") == nil)
        let incomplete = """
            {"ok": true, "result": {"terminals": [{"handle": "term_x1", "tabId": "\(OrcaSample.tab)"}, 7,
             {"handle": "term_x2", "tabId": "\(OrcaSample.tab)", "leafId": "\(OrcaSample.leaf)"}]}}
            """
        #expect(OrcaQuery.handle(ofPane: OrcaSample.pane, inTerminals: incomplete) == "term_x2")
    }

    @Test func `Reads whether an Orca window took the worktree`() {
        #expect(OrcaQuery.activated(in: OrcaAnswer.activated()) == true)
        #expect(OrcaQuery.activated(in: OrcaAnswer.activated(hostWindow: nil)) == true)
        #expect(OrcaQuery.activated(in: OrcaAnswer.activated(hostWindow: "none")) == false)
        #expect(OrcaQuery.activated(in: OrcaAnswer.activated(hostWindow: "unavailable")) == false)
        #expect(OrcaQuery.activated(in: "{\"ok\": false}") == nil)
    }
}

struct OrcaLookupTests {
    private func show(_ agent: OrcaAgent, _ runner: RecordingOrcaRunner) async -> OrcaLookup.Shown {
        await OrcaLookup(runner: runner).show(agent, inApp: orcaBundle)
    }

    @Test func `Switches to the session's terminal by its handle`() async throws {
        let runner = RecordingOrcaRunner { _ in OrcaAnswer.switched() }

        #expect(await show(try OrcaSample.agent(), runner) == .terminal(confirmed: true))
        #expect(runner.calls == [.init(arguments: OrcaQuery.switchTerminal(OrcaSample.handle), bundle: orcaBundle)])
    }

    /// No window confirmed it; another handle wouldn't change that.
    @Test func `Leaves it at the request when no window confirmed the switch`() async throws {
        let runner = RecordingOrcaRunner { _ in OrcaAnswer.switched(navigated: false) }

        #expect(await show(try OrcaSample.agent(), runner) == .terminal(confirmed: false))
        #expect(runner.commands == [OrcaQuery.switchTerminal(OrcaSample.handle)])
    }

    /// Orca restarted and handed out new handles; the pane stayed.
    @Test func `Finds the terminal's new handle by its pane`() async throws {
        let runner = RecordingOrcaRunner { arguments in
            switch arguments {
            case OrcaQuery.switchTerminal(OrcaSample.newHandle): OrcaAnswer.switched(OrcaSample.newHandle)
            case OrcaQuery.terminals: OrcaAnswer.terminals()
            default: nil
            }
        }

        #expect(await show(try OrcaSample.agent(), runner) == .terminal(confirmed: true))
        #expect(runner.commands == [
            OrcaQuery.switchTerminal(OrcaSample.handle), OrcaQuery.terminals, OrcaQuery.switchTerminal(OrcaSample.newHandle),
        ])
    }

    @Test func `Tries no handle twice and gives up on a pane that's gone`() async throws {
        let same = RecordingOrcaRunner { $0 == OrcaQuery.terminals ? OrcaAnswer.terminals(handle: OrcaSample.handle) : nil }
        let gone = RecordingOrcaRunner { $0 == OrcaQuery.terminals ? OrcaAnswer.terminals(pane: "tab-other:\(OrcaSample.leaf)") : nil }

        #expect(await show(try OrcaSample.agent(), same) == .nothing)
        #expect(same.commands == [OrcaQuery.switchTerminal(OrcaSample.handle), OrcaQuery.terminals])
        #expect(await show(try OrcaSample.agent(), gone) == .nothing)
        #expect(gone.commands == [OrcaQuery.switchTerminal(OrcaSample.handle), OrcaQuery.terminals])
    }

    /// Orca's CLI shows terminals, not chats; the worktree is what it can open.
    @Test func `Opens the worktree of a chat, which Orca names for its session`() async throws {
        let runner = RecordingOrcaRunner { arguments in
            switch arguments {
            case OrcaQuery.showAgent(OrcaSample.session): OrcaAnswer.shown([OrcaAnswer.place(kind: "chat")])
            case OrcaQuery.activateWorktree(OrcaSample.worktree): OrcaAnswer.activated()
            default: nil
            }
        }

        #expect(await show(try OrcaSample.chat(), runner) == .worktree(confirmed: true))
        #expect(runner.commands == [OrcaQuery.showAgent(OrcaSample.session), OrcaQuery.activateWorktree(OrcaSample.worktree)])
        #expect(runner.calls.allSatisfy { $0.bundle == orcaBundle })
    }

    @Test func `Says so when no Orca window took the worktree`() async throws {
        let runner = RecordingOrcaRunner { arguments in
            arguments.first == "agent" ? OrcaAnswer.shown([OrcaAnswer.place(kind: "chat")]) : OrcaAnswer.activated(hostWindow: "none")
        }

        #expect(await show(try OrcaSample.chat(), runner) == .worktree(confirmed: false))
    }

    /// A terminal agent known only by its session: its pane leads to the handle.
    @Test func `Finds a terminal agent's terminal by the pane Orca names for its session`() async throws {
        let runner = RecordingOrcaRunner { arguments in
            switch arguments {
            case OrcaQuery.showAgent(OrcaSample.session): OrcaAnswer.shown([OrcaAnswer.place(kind: "terminal")])
            case OrcaQuery.terminals: OrcaAnswer.terminals()
            case OrcaQuery.switchTerminal(OrcaSample.newHandle): OrcaAnswer.switched(OrcaSample.newHandle)
            default: nil
            }
        }

        #expect(await show(try OrcaSample.chat(), runner) == .terminal(confirmed: true))
        #expect(runner.commands == [OrcaQuery.showAgent(OrcaSample.session), OrcaQuery.terminals,
                                    OrcaQuery.switchTerminal(OrcaSample.newHandle)])
    }

    /// Opening its worktree would wake a workspace that sleeps.
    @Test func `Opens no worktree for a terminal it can't find`() async throws {
        let runner = RecordingOrcaRunner { arguments in
            switch arguments {
            case OrcaQuery.showAgent(OrcaSample.session): OrcaAnswer.shown([OrcaAnswer.place(kind: "terminal")])
            case OrcaQuery.terminals: OrcaAnswer.terminals(pane: "tab-other:\(OrcaSample.leaf)")
            default: OrcaAnswer.activated()
            }
        }

        #expect(await show(try OrcaSample.chat(), runner) == .nothing)
        #expect(!runner.commands.contains { $0.first == "worktree" })
    }

    @Test func `Shows nothing for a closed agent or an Orca that doesn't answer`() async throws {
        let closed = RecordingOrcaRunner { _ in OrcaAnswer.shown([]) }
        let silent = RecordingOrcaRunner()

        #expect(await show(try OrcaSample.chat(), closed) == .nothing)
        #expect(closed.commands == [OrcaQuery.showAgent(OrcaSample.session)])
        #expect(await show(try OrcaSample.agent(pane: nil), silent) == .nothing)
        #expect(silent.commands == [OrcaQuery.switchTerminal(OrcaSample.handle)])
    }

    /// The runner of the app never runs Orca's CLI in tests.
    @Test func `Runs nothing while testing`() async {
        #expect(await SystemOrcaRunner().run(OrcaQuery.terminals, inApp: orcaBundle, timeout: .seconds(1)) == nil)
    }
}

/// Who may have put the CLI Claude Ring runs.
struct OrcaTrustTests {
    private let temporary = TemporaryFolder("Orca")
    private let user: uid_t = 501
    private let other: uid_t = 502
    private let program = "/Applications/Orca.app/Contents/Resources/bin/orca"

    @Test func `Counts every folder from the program up to the bundle, and the link's`() {
        let bundle = "/Applications/Orca.app"
        let inside = ["/Applications/Orca.app/Contents/Resources/bin", "/Applications/Orca.app/Contents/Resources",
                      "/Applications/Orca.app/Contents", bundle]

        #expect(OrcaBinary.folders(of: program, link: program, inBundle: bundle) == inside)
        #expect(OrcaBinary.folders(of: program, link: OrcaBinary.linkPath, inBundle: bundle) == inside + ["/usr/local/bin"])
    }

    /// Such as another program called orca in /usr/local/bin, or another Orca.
    @Test func `Runs no program outside the bundle of the Orca that runs`() {
        for outside in ["/opt/homebrew/bin/orca", "/Applications/Orca.app.old/Contents/Resources/bin/orca",
                        "/Applications/Orca 2.app/Contents/Resources/bin/orca", "/Applications/Orca.app"] {
            #expect(OrcaBinary.folders(of: outside, link: OrcaBinary.linkPath, inBundle: "/Applications/Orca.app") == nil, "\(outside)")
        }
        #expect(OrcaBinary.folders(of: program, link: program, inBundle: "Applications/Orca.app") == nil)
    }

    private func file(_ mode: mode_t, owner: uid_t? = nil) -> FileStatus {
        FileStatus(owner: owner ?? user, mode: S_IFREG | mode)
    }

    private func folder(_ mode: mode_t, owner: uid_t? = nil) -> FileStatus {
        FileStatus(owner: owner ?? user, mode: S_IFDIR | mode)
    }

    @Test func `Runs a CLI that only root and this user could have changed`() {
        // Orca in /Applications belongs to the user who installed it, the link to root.
        #expect(TrustedProgram.mayRun(program, named: "orca", status: file(0o755),
                                      folders: [folder(0o755), folder(0o755), folder(0o755), folder(0o755), folder(0o755, owner: 0)],
                                      user: user))
        let cases: [(status: FileStatus, folders: [FileStatus?])] = [
            (file(0o755, owner: other), [folder(0o755)]),
            (file(0o775), [folder(0o755)]),
            (file(0o644), [folder(0o755)]),
            (file(0o755), [folder(0o755), folder(0o775)]),
            (file(0o755), [folder(0o755), folder(0o755, owner: other)]),
            (file(0o755), [folder(0o755), nil]),
            (file(0o755), []),
        ]
        for (status, folders) in cases {
            #expect(!TrustedProgram.mayRun(program, named: "orca", status: status, folders: folders, user: user), "\(status) \(folders)")
        }
        #expect(!TrustedProgram.mayRun("/Applications/Orca.app/Contents/Resources/bin/orca-dev", named: "orca", status: file(0o755),
                                       folders: [folder(0o755)], user: user))
    }

    private func makeBundle(cli mode: Int = 0o755) throws -> URL {
        let bundle = temporary.url.appending(path: "Orca.app", directoryHint: .isDirectory)
        let bin = bundle.appending(path: "Contents/Resources/bin", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let cli = bin.appending(path: "orca")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: cli.path)
        return bundle
    }

    @Test func `Finds the CLI in the bundle of the Orca that runs`() throws {
        let bundle = try makeBundle()
        let found = try #require(OrcaBinary.find(inApp: bundle))

        #expect(found.path == TrustedProgram.resolvedPath(bundle.appending(path: OrcaBinary.bundledPath).path))
    }

    @Test func `Finds no CLI that isn't executable or whose folders others may change`() throws {
        #expect(OrcaBinary.find(inApp: try makeBundle(cli: 0o644)) == nil)
        let bundle = try makeBundle()
        try FileManager.default.setAttributes([.posixPermissions: 0o775], ofItemAtPath: bundle.appending(path: "Contents").path)
        #expect(OrcaBinary.find(inApp: bundle) == nil)
        #expect(OrcaBinary.find(inApp: temporary.url.appending(path: "Missing.app")) == nil)
    }

    @Test func `Follows no link out of the bundle`() throws {
        let bundle = try makeBundle()
        let cli = bundle.appending(path: OrcaBinary.bundledPath)
        let outside = temporary.url.appending(path: "orca")
        try FileManager.default.moveItem(at: cli, to: outside)
        try FileManager.default.createSymbolicLink(at: cli, withDestinationURL: outside)

        #expect(OrcaBinary.find(inApp: bundle) == nil)
    }

    /// Claude Ring may have been started from a shell in Orca, or one with
    /// NODE_OPTIONS.
    @Test func `Gives the CLI home, user and the system's PATH, and nothing else`() {
        let own = [
            "HOME": "/Users/me", "USER": "me", "LOGNAME": "me", "TMPDIR": "/var/folders/xy/T/", "PATH": "/opt/homebrew/bin:/usr/bin",
            "ORCA_TERMINAL_HANDLE": OrcaSample.handle, "ORCA_ENVIRONMENT": "server", "ORCA_PAIRING_CODE": "secret",
            "ORCA_CLI_COMMAND": "/tmp/orca", "NODE_OPTIONS": "--require /tmp/x.js", "SHELL": "/bin/zsh",
        ]

        #expect(OrcaBinary.environment(from: own) == [
            "HOME": "/Users/me", "USER": "me", "LOGNAME": "me", "TMPDIR": "/var/folders/xy/T/", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ])
        #expect(OrcaBinary.environment(from: [:])["HOME"] == NSHomeDirectory())
    }
}

@MainActor
struct OrcaLocatorTests {
    private let delivered = Date(timeIntervalSince1970: 2_000_000)

    private final class Asked {
        var pids: [pid_t] = []
    }

    private func locator(
        alive: Bool = true, host: AppTarget? = orcaTarget, running: [String: AppTarget] = [OrcaApp.bundleID: orcaTarget],
        agent: OrcaAgent?, asked: Asked = Asked()
    ) -> SessionLocator {
        var locator = SessionLocator()
        locator.isAlive = { _, _ in alive }
        locator.hostApp = { _ in host }
        locator.terminal = { _ in nil }
        locator.runningApp = { running[$0] }
        locator.isHeld = { _, _ in true }
        locator.tmuxPane = { _ in nil }
        locator.orcaAgent = { pid in
            asked.pids.append(pid)
            return agent
        }
        return locator
    }

    private func session(isBackground: Bool = false) -> ClaudeSession {
        ClaudeSession(id: "2074-a", pid: 2_074, projectName: "claude-ring", workingFolderName: nil,
                      isBackground: isBackground, activity: .waiting, since: delivered)
    }

    @Test func `Leads a running session in Orca to Orca, with what Orca knows it by`() throws {
        let agent = try OrcaSample.agent()

        #expect(locator(agent: agent).locate(session()) == SessionLocation(app: orcaTarget, tty: nil, orca: agent))
    }

    /// Such as an editor started from a shell in Orca, which inherited
    /// Orca's variables: its app comes first among the parents.
    @Test func `Reads no variable of Orca's for a session in another app`() throws {
        let asked = Asked()
        let found = locator(host: iTermTarget, agent: try OrcaSample.agent(), asked: asked).locate(session())

        #expect(found == SessionLocation(app: iTermTarget, tty: nil))
        #expect(asked.pids.isEmpty)
    }

    @Test func `Brings Orca alone forward for a background session`() throws {
        let asked = Asked()

        #expect(locator(agent: try OrcaSample.agent(), asked: asked).locate(session(isBackground: true))?.orca == nil)
        #expect(asked.pids.isEmpty)
    }

    @Test func `Takes what the notification stored, or for an older one the running process's`() throws {
        let stored = try OrcaSample.agent()
        let running = try OrcaSample.agent(terminal: OrcaSample.newHandle)
        let asked = Asked()
        let locator = locator(agent: running, asked: asked)

        #expect(locator.locate(SessionNotificationInfo(pid: 2_074, orca: stored), deliveredAt: delivered)?.orca == stored)
        #expect(asked.pids.isEmpty)
        #expect(locator.locate(SessionNotificationInfo(pid: 2_074), deliveredAt: delivered)?.orca == running)
        #expect(asked.pids == [2_074])
    }

    /// The session ended; its tab may still be open.
    @Test func `Leads to Orca's tab after the session ended, while Orca runs`() throws {
        let stored = SessionNotificationInfo(pid: 2_074, hostBundleID: OrcaApp.bundleID, orca: try OrcaSample.agent())
        let asked = Asked()

        let found = locator(alive: false, agent: nil, asked: asked).locate(stored, deliveredAt: delivered)

        #expect(found == SessionLocation(app: orcaTarget, tty: nil, orca: stored.orca))
        #expect(asked.pids.isEmpty)
        #expect(locator(alive: false, running: [:], agent: nil).locate(stored, deliveredAt: delivered) == nil)
    }

    /// Stored values only count for the app they came with.
    @Test func `Hands Orca's values to no other app`() throws {
        let stored = SessionNotificationInfo(pid: 2_074, hostBundleID: TerminalTab.iTermBundleID, orca: try OrcaSample.agent())
        let found = locator(alive: false, running: [TerminalTab.iTermBundleID: iTermTarget], agent: nil)
            .locate(stored, deliveredAt: delivered)

        #expect(found == SessionLocation(app: iTermTarget, tty: nil))
    }

    /// tmux runs in a terminal of Orca: Orca shows that terminal, tmux the pane.
    @Test func `Leads a session in tmux to the terminal of Orca its client runs in`() async throws {
        let agent = try OrcaSample.agent()
        let asked = Asked()
        var locator = locator(agent: agent, asked: asked)
        locator.hostApp = { $0 == 812 ? orcaTarget : nil }
        locator.allowsServer = { _, _ in true }
        locator.tmux = TmuxLookup(runner: RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004"))

        let found = await locator.locate(try tmuxTestPane())

        #expect(found?.app == orcaTarget)
        #expect(found?.orca == agent)
        #expect(found?.tmux?.clientTTY == "/dev/ttys004")
        #expect(asked.pids == [812])
    }

    @Test func `Reads no variable of Orca's for a tmux client in another terminal`() async throws {
        let asked = Asked()
        var locator = locator(agent: try OrcaSample.agent(), asked: asked)
        locator.hostApp = { $0 == 812 ? iTermTarget : nil }
        locator.allowsServer = { _, _ in true }
        locator.tmux = TmuxLookup(runner: RecordingTmuxRunner(panes: "4242 $1 @3 %5", clients: "812 100 $1 0 /dev/ttys004"))

        #expect(await locator.locate(try tmuxTestPane())?.orca == nil)
        #expect(asked.pids.isEmpty)
    }
}

@MainActor
struct OrcaFocusTests {
    private let activator = RecordingActivator()
    private let script = RecordingScriptRunner()
    private let opener = RecordingPageOpener()
    private let center = NotificationCenter()
    private let clock = FocusClock()

    private func makeFocus(_ orca: RecordingOrcaRunner) -> NotificationFocus {
        let clock = clock
        return NotificationFocus(activator: activator, runner: script, tmux: TmuxLookup(runner: RecordingTmuxRunner()),
                                 orca: OrcaLookup(runner: orca), opener: opener, center: center, now: { clock.now })
    }

    private func location(_ agent: OrcaAgent? = nil, app: AppTarget = orcaTarget) throws -> SessionLocation {
        SessionLocation(app: app, tty: "/dev/ttys012", orca: try agent ?? OrcaSample.agent())
    }

    @Test func `Has Orca switch to the session's terminal as Orca comes forward`() async throws {
        let orca = RecordingOrcaRunner { _ in OrcaAnswer.switched() }
        let focus = makeFocus(orca)

        focus.showTerminal(try location())
        await focus.orcaTask?.value

        #expect(orca.calls == [.init(arguments: OrcaQuery.switchTerminal(OrcaSample.handle), bundle: orcaBundle)])
        #expect(activator.handOvers == [orcaTarget])
        // Orca's terminals are no tabs of iTerm2 or Terminal.
        #expect(script.calls.isEmpty)
    }

    @Test func `Has Orca show the session for a click in the popover too`() async throws {
        let orca = RecordingOrcaRunner { _ in OrcaAnswer.switched() }
        let focus = makeFocus(orca)

        focus.showSession(try location())
        await focus.orcaTask?.value

        #expect(orca.commands == [OrcaQuery.switchTerminal(OrcaSample.handle)])
        #expect(activator.handOvers == [orcaTarget])
    }

    @Test func `Runs Orca's CLI only for a session in Orca`() async throws {
        let orca = RecordingOrcaRunner { _ in OrcaAnswer.switched() }
        let focus = makeFocus(orca)
        let unbundled = AppTarget(processIdentifier: orcaTarget.processIdentifier, bundleIdentifier: OrcaApp.bundleID)

        focus.showTerminal(SessionLocation(app: orcaTarget, tty: nil))
        focus.showTerminal(try location(app: iTermTarget))
        focus.showTerminal(try location(app: unbundled))
        await focus.orcaTask?.value

        #expect(orca.calls.isEmpty)
        #expect(activator.handOvers == [orcaTarget, iTermTarget, unbundled])
    }

    /// usernoted's bring-front left the focus with Claude Ring while the CLI ran.
    @Test func `Hands the focus to Orca again if Claude Ring holds it once Orca switched`() async throws {
        let focus = makeFocus(RecordingOrcaRunner { _ in OrcaAnswer.switched() })
        activator.isActive = true

        focus.showTerminal(try location())
        await focus.orcaTask?.value

        #expect(activator.handOvers == [orcaTarget, orcaTarget])
    }

    @Test func `Leaves a window of Claude Ring alone that people turned to meanwhile`() async throws {
        let focus = makeFocus(RecordingOrcaRunner { _ in OrcaAnswer.switched() })
        activator.isActive = true
        activator.hasKeyWindow = true

        focus.showTerminal(try location())
        await focus.orcaTask?.value

        #expect(activator.handOvers == [orcaTarget])
    }

    @Test func `Leaves the focus to a later click`() async throws {
        let focus = makeFocus(RecordingOrcaRunner { _ in OrcaAnswer.switched() })
        activator.isActive = true

        focus.showTerminal(try location())
        let first = focus.orcaTask
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: nil))
        await first?.value

        #expect(activator.handOvers == [orcaTarget, iTermTarget])
    }
}

@MainActor
struct OrcaNotificationTests {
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

    /// A notifier whose lookups and clicks go to recorders: no CLI, no
    /// process lookups, no app activated.
    private func makeNotifier(
        _ orca: RecordingOrcaRunner, alive: Bool = false, running: [String: AppTarget] = [OrcaApp.bundleID: orcaTarget]
    ) async -> UsageNotifier {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let collected = collected
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, waitingDelay: .zero,
                                     authorizationStatus: { .authorized }, deliver: { collected.requests.append($0) })
        let clock = clock
        notifier.focus = NotificationFocus(activator: activator, runner: script, tmux: TmuxLookup(runner: RecordingTmuxRunner()),
                                           orca: OrcaLookup(runner: orca), opener: opener, center: center, now: { clock.now })
        var locator = SessionLocator()
        locator.isAlive = { _, _ in alive }
        locator.hostApp = { _ in orcaTarget }
        locator.terminal = { _ in nil }
        locator.runningApp = { running[$0] }
        locator.isHeld = { _, _ in true }
        locator.tmuxPane = { _ in nil }
        locator.orcaAgent = { _ in nil }
        notifier.locator = locator
        notifier.withdrawDelivered = { _ in }
        await notifier.refreshAuthorization()
        return notifier
    }

    /// Made after the notifier, which counts waits from its start.
    private func session() -> ClaudeSession {
        ClaudeSession(id: "2074-a", pid: 2_074, projectName: "claude-ring", workingFolderName: nil,
                      isBackground: false, activity: .waiting, since: .now, sessionID: "a")
    }

    @Test func `Stores what Orca knows the session by with its notification`() async throws {
        let notifier = await makeNotifier(RecordingOrcaRunner())
        let info = SessionNotificationInfo(pid: 2_074, tty: "/dev/ttys012", hostBundleID: OrcaApp.bundleID, orca: try OrcaSample.agent())
        notifier.sessionInfo = { _ in info }

        notifier.sessionsChanged([session()])
        try await waitForFocus { !collected.requests.isEmpty }

        let request = try #require(collected.requests.first)
        #expect(request.identifier == "waiting-2074-a")
        #expect(request.content.userInfo["orcaTerminal"] as? String == OrcaSample.handle)
        #expect(SessionNotificationInfo(userInfo: request.content.userInfo) == info)
    }

    /// The session ended since, its tab is still open.
    @Test func `Brings Orca forward and has it switch to the session's terminal`() async throws {
        let orca = RecordingOrcaRunner { _ in OrcaAnswer.switched() }
        let notifier = await makeNotifier(orca)
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }
        let stored = SessionNotificationInfo(pid: 2_074, hostBundleID: OrcaApp.bundleID, orca: try OrcaSample.agent())

        notifier.handle(UsageNotifier.Click(identifier: "done-2074-a", session: stored, deliveredAt: clock.now))
        try await waitForFocus { !orca.calls.isEmpty }

        #expect(activator.handOvers.first == orcaTarget)
        #expect(orca.commands == [OrcaQuery.switchTerminal(OrcaSample.handle)])
        #expect(!openedPopover)
    }

    @Test func `Opens the worktree of a chat for a click`() async throws {
        let orca = RecordingOrcaRunner { arguments in
            arguments.first == "agent" ? OrcaAnswer.shown([OrcaAnswer.place(kind: "chat")]) : OrcaAnswer.activated()
        }
        let notifier = await makeNotifier(orca)
        let stored = SessionNotificationInfo(pid: 2_074, hostBundleID: OrcaApp.bundleID, orca: try OrcaSample.chat())

        notifier.handle(UsageNotifier.Click(identifier: "waiting-2074-a", session: stored, deliveredAt: clock.now))
        try await waitForFocus { orca.calls.count == 2 }

        #expect(activator.handOvers.first == orcaTarget)
        #expect(orca.commands == [OrcaQuery.showAgent(OrcaSample.session), OrcaQuery.activateWorktree(OrcaSample.worktree)])
    }

    /// As before Orca counted: nothing to bring forward.
    @Test func `Opens the popover once Orca quit`() async throws {
        let orca = RecordingOrcaRunner { _ in OrcaAnswer.switched() }
        let notifier = await makeNotifier(orca, running: [:])
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }
        let stored = SessionNotificationInfo(pid: 2_074, hostBundleID: OrcaApp.bundleID, orca: try OrcaSample.agent())

        notifier.handle(UsageNotifier.Click(identifier: "context-2074-a", session: stored, deliveredAt: clock.now))

        #expect(openedPopover)
        #expect(activator.handOvers.isEmpty)
        #expect(orca.calls.isEmpty)
    }
}

struct OrcaNotificationInfoTests {
    @Test func `Keeps what Orca knows a session by in the notification's user info`() throws {
        let info = SessionNotificationInfo(pid: 2_074, hostBundleID: OrcaApp.bundleID,
                                           orca: try OrcaSample.agent(session: OrcaSample.session))

        #expect(info.userInfo["orcaTerminal"] as? String == OrcaSample.handle)
        #expect(info.userInfo["orcaPane"] as? String == OrcaSample.pane)
        #expect(info.userInfo["orcaSession"] as? String == OrcaSample.session)
        #expect(SessionNotificationInfo(userInfo: info.userInfo) == info)
        // A chat has neither terminal nor pane.
        let chat = SessionNotificationInfo(pid: 2_074, orca: try OrcaSample.chat())
        #expect(chat.userInfo.keys.sorted() == ["orcaSession", "pid"])
    }

    /// A click after the pane closed still finds the tab of Orca.
    @Test func `Keeps the terminal of Orca that showed a session in tmux`() throws {
        let info = SessionNotificationInfo(pid: 15_014, tmuxPane: try tmuxTestPane())
        let agent = try OrcaSample.agent()

        #expect(info.showing(SessionLocation(app: orcaTarget, tty: "/dev/ttys004", orca: agent))
            == SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys004", hostBundleID: OrcaApp.bundleID, tmuxPane: info.tmuxPane, orca: agent))
        #expect(info.showing(SessionLocation(app: iTermTarget, tty: "/dev/ttys004")).orca == nil)
    }

    @Test func `Ignores Orca values stored with odd values`() {
        let odd: [String: Any] = ["pid": 2_074, "orcaTerminal": "term_x; rm", "orcaPane": 5, "orcaSession": "orca_session_id:x"]
        #expect(SessionNotificationInfo(userInfo: odd).orca == nil)

        var partly = odd
        partly["orcaPane"] = OrcaSample.pane
        #expect(SessionNotificationInfo(userInfo: partly).orca == OrcaAgent(terminal: nil, pane: OrcaSample.pane, session: nil))
    }
}
