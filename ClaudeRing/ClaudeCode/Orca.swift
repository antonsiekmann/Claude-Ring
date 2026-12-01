import Darwin
import Foundation

/// Orca, an app for agents in worktrees. Its terminals and chats run in a
/// process of their own, "Orca Agents", which launchd owns and which
/// outlives a restart of the app; Orca shows what runs there.
enum OrcaApp {
    static let bundleID = "com.stablyai.orca"
    /// The name the kernel gives that process.
    static let serverName = "Orca Agents"

    static func isOrca(_ app: AppTarget) -> Bool {
        app.bundleIdentifier == bundleID
    }
}

/// What Orca knows a Claude Code session in it by, from the variables Orca
/// gives the processes it starts: a session in a terminal by the terminal's
/// handle and pane, a chat by its agent's session id.
struct OrcaAgent: Equatable, Sendable {
    /// "term_…", which `orca terminal switch` takes. Orca hands out new
    /// handles when it restarts.
    let terminal: String?
    /// "<tab>:<leaf>", which stays across restarts: `orca terminal list`
    /// names the terminal's current handle for it.
    let pane: String?
    /// The agent's Orca session id, a UUID in lowercase: `orca agent show`
    /// names where the agent is open.
    let session: String?

    /// Nil unless one of them looks as Orca writes it; the others are left
    /// out, as anything stored must pass the check again.
    init?(terminal: String?, pane: String?, session: String?) {
        let terminal = terminal.flatMap { OrcaID.isTerminalHandle($0) ? $0 : nil }
        let pane = pane.flatMap { OrcaID.isPaneKey($0) ? $0 : nil }
        let session = session.flatMap(OrcaID.sessionID)
        guard terminal != nil || pane != nil || session != nil else { return nil }
        self.terminal = terminal
        self.pane = pane
        self.session = session
    }
}

extension OrcaAgent {
    static let terminalVariable = "ORCA_TERMINAL_HANDLE"
    static let paneVariable = "ORCA_PANE_KEY"
    static let sessionVariable = "ORCA_AGENT_SESSION_ID"

    /// What Orca knows `pid` by. Only for a process whose app `HostApp`
    /// found to be Orca: the variables come along into anything started from
    /// a shell in Orca, such as an editor with terminals of its own, and then
    /// that app comes first among the process's parents.
    static func of(pid: pid_t) -> OrcaAgent? {
        let variables = ProcessEnvironment.values([terminalVariable, paneVariable, sessionVariable], ofPID: pid)
        return OrcaAgent(terminal: variables[terminalVariable], pane: variables[paneVariable], session: variables[sessionVariable])
    }
}

/// The ids Orca writes. They reach its CLI or a notification only after
/// this check.
enum OrcaID {
    /// "term_", then letters, digits, "_" and "-", at most 128 characters in
    /// all, as Orca checks its handles itself.
    static func isTerminalHandle(_ value: some StringProtocol) -> Bool {
        value.hasPrefix("term_") && (6...128).contains(value.unicodeScalars.count)
            && value.unicodeScalars.allSatisfy { isLetterOrDigit($0) || $0 == "_" || $0 == "-" }
    }

    /// "<tab>:<leaf>": a tab id of at most 512 visible ASCII characters
    /// other than ":", and the leaf's UUID.
    static func isPaneKey(_ value: some StringProtocol) -> Bool {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, (1...512).contains(parts[0].unicodeScalars.count) else { return false }
        return parts[0].unicodeScalars.allSatisfy { $0.value > 0x20 && $0.value < 0x7F } && isUUID(parts[1])
    }

    /// The UUID in lowercase, as Orca writes it; nil for anything else.
    static func sessionID(_ value: String) -> String? {
        isUUID(value) ? value.lowercased() : nil
    }

    /// "<repo>::<path>" from Orca's own answers, for `--worktree id:…`: at
    /// most 4096 characters, as Orca checks it, and no control characters.
    static func isWorktreeID(_ value: String) -> Bool {
        value.contains("::") && value.unicodeScalars.count <= 4096
            && !value.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }

    /// 8-4-4-4-12 hexadecimal digits, in either case.
    private static func isUUID(_ value: some StringProtocol) -> Bool {
        let groups = value.split(separator: "-", omittingEmptySubsequences: false)
        return groups.map(\.unicodeScalars.count) == [8, 4, 4, 4, 12]
            && groups.allSatisfy { $0.unicodeScalars.allSatisfy { $0.isASCII && Character($0).isHexDigit } }
    }

    private static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
    }
}

/// Where Orca has an agent open, from `orca agent show`.
struct OrcaPlace: Equatable, Sendable {
    enum Kind: String, Sendable {
        case chat, terminal
    }

    let kind: Kind
    /// "<repo>::<path>", which `orca worktree activate` opens.
    let worktree: String?
    /// A terminal's "<tab>:<leaf>".
    let pane: String?
}

/// What Claude Ring asks Orca's CLI, only with ids that passed `OrcaID`,
/// and how it reads the answers: JSON whose `ok` says whether Orca did it.
enum OrcaQuery {
    static func switchTerminal(_ handle: String) -> [String] {
        ["terminal", "switch", "--terminal", handle, "--json"]
    }

    /// Every terminal, each with its handle, tab and leaf.
    static let terminals = ["terminal", "list", "--json"]

    static func showAgent(_ session: String) -> [String] {
        ["agent", "show", "orca_session_id:\(session)", "--json"]
    }

    static func activateWorktree(_ worktree: String) -> [String] {
        ["worktree", "activate", "--worktree", "id:\(worktree)", "--json"]
    }

    /// False when Orca took the request but no window confirmed it showed
    /// the terminal (`navigated: false`); nil when Orca refused it, as for a
    /// handle from before a restart.
    static func switched(in output: String) -> Bool? {
        guard let result = result(in: output) else { return nil }
        return ((result["focus"] as? [String: Any])?["navigated"] as? Bool) != false
    }

    /// Where an agent is open: none once it's closed, two when it was
    /// resumed in two panes. Kinds Orca may add later are left out.
    static func places(in output: String) -> [OrcaPlace] {
        guard let places = result(in: output)?["places"] as? [Any] else { return [] }
        return places.compactMap { item in
            guard let place = item as? [String: Any],
                  let kind = (place["kind"] as? String).flatMap(OrcaPlace.Kind.init(rawValue:))
            else { return nil }
            return OrcaPlace(kind: kind,
                             worktree: (place["worktreeId"] as? String).flatMap { OrcaID.isWorktreeID($0) ? $0 : nil },
                             pane: (place["paneKey"] as? String).flatMap { OrcaID.isPaneKey($0) ? $0 : nil })
        }
    }

    /// The handle of the terminal in a pane: Orca's guide joins a pane key
    /// to the tab and leaf of a terminal in the list.
    static func handle(ofPane pane: String, inTerminals output: String) -> String? {
        guard let terminals = result(in: output)?["terminals"] as? [Any] else { return nil }
        for case let terminal as [String: Any] in terminals {
            guard let tab = terminal["tabId"] as? String, let leaf = terminal["leafId"] as? String, "\(tab):\(leaf)" == pane,
                  let handle = terminal["handle"] as? String, OrcaID.isTerminalHandle(handle)
            else { continue }
            return handle
        }
        return nil
    }

    /// False when no Orca window was open or reachable to take the
    /// worktree; nil when Orca refused it.
    static func activated(in output: String) -> Bool? {
        guard let result = result(in: output) else { return nil }
        // An older Orca doesn't say whether a window got it.
        switch result["hostWindow"] as? String {
        case "none", "unavailable": return false
        default: return true
        }
    }

    private static func result(in output: String) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any],
              object["ok"] as? Bool == true
        else { return nil }
        return object["result"] as? [String: Any] ?? [:]
    }
}

/// Has Orca show a session that runs in it; Orca itself comes forward like
/// any other app.
struct OrcaLookup: Sendable {
    var runner: any OrcaRunning = SystemOrcaRunner()
    /// The CLI answers within a few hundred milliseconds; one that hangs
    /// mustn't hold a click.
    static let timeout: Duration = .seconds(3)

    /// What Orca was asked to show, for the log.
    enum Shown: Equatable, Sendable {
        /// The session's terminal; unconfirmed while no window said it did.
        case terminal(confirmed: Bool)
        /// The worktree of a chat.
        case worktree(confirmed: Bool)
        case nothing
    }

    /// The terminal by its handle, after a restart of Orca by its pane,
    /// which the list of terminals maps to the new handle. Orca's CLI has no
    /// command that shows a chat, so for a chat the worktree it is in.
    func show(_ agent: OrcaAgent, inApp bundle: URL) async -> Shown {
        if let handle = agent.terminal, let confirmed = await switchTerminal(handle, inApp: bundle) {
            return .terminal(confirmed: confirmed)
        }
        var panes = agent.pane.map { [$0] } ?? []
        var chatWorktree: String?
        if panes.isEmpty, let session = agent.session,
           let output = await runner.run(OrcaQuery.showAgent(session), inApp: bundle, timeout: Self.timeout) {
            let places = OrcaQuery.places(in: output)
            panes = places.filter { $0.kind == .terminal }.compactMap(\.pane)
            chatWorktree = places.first { $0.kind == .chat }?.worktree
        }
        if !panes.isEmpty, let terminals = await runner.run(OrcaQuery.terminals, inApp: bundle, timeout: Self.timeout) {
            for pane in panes {
                // The handle that failed would fail again.
                guard let handle = OrcaQuery.handle(ofPane: pane, inTerminals: terminals), handle != agent.terminal else { continue }
                if let confirmed = await switchTerminal(handle, inApp: bundle) { return .terminal(confirmed: confirmed) }
            }
        }
        if let chatWorktree,
           let output = await runner.run(OrcaQuery.activateWorktree(chatWorktree), inApp: bundle, timeout: Self.timeout),
           let confirmed = OrcaQuery.activated(in: output) {
            return .worktree(confirmed: confirmed)
        }
        return .nothing
    }

    private func switchTerminal(_ handle: String, inApp bundle: URL) async -> Bool? {
        guard let output = await runner.run(OrcaQuery.switchTerminal(handle), inApp: bundle, timeout: Self.timeout) else { return nil }
        return OrcaQuery.switched(in: output)
    }
}

/// Runs Orca's CLI; tests answer for it instead.
protocol OrcaRunning: Sendable {
    /// What the CLI of the Orca in `bundle` printed; nil when it failed,
    /// took longer than `timeout` or may not run.
    func run(_ arguments: [String], inApp bundle: URL, timeout: Duration) async -> String?
}

/// Runs Orca's CLI as a child process.
struct SystemOrcaRunner: OrcaRunning {
    func run(_ arguments: [String], inApp bundle: URL, timeout: Duration) async -> String? {
        // Tests never run Orca's CLI. The program is checked right before
        // each run, as an update may have replaced it since.
        guard !AppEnvironment.isRunningTests, !Task.isCancelled, let orca = OrcaBinary.find(inApp: bundle) else { return nil }
        return await ChildProcess(executable: orca, arguments: arguments,
                                  environment: OrcaBinary.environment(from: ProcessInfo.processInfo.environment))
            .run(timeout: timeout)
    }
}

/// Which program runs Orca's commands: the CLI in the bundle of the Orca
/// that runs, which speaks its protocol, or the link Orca puts into
/// /usr/local/bin if it leads into that bundle. Only if nobody but root and
/// this user can have put it there: the program, every folder up to the
/// bundle and the link's folder.
enum OrcaBinary {
    /// A script that starts Orca's own Node with the CLI from the bundle.
    static let bundledPath = "Contents/Resources/bin/orca"
    static let linkPath = "/usr/local/bin/orca"

    /// The resolved path of a CLI that may run; nil without one.
    static func find(inApp bundle: URL) -> URL? {
        guard let bundlePath = TrustedProgram.resolvedPath(bundle.path) else { return nil }
        let user = getuid()
        for path in [bundle.appending(path: bundledPath).path, linkPath] {
            guard let program = TrustedProgram.resolvedPath(path),
                  let folders = folders(of: program, link: path, inBundle: bundlePath),
                  TrustedProgram.mayRun(program, named: "orca", status: FileStatus.of(program), folders: folders.map(FileStatus.of), user: user)
            else { continue }
            return URL(filePath: program)
        }
        return nil
    }

    /// The folders whose owners count: those from the program's up to the
    /// bundle, as the script runs the rest of the bundle, and the link's.
    /// Nil for a program outside the bundle. Internal for tests.
    static func folders(of program: String, link: String, inBundle bundle: String) -> [String]? {
        guard bundle.hasPrefix("/"), program.hasPrefix(bundle + "/") else { return nil }
        var folders: [String] = []
        var folder = (program as NSString).deletingLastPathComponent
        while folder.count > bundle.count {
            folders.append(folder)
            folder = (folder as NSString).deletingLastPathComponent
        }
        folders.append(bundle)
        let linkFolder = (link as NSString).deletingLastPathComponent
        if !folders.contains(linkFolder) {
            folders.append(linkFolder)
        }
        return folders
    }

    /// What the CLI gets of Claude Ring's environment: home and user, and a
    /// PATH of the system's folders, where the script finds bash. Nothing
    /// else: an ORCA_ variable, which a shell in Orca may have passed on to
    /// Claude Ring, points the CLI at another Orca or a terminal of its own,
    /// and NODE_OPTIONS loads code into it.
    static func environment(from own: [String: String]) -> [String: String] {
        var environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": own["HOME"] ?? NSHomeDirectory()]
        for name in ["USER", "LOGNAME", "TMPDIR"] {
            environment[name] = own[name]
        }
        return environment
    }
}
