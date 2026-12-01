import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import ClaudeRing

/// Which events outside the open popover close it.
@MainActor
struct PopoverDismissalTests {
    @Test func `Closes for a click in another app or another window of the app`() {
        #expect(PopoverDismissal.shouldClose(after: .mouseDown(.otherApp), isAttached: true))
        #expect(PopoverDismissal.shouldClose(after: .mouseDown(.ownWindow), isAttached: true))
    }

    /// The icon's own action closes it on mouse-up; the screenshot overlay
    /// must not take away what it pictures.
    @Test func `Stays for clicks in the popover, on the icon and for a screenshot`() {
        #expect(!PopoverDismissal.shouldClose(after: .mouseDown(.popover), isAttached: true))
        #expect(!PopoverDismissal.shouldClose(after: .mouseDown(.statusItem(press: 7)), isAttached: true))
        #expect(!PopoverDismissal.shouldClose(after: .mouseDown(.screenshot), isAttached: true))
    }

    /// Closing the welcome window hands the focus on just as the popover opens.
    @Test func `Closes when another app comes to the front, unless right after opening`() {
        #expect(PopoverDismissal.shouldClose(after: .otherAppActivated(secondsSinceShown: 5), isAttached: true))
        #expect(PopoverDismissal.shouldClose(after: .otherAppActivated(secondsSinceShown: 1), isAttached: true))
        #expect(!PopoverDismissal.shouldClose(after: .otherAppActivated(secondsSinceShown: 0.2), isAttached: true))
    }

    @Test(arguments: [
        PopoverOutsideEvent.mouseDown(.otherApp), .mouseDown(.ownWindow), .otherAppActivated(secondsSinceShown: 60),
    ])
    func `Never closes torn off`(event: PopoverOutsideEvent) {
        #expect(!PopoverDismissal.shouldClose(after: event, isAttached: false))
    }

    /// Only then does the focus go back to the app from before.
    @Test func `Counts a key press in the popover as a close by keyboard, not one before a click elsewhere`() {
        #expect(StatusItemController.isKeyboardClose(eventType: .keyDown, inPopover: true, fromOutside: false))
        #expect(!StatusItemController.isKeyboardClose(eventType: .keyDown, inPopover: true, fromOutside: true))
        #expect(!StatusItemController.isKeyboardClose(eventType: .keyDown, inPopover: false, fromOutside: false))
        #expect(!StatusItemController.isKeyboardClose(eventType: .leftMouseDown, inPopover: true, fromOutside: false))
        #expect(!StatusItemController.isKeyboardClose(eventType: nil, inPopover: false, fromOutside: false))
    }

    /// A press on the icon that began while the popover was open closes it
    /// with its mouse-up, however long it lasted.
    @Test func `Knows the mouse-up of a press on the icon by its number`() throws {
        let mouseUp = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 42, clickCount: 1, pressure: 0
        ))
        // Return in the menu bar's keyboard navigation also sends the action;
        // a key event has no number to compare.
        let returnKey = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: UInt16(kVK_Return)
        ))

        #expect(StatusItemController.isMouseUp(mouseUp, of: 42))
        #expect(!StatusItemController.isMouseUp(mouseUp, of: 41))
        #expect(!StatusItemController.isMouseUp(mouseUp, of: nil))
        #expect(!StatusItemController.isMouseUp(nil, of: 42))
        #expect(!StatusItemController.isMouseUp(returnKey, of: 42))
    }

    @Test func `Tells the popover's windows from the app's others`() throws {
        let anchor = PopoverFixture.window(x: -10_000)
        let other = PopoverFixture.window(x: -9_000)
        defer { anchor.orderOut(nil); other.orderOut(nil) }
        let popover = PopoverFixture.popover()
        let anchorView = try #require(anchor.contentView)
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        defer { popover.performClose(nil) }
        let popoverWindow = try #require(popover.contentViewController?.view.window)
        let child = PopoverFixture.window(x: -8_000)
        popoverWindow.addChildWindow(child, ordered: .above)
        defer { popoverWindow.removeChildWindow(child); child.orderOut(nil) }

        func target(_ window: NSWindow?) -> PopoverClickTarget? {
            PopoverDismissal.target(of: window, press: 7, popover: popoverWindow, statusItem: anchor)
        }

        #expect(target(popoverWindow) == .popover)
        #expect(target(child) == .popover)
        // The popover's window hangs off the icon's; the icon still counts as the icon.
        #expect(popoverWindow.parent === anchor)
        #expect(target(anchor) == .statusItem(press: 7))
        #expect(target(other) == .ownWindow)
        #expect(target(nil) == nil)
    }
}

/// The watcher with stand-ins for AppKit's event monitors, the notification
/// centers, the clock and the focus: the test host is never active, and a
/// real global monitor or `makeKey()` would reach into the person's session.
@MainActor
struct PopoverWatcherTests {
    private let monitoring = FakeEventMonitoring()
    private let appCenter = NotificationCenter()
    private let workspaceCenter = NotificationCenter()
    private let clock = TestClock()

    private func makeWatcher(
        focus: PopoverFocus = FocusRecorder().focus, screenshotUI: @escaping @MainActor (NSPoint) -> Bool = { _ in false }
    ) -> PopoverWatcher {
        let clock = clock
        return PopoverWatcher(
            focus: focus, monitoring: monitoring, appCenter: appCenter, workspaceCenter: workspaceCenter,
            ownProcess: ProcessInfo.processInfo.processIdentifier, uptime: { clock.now }, isScreenshotUI: screenshotUI
        )
    }

    private static let noWindows = PopoverWatcher.Windows(popover: { nil }, statusItem: { nil })

    private func activation(of app: NSRunningApplication) {
        workspaceCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: nil,
                             userInfo: [NSWorkspace.applicationUserInfoKey: app])
    }

    // MARK: Focus

    @Test func `Makes the popover's window key when it opens, without activating the app`() throws {
        let window = PopoverFixture.window(x: -10_000)
        defer { window.orderOut(nil) }
        let recorder = FocusRecorder()
        let watcher = makeWatcher(focus: recorder.focus)

        watcher.start(windows: .init(popover: { window }, statusItem: { nil })) { _ in }
        defer { watcher.stop() }

        #expect(recorder.keyed.count == 1)
        #expect(recorder.keyed.first === window)
        #expect(recorder.activations == 0)
    }

    @Test func `Asks for activation only when the window can't take the keyboard, and makes it key once active`() async throws {
        let window = PopoverFixture.window(x: -10_000)
        defer { window.orderOut(nil) }
        let recorder = FocusRecorder()
        recorder.becomesKey = false
        let watcher = makeWatcher(focus: recorder.focus)
        watcher.start(windows: .init(popover: { window }, statusItem: { nil })) { _ in }
        defer { watcher.stop() }
        #expect(recorder.activations == 1)
        #expect(recorder.keyed.count == 1)

        appCenter.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        for _ in 0..<3_000 where recorder.keyed.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(recorder.keyed.count == 2)
        #expect(recorder.keyed.last === window)
        #expect(recorder.activations == 1)
    }

    // MARK: Clicks

    @Test func `Watches mouse-downs with one global and one local monitor and removes each once`() {
        let watcher = makeWatcher()
        watcher.start(windows: Self.noWindows) { _ in }

        #expect(monitoring.installed.count == 2)
        #expect(monitoring.installed.filter { $0.global != nil }.count == 1)
        // No keys, which would need Accessibility; no mouse-up, which ends the click that opened it.
        #expect(monitoring.installed.allSatisfy { $0.mask == [.leftMouseDown, .rightMouseDown, .otherMouseDown] })

        watcher.stop()
        watcher.stop()
        #expect(monitoring.installed.isEmpty)
        #expect(monitoring.monitors.allSatisfy { $0.removals == 1 })

        // Opening again starts afresh, also without a close before.
        watcher.start(windows: Self.noWindows) { _ in }
        watcher.start(windows: Self.noWindows) { _ in }
        #expect(monitoring.installed.count == 2)
        #expect(monitoring.monitors.count == 6)
        #expect(monitoring.monitors.allSatisfy { $0.removals <= 1 })
        watcher.stop()
    }

    @Test func `A click in another app closes the open popover`() async throws {
        let anchor = PopoverFixture.window(x: -10_000)
        defer { anchor.orderOut(nil) }
        let popover = PopoverFixture.popover()
        let anchorView = try #require(anchor.contentView)
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        defer { popover.performClose(nil) }
        #expect(popover.isShown)
        let watcher = makeWatcher()
        // As the status item controller decides.
        watcher.start(windows: .init(popover: { popover.contentViewController?.view.window }, statusItem: { anchor })) { event in
            if PopoverDismissal.shouldClose(after: event, isAttached: popover.isShown && !popover.isDetached) {
                popover.performClose(nil)
            }
        }
        defer { watcher.stop() }

        monitoring.clickInOtherApp(try #require(PopoverFixture.mouseDown(in: nil)))
        for _ in 0..<3_000 where popover.isShown {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(!popover.isShown)
    }

    @Test func `Leaves the popover to a click on the screenshot UI`() throws {
        var events: [PopoverOutsideEvent] = []
        let watcher = makeWatcher(screenshotUI: { _ in true })
        watcher.start(windows: Self.noWindows) { events.append($0) }
        defer { watcher.stop() }

        monitoring.clickInOtherApp(try #require(PopoverFixture.mouseDown(in: nil, .rightMouseDown)))

        #expect(events == [.mouseDown(.screenshot)])
    }

    /// The screenshot UI's process runs on for seconds after a capture and
    /// through a whole recording; the click back into the app in front, which
    /// switches no app, must close the popover all the same.
    @Test func `A click elsewhere closes the popover while the screenshot UI still runs`() async throws {
        let anchor = PopoverFixture.window(x: -10_000)
        defer { anchor.orderOut(nil) }
        let popover = PopoverFixture.popover()
        let anchorView = try #require(anchor.contentView)
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        defer { popover.performClose(nil) }
        // The first click goes to the screenshot overlay, the next one elsewhere.
        var screenshotUIUnderPointer = [true, false]
        var events: [PopoverOutsideEvent] = []
        let watcher = makeWatcher(screenshotUI: { _ in screenshotUIUnderPointer.removeFirst() })
        watcher.start(windows: .init(popover: { popover.contentViewController?.view.window }, statusItem: { anchor })) { event in
            events.append(event)
            if PopoverDismissal.shouldClose(after: event, isAttached: popover.isShown && !popover.isDetached) {
                popover.performClose(nil)
            }
        }
        defer { watcher.stop() }

        monitoring.clickInOtherApp(try #require(PopoverFixture.mouseDown(in: nil)))
        #expect(popover.isShown)
        monitoring.clickInOtherApp(try #require(PopoverFixture.mouseDown(in: nil)))
        for _ in 0..<3_000 where popover.isShown {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(events == [.mouseDown(.screenshot), .mouseDown(.otherApp)])
        #expect(!popover.isShown)
    }

    @Test func `Tells clicks in the popover and on the icon from the app's other windows, without taking them`() throws {
        let anchor = PopoverFixture.window(x: -10_000)
        let other = PopoverFixture.window(x: -9_000)
        defer { anchor.orderOut(nil); other.orderOut(nil) }
        let popover = PopoverFixture.popover()
        let anchorView = try #require(anchor.contentView)
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        defer { popover.performClose(nil) }
        let popoverWindow = try #require(popover.contentViewController?.view.window)
        var events: [PopoverOutsideEvent] = []
        let watcher = makeWatcher()
        watcher.start(windows: .init(popover: { popoverWindow }, statusItem: { anchor })) { events.append($0) }
        defer { watcher.stop() }
        let inPopover = try #require(PopoverFixture.mouseDown(in: popoverWindow))
        let onIcon = try #require(PopoverFixture.mouseDown(in: anchor, press: 42))
        let inSettings = try #require(PopoverFixture.mouseDown(in: other, .otherMouseDown))

        #expect(monitoring.clickInOwnWindow(inPopover) == [inPopover])
        #expect(monitoring.clickInOwnWindow(onIcon) == [onIcon])
        #expect(monitoring.clickInOwnWindow(inSettings) == [inSettings])
        #expect(events == [.mouseDown(.popover), .mouseDown(.statusItem(press: 42)), .mouseDown(.ownWindow)])
    }

    // MARK: App switches

    @Test func `Reports another app coming to the front with the time since opening, not Claude Ring itself`() async throws {
        let other = try #require(NSWorkspace.shared.runningApplications.first {
            $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        })
        var events: [PopoverOutsideEvent] = []
        let watcher = makeWatcher()
        watcher.start(windows: Self.noWindows) { events.append($0) }
        defer { watcher.stop() }
        clock.now += 2

        activation(of: .current)
        activation(of: other)
        for _ in 0..<3_000 where events.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(events == [.otherAppActivated(secondsSinceShown: 2)])
    }

    @Test func `Stops reporting once stopped`() async throws {
        let other = try #require(NSWorkspace.shared.runningApplications.first {
            $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        })
        var events: [PopoverOutsideEvent] = []
        let watcher = makeWatcher()
        watcher.start(windows: Self.noWindows) { events.append($0) }
        let handlers = monitoring.monitors
        watcher.stop()

        // A handler AppKit is still running, and an app switch afterwards.
        monitoring.clickInOtherApp(try #require(PopoverFixture.mouseDown(in: nil)), monitors: handlers)
        activation(of: other)
        // Opened again, only the new watch reports, once.
        watcher.start(windows: Self.noWindows) { events.append($0) }
        defer { watcher.stop() }
        activation(of: other)
        for _ in 0..<3_000 where events.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(events == [.otherAppActivated(secondsSinceShown: 0)])
    }

    /// The real local monitor sees the app's own clicks as
    /// `NSApplication.sendEvent(_:)` dispatches them. A middle click, which
    /// NSPopover's own transient monitor ignores, so other tests' popovers stay.
    @Test func `AppKit's local monitor sees a click in a window of the app`() throws {
        let window = PopoverFixture.window(x: -9_000)
        defer { window.orderOut(nil) }
        var seen: [NSEvent.EventType] = []
        let appKit = SystemEventMonitoring()
        let monitor = try #require(appKit.addLocalMonitor(matching: PopoverWatcher.mouseDowns) { event in
            seen.append(event.type)
            return event
        })
        defer { appKit.removeMonitor(monitor) }

        NSApp.sendEvent(try #require(PopoverFixture.mouseDown(in: window, .otherMouseDown)))

        #expect(seen == [.otherMouseDown])
    }
}

/// Whose window a click in another app went to, from the window server.
struct ScreenshotUITests {
    /// Windows on screen, such as the menu bar's, the Dock's or the desktop
    /// picture's; the test host's own lie off screen, where no click goes. A
    /// window that closed in between has no owner any more.
    @Test func `Reads the owner of a window on screen, also without Screen Recording permission`() {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        var found = 0
        for window in windows.suffix(20) {
            guard let number = window[kCGWindowNumber as String] as? NSNumber,
                  let owner = window[kCGWindowOwnerPID as String] as? NSNumber,
                  let read = ScreenshotUI.owner(ofWindow: number.uint32Value)
            else { continue }
            #expect(read == owner.int32Value)
            found += 1
        }

        #expect(found > 0)
        #expect(ScreenshotUI.owner(ofWindow: kCGNullWindowID) == nil)
    }

    @Test func `Takes only the screenshot UI's process for it`() {
        #expect(!ScreenshotUI.isScreenshotUI(ProcessInfo.processInfo.processIdentifier))
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: ScreenshotUI.bundleIdentifier) {
            #expect(ScreenshotUI.isScreenshotUI(app.processIdentifier))
        }
    }
}

// MARK: - Stand-ins

/// Stands in for AppKit's event monitors and keeps every handler, also after
/// its removal, as AppKit may still be running one.
@MainActor
private final class FakeEventMonitoring: EventMonitoring {
    final class Monitor {
        let mask: NSEvent.EventTypeMask
        let global: (@MainActor (NSEvent) -> Void)?
        let local: (@MainActor (NSEvent) -> NSEvent?)?
        var removals = 0

        init(mask: NSEvent.EventTypeMask, global: (@MainActor (NSEvent) -> Void)? = nil,
             local: (@MainActor (NSEvent) -> NSEvent?)? = nil) {
            self.mask = mask
            self.global = global
            self.local = local
        }
    }

    private(set) var monitors: [Monitor] = []
    var installed: [Monitor] { monitors.filter { $0.removals == 0 } }

    func addGlobalMonitor(matching mask: NSEvent.EventTypeMask, handler: @escaping @MainActor (NSEvent) -> Void) -> Any? {
        let monitor = Monitor(mask: mask, global: handler)
        monitors.append(monitor)
        return monitor
    }

    func addLocalMonitor(matching mask: NSEvent.EventTypeMask, handler: @escaping @MainActor (NSEvent) -> NSEvent?) -> Any? {
        let monitor = Monitor(mask: mask, local: handler)
        monitors.append(monitor)
        return monitor
    }

    func removeMonitor(_ monitor: Any) {
        (monitor as? Monitor)?.removals += 1
    }

    /// A click elsewhere reaches the global monitors, the installed ones
    /// unless others are given.
    func clickInOtherApp(_ event: NSEvent, monitors: [Monitor]? = nil) {
        for monitor in monitors ?? installed {
            monitor.global?(event)
        }
    }

    /// A click in a window of the app passes the local monitors; returns what
    /// each passes on.
    func clickInOwnWindow(_ event: NSEvent) -> [NSEvent?] {
        installed.compactMap(\.local).map { $0(event) }
    }
}

/// Records what the watcher asks of AppKit without taking the keyboard.
@MainActor
private final class FocusRecorder {
    var keyed: [NSWindow] = []
    var activations = 0
    var becomesKey = true

    /// Strong captures: tests may keep only the focus.
    var focus: PopoverFocus {
        PopoverFocus(
            makeKey: { window in
                self.keyed.append(window)
                return self.becomesKey
            },
            activate: { self.activations += 1 }
        )
    }
}

/// A clock the test moves on.
@MainActor
private final class TestClock {
    var now: TimeInterval = 100
}

/// Offscreen windows and a light popover, as the tests can't use the menu bar.
@MainActor
private enum PopoverFixture {
    static func window(x: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: x, y: -10_000, width: 120, height: 24), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        return window
    }

    static func popover() -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: Text(verbatim: "Popover").frame(width: 120, height: 60))
        return popover
    }

    static func mouseDown(in window: NSWindow?, _ type: NSEvent.EventType = .leftMouseDown, press: Int = 1) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: 10, y: 10), modifierFlags: [],
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
                           context: nil, eventNumber: press, clickCount: 1, pressure: 1)
    }
}
