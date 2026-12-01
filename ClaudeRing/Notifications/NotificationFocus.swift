import AppKit
import os

/// An app the focus can go to, by process and bundle; tests make up their own.
struct AppTarget: Equatable, Sendable {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
}

extension AppTarget {
    init(_ app: NSRunningApplication) {
        self.init(processIdentifier: app.processIdentifier, bundleIdentifier: app.bundleIdentifier)
    }
}

/// Hands the focus to other apps; tests record the hand-overs instead.
@MainActor
protocol AppActivating {
    /// Whether Claude Ring is the active app.
    var isActive: Bool { get }
    func handOver(to app: AppTarget)
}

/// Activation is cooperative since macOS 14: only the active app can yield,
/// `activate()` on an app that is active again cancels its earlier yields,
/// and the target then asks to be activated (Apple's "Passing control from
/// one app to another with cooperative activation"). Hence a yield before
/// every hand-over; `activateIgnoringOtherApps` no longer has an effect.
@MainActor
struct SystemActivator: AppActivating {
    var isActive: Bool { NSApp.isActive }

    func handOver(to target: AppTarget) {
        guard !AppEnvironment.isRunningTests,
              let app = NSRunningApplication(processIdentifier: target.processIdentifier),
              app.bundleIdentifier == target.bundleIdentifier, !app.isTerminated
        else { return }
        HostApp.activate(app)
    }
}

/// Which app was in front before Claude Ring, so a click that opened
/// nothing can give the focus back.
struct FocusHistory: Equatable {
    /// The last other app that became active.
    private(set) var previous: AppTarget?
    /// When Claude Ring itself became active the last time.
    private(set) var ownActivation: Date?

    mutating func noteActivation(of app: AppTarget, isOwn: Bool, at date: Date) {
        if isOwn {
            ownActivation = date
        } else {
            previous = app
        }
    }

    /// True when Claude Ring became active within `window` before `date`,
    /// such as by usernoted for the click being handled.
    func becameActiveRecently(before date: Date, within window: TimeInterval) -> Bool {
        guard let ownActivation else { return false }
        return abs(date.timeIntervalSince(ownActivation)) <= window
    }
}

/// Brings forward what a notification click asks for. usernoted brings
/// Claude Ring to the front for every click, before or after the delegate
/// hears of it (in the log 7 ms after Claude Ring had handed the focus to
/// iTerm2), so a hand-over happens at once and once more if Claude Ring
/// becomes active shortly after.
@MainActor
final class NotificationFocus {
    /// How long after a click Claude Ring's activation still counts as
    /// usernoted bringing it forward for that click.
    static let window: TimeInterval = 2
    /// The first script waits for people to answer macOS's question.
    static let scriptTimeout: Duration = .seconds(60)
    /// Shows in the unified log next to usernoted's lines for a click.
    private static let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "notification-click")

    private let activator: any AppActivating
    private let runner: any ScriptRunning
    private let center: NotificationCenter
    private let now: () -> Date
    /// Internal for tests.
    var history = FocusHistory()
    private var pendingObserver: NSObjectProtocol?
    private var pendingExpiry: Task<Void, Never>?
    private var scriptTask: Task<Void, Never>?
    /// Counts clicks and Claude Ring's own windows: a follow-up of an
    /// earlier click then does nothing.
    private var generation = 0
    private var historyObservers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    /// - Parameters:
    ///   - center: Where Claude Ring's own activation is announced.
    init(
        activator: any AppActivating = SystemActivator(),
        runner: any ScriptRunning = OSAScriptRunner(),
        center: NotificationCenter = .default,
        now: @escaping () -> Date = Date.init
    ) {
        self.activator = activator
        self.runner = runner
        self.center = center
        self.now = now
    }

    /// Follows which app is active, for `returnFocus()`.
    func start(workspace: NSWorkspace = .shared) {
        guard historyObservers.isEmpty else { return }
        if let front = workspace.frontmostApplication, front != .current {
            history.noteActivation(of: AppTarget(front), isOwn: false, at: now())
        }
        let other = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != .current
            else { return }
            let target = AppTarget(app)
            MainActor.assumeIsolated {
                guard let self else { return }
                self.history.noteActivation(of: target, isOwn: false, at: self.now())
            }
        }
        // Recorded right away, before a click's response looks at it.
        let own = center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in
            // AppKit posts it on the main thread.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.history.noteActivation(of: AppTarget(.current), isOwn: true, at: self.now())
            }
        }
        historyObservers = [(workspace.notificationCenter, other), (center, own)]
    }

    /// A session's terminal: at once and once more if Claude Ring becomes
    /// active right after. In iTerm2 and Terminal the session's tab comes
    /// forward too; without permission, or if the tab is gone, the app alone.
    func showTerminal(_ location: SessionLocation) {
        cancelPendingHandOver()
        let app = location.app
        activator.handOver(to: app)
        handOverOnActivation { app }
        selectTab(of: location)
    }

    /// After a click that opened nothing: back to the app that was in front,
    /// as Claude Ring has no window to show. A window of Claude Ring that was
    /// in use before the click keeps the focus.
    func returnFocus() {
        cancelPendingHandOver()
        guard activator.isActive else {
            handOverOnActivation { [weak self] in self?.history.previous }
            return
        }
        guard history.becameActiveRecently(before: now(), within: Self.window), let previous = history.previous else { return }
        activator.handOver(to: previous)
    }

    /// After a click that opened a page in the browser, which takes the
    /// focus itself: if usernoted brings Claude Ring forward afterwards, the
    /// focus goes back to the app before it.
    func keepFocusAway() {
        cancelPendingHandOver()
        handOverOnActivation { [weak self] in self?.history.previous }
    }

    /// For each click, and when Claude Ring shows a window or the popover on
    /// purpose: nothing pending may take the focus from it.
    func cancelPendingHandOver() {
        generation += 1
        removePendingObserver()
    }

    /// One-shot, gone after use or after `window`.
    private func handOverOnActivation(to target: @escaping @MainActor () -> AppTarget?) {
        let armedAt = now()
        let generation = generation
        pendingObserver = center.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil
        ) { [weak self] _ in
            // AppKit posts it on the main thread.
            MainActor.assumeIsolated {
                guard let self, self.generation == generation else { return }
                self.removePendingObserver()
                guard self.now().timeIntervalSince(armedAt) <= Self.window, let app = target() else { return }
                Self.logger.info("Brought forward after the click; handing over again to \(app.bundleIdentifier ?? "?", privacy: .public)")
                self.activator.handOver(to: app)
            }
        }
        pendingExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.window))
            guard !Task.isCancelled, let self, self.generation == generation else { return }
            self.removePendingObserver()
        }
    }

    private func removePendingObserver() {
        if let pendingObserver {
            center.removeObserver(pendingObserver)
        }
        pendingObserver = nil
        pendingExpiry?.cancel()
        pendingExpiry = nil
    }

    private func selectTab(of location: SessionLocation) {
        scriptTask?.cancel()
        guard let tty = location.tty, TerminalDevice.isTerminalPath(tty),
              let source = TerminalTab.script(forBundleID: location.app.bundleIdentifier)
        else { return }
        let runner = runner
        let app = location.app
        let generation = generation
        scriptTask = Task { [weak self] in
            let result = await runner.run(source, arguments: [tty], timeout: Self.scriptTimeout)
            // "missing", or nil without permission, after an error or the timeout.
            Self.logger.notice("Tab in \(app.bundleIdentifier ?? "?", privacy: .public): \(result ?? "script failed", privacy: .public)")
            // Found or not: if usernoted or macOS's question left the focus
            // with Claude Ring meanwhile, the terminal gets it.
            guard !Task.isCancelled, let self, self.generation == generation, self.activator.isActive else { return }
            self.activator.handOver(to: app)
        }
    }
}
