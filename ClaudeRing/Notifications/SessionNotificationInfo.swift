import AppKit

/// What a session's notification remembers for a click: the claude process,
/// its terminal device and the app it ran in, from the time it was posted.
/// A click after the session ended then still finds the tab.
struct SessionNotificationInfo: Equatable, Sendable {
    var pid: pid_t?
    var tty: String?
    var hostBundleID: String?

    private static let pidKey = "pid"
    private static let ttyKey = "tty"
    private static let hostKey = "host"

    init(pid: pid_t? = nil, tty: String? = nil, hostBundleID: String? = nil) {
        self.pid = pid
        self.tty = tty
        self.hostBundleID = hostBundleID
    }

    init(userInfo: [AnyHashable: Any]) {
        self.init(
            pid: (userInfo[Self.pidKey] as? Int).map(pid_t.init),
            tty: userInfo[Self.ttyKey] as? String,
            hostBundleID: userInfo[Self.hostKey] as? String
        )
    }

    var userInfo: [String: Any] {
        var userInfo: [String: Any] = [:]
        if let pid { userInfo[Self.pidKey] = Int(pid) }
        if let tty { userInfo[Self.ttyKey] = tty }
        if let hostBundleID { userInfo[Self.hostKey] = hostBundleID }
        return userInfo
    }

    /// Looked up while the session runs; only the pid once it is gone or
    /// its pid belongs to another program.
    @MainActor
    static func of(_ session: ClaudeSession, probe: any ProcessProbing = SystemProcessProbe()) -> SessionNotificationInfo {
        guard probe.isAlive(pid: session.pid, recordedAt: session.since) else { return SessionNotificationInfo(pid: session.pid) }
        return SessionNotificationInfo(
            pid: session.pid,
            tty: TerminalDevice.path(ofPID: session.pid),
            hostBundleID: HostApp.of(pid: session.pid)?.bundleIdentifier
        )
    }
}

/// The app and tab a click on a session's notification brings forward.
struct SessionLocation: Equatable, Sendable {
    let app: AppTarget
    /// Selects the tab in iTerm2 and Terminal; nil brings the app alone.
    let tty: String?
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
}
