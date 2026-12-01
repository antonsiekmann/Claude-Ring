import AppKit

/// How the open popover takes the keyboard. Tests swap it: the test host is
/// never active and must not take the keyboard from the person.
@MainActor
struct PopoverFocus {
    /// Makes the window key and tells whether it is key now.
    var makeKey: @MainActor (NSWindow) -> Bool
    /// Asks macOS to activate the app; since macOS 14 only a request.
    var activate: @MainActor () -> Void

    /// The popover's window hangs off the menu bar's window, which doesn't
    /// activate its app, so it takes the keyboard without activating Claude
    /// Ring, like a menu. NSPopover doesn't make it key itself, as no view of
    /// its SwiftUI content accepts first responder.
    static var system: PopoverFocus {
        PopoverFocus(
            makeKey: { window in
                window.makeKey()
                return window.isKeyWindow
            },
            activate: { NSApp.activate() }
        )
    }
}

/// Something outside the open popover that may close it.
enum PopoverOutsideEvent: Equatable, Sendable {
    case mouseDown(PopoverClickTarget)
    /// Another app became active: ⌘⇥, the Dock, a link opened from the popover.
    case otherAppActivated(secondsSinceShown: TimeInterval)
}

/// Where a mouse button went down while the popover was open.
enum PopoverClickTarget: Equatable, Sendable {
    /// The popover, or a window it shows, such as a sheet.
    case popover
    /// The menu bar icon. Its action on mouse-up toggles the popover; that
    /// mouse-up carries the number of this press.
    case statusItem(press: Int)
    /// Another window of Claude Ring: settings, statistics.
    case ownWindow
    /// Another app, the desktop, the Dock, another menu bar item; on macOS 27,
    /// where the menu bar runs in a process of its own, the icon too.
    case otherApp
    /// The screenshot overlay (⌘⇧4): the popover stays for the picture.
    case screenshot
}

/// Which of those close the popover. NSPopover's transient behavior closes
/// it only while the app is active, which macOS doesn't grant a menu bar app
/// for a click on its icon.
enum PopoverDismissal {
    /// An app switch this soon after opening was under way before or comes
    /// from the opening, such as the welcome window closing. Clicks always count.
    static let openingGrace: TimeInterval = 1

    /// Torn off, the popover is a window of its own and stays.
    static func shouldClose(after event: PopoverOutsideEvent, isAttached: Bool) -> Bool {
        guard isAttached else { return false }
        switch event {
        case .mouseDown(let target):
            switch target {
            case .otherApp, .ownWindow: return true
            // The icon's own action closes it, on mouse-up.
            case .popover, .statusItem, .screenshot: return false
            }
        case .otherAppActivated(let secondsSinceShown):
            return secondsSinceShown >= openingGrace
        }
    }

    /// Where a click in one of the app's own windows went; nil for an event
    /// without a window.
    @MainActor
    static func target(of window: NSWindow?, press: Int, popover: NSWindow?, statusItem: NSWindow?) -> PopoverClickTarget? {
        guard let window else { return nil }
        if window === statusItem { return .statusItem(press: press) }
        // The popover's window is a child of the icon's, so walk up from the clicked one.
        var current: NSWindow? = window
        while let candidate = current {
            if candidate === popover { return .popover }
            current = candidate.parent ?? candidate.sheetParent
        }
        return .ownWindow
    }
}

/// Installs NSEvent monitors: AppKit's in the app, a stand-in in tests, which
/// can't click in another app.
@MainActor
protocol EventMonitoring {
    func addGlobalMonitor(matching mask: NSEvent.EventTypeMask, handler: @escaping @MainActor (NSEvent) -> Void) -> Any?
    func addLocalMonitor(matching mask: NSEvent.EventTypeMask, handler: @escaping @MainActor (NSEvent) -> NSEvent?) -> Any?
    func removeMonitor(_ monitor: Any)
}

/// AppKit calls both kinds of monitor on the main thread.
@MainActor
struct SystemEventMonitoring: EventMonitoring {
    /// Events sent to other apps only; mouse events need no permission.
    func addGlobalMonitor(matching mask: NSEvent.EventTypeMask, handler: @escaping @MainActor (NSEvent) -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: mask) { event in
            handler(event)
        }
    }

    /// The app's own events, before `NSApplication.sendEvent(_:)` dispatches them.
    func addLocalMonitor(matching mask: NSEvent.EventTypeMask, handler: @escaping @MainActor (NSEvent) -> NSEvent?) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: mask) { event in
            handler(event)
        }
    }

    func removeMonitor(_ monitor: Any) {
        NSEvent.removeMonitor(monitor)
    }
}

/// While the popover is open at the icon: gives it the keyboard and reports
/// clicks and app switches outside it, whether or not macOS let the app
/// become active. The handlers hold the watcher weakly.
@MainActor
final class PopoverWatcher {
    /// Read when an event comes in, so they are the windows of that moment.
    struct Windows {
        var popover: @MainActor () -> NSWindow?
        var statusItem: @MainActor () -> NSWindow?
    }

    /// Mouse-downs only: keys would need Accessibility, and the mouse-up of
    /// the click that opened the popover must not count.
    static let mouseDowns: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    /// Runs while macOS takes a screenshot (⌘⇧4, ⌘⇧5); launched on demand.
    static let screenshotApp = "com.apple.screencaptureui"

    private let focus: PopoverFocus
    private let monitoring: any EventMonitoring
    private let appCenter: NotificationCenter
    private let workspaceCenter: NotificationCenter
    private let ownProcess: pid_t
    private let uptime: @MainActor () -> TimeInterval
    private let isTakingScreenshot: @MainActor () -> Bool

    private var windows: Windows?
    private var onOutside: (@MainActor (PopoverOutsideEvent) -> Void)?
    private var shownAt: TimeInterval = 0
    private var monitors: [Any] = []
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    init(
        focus: PopoverFocus = .system,
        monitoring: any EventMonitoring = SystemEventMonitoring(),
        appCenter: NotificationCenter = .default,
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        ownProcess: pid_t = ProcessInfo.processInfo.processIdentifier,
        uptime: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        isTakingScreenshot: @escaping @MainActor () -> Bool = {
            !NSRunningApplication.runningApplications(withBundleIdentifier: PopoverWatcher.screenshotApp).isEmpty
        }
    ) {
        self.focus = focus
        self.monitoring = monitoring
        self.appCenter = appCenter
        self.workspaceCenter = workspaceCenter
        self.ownProcess = ownProcess
        self.uptime = uptime
        self.isTakingScreenshot = isTakingScreenshot
    }

    /// Call right after the popover showed: gives it the keyboard and watches
    /// until `stop()`.
    func start(windows: Windows, onOutside: @escaping @MainActor (PopoverOutsideEvent) -> Void) {
        stop()
        self.windows = windows
        self.onOutside = onOutside
        shownAt = uptime()
        takeKeyboard()

        if let monitor = monitoring.addGlobalMonitor(matching: Self.mouseDowns, handler: { [weak self] _ in
            guard let self else { return }
            report(.mouseDown(isTakingScreenshot() ? .screenshot : .otherApp))
        }) {
            monitors.append(monitor)
        }
        if let monitor = monitoring.addLocalMonitor(matching: Self.mouseDowns, handler: { [weak self] event in
            self?.ownMouseDown(event)
            // Only watching: the click still does what it does.
            return event
        }) {
            monitors.append(monitor)
        }
        observe(NSWorkspace.didActivateApplicationNotification, in: workspaceCenter) { watcher, pid in
            guard let pid, pid != watcher.ownProcess else { return }
            watcher.report(.otherAppActivated(secondsSinceShown: watcher.uptime() - watcher.shownAt))
        }
    }

    /// Any number of calls; each monitor is removed once, as AppKit requires.
    func stop() {
        let monitors = self.monitors
        self.monitors = []
        for monitor in monitors {
            monitoring.removeMonitor(monitor)
        }
        let observers = self.observers
        self.observers = []
        for observer in observers {
            observer.center.removeObserver(observer.token)
        }
        windows = nil
        onOutside = nil
    }

    /// Activation only if the window couldn't take the keyboard by itself.
    private func takeKeyboard() {
        guard let window = windows?.popover(), !focus.makeKey(window) else { return }
        // Only a request; from the shortcut AppKit vouches for it with the key press.
        focus.activate()
        observe(NSApplication.didBecomeActiveNotification, in: appCenter) { watcher, _ in
            if let window = watcher.windows?.popover() {
                _ = watcher.focus.makeKey(window)
            }
        }
    }

    private func ownMouseDown(_ event: NSEvent) {
        guard let windows,
              let target = PopoverDismissal.target(of: event.window, press: event.eventNumber,
                                                   popover: windows.popover(), statusItem: windows.statusItem())
        else { return }
        report(.mouseDown(target))
    }

    private func report(_ event: PopoverOutsideEvent) {
        onOutside?(event)
    }

    /// Only the app's pid leaves the notification, which isn't Sendable.
    private func observe(_ name: Notification.Name, in center: NotificationCenter,
                         _ handle: @escaping @MainActor (PopoverWatcher, pid_t?) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
            let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                guard let self else { return }
                handle(self, pid)
            }
        }
        observers.append((center, token))
    }
}
