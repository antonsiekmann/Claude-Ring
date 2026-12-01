import AppKit
import Darwin

/// Finds the app a process runs in, such as the terminal or the editor of a
/// Claude Code session, by following its parent processes.
enum HostApp {
    /// - Returns: The first app with a Dock icon among the parents of `pid`,
    ///   or the app whose session server comes first; nil for sessions
    ///   without one, such as background sessions or those inside tmux,
    ///   whose server does not run in the terminal. For those tmux names the
    ///   terminal; see `TmuxPane`.
    @MainActor
    static func of(pid: pid_t) -> NSRunningApplication? {
        var current = pid
        // Terminal → login → shell → claude is the usual chain; the limit only
        // guards against surprises.
        for _ in 0..<16 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular {
                return app
            }
            guard let parent = parentPID(of: current) else { return appOfOrphanedServer(current) }
            current = parent
        }
        return nil
    }

    /// The parent of `pid`; nil when the process is gone or its parent is
    /// launchd.
    static func parentPID(of pid: pid_t) -> pid_t? {
        guard pid > 1, let info = KernelProcess.info(of: pid) else { return nil }
        let parent = info.kp_eproc.e_ppid
        return parent > 1 ? parent : nil
    }

    /// iTerm2 keeps its sessions in a server process that outlives a restart
    /// of the app and then belongs to launchd; the new iTerm2 shows them
    /// again. Orca's terminals and chats run in such a process from the
    /// start. Nil while the app doesn't run.
    @MainActor
    private static func appOfOrphanedServer(_ pid: pid_t) -> NSRunningApplication? {
        guard let info = KernelProcess.info(of: pid),
              let bundleID = serverAppBundleID(forProcessName: KernelProcess.name(of: info))
        else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }
    }

    /// The app whose session server a process is: iTerm2's
    /// "iTermServer-3.7.9", which the kernel cuts to 16 characters, or
    /// Orca's "Orca Agents". Internal for tests.
    static func serverAppBundleID(forProcessName name: String) -> String? {
        if name.hasPrefix("iTermServer") { return TerminalTab.iTermBundleID }
        if name == OrcaApp.serverName { return OrcaApp.bundleID }
        return nil
    }
}

extension HostApp {
    /// The app of a running Claude Code session. Nil when the session runs
    /// without one, or when its pid now belongs to a process that started
    /// after the session's record: macOS reuses pids.
    @MainActor
    static func of(_ session: ClaudeSession, probe: any ProcessProbing = SystemProcessProbe()) -> NSRunningApplication? {
        guard probe.isAlive(pid: session.pid, recordedAt: session.since) else { return nil }
        return of(pid: session.pid)
    }

    /// How the popover names an app: "iTerm2".
    @MainActor
    static func displayName(of app: NSRunningApplication) -> String {
        app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? app.bundleIdentifier ?? ""
    }

    /// Brings `app` to the front.
    @MainActor
    static func activate(_ app: NSRunningApplication) {
        switch activation(appIsActive: app.isActive, bundleURL: app.bundleURL,
                          claudeRingIsFrontmost: NSWorkspace.shared.frontmostApplication == .current,
                          claudeRingHasFocus: NSApp.isActive) {
        case .alreadyInFront:
            break
        case .handOver:
            NSApp.yieldActivation(to: app)
            app.activate()
        case .open(let url):
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: nil)
        }
    }

    /// How `activate(_:)` brings an app to the front.
    enum Activation: Equatable {
        case alreadyInFront
        /// Activation is cooperative since macOS 14: the active app hands it over.
        case handOver
        /// Only the active app can hand the activation over, and Claude Ring
        /// isn't, as while its popover holds the keyboard without activating
        /// it. LaunchServices opens the app, which brings it forward as a
        /// click in the Dock does.
        case open(URL)
    }

    /// - Parameters:
    ///   - claudeRingHasFocus: `NSApp.isActive`: true also while the popover
    ///     only holds the keyboard.
    static func activation(appIsActive: Bool, bundleURL: URL?, claudeRingIsFrontmost: Bool, claudeRingHasFocus: Bool) -> Activation {
        if claudeRingIsFrontmost { return .handOver }
        // Just after Claude Ring took the focus, as usernoted does for a
        // notification click, the app it took it from may still read as active.
        if appIsActive, !claudeRingHasFocus { return .alreadyInFront }
        // Without a bundle there is nothing to open; the request is all that's left.
        guard let bundleURL else { return .handOver }
        return .open(bundleURL)
    }
}
