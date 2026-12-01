import AppKit
import Darwin

/// Finds the app a process runs in, such as the terminal or the editor of a
/// Claude Code session, by following its parent processes.
enum HostApp {
    /// - Returns: The first app with a Dock icon among the parents of `pid`;
    ///   nil for sessions without one, such as background sessions or those
    ///   inside tmux, whose server does not run in the terminal.
    @MainActor
    static func of(pid: pid_t) -> NSRunningApplication? {
        var current = pid
        // Terminal → login → shell → claude is the usual chain; the limit only
        // guards against surprises.
        for _ in 0..<16 {
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular {
                return app
            }
            guard let parent = parentPID(of: current) else { return nil }
            current = parent
        }
        return nil
    }

    /// The parent of `pid`; nil when the process is gone or its parent is
    /// launchd.
    static func parentPID(of pid: pid_t) -> pid_t? {
        guard pid > 1 else { return nil }
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        // The size comes back as 0 when no such process exists.
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let parent = info.kp_eproc.e_ppid
        return parent > 1 ? parent : nil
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

    /// Brings `app` to the front.
    @MainActor
    static func activate(_ app: NSRunningApplication) {
        switch activation(appIsActive: app.isActive, bundleURL: app.bundleURL,
                          claudeRingIsActive: NSWorkspace.shared.frontmostApplication == .current) {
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

    static func activation(appIsActive: Bool, bundleURL: URL?, claudeRingIsActive: Bool) -> Activation {
        if appIsActive { return .alreadyInFront }
        if claudeRingIsActive { return .handOver }
        // Without a bundle there is nothing to open; the request is all that's left.
        guard let bundleURL else { return .handOver }
        return .open(bundleURL)
    }
}
