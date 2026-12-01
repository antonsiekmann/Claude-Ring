import AppKit

/// What a session's notification remembers for a click: the claude process,
/// its terminal device and the app it ran in, from the time it was posted.
/// A click after the session ended then still finds the tab.
struct SessionNotificationInfo: Equatable, Sendable {
    var pid: pid_t?
    /// For a session in tmux, the tty of the terminal that showed its pane.
    var tty: String?
    /// For a session in tmux, the terminal that showed its pane.
    var hostBundleID: String?
    /// The pane of a session in tmux, which tmux is asked about at the click.
    var tmuxPane: TmuxPane?

    private static let pidKey = "pid"
    private static let ttyKey = "tty"
    private static let hostKey = "host"
    private static let tmuxSocketKey = "tmuxSocket"
    private static let tmuxServerKey = "tmuxServer"
    private static let tmuxPaneKey = "tmuxPane"

    init(pid: pid_t? = nil, tty: String? = nil, hostBundleID: String? = nil, tmuxPane: TmuxPane? = nil) {
        self.pid = pid
        self.tty = tty
        self.hostBundleID = hostBundleID
        self.tmuxPane = tmuxPane
    }

    init(userInfo: [AnyHashable: Any]) {
        var pane: TmuxPane?
        if let socket = userInfo[Self.tmuxSocketKey] as? String, let server = userInfo[Self.tmuxServerKey] as? Int,
           let id = userInfo[Self.tmuxPaneKey] as? String, let serverPID = pid_t(exactly: server) {
            pane = TmuxPane(socket: socket, serverPID: serverPID, id: id)
        }
        self.init(
            pid: (userInfo[Self.pidKey] as? Int).map(pid_t.init),
            tty: userInfo[Self.ttyKey] as? String,
            hostBundleID: userInfo[Self.hostKey] as? String,
            tmuxPane: pane
        )
    }

    var userInfo: [String: Any] {
        var userInfo: [String: Any] = [:]
        if let pid { userInfo[Self.pidKey] = Int(pid) }
        if let tty { userInfo[Self.ttyKey] = tty }
        if let hostBundleID { userInfo[Self.hostKey] = hostBundleID }
        if let tmuxPane {
            userInfo[Self.tmuxSocketKey] = tmuxPane.server.socket
            userInfo[Self.tmuxServerKey] = Int(tmuxPane.server.pid)
            userInfo[Self.tmuxPaneKey] = tmuxPane.id
        }
        return userInfo
    }

    /// Looked up while the session runs; only the pid once it is gone or
    /// its pid belongs to another program. For a session in tmux the pane:
    /// its own tty is no tab of any terminal, and tmux names the terminal
    /// that shows it as the notification goes out (`showing(_:)`). A
    /// background session runs in no pane, wherever it was started.
    @MainActor
    static func of(_ session: ClaudeSession, probe: any ProcessProbing = SystemProcessProbe()) -> SessionNotificationInfo {
        guard probe.isAlive(pid: session.pid, recordedAt: session.since) else { return SessionNotificationInfo(pid: session.pid) }
        let pane = session.isBackground ? nil : TmuxPane.of(pid: session.pid)
        return SessionNotificationInfo(
            pid: session.pid,
            tty: pane == nil ? TerminalDevice.path(ofPID: session.pid) : nil,
            hostBundleID: HostApp.of(pid: session.pid)?.bundleIdentifier,
            tmuxPane: pane
        )
    }

    /// With the terminal that shows a session in tmux, so a click after its
    /// pane closed still finds the tab while the terminal's client runs.
    func showing(_ terminal: SessionLocation?) -> SessionNotificationInfo {
        guard let terminal else { return self }
        var info = self
        info.tty = terminal.tty
        info.hostBundleID = terminal.app.bundleIdentifier
        return info
    }
}

/// The app and tab a click on a session's notification brings forward.
struct SessionLocation: Equatable, Sendable {
    let app: AppTarget
    /// Selects the tab in iTerm2 and Terminal; nil brings the app alone.
    let tty: String?
    /// For a session in tmux, what the terminal's client is to show.
    var tmux: TmuxSelection?
}

/// Finds where a session's notification leads. The lookups are injected for
/// tests.
@MainActor
struct SessionLocator {
    /// Guards against pid reuse; see `SystemProcessProbe`.
    var isAlive: @MainActor (pid_t, Date) -> Bool = { SystemProcessProbe().isAlive(pid: $0, recordedAt: $1) }
    var hostApp: @MainActor (pid_t) -> AppTarget? = { HostApp.of(pid: $0).map(AppTarget.init) }
    var terminal: @MainActor (pid_t) -> String? = { TerminalDevice.path(ofPID: $0) }
    var runningApp: @MainActor (String) -> AppTarget? = { bundleID in
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }.map(AppTarget.init)
    }
    /// Whether the tty still belongs to the session's tab; see `TerminalDevice.isHeld`.
    var isHeld: @MainActor (String, Date) -> Bool = { TerminalDevice.isHeld($0, since: $1) }
    /// The tmux pane a process runs in; see `TmuxPane.of(pid:)`.
    var tmuxPane: @MainActor (pid_t) -> TmuxPane? = { TmuxPane.of(pid: $0) }
    /// Whether tmux may be asked through a server's socket, for a server
    /// that must have started by the date; see `TmuxServerCheck`.
    var allowsServer: @MainActor (TmuxServer, Date) -> Bool = { TmuxServerCheck.allows($0, startedBy: $1) }
    /// Asks tmux about a pane.
    var tmux = TmuxLookup()

    /// While the session runs, its process leads the way. Afterwards what
    /// the notification stored: the app if it still runs, with the tab if
    /// no later tab took its tty. Nil when nothing is known.
    func locate(_ info: SessionNotificationInfo, deliveredAt date: Date) -> SessionLocation? {
        if let pid = info.pid, isAlive(pid, date), let app = hostApp(pid) {
            return SessionLocation(app: app, tty: terminal(pid) ?? info.tty)
        }
        guard let bundleID = info.hostBundleID, let app = runningApp(bundleID) else { return nil }
        return SessionLocation(app: app, tty: info.tty.flatMap { isHeld($0, date) ? $0 : nil })
    }

    /// A session in the popover, only while it runs: nil once its pid
    /// belongs to another program or it has no app.
    func locate(_ session: ClaudeSession) -> SessionLocation? {
        guard isAlive(session.pid, session.since), let app = hostApp(session.pid) else { return nil }
        return SessionLocation(app: app, tty: terminal(session.pid))
    }

    /// The pane of a notification's session in tmux: the one it stored, or
    /// for a notification from before tmux counted, the running process's.
    /// Nil, as outside tmux, unless its server passes the check for a server
    /// that ran when the notification came: the stored values may be stale.
    func tmuxPane(of info: SessionNotificationInfo, deliveredAt date: Date) -> TmuxPane? {
        var pane = info.tmuxPane
        if pane == nil, let pid = info.pid, isAlive(pid, date) {
            pane = tmuxPane(pid)
        }
        guard let pane, allowsServer(pane.server, date) else { return nil }
        return pane
    }

    /// Where tmux shows a pane: the terminal of the client people used last,
    /// among those with an app here, with its tab and what its client is to
    /// show. Nil while no terminal shows the session, as when it's detached,
    /// and unless the server passes the check for one that ran by `date`.
    func locate(_ pane: TmuxPane, startedBy date: Date = .now) async -> SessionLocation? {
        guard allowsServer(pane.server, date), let found = await tmux.candidates(for: pane) else { return nil }
        for client in found.clients {
            // Such as a client over ssh, which runs in no app here.
            guard let app = hostApp(client.pid) else { continue }
            let selection = TmuxSelection(pane: pane, window: found.place.window, session: client.session, clientTTY: client.tty)
            return SessionLocation(app: app, tty: client.isControlMode ? nil : client.tty, tmux: selection)
        }
        return nil
    }

    /// A session in the popover that runs in tmux, only while it runs. A
    /// background session runs in no pane, wherever it was started.
    func locateInTmux(_ session: ClaudeSession) async -> SessionLocation? {
        guard !session.isBackground, isAlive(session.pid, session.since), let pane = tmuxPane(session.pid) else { return nil }
        // The server is the session's ancestor, so it started before.
        return await locate(pane, startedBy: session.since)
    }
}

/// What a click on a session in the popover does. The app delegate points it
/// at `NotificationFocus.showSession(_:)`, which also selects the tab; true
/// when something came forward.
@MainActor
enum SessionRowAction {
    static var show: (ClaudeSession) -> Bool = { session in
        guard let app = HostApp.of(session) else { return false }
        HostApp.activate(app)
        return true
    }

    /// Where a session in tmux shows, for its row; nil leaves the row as it
    /// is. The app delegate points it at `SessionLocator`, which asks tmux.
    static var locateInTmux: @MainActor (ClaudeSession) async -> SessionLocation? = { _ in nil }

    /// A click on the row of a session in tmux, with what `locateInTmux`
    /// found as the popover opened; true when something comes forward. The
    /// app delegate asks tmux again, as another terminal may show it by now.
    static var showInTmux: @MainActor (SessionLocation) -> Bool = { location in
        guard let app = NSRunningApplication(processIdentifier: location.app.processIdentifier) else { return false }
        HostApp.activate(app)
        return true
    }
}
