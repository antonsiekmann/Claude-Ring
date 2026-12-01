import AppKit
import Foundation
import Testing
@testable import ClaudeRing

/// Records hand-overs instead of activating apps; the test host is never
/// active, so the tests say whether Claude Ring is and whether one of its
/// windows has the keyboard focus.
@MainActor
final class RecordingActivator: AppActivating {
    var isActive = false
    var hasKeyWindow = false
    private(set) var handOvers: [AppTarget] = []

    func handOver(to app: AppTarget) {
        handOvers.append(app)
    }
}

/// Records pages instead of opening them; the test says which browser runs
/// and when it has the page.
@MainActor
final class RecordingPageOpener: PageOpening {
    /// The browser that runs already; nil while it still has to launch.
    var browser: AppTarget?
    private(set) var opened: [URL] = []
    private var completions: [@MainActor @Sendable (AppTarget?) -> Void] = []

    init(browser: AppTarget? = nil) {
        self.browser = browser
    }

    func runningBrowser(for url: URL) -> AppTarget? {
        browser
    }

    func open(_ url: URL, opened completion: @escaping @MainActor @Sendable (AppTarget?) -> Void) {
        opened.append(url)
        completions.append(completion)
    }

    /// What Launch Services reports once the browser has the page.
    func finish(with app: AppTarget?) {
        let pending = completions
        completions = []
        for completion in pending {
            completion(app)
        }
    }
}

/// Holds every script until the test lets it end, as macOS's question
/// holds the first one: tests never send Apple Events.
final class HeldScriptRunner: ScriptRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var held: [CheckedContinuation<String?, Never>] = []

    var waiting: Int { lock.withLock { held.count } }

    func run(_ source: String, arguments: [String], timeout: Duration) async -> String? {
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

/// Records scripts instead of running them: tests never send Apple Events.
final class RecordingScriptRunner: ScriptRunning, @unchecked Sendable {
    struct Call: Equatable {
        let source: String
        let arguments: [String]
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let result: String?

    /// "found" is what the scripts return once the tab is selected.
    init(result: String? = "found") {
        self.result = result
    }

    var calls: [Call] { lock.withLock { recorded } }

    func run(_ source: String, arguments: [String], timeout: Duration) async -> String? {
        lock.withLock { recorded.append(Call(source: source, arguments: arguments)) }
        return result
    }
}

@MainActor
final class FocusClock {
    var now = Date(timeIntervalSince1970: 2_000_000)

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

/// Counts tries rather than time: CI's main actor can stall for a minute.
@MainActor
func waitForFocus(_ condition: @MainActor () -> Bool) async throws {
    for _ in 0..<3_000 where !condition() {
        try await Task.sleep(for: .milliseconds(10))
    }
}

let iTermTarget = AppTarget(processIdentifier: 80_897, bundleIdentifier: TerminalTab.iTermBundleID)
let terminalTarget = AppTarget(processIdentifier: 70_123, bundleIdentifier: TerminalTab.terminalBundleID)
let ghosttyTarget = AppTarget(processIdentifier: 60_456, bundleIdentifier: "com.mitchellh.ghostty")
let chromeTarget = AppTarget(processIdentifier: 54_774, bundleIdentifier: "com.google.Chrome")

@MainActor
struct NotificationFocusTests {
    private let activator = RecordingActivator()
    private let opener = RecordingPageOpener()
    private let center = NotificationCenter()
    private let clock = FocusClock()
    private let page = URL(string: "https://status.claude.com")!

    private func makeFocus(_ runner: any ScriptRunning = RecordingScriptRunner()) -> NotificationFocus {
        let clock = clock
        return NotificationFocus(activator: activator, runner: runner, opener: opener, center: center, now: { clock.now })
    }

    /// What AppKit posts when usernoted brings Claude Ring to the front.
    private func becomeActive() {
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    /// Claude Ring is active, brought forward at the clock's time.
    private func broughtForward(_ focus: NotificationFocus) {
        focus.history.noteActivation(of: AppTarget(processIdentifier: getpid(), bundleIdentifier: nil), isOwn: true, at: clock.now)
        activator.isActive = true
    }

    @Test func `Hands the focus to the terminal at once and again when Claude Ring is brought forward`() {
        let focus = makeFocus()
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: nil))
        #expect(activator.handOvers == [ghosttyTarget])

        // In the log usernoted's bring-front came 7 ms after the hand-over.
        clock.advance(0.007)
        becomeActive()
        #expect(activator.handOvers == [ghosttyTarget, ghosttyTarget])

        // Once only: a later activation is people's own.
        becomeActive()
        #expect(activator.handOvers == [ghosttyTarget, ghosttyTarget])
    }

    @Test func `Leaves an activation after the click's window alone`() {
        let focus = makeFocus()
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: nil))
        clock.advance(NotificationFocus.window + 0.5)
        becomeActive()

        #expect(activator.handOvers == [ghosttyTarget])
    }

    /// usernoted was faster than the response: nothing is left to undo, so
    /// a click on the torn-off popover right after keeps the focus.
    @Test func `Arms no second hand-over when usernoted brought Claude Ring forward first`() {
        let focus = makeFocus()
        broughtForward(focus)
        clock.advance(0.01)
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: nil))
        #expect(activator.handOvers == [ghosttyTarget])

        clock.advance(0.5)
        becomeActive()
        #expect(activator.handOvers == [ghosttyTarget])
    }

    /// A window of Claude Ring was in use before the click, so usernoted's
    /// bring-front is still to come.
    @Test func `Hands over again when Claude Ring was in use long before the click`() {
        let focus = makeFocus()
        broughtForward(focus)
        clock.advance(60)
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: nil))
        clock.advance(0.007)
        becomeActive()

        #expect(activator.handOvers == [ghosttyTarget, ghosttyTarget])
    }

    @Test func `Leaves a window that Claude Ring opens on purpose alone`() {
        let focus = makeFocus()
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: nil))
        focus.cancelPendingHandOver()
        becomeActive()

        #expect(activator.handOvers == [ghosttyTarget])
    }

    @Test func `Follows only the latest click`() {
        let focus = makeFocus()
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: nil))
        focus.showTerminal(SessionLocation(app: chromeTarget, tty: nil))
        becomeActive()

        #expect(activator.handOvers == [ghosttyTarget, chromeTarget, chromeTarget])
    }

    @Test func `Selects the session's tab in iTerm2, the tty passed as an argument`() async throws {
        let runner = RecordingScriptRunner()
        let focus = makeFocus(runner)
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
        try await waitForFocus { !runner.calls.isEmpty }

        let call = try #require(runner.calls.first)
        #expect(runner.calls.count == 1)
        #expect(call.arguments == ["/dev/ttys001"])
        #expect(call.source == TerminalTab.script(forBundleID: TerminalTab.iTermBundleID))
        #expect(!call.source.contains("ttys001"))
        // The app comes forward right away, not only after the script.
        #expect(activator.handOvers.first == iTermTarget)
    }

    /// A click on a session in the popover: usernoted brings nothing
    /// forward, so nothing waits for Claude Ring's activation.
    @Test func `Shows a session from the popover with its tab and arms no second hand-over`() async throws {
        let runner = RecordingScriptRunner()
        let focus = makeFocus(runner)
        focus.showSession(SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
        try await waitForFocus { !runner.calls.isEmpty }

        #expect(runner.calls.first?.arguments == ["/dev/ttys001"])
        #expect(runner.calls.first?.source == TerminalTab.script(forBundleID: TerminalTab.iTermBundleID))
        becomeActive()
        #expect(activator.handOvers == [iTermTarget])
    }

    @Test func `Cancels a notification click's pending hand-over when a session is shown from the popover`() {
        let focus = makeFocus()
        focus.showTerminal(SessionLocation(app: terminalTarget, tty: nil))
        focus.showSession(SessionLocation(app: iTermTarget, tty: nil))
        becomeActive()

        #expect(activator.handOvers == [terminalTarget, iTermTarget])
    }

    @Test func `Selects the session's tab in Terminal`() async throws {
        let runner = RecordingScriptRunner()
        let focus = makeFocus(runner)
        focus.showTerminal(SessionLocation(app: terminalTarget, tty: "/dev/ttys004"))
        try await waitForFocus { !runner.calls.isEmpty }

        #expect(runner.calls == [.init(source: TerminalTab.script(forBundleID: TerminalTab.terminalBundleID) ?? "",
                                       arguments: ["/dev/ttys004"])])
        #expect(activator.handOvers == [terminalTarget])
    }

    @Test func `Only brings other terminals and editors forward`() async throws {
        let runner = RecordingScriptRunner()
        let focus = makeFocus(runner)
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: "/dev/ttys001"))
        focus.showTerminal(SessionLocation(app: AppTarget(processIdentifier: 1_234, bundleIdentifier: "com.microsoft.VSCode"),
                                           tty: "/dev/ttys002"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(runner.calls.isEmpty)
        #expect(activator.handOvers.count == 2)
    }

    @Test func `Runs no script without a proper tty`() async throws {
        let runner = RecordingScriptRunner()
        let focus = makeFocus(runner)
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: nil))
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: "/dev/ttys001\" & quit"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(runner.calls.isEmpty)
        #expect(activator.handOvers == [iTermTarget, iTermTarget])
    }

    /// Without permission, or when macOS's question took the focus.
    @Test func `Hands the focus over again after the script if Claude Ring holds it then`() async throws {
        let runner = RecordingScriptRunner(result: nil)
        let focus = makeFocus(runner)
        activator.isActive = true
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
        try await waitForFocus { activator.handOvers.count == 2 }

        #expect(activator.handOvers == [iTermTarget, iTermTarget])
    }

    /// macOS's question held the script; meanwhile people turned to the
    /// statistics window, which answering it or the timeout leaves alone.
    @Test func `Leaves a window of Claude Ring alone that people turned to while the script waited`() async throws {
        let runner = HeldScriptRunner()
        let focus = makeFocus(runner)
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
        try await waitForFocus { runner.waiting == 1 }

        activator.isActive = true
        activator.hasKeyWindow = true
        runner.finish(with: nil)
        await focus.scriptTask?.value

        #expect(runner.waiting == 0)
        #expect(activator.handOvers == [iTermTarget])
    }

    @Test func `Hands the focus over after macOS's question when Claude Ring holds it without a window`() async throws {
        let runner = HeldScriptRunner()
        let focus = makeFocus(runner)
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
        try await waitForFocus { runner.waiting == 1 }

        activator.isActive = true
        runner.finish(with: "found")
        await focus.scriptTask?.value

        #expect(activator.handOvers == [iTermTarget, iTermTarget])
    }

    @Test func `Leaves the focus alone after the script while Claude Ring doesn't hold it`() async throws {
        let runner = RecordingScriptRunner()
        let focus = makeFocus(runner)
        focus.showTerminal(SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
        try await waitForFocus { !runner.calls.isEmpty }
        try await Task.sleep(for: .milliseconds(50))

        #expect(activator.handOvers == [iTermTarget])
    }

    @Test func `Gives the focus back to the app in front once Claude Ring is brought forward`() {
        let focus = makeFocus()
        focus.history.noteActivation(of: chromeTarget, isOwn: false, at: clock.now)
        focus.returnFocus()
        #expect(activator.handOvers.isEmpty)

        clock.advance(0.02)
        becomeActive()
        #expect(activator.handOvers == [chromeTarget])
    }

    @Test func `Gives the focus back at once when usernoted was faster than the response`() {
        let focus = makeFocus()
        focus.history.noteActivation(of: chromeTarget, isOwn: false, at: clock.now)
        clock.advance(0.01)
        focus.history.noteActivation(of: AppTarget(processIdentifier: getpid(), bundleIdentifier: nil), isOwn: true, at: clock.now)
        activator.isActive = true
        clock.advance(0.02)
        focus.returnFocus()

        #expect(activator.handOvers == [chromeTarget])
    }

    @Test func `Leaves the focus with Claude Ring when it was in use before the click`() {
        let focus = makeFocus()
        focus.history.noteActivation(of: chromeTarget, isOwn: false, at: clock.now)
        focus.history.noteActivation(of: AppTarget(processIdentifier: getpid(), bundleIdentifier: nil), isOwn: true, at: clock.now)
        activator.isActive = true
        clock.advance(60)
        focus.returnFocus()

        #expect(activator.handOvers.isEmpty)
    }

    @Test func `Lets the browser keep the focus after opening a page`() {
        let focus = makeFocus()
        opener.browser = chromeTarget
        focus.openPage(page)
        // The browser became active, then usernoted brought Claude Ring forward.
        focus.history.noteActivation(of: chromeTarget, isOwn: false, at: clock.now)
        becomeActive()

        #expect(opener.opened == [page])
        #expect(activator.handOvers == [chromeTarget])
    }

    /// usernoted's bring-front lands before the browser's activation counts:
    /// the focus goes to the browser, not to the terminal in front before.
    @Test func `Hands the focus to the browser when usernoted is faster than the browser`() {
        let focus = makeFocus()
        focus.history.noteActivation(of: iTermTarget, isOwn: false, at: clock.now)
        opener.browser = chromeTarget
        focus.openPage(page)
        #expect(activator.handOvers.isEmpty)

        clock.advance(0.019)
        becomeActive()
        focus.history.noteActivation(of: chromeTarget, isOwn: false, at: clock.now)
        opener.finish(with: chromeTarget)

        #expect(activator.handOvers == [chromeTarget])
    }

    /// The browser still launches when usernoted brings Claude Ring forward;
    /// the app in front before must not get the focus meanwhile.
    @Test func `Hands the focus to a browser that still launched once it has the page`() {
        let focus = makeFocus()
        focus.history.noteActivation(of: iTermTarget, isOwn: false, at: clock.now)
        focus.openPage(page)
        clock.advance(0.019)
        becomeActive()
        #expect(activator.handOvers.isEmpty)

        activator.isActive = true
        clock.advance(1.5)
        opener.finish(with: chromeTarget)

        #expect(activator.handOvers == [chromeTarget])
    }

    @Test func `Leaves a window of Claude Ring alone that people turned to while the browser launched`() {
        let focus = makeFocus()
        focus.openPage(page)
        activator.isActive = true
        activator.hasKeyWindow = true
        opener.finish(with: chromeTarget)

        #expect(activator.handOvers.isEmpty)
    }

    /// The browser had the page before usernoted's bring-front landed.
    @Test func `Hands a later bring-front to the browser once it has the page`() {
        let focus = makeFocus()
        focus.history.noteActivation(of: iTermTarget, isOwn: false, at: clock.now)
        focus.openPage(page)
        opener.finish(with: chromeTarget)
        #expect(activator.handOvers.isEmpty)

        becomeActive()
        #expect(activator.handOvers == [chromeTarget])
    }

    @Test func `Gives the focus back when the page didn't open`() {
        let focus = makeFocus()
        focus.history.noteActivation(of: iTermTarget, isOwn: false, at: clock.now)
        focus.openPage(page)
        becomeActive()
        activator.isActive = true
        opener.finish(with: nil)

        #expect(activator.handOvers == [iTermTarget])
    }

    @Test func `Arms no second hand-over for a page when usernoted brought Claude Ring forward first`() {
        let focus = makeFocus()
        opener.browser = chromeTarget
        broughtForward(focus)
        clock.advance(0.01)
        focus.openPage(page)
        // The browser came to the front; later people click a window of Claude Ring.
        activator.isActive = false
        opener.finish(with: chromeTarget)
        clock.advance(0.5)
        becomeActive()

        #expect(activator.handOvers.isEmpty)
    }

    @Test func `Leaves a later click's focus to that click`() {
        let focus = makeFocus()
        focus.openPage(page)
        focus.showTerminal(SessionLocation(app: ghosttyTarget, tty: nil))
        activator.isActive = true
        opener.finish(with: chromeTarget)

        #expect(activator.handOvers == [ghosttyTarget])
    }
}

struct FocusHistoryTests {
    private let start = Date(timeIntervalSince1970: 2_000_000)
    private let own = AppTarget(processIdentifier: 99, bundleIdentifier: "eu.siekmann.ClaudeRing")

    @Test func `Remembers the last other app and when Claude Ring became active`() {
        var history = FocusHistory()
        history.noteActivation(of: chromeTarget, isOwn: false, at: start)
        history.noteActivation(of: iTermTarget, isOwn: false, at: start.addingTimeInterval(5))
        history.noteActivation(of: own, isOwn: true, at: start.addingTimeInterval(9))

        #expect(history.previous == iTermTarget)
        #expect(history.becameActiveRecently(before: start.addingTimeInterval(10), within: 2))
        #expect(!history.becameActiveRecently(before: start.addingTimeInterval(12), within: 2))
        #expect(!FocusHistory().becameActiveRecently(before: start, within: 2))
    }
}

@MainActor
struct SessionLocatorTests {
    private let delivered = Date(timeIntervalSince1970: 2_000_000)
    private let stored = SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys001", hostBundleID: TerminalTab.iTermBundleID)

    private func locator(
        alive: Bool, host: AppTarget? = nil, terminal: String? = nil,
        running: [String: AppTarget] = [:], held: Bool = true
    ) -> SessionLocator {
        var locator = SessionLocator()
        locator.isAlive = { _, _ in alive }
        locator.hostApp = { _ in host }
        locator.terminal = { _ in terminal }
        locator.runningApp = { running[$0] }
        locator.isHeld = { _, _ in held }
        return locator
    }

    @Test func `Follows a running session to its terminal and tab`() {
        let found = locator(alive: true, host: iTermTarget, terminal: "/dev/ttys001").locate(stored, deliveredAt: delivered)

        #expect(found == SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
    }

    private func session(pid: Int32 = 15_014) -> ClaudeSession {
        ClaudeSession(id: "s", pid: pid, projectName: "claude-ring", workingFolderName: nil,
                      isBackground: false, activity: .working, since: delivered)
    }

    @Test func `Finds a running session's terminal and tab for the popover`() {
        let found = locator(alive: true, host: iTermTarget, terminal: "/dev/ttys001").locate(session())

        #expect(found == SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
    }

    /// The popover lists running sessions; one whose pid another program got
    /// meanwhile, or one without an app, leads nowhere.
    @Test func `Finds nothing for a session that isn't running or has no app`() {
        #expect(locator(alive: false, host: iTermTarget, terminal: "/dev/ttys001").locate(session()) == nil)
        #expect(locator(alive: true, host: nil, terminal: "/dev/ttys001").locate(session()) == nil)
        #expect(locator(alive: true, host: ghosttyTarget, terminal: nil).locate(session()) == SessionLocation(app: ghosttyTarget, tty: nil))
    }

    @Test func `Finds the tab of a session that ended by what its notification stored`() {
        let found = locator(alive: false, running: [TerminalTab.iTermBundleID: iTermTarget]).locate(stored, deliveredAt: delivered)

        #expect(found == SessionLocation(app: iTermTarget, tty: "/dev/ttys001"))
    }

    /// macOS reuses pids: the app of the program with the session's old pid
    /// must not come forward.
    @Test func `Ignores the app of a program that got the session's pid`() {
        let found = locator(alive: false, host: chromeTarget, running: [TerminalTab.iTermBundleID: iTermTarget])
            .locate(stored, deliveredAt: delivered)

        #expect(found?.app == iTermTarget)
    }

    @Test func `Brings only the app forward when a later tab got the tty`() {
        let found = locator(alive: false, running: [TerminalTab.iTermBundleID: iTermTarget], held: false)
            .locate(stored, deliveredAt: delivered)

        #expect(found == SessionLocation(app: iTermTarget, tty: nil))
    }

    @Test func `Checks the tty against the time the notification came`() {
        var asked: (tty: String, date: Date)?
        var locator = locator(alive: false, running: [TerminalTab.iTermBundleID: iTermTarget])
        locator.isHeld = { tty, date in
            asked = (tty, date)
            return true
        }
        _ = locator.locate(stored, deliveredAt: delivered)

        #expect(asked?.tty == "/dev/ttys001")
        #expect(asked?.date == delivered)
    }

    @Test func `Knows nothing without a stored app that still runs`() {
        #expect(locator(alive: false).locate(stored, deliveredAt: delivered) == nil)
        #expect(locator(alive: false, running: [TerminalTab.iTermBundleID: iTermTarget])
            .locate(SessionNotificationInfo(pid: 15_014), deliveredAt: delivered) == nil)
        // A session in tmux runs in no app; tmux is asked for it on its own.
        #expect(locator(alive: true, terminal: "/dev/ttys009").locate(SessionNotificationInfo(pid: 15_014), deliveredAt: delivered) == nil)
    }
}

struct SessionNotificationInfoTests {
    @Test func `Keeps pid, tty and app in the notification's user info`() {
        let info = SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys001", hostBundleID: TerminalTab.iTermBundleID)

        #expect(info.userInfo["pid"] as? Int == 15_014)
        #expect(SessionNotificationInfo(userInfo: info.userInfo) == info)
        #expect(SessionNotificationInfo(userInfo: [:]) == SessionNotificationInfo())
        #expect(SessionNotificationInfo(pid: 7).userInfo.count == 1)
    }

    /// A notification from before this version has only the pid.
    @Test func `Reads a notification that stored only the pid`() {
        #expect(SessionNotificationInfo(userInfo: ["pid": 4_242]) == SessionNotificationInfo(pid: 4_242))
    }

    @Test @MainActor func `Stores only the pid of a session whose process is gone`() {
        let session = ClaudeSession(id: "99999-a", pid: 99_999, projectName: "claude-ring", workingFolderName: nil,
                                    isBackground: false, activity: .idle, since: .now)

        #expect(SessionNotificationInfo.of(session) == SessionNotificationInfo(pid: 99_999))
    }
}

struct TerminalTabScriptTests {
    @Test func `Has a script for iTerm2 and Terminal only`() {
        #expect(TerminalTab.script(forBundleID: TerminalTab.iTermBundleID) != nil)
        #expect(TerminalTab.script(forBundleID: TerminalTab.terminalBundleID) != nil)
        for other in ["com.mitchellh.ghostty", "com.github.wez.wezterm", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92"] {
            #expect(TerminalTab.script(forBundleID: other) == nil)
        }
        #expect(TerminalTab.script(forBundleID: nil) == nil)
    }

    /// The terms of the sdef files; never launches a terminal that quit.
    @Test func `Selects window, tab and session by the tty from the arguments`() throws {
        let iTerm = try #require(TerminalTab.script(forBundleID: TerminalTab.iTermBundleID))
        #expect(iTerm.contains("set wanted to item 1 of argv"))
        #expect(iTerm.contains("if application id \"com.googlecode.iterm2\" is not running then return \"missing\""))
        #expect(iTerm.contains("if tty of aSession is wanted then"))
        #expect(iTerm.contains("select theWindow"))
        #expect(iTerm.contains("select session sessionNumber of tab tabNumber of theWindow"))

        let terminal = try #require(TerminalTab.script(forBundleID: TerminalTab.terminalBundleID))
        #expect(terminal.contains("set wanted to item 1 of argv"))
        #expect(terminal.contains("if application id \"com.apple.Terminal\" is not running then return \"missing\""))
        #expect(terminal.contains("if tty of aTab is wanted then"))
        #expect(terminal.contains("set selected of tab tabNumber of theWindow to true"))
        #expect(terminal.contains("set frontmost of theWindow to true"))
    }
}

struct TerminalDeviceTests {
    @Test func `Accepts only terminal devices`() {
        for path in ["/dev/ttys001", "/dev/ttys012", "/dev/ttyp0"] {
            #expect(TerminalDevice.isTerminalPath(path), "\(path)")
        }
        for path in ["/dev/console", "ttys001", "/dev/tty", "/dev/ttys001 ", "/dev/ttys001\"", "/dev/../dev/ttys001", "/dev/ttys00ä"] {
            #expect(!TerminalDevice.isTerminalPath(path), "\(path)")
        }
    }

    @Test func `Finds no terminal for missing processes and devices`() {
        #expect(TerminalDevice.path(ofPID: 99_999) == nil)
        #expect(TerminalDevice.path(ofPID: 1) == nil)
        #expect(TerminalDevice.path(of: TerminalDevice.noDevice) == nil)
        #expect(!TerminalDevice.isHeld("/dev/console", since: .now))
        #expect(!TerminalDevice.isHeld("/dev/ttys999", since: .now))
    }

    /// The shell of the tab started before the session; a later tab's processes
    /// all started after the notification.
    @Test func `Counts a tty as the session's while a process from before holds it`() {
        let delivered = Date(timeIntervalSince1970: 2_000_000)

        #expect(TerminalDevice.isHeld(startTimes: [delivered.addingTimeInterval(-3_600), delivered.addingTimeInterval(60)], since: delivered))
        #expect(TerminalDevice.isHeld(startTimes: [delivered.addingTimeInterval(0.5)], since: delivered))
        #expect(!TerminalDevice.isHeld(startTimes: [delivered.addingTimeInterval(30), delivered.addingTimeInterval(31)], since: delivered))
        #expect(!TerminalDevice.isHeld(startTimes: [], since: delivered))
    }
}

@MainActor
struct ReopenGateTests {
    private final class Counter {
        var value = 0
    }

    @Test func `Opens the settings for a reopen from Finder or Spotlight`() async throws {
        let gate = ReopenGate(wait: .zero)
        let opened = Counter()
        gate.reopen { opened.value += 1 }
        try await waitForFocus { opened.value == 1 }

        #expect(opened.value == 1)
    }

    @Test func `Ignores the reopen that follows a notification click`() async throws {
        let clock = FocusClock()
        let gate = ReopenGate(now: { clock.now }, wait: .zero)
        let opened = Counter()
        gate.noteNotificationResponse()
        clock.advance(0.02)
        gate.reopen { opened.value += 1 }
        try await Task.sleep(for: .milliseconds(50))

        #expect(opened.value == 0)
    }

    @Test func `Ignores the reopen that comes just before a notification click`() async throws {
        let gate = ReopenGate(wait: .zero)
        let opened = Counter()
        gate.reopen { opened.value += 1 }
        gate.noteNotificationResponse()
        try await Task.sleep(for: .milliseconds(50))

        #expect(opened.value == 0)
    }

    @Test func `Opens the settings again for a reopen long after a click`() async throws {
        let clock = FocusClock()
        let gate = ReopenGate(now: { clock.now }, wait: .zero)
        let opened = Counter()
        gate.noteNotificationResponse()
        clock.advance(5)
        gate.reopen { opened.value += 1 }
        try await waitForFocus { opened.value == 1 }

        #expect(opened.value == 1)
    }

    @Test func `Counts a reopen within two seconds of a response as part of the click`() {
        let response = Date(timeIntervalSince1970: 2_000_000)

        #expect(ReopenGate.isPartOfClick(lastResponse: response, now: response.addingTimeInterval(0.007)))
        #expect(ReopenGate.isPartOfClick(lastResponse: response, now: response.addingTimeInterval(1.9)))
        #expect(!ReopenGate.isPartOfClick(lastResponse: response, now: response.addingTimeInterval(2.5)))
        #expect(!ReopenGate.isPartOfClick(lastResponse: nil, now: response))
    }
}
