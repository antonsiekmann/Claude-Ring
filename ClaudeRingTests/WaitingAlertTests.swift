import AppKit
import Foundation
import Testing
@testable import ClaudeRing

private let start = Date(timeIntervalSince1970: 1_000_000)

private func session(
    _ id: String, _ activity: ClaudeActivity, since: Date = start.addingTimeInterval(5)
) -> ClaudeSession {
    ClaudeSession(id: id, pid: 100, projectName: id, workingFolderName: nil, isBackground: false, activity: activity, since: since)
}

struct WaitingAlertTrackerTests {
    @Test func `Reports a session that starts waiting once`() {
        var tracker = WaitingAlertTracker(watchingSince: start)
        #expect(tracker.update([session("a", .working)]) == .init())

        let waiting = session("a", .waiting)
        #expect(tracker.update([waiting]).started == [waiting])
        #expect(tracker.isWaiting(waiting))
        // The same wait in the next update is not new.
        #expect(tracker.update([waiting, session("b", .working)]) == .init())
    }

    @Test func `Ends the wait when the session continues or quits`() {
        var tracker = WaitingAlertTracker(watchingSince: start)
        let waiting = session("a", .waiting)
        _ = tracker.update([waiting])

        #expect(tracker.update([session("a", .working)]) == .init(ended: ["a"]))
        #expect(!tracker.isWaiting(waiting))

        _ = tracker.update([session("a", .waiting, since: start.addingTimeInterval(20))])
        #expect(tracker.update([]) == .init(ended: ["a"]))
    }

    @Test func `Counts a new wait after an answer as new`() {
        var tracker = WaitingAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .waiting)])

        // Answered and asked again between two updates: only the start differs.
        let again = session("a", .waiting, since: start.addingTimeInterval(30))
        #expect(tracker.update([again]) == .init(started: [again], ended: ["a"]))
    }

    @Test func `Skips waits that began before the app was watching`() {
        var tracker = WaitingAlertTracker(watchingSince: start)
        let old = session("a", .waiting, since: start.addingTimeInterval(-60))

        #expect(tracker.update([old]).started.isEmpty)
        // Its end still counts, so a delivered notification would go away.
        #expect(tracker.update([]) == .init(ended: ["a"]))
    }

    @Test func `Reports several waiting sessions in the order they started`() {
        var tracker = WaitingAlertTracker(watchingSince: start)
        let later = session("a", .waiting, since: start.addingTimeInterval(9))
        let earlier = session("b", .waiting, since: start.addingTimeInterval(3))

        #expect(tracker.update([later, earlier, session("c", .idle)]).started == [earlier, later])
    }
}

@MainActor
struct WaitingNotificationClickTests {
    private let store = TestDefaults()
    private let activator = RecordingActivator()
    private let runner = RecordingScriptRunner()
    private let opener = RecordingPageOpener()
    private let center = NotificationCenter()
    private let clock = FocusClock()

    /// A notifier whose clicks hand the focus to a recorder, never to a real
    /// app, and open no browser.
    private func makeNotifier(locator: SessionLocator = SessionLocator()) -> UsageNotifier {
        let notifier = UsageNotifier(settings: AppSettings(defaults: store.defaults), defaults: store.defaults)
        let clock = clock
        notifier.focus = NotificationFocus(activator: activator, runner: runner, opener: opener, center: center, now: { clock.now })
        notifier.locator = locator
        return notifier
    }

    private func becomeActive() {
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    private func click(_ identifier: String, session: SessionNotificationInfo = SessionNotificationInfo()) -> UsageNotifier.Click {
        UsageNotifier.Click(identifier: identifier, session: session, deliveredAt: clock.now)
    }

    @Test func `Opens the popover instead of an app that got the pid of an ended session`() {
        let notifier = makeNotifier()
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }
        // Any app with a Dock icon stands in for the program that got the pid
        // later; its process started after the notification.
        let pid = NSWorkspace.shared.runningApplications.first { $0.activationPolicy == .regular }?.processIdentifier
        notifier.showSession(SessionNotificationInfo(pid: pid ?? getpid()), deliveredAt: .distantPast)

        #expect(openedPopover)
        #expect(activator.handOvers.isEmpty)
    }

    /// The log of the bug: Claude Ring handed the focus to iTerm2, then
    /// usernoted brought Claude Ring forward 7 ms later and kept it.
    @Test func `Brings the session's terminal and tab forward and keeps them there`() async throws {
        var locator = SessionLocator()
        locator.isAlive = { _, _ in true }
        locator.hostApp = { _ in iTermTarget }
        locator.terminal = { _ in "/dev/ttys001" }
        // Not in tmux, so nothing is asked before the hand-over.
        locator.tmuxPane = { _ in nil }
        let notifier = makeNotifier(locator: locator)
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }

        notifier.handle(click("done-15014-a", session: SessionNotificationInfo(pid: 15_014)))
        clock.advance(0.007)
        becomeActive()
        try await waitForFocus { !runner.calls.isEmpty }

        #expect(activator.handOvers == [iTermTarget, iTermTarget])
        #expect(runner.calls.map(\.arguments) == [["/dev/ttys001"]])
        #expect(!openedPopover)
    }

    @Test func `Brings the tab of a session that ended forward by what its notification stored`() async throws {
        var locator = SessionLocator()
        locator.isAlive = { _, _ in false }
        locator.runningApp = { $0 == TerminalTab.iTermBundleID ? iTermTarget : nil }
        locator.isHeld = { _, _ in true }
        let notifier = makeNotifier(locator: locator)
        var openedPopover = false
        notifier.showSessions = { openedPopover = true }

        let stored = SessionNotificationInfo(pid: 15_014, tty: "/dev/ttys001", hostBundleID: TerminalTab.iTermBundleID)
        notifier.handle(click("waiting-15014-a", session: stored))
        try await waitForFocus { !runner.calls.isEmpty }

        #expect(activator.handOvers == [iTermTarget])
        #expect(runner.calls.map(\.arguments) == [["/dev/ttys001"]])
        #expect(!openedPopover)
    }

    @Test func `Gives the focus back after a click on a notification that opens nothing`() {
        let notifier = makeNotifier()
        notifier.focus.history.noteActivation(of: chromeTarget, isOwn: false, at: clock.now)

        notifier.handle(click("five_hour-warning"))
        becomeActive()

        #expect(activator.handOvers == [chromeTarget])
    }

    @Test func `Keeps the statistics in front that a click opened`() {
        let notifier = makeNotifier()
        var openedStatistics = 0
        notifier.openStatistics = { openedStatistics += 1 }
        notifier.focus.history.noteActivation(of: chromeTarget, isOwn: false, at: clock.now)

        notifier.handle(click(DailyDigest.notificationID))
        becomeActive()

        #expect(openedStatistics == 1)
        #expect(activator.handOvers.isEmpty)
    }

    /// In the order of the log: the response, then usernoted's bring-front
    /// before the browser's activation counts.
    @Test func `Leaves the browser in front after opening the status page`() {
        let notifier = makeNotifier()
        opener.browser = chromeTarget
        notifier.focus.history.noteActivation(of: iTermTarget, isOwn: false, at: clock.now)

        notifier.handle(click("incident-abc"))
        clock.advance(0.019)
        becomeActive()

        #expect(opener.opened == [AnthropicStatus.pageURL])
        #expect(activator.handOvers == [chromeTarget])
    }

    /// The app delegate tells usernoted's reopen from one people asked for.
    @Test func `Reports every response before handling it`() {
        let notifier = makeNotifier()
        var responses = 0
        notifier.onResponse = { responses += 1 }

        notifier.handle(click("five_hour-reset"))
        notifier.handle(UsageNotifier.Click(action: UsageNotifier.pauseActionID, identifier: "done-1-a", deliveredAt: clock.now))

        #expect(responses == 2)
        #expect(activator.handOvers.isEmpty)
    }

    @Test func `Leads each notification where it belongs`() {
        let routes: [String: UsageNotifier.Route] = [
            "update": .update,
            "waiting-15014-a": .session,
            "done-15014-a": .session,
            "context-15014-a": .session,
            SessionCostAlert.notificationPrefix + "15014-a": .expensiveSession,
            "incident-abc": .statusPage,
            ProjectBudgetAlert.notificationPrefix + "claude-ring": .projectBudget,
            BudgetAlert.notificationID: .statistics,
            WeeklyDigest.notificationID: .statistics,
            DailyDigest.notificationID: .statistics,
            "five_hour-warning": .nothing,
            "seven_day-critical": .nothing,
            "five_hour-reset": .nothing,
            ForecastAlert.notificationID: .nothing,
            "test": .nothing,
        ]
        for (identifier, route) in routes {
            #expect(UsageNotifier.route(for: identifier) == route, "\(identifier)")
        }
    }
}

struct HostAppTests {
    @Test func `Finds the parent of a process`() {
        // The test host may have been started by launchd, which counts as none.
        let parent = getppid()
        #expect(HostApp.parentPID(of: getpid()) == (parent > 1 ? parent : nil))
    }

    @Test func `Stops at launchd and missing processes`() {
        #expect(HostApp.parentPID(of: 1) == nil)
        #expect(HostApp.parentPID(of: 0) == nil)
        #expect(HostApp.parentPID(of: 99_999) == nil)
    }

    /// iTerm2 restarted, its session server outlived it under launchd.
    @Test func `Maps an orphaned session server of iTerm2 to iTerm2`() {
        #expect(HostApp.serverAppBundleID(forProcessName: "iTermServer-3.7.") == TerminalTab.iTermBundleID)
        for name in ["iTerm2", "login", "-zsh", "tmux", "2.1.332"] {
            #expect(HostApp.serverAppBundleID(forProcessName: name) == nil)
        }
    }

    /// claude ← orca-provider-exec ← Orca Agents ← launchd: Orca's terminals
    /// and chats run in a server of its own, which Orca shows.
    @Test func `Maps Orca's server for terminals and chats to Orca`() {
        #expect(HostApp.serverAppBundleID(forProcessName: "Orca Agents") == OrcaApp.bundleID)
        for name in ["Orca", "Orca Helper", "orca-provider-ex", "orca", "Orca Agents 2", "Orca Agent"] {
            #expect(HostApp.serverAppBundleID(forProcessName: name) == nil, "\(name)")
        }
    }

    @Test func `Reads a process's name and start from the kernel`() throws {
        let info = try #require(KernelProcess.info(of: getpid()))

        #expect(KernelProcess.name(of: info) == "ClaudeRing")
        #expect(KernelProcess.startDate(of: info) <= .now)
        #expect(KernelProcess.info(of: 99_999) == nil)
    }

    private static let terminal = URL(filePath: "/Applications/Utilities/Terminal.app", directoryHint: .isDirectory)

    /// The popover holds the keyboard without activating Claude Ring, and
    /// only the active app can hand the activation over.
    @Test func `Opens a session's app through LaunchServices while Claude Ring isn't the active app`() {
        #expect(HostApp.activation(appIsActive: false, bundleURL: Self.terminal, claudeRingIsFrontmost: false, claudeRingHasFocus: true) == .open(Self.terminal))
        #expect(HostApp.activation(appIsActive: false, bundleURL: Self.terminal, claudeRingIsFrontmost: false, claudeRingHasFocus: false) == .open(Self.terminal))
    }

    /// As after Esc, when the focus goes back to the app from before, or
    /// after usernoted brought Claude Ring forward for a notification click.
    @Test func `Hands the activation over while Claude Ring is the active app`() {
        #expect(HostApp.activation(appIsActive: false, bundleURL: Self.terminal, claudeRingIsFrontmost: true, claudeRingHasFocus: true) == .handOver)
        #expect(HostApp.activation(appIsActive: false, bundleURL: nil, claudeRingIsFrontmost: false, claudeRingHasFocus: false) == .handOver)
    }

    /// Right after Claude Ring took over, the app it took over from may still
    /// read as active.
    @Test func `Hands the activation over while Claude Ring is in front, whatever the app's state says`() {
        #expect(HostApp.activation(appIsActive: true, bundleURL: Self.terminal, claudeRingIsFrontmost: true, claudeRingHasFocus: true) == .handOver)
        #expect(HostApp.activation(appIsActive: true, bundleURL: Self.terminal, claudeRingIsFrontmost: false, claudeRingHasFocus: true) == .open(Self.terminal))
    }

    @Test func `Leaves an app alone that is in front already`() {
        #expect(HostApp.activation(appIsActive: true, bundleURL: Self.terminal, claudeRingIsFrontmost: false, claudeRingHasFocus: false) == .alreadyInFront)
    }
}
