import AppKit
import os

/// An app the focus can go to, by process and bundle; tests make up their own.
struct AppTarget: Equatable, Sendable {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    /// Where the app is, for Orca, whose CLI lies in its bundle.
    var bundleURL: URL?
}

extension AppTarget {
    init(_ app: NSRunningApplication) {
        self.init(processIdentifier: app.processIdentifier, bundleIdentifier: app.bundleIdentifier, bundleURL: app.bundleURL)
    }
}

/// Hands the focus to other apps; tests record the hand-overs instead.
@MainActor
protocol AppActivating {
    /// Whether Claude Ring is the active app.
    var isActive: Bool { get }
    /// Whether a window of Claude Ring takes the keystrokes, as when people
    /// work in it. usernoted's bring-front leaves none while no window of
    /// Claude Ring is open.
    var hasKeyWindow: Bool { get }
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
    var hasKeyWindow: Bool { NSApp.keyWindow != nil }

    func handOver(to target: AppTarget) {
        guard !AppEnvironment.isRunningTests,
              let app = NSRunningApplication(processIdentifier: target.processIdentifier),
              app.bundleIdentifier == target.bundleIdentifier, !app.isTerminated
        else { return }
        HostApp.activate(app)
    }
}

/// Opens web pages in the browser; tests record them instead.
@MainActor
protocol PageOpening {
    /// The browser that shows `url`, if it runs already.
    func runningBrowser(for url: URL) -> AppTarget?
    /// Opens `url`; `opened` gets the browser once it has the page, nil if
    /// that failed.
    func open(_ url: URL, opened: @escaping @MainActor @Sendable (AppTarget?) -> Void)
}

/// The default browser, through Launch Services.
@MainActor
struct WorkspacePageOpener: PageOpening {
    func runningBrowser(for url: URL) -> AppTarget? {
        guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
              let bundleID = Bundle(url: appURL)?.bundleIdentifier
        else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { !$0.isTerminated }.map(AppTarget.init)
    }

    func open(_ url: URL, opened: @escaping @MainActor @Sendable (AppTarget?) -> Void) {
        // Tests never open a browser.
        guard !AppEnvironment.isRunningTests else { return }
        // A browser that isn't running yet is known once it has launched.
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { app, _ in
            let browser = app.map(AppTarget.init)
            Task { @MainActor in opened(browser) }
        }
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
/// becomes active shortly after; not when usernoted was first.
@MainActor
final class NotificationFocus {
    /// How close to a click Claude Ring's activation still counts as
    /// usernoted bringing it forward for that click. In the log it came
    /// 19 ms after the response; a later one is people's own.
    static let window: TimeInterval = 1
    /// The first script waits for people to answer macOS's question.
    static let scriptTimeout: Duration = .seconds(60)
    /// Shows in the unified log next to usernoted's lines for a click.
    private static let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "notification-click")

    private let activator: any AppActivating
    private let runner: any ScriptRunning
    private let tmux: TmuxLookup
    private let orca: OrcaLookup
    private let opener: any PageOpening
    private let center: NotificationCenter
    private let now: () -> Date
    /// Internal for tests.
    var history = FocusHistory()
    private var pendingObserver: NSObjectProtocol?
    private var pendingExpiry: Task<Void, Never>?
    /// Selects the tab of the latest click. Internal for tests.
    private(set) var scriptTask: Task<Void, Never>?
    /// Has tmux show the pane of the latest click. Internal for tests.
    private(set) var paneTask: Task<Void, Never>?
    /// Has Orca show the terminal or chat of the latest click. Internal for
    /// tests.
    private(set) var orcaTask: Task<Void, Never>?
    /// Asks tmux which terminal shows the session of the latest click.
    /// Internal for tests.
    private(set) var lookupTask: Task<Void, Never>?
    /// Counts clicks and Claude Ring's own windows: a follow-up of an
    /// earlier click then does nothing.
    private var generation = 0
    private var historyObservers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    /// - Parameters:
    ///   - center: Where Claude Ring's own activation is announced.
    init(
        activator: any AppActivating = SystemActivator(),
        runner: any ScriptRunning = OSAScriptRunner(),
        tmux: TmuxLookup = TmuxLookup(),
        orca: OrcaLookup = OrcaLookup(),
        opener: any PageOpening = WorkspacePageOpener(),
        center: NotificationCenter = .default,
        now: @escaping () -> Date = Date.init
    ) {
        self.activator = activator
        self.runner = runner
        self.tmux = tmux
        self.orca = orca
        self.opener = opener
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
    /// For a session in tmux the terminal's client shows its pane, in Orca
    /// Orca shows its terminal or chat.
    func showTerminal(_ location: SessionLocation) {
        let broughtForward = beginClick()
        let app = location.app
        selectPane(of: location)
        showInOrca(location)
        activator.handOver(to: app)
        if !broughtForward {
            handOverOnActivation { app }
        }
        selectTab(of: location)
    }

    /// A click on a session in the popover: like `showTerminal(_:)`, but with
    /// no hand-over armed for later, as usernoted brings nothing forward.
    func showSession(_ location: SessionLocation) {
        cancelPendingHandOver()
        selectPane(of: location)
        showInOrca(location)
        activator.handOver(to: location.app)
        selectTab(of: location)
    }

    /// `showTerminal(_:)` for a session whose terminal is still to be found,
    /// as tmux is asked for a session in tmux; `otherwise` when none is. A
    /// later click, or a window of Claude Ring shown meanwhile, takes over.
    /// usernoted's bring-front during the lookup counts as one that came
    /// before the response.
    func showTerminal(
        lookingUp lookup: @escaping @MainActor () async -> SessionLocation?, otherwise: @escaping @MainActor () -> Void
    ) {
        afterLookup(lookup) { [weak self] location in
            guard let location else { return otherwise() }
            self?.showTerminal(location)
        }
    }

    /// `showSession(_:)` for a session in tmux, whose terminal tmux names.
    func showSession(lookingUp lookup: @escaping @MainActor () async -> SessionLocation?) {
        afterLookup(lookup) { [weak self] location in
            guard let location else { return }
            self?.showSession(location)
        }
    }

    private func afterLookup(
        _ lookup: @escaping @MainActor () async -> SessionLocation?, then show: @escaping @MainActor (SessionLocation?) -> Void
    ) {
        cancelPendingHandOver()
        lookupTask?.cancel()
        let generation = generation
        lookupTask = Task { [weak self] in
            let location = await lookup()
            guard !Task.isCancelled, let self, self.generation == generation else { return }
            show(location)
        }
    }

    /// After a click that opened nothing: back to the app that was in front,
    /// as Claude Ring has no window to show. A window of Claude Ring that was
    /// in use before the click keeps the focus.
    func returnFocus() {
        let broughtForward = beginClick()
        guard activator.isActive else {
            handOverOnActivation { [weak self] in self?.history.previous }
            return
        }
        guard broughtForward, let previous = history.previous else { return }
        activator.handOver(to: previous)
    }

    /// A page in the browser, which takes the focus itself. usernoted may
    /// bring Claude Ring forward before the browser has come to the front,
    /// so the focus then goes to the browser, not to the app in front before
    /// the click; a browser that still launches gets it once it has the page.
    func openPage(_ url: URL) {
        let broughtForward = beginClick()
        let generation = generation
        let browser = PageBrowser(opener.runningBrowser(for: url))
        if !broughtForward {
            handOverOnActivation { browser.app }
        }
        opener.open(url) { [weak self] app in
            guard let self, self.generation == generation else { return }
            // Nothing opened: back to the app in front before, as after a
            // click that opens nothing.
            guard let target = app ?? self.history.previous else { return }
            browser.app = target
            self.handOverIfStillInFront(to: target, generation: generation)
        }
    }

    /// For each click, and when Claude Ring shows a window or the popover on
    /// purpose: nothing pending may take the focus from it.
    func cancelPendingHandOver() {
        generation += 1
        removePendingObserver()
    }

    /// Ends what an earlier click left pending. True when usernoted brought
    /// Claude Ring forward for this click already, before its response came:
    /// then no bring-front is left to undo, and a one-shot would only take
    /// the focus from a window of Claude Ring people click right after.
    private func beginClick() -> Bool {
        cancelPendingHandOver()
        return activator.isActive && history.becameActiveRecently(before: now(), within: Self.window)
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
                guard self.now().timeIntervalSince(armedAt) <= Self.window else { return }
                guard let app = target() else {
                    Self.logger.info("Brought forward after the click; the app to hand over to isn't known yet")
                    return
                }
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

    /// After a script or a browser that took a while: the focus goes on
    /// only while Claude Ring holds it with no window, as usernoted's
    /// bring-front or macOS's question leave it. A window of Claude Ring
    /// that people turned to meanwhile keeps it.
    private func handOverIfStillInFront(to app: AppTarget, generation: Int) {
        guard self.generation == generation, activator.isActive, !activator.hasKeyWindow else { return }
        Self.logger.info("Still in front without a window; handing over to \(app.bundleIdentifier ?? "?", privacy: .public)")
        activator.handOver(to: app)
    }

    private func removePendingObserver() {
        if let pendingObserver {
            center.removeObserver(pendingObserver)
        }
        pendingObserver = nil
        pendingExpiry?.cancel()
        pendingExpiry = nil
    }

    /// Right away: the terminal takes longer to come forward than tmux to
    /// switch, so it shows the pane as it does.
    private func selectPane(of location: SessionLocation) {
        paneTask?.cancel()
        guard let selection = location.tmux else { return }
        let tmux = tmux
        paneTask = Task {
            let selected = await tmux.select(selection)
            Self.logger.notice("Pane in tmux: \(selected ? "selected" : "tmux failed", privacy: .public)")
        }
    }

    /// Right away too, as Orca switches while it comes forward. Its CLI takes
    /// a moment to start, so if usernoted left the focus with Claude Ring
    /// meanwhile, Orca gets it afterwards.
    private func showInOrca(_ location: SessionLocation) {
        orcaTask?.cancel()
        guard let agent = location.orca, OrcaApp.isOrca(location.app), let bundle = location.app.bundleURL else { return }
        let orca = orca
        let app = location.app
        let generation = generation
        orcaTask = Task { [weak self] in
            let shown = await orca.show(agent, inApp: bundle)
            Self.logger.notice("Orca: \(String(describing: shown), privacy: .public)")
            guard !Task.isCancelled, let self else { return }
            self.handOverIfStillInFront(to: app, generation: generation)
        }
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
            guard !Task.isCancelled, let self else { return }
            self.handOverIfStillInFront(to: app, generation: generation)
        }
    }
}

/// The browser of a page click: known at once while it runs, otherwise once
/// it has the page.
@MainActor
private final class PageBrowser {
    var app: AppTarget?

    init(_ app: AppTarget?) {
        self.app = app
    }
}
