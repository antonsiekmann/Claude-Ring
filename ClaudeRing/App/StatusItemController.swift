import AppKit
import Observation
import QuartzCore
import SwiftUI

/// Owns the menu bar item. A left click toggles the popover, a right click
/// (or Control-click) opens a small menu.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let monitor: UsageMonitor
    private let settings: AppSettings
    private let sessions: ClaudeSessionStore
    private let tokenUsage: TokenUsageStore?
    private let launchAtLogin: LaunchAtLogin?
    private let anthropicStatus: AnthropicStatusStore?
    private let openSettings: () -> Void
    private let checkForUpdates: () -> Void
    private let openWelcome: () -> Void
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var displayTask: Task<Void, Never>?
    private let clock = MenuBarClock()
    private var renderedDisplay: MenuBarDisplay?
    private var appearanceObservation: NSKeyValueObservation?
    private var accessibilityObserver: NSObjectProtocol?
    private var powerStateObserver: NSObjectProtocol?
    /// The pulsing dot while Claude Code works. Core Animation runs the
    /// animation in the window server, so the app does not wake up for it.
    private var pulseLayer: CAShapeLayer?
    /// A click that closed the popover on mouse-down, such as one on the icon
    /// on macOS 27, where the menu bar runs in its own process: the action on
    /// mouse-up must then not open it again.
    private var popoverClosedAt: Date?
    /// While the popover is open at the icon: gives it the keyboard and
    /// reports clicks and app switches elsewhere.
    private let popoverWatcher = PopoverWatcher()
    /// Something outside closed the popover: a key pressed before doesn't
    /// make that a close by keyboard.
    private var closesFromOutside = false
    /// A press on the icon that began while the popover was open; its
    /// mouse-up closes the popover and never opens it again.
    private var iconPressWhileOpen: Int?

    init(
        monitor: UsageMonitor,
        settings: AppSettings,
        sessions: ClaudeSessionStore,
        updater: AppUpdater,
        openSettings: @escaping () -> Void,
        checkForUpdates: @escaping () -> Void,
        openWelcome: @escaping () -> Void = {},
        installer: HookInstaller? = nil,
        tokenUsage: TokenUsageStore? = nil,
        launchAtLogin: LaunchAtLogin? = nil,
        anthropicStatus: AnthropicStatusStore? = nil
    ) {
        self.monitor = monitor
        self.settings = settings
        self.sessions = sessions
        self.tokenUsage = tokenUsage
        self.launchAtLogin = launchAtLogin
        self.anthropicStatus = anthropicStatus
        self.openSettings = openSettings
        self.checkForUpdates = checkForUpdates
        self.openWelcome = openWelcome
        super.init()

        statusItem.autosaveName = "ClaudeRing"
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(handleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            // The image draws lazily, but redraw anyway when the menu bar
            // switches between light and dark.
            appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.redraw() }
            }
        }

        // Low Power Mode switches the pulsing off.
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.redraw() }
        }

        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.redraw() }
        }

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let hostingController = NSHostingController(rootView: UsagePopoverView(
            monitor: monitor,
            settings: settings,
            sessions: sessions,
            updater: updater,
            openSettings: { [weak self] in
                guard let self else { return }
                self.openWindowFromPopover(self.openSettings)
            },
            // A session row brought its terminal forward, or a link the
            // browser, which keeps the focus. Torn off as a window, the
            // popover stays.
            closePopover: { [weak self] in
                guard let self, !self.popover.isDetached else { return }
                self.previousApp = nil
                self.popover.performClose(nil)
            },
            installer: installer,
            tokenUsage: tokenUsage,
            launchAtLogin: launchAtLogin,
            anthropicStatus: anthropicStatus,
            layout: popoverLayout,
            openStatistics: { [weak self] in
                guard let self else { return }
                self.openWindowFromPopover(self.openStatistics)
            }
        ))
        hostingController.sizingOptions = .preferredContentSize
        // The title of the window the popover becomes when torn off.
        hostingController.title = String(localized: "Claude-Nutzung")
        popover.contentViewController = hostingController

        observeDisplay()
    }

    /// Takes the item out of the menu bar for good.
    func remove() {
        displayTask?.cancel()
        clock.wake(at: nil)
        appearanceObservation = nil
        if let accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(accessibilityObserver)
        }
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
        }
        pulseLayer?.removeFromSuperlayer()
        popoverWatcher.stop()
        popover.performClose(nil)
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    // MARK: - Menu bar image

    private func observeDisplay() {
        let monitor = monitor
        let settings = settings
        let sessions = sessions
        let tokenUsage = tokenUsage
        let clock = clock
        displayTask = Task { [weak self] in
            let displays = Observations {
                let now = clock.now
                return (
                    display: MenuBarDisplay.make(
                        monitor: monitor, settings: settings, activity: sessions.aggregate, tokenUsage: tokenUsage, now: now
                    ),
                    nextChange: MenuBarDisplay.nextChange(value: settings.menuBarValue, snapshot: monitor.snapshot, after: now)
                )
            }
            for await (display, nextChange) in displays {
                self?.render(display)
                clock.wake(at: nextChange)
            }
        }
    }

    private func render(_ display: MenuBarDisplay) {
        guard display != renderedDisplay else { return }
        renderedDisplay = display
        redraw()
    }

    private func redraw() {
        guard let display = renderedDisplay, let button = statusItem.button else { return }
        let pulses = Self.shouldPulse(display)
        button.image = MenuBarIconRenderer.image(for: display, drawsDot: !pulses)
        button.setAccessibilityLabel(display.accessibilityLabel)
        updatePulse(pulses ? display : nil, in: button)
    }

    /// Only "working" pulses, and not with Reduce Motion or in Low Power Mode.
    private static func shouldPulse(_ display: MenuBarDisplay) -> Bool {
        display.activity == .working
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private func updatePulse(_ display: MenuBarDisplay?, in button: NSStatusBarButton) {
        guard let display, let activity = display.activity, let dot = MenuBarIconRenderer.dotRect(for: display),
              let imageSize = button.image?.size
        else {
            pulseLayer?.removeFromSuperlayer()
            pulseLayer = nil
            return
        }

        button.wantsLayer = true
        button.layoutSubtreeIfNeeded()
        let imageRect = button.cell?.imageRect(forBounds: button.bounds)
            ?? NSRect(x: (button.bounds.width - imageSize.width) / 2, y: (button.bounds.height - imageSize.height) / 2,
                      width: imageSize.width, height: imageSize.height)
        // The dot is centered vertically, so the frame works in flipped and
        // unflipped coordinates alike.
        let frame = NSRect(x: imageRect.minX + dot.minX, y: imageRect.midY - dot.height / 2, width: dot.width, height: dot.height)

        let layer = pulseLayer ?? makePulseLayer(in: button)
        var color: CGColor?
        button.effectiveAppearance.performAsCurrentDrawingAppearance {
            color = activity.nsColor.cgColor
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = frame
        layer.path = CGPath(ellipseIn: CGRect(origin: .zero, size: frame.size), transform: nil)
        layer.fillColor = color
        layer.contentsScale = button.window?.backingScaleFactor ?? 2
        CATransaction.commit()
    }

    private func makePulseLayer(in button: NSStatusBarButton) -> CAShapeLayer {
        let layer = CAShapeLayer()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0.3
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = 0.7
        let pulse = CAAnimationGroup()
        pulse.animations = [fade, shrink]
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: "pulse")
        button.layer?.addSublayer(layer)
        pulseLayer = layer
        return layer
    }

    // MARK: - Clicks

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else if Self.isMouseUp(event, of: iconPressWhileOpen) {
            // However long the press lasted, it began while the popover was open.
            iconPressWhileOpen = nil
            if popover.isShown {
                popover.performClose(nil)
            }
        } else {
            togglePopover()
        }
    }

    /// Whether `event` ends `press`: a mouse-up has the number of its
    /// mouse-down. Only mouse events have one; reading it raises for others,
    /// such as Return in the menu bar's keyboard navigation.
    nonisolated static func isMouseUp(_ event: NSEvent?, of press: Int?) -> Bool {
        guard let event, let press, event.type == .leftMouseUp else { return false }
        return event.eventNumber == press
    }

    /// How tall the popover may get on the screen it opens on.
    private let popoverLayout = PopoverLayout()
    /// Room for the popover's arrow and some space below the menu bar and
    /// above the bottom of the screen.
    private static let popoverScreenMargin: CGFloat = 32
    /// The app that was active before the popover opened, to give the focus
    /// back when the popover closes by keyboard.
    private var previousApp: NSRunningApplication?
    private var closesByKeyboard = false
    /// The app's windows that were open when the popover opened; another
    /// one afterwards was opened from it and keeps the focus.
    private var windowsBeforePopover: Set<ObjectIdentifier> = []
    /// The window the popover became when torn off; closing it may take the
    /// app out of the Dock again.
    private weak var detachedWindow: NSWindow?

    /// For a click on the icon and for the global shortcut.
    func togglePopover(fromKeyboard: Bool = false) {
        if popover.isShown {
            closesByKeyboard = fromKeyboard
            popover.performClose(nil)
            return
        }
        if let popoverClosedAt, Date.now.timeIntervalSince(popoverClosedAt) < 0.3 {
            return
        }
        showPopover()
    }

    /// Opens the popover at the icon, also to show where Claude Ring sits.
    func showPopover() {
        guard let button = statusItem.button, !popover.isShown else { return }
        monitor.refreshIfStale()
        tokenUsage?.refreshIfStale()
        anthropicStatus?.refreshIfStale()
        // Opening it doesn't activate the app; what reads System Settings
        // again on activation, such as the login item, does so now.
        NotificationCenter.default.post(name: AppActivation.popoverWillShowNotification, object: nil)
        if let screen = button.window?.screen ?? NSScreen.main {
            popoverLayout.maxHeight = screen.visibleFrame.height - Self.popoverScreenMargin
        }
        AppActivation.willShowOwnUI()
        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost == .current ? nil : frontmost
        windowsBeforePopover = Set(Self.visibleWindows().map(ObjectIdentifier.init))
        // No activation: macOS declines it for a click on a menu bar item. The
        // watcher gives the popover the keyboard without it, like a menu, and
        // closes it on clicks elsewhere, which the transient behavior misses
        // while the app isn't active.
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        button.highlight(true)
        // Not shown while the icon's window isn't visible.
        guard popover.isShown else { return }
        popoverWatcher.start(windows: .init(
            popover: { [weak self] in self?.popover.contentViewController?.view.window },
            statusItem: { [weak self] in self?.statusItem.button?.window }
        )) { [weak self] event in
            self?.closeForOutside(event)
        }
    }

    /// What the watcher saw; a press on the icon is left to its mouse-up.
    private func closeForOutside(_ event: PopoverOutsideEvent) {
        if case .mouseDown(.statusItem(let press)) = event {
            iconPressWhileOpen = press
        }
        guard PopoverDismissal.shouldClose(after: event, isAttached: popover.isShown && !popover.isDetached) else { return }
        closesFromOutside = true
        popover.performClose(nil)
    }

    /// Whether people can see the icon. A full menu bar on a Mac with a notch
    /// hides items behind it without telling the app; such an item's window
    /// is not visible on any screen. A heuristic, but errs on the safe side.
    var isIconVisible: Bool {
        guard statusItem.isVisible, let window = statusItem.button?.window else { return false }
        return window.occlusionState.contains(.visible)
            && NSScreen.screens.contains { $0.frame.contains(window.frame) }
    }

    // MARK: Tearing off

    /// Dragged away from the menu bar, the popover stays open as a small
    /// window, to keep an eye on a long session.
    func popoverShouldDetach(_ popover: NSPopover) -> Bool {
        true
    }

    func popoverDidDetach(_ popover: NSPopover) {
        popoverWatcher.stop()
        statusItem.button?.highlight(false)
        // Now a window of its own: closing it leaves the focus where it is.
        previousApp = nil
        // Over the terminal also while another app is in front; it closes
        // with its close button, a click on the icon or the shortcut.
        if let window = popover.contentViewController?.view.window {
            detachedWindow = window
            window.hidesOnDeactivate = false
            window.level = .floating
        }
    }

    /// Comes for every close and for tearing off, before either happens.
    func popoverWillClose(_ notification: Notification) {
        popoverWatcher.stop()
        let event = NSApp.currentEvent
        if Self.isKeyboardClose(eventType: event?.type, inPopover: event?.window === popover.contentViewController?.view.window,
                                fromOutside: closesFromOutside) {
            closesByKeyboard = true
        }
    }

    /// Esc, or a shortcut such as ⌘, in the popover; not a key pressed before
    /// a click elsewhere closed it: `currentEvent` is the last event the app
    /// itself got, and a click in another app never is one.
    nonisolated static func isKeyboardClose(eventType: NSEvent.EventType?, inPopover: Bool, fromOutside: Bool) -> Bool {
        !fromOutside && eventType == .keyDown && inPopover
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = .now
        statusItem.button?.highlight(false)
        // Torn off, the popover was a window with a title bar, which kept the
        // app in the Dock and the app switcher.
        if let window = detachedWindow {
            detachedWindow = nil
            AppActivation.windowWillClose(window)
        }
        let previous = previousApp
        let byKeyboard = closesByKeyboard
        previousApp = nil
        closesByKeyboard = false
        closesFromOutside = false
        // A click elsewhere already moved the focus. After the keyboard it
        // goes back to where it was, unless the popover opened a window,
        // which shows by the next turn of the run loop.
        guard byKeyboard, let previous else { return }
        let before = windowsBeforePopover
        DispatchQueue.main.async {
            // Only when the app came to the front. Holding the keyboard for
            // the popover isn't that, though AppKit counts it as active; the
            // keyboard goes back by itself when the popover closes.
            guard NSWorkspace.shared.frontmostApplication == .current, !previous.isTerminated,
                  !Self.visibleWindows().contains(where: { !before.contains(ObjectIdentifier($0)) })
            else { return }
            HostApp.activate(previous)
        }
    }

    /// Settings, statistics and the like; not the popover's own window.
    private static func visibleWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
    }

    /// Opens the statistics window; set by the app delegate.
    var openStatistics: () -> Void = {}

    /// macOS 27 menus show icons only for a few standard items, so these
    /// items have none.
    private func showMenu() {
        // Open at the icon, the popover makes way for the menu.
        if popover.isShown, !popover.isDetached {
            closesFromOutside = true
            popover.performClose(nil)
        }
        let menu = NSMenu()
        let settingsItem = NSMenuItem(title: String(localized: "Einstellungen …"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let statistics = NSMenuItem(title: String(localized: "Statistik …"), action: #selector(showStatistics), keyEquivalent: "")
        statistics.target = self
        menu.addItem(statistics)
        let refresh = NSMenuItem(title: String(localized: "Jetzt aktualisieren"), action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)
        let updates = NSMenuItem(title: String(localized: "Nach Updates suchen …"), action: #selector(showUpdates), keyEquivalent: "")
        updates.target = self
        menu.addItem(updates)
        let welcome = NSMenuItem(title: String(localized: "Einrichtung …"), action: #selector(showWelcome), keyEquivalent: "")
        welcome.target = self
        menu.addItem(welcome)
        menu.addItem(.separator())
        if let pause = pauseItem() {
            if let quietHours = quietHoursItem() {
                menu.addItem(quietHours)
            }
            menu.addItem(pause)
            menu.addItem(.separator())
        }
        menu.addItem(NSMenuItem(title: String(localized: "Claude Ring beenden"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func refreshNow() {
        monitor.refreshNow()
    }

    // MARK: Pausing notifications

    /// "Mitteilungen pausieren" with a submenu, or, while paused, the way
    /// back. Nothing while notifications are off.
    private func pauseItem() -> NSMenuItem? {
        guard settings.notificationsEnabled else { return nil }
        if let until = settings.notificationsPausedUntil, until > .now {
            let resume = NSMenuItem(
                title: String(localized: "Mitteilungen fortsetzen (pausiert bis \(Self.pauseEndText(until)))"),
                action: #selector(resumeNotifications), keyEquivalent: ""
            )
            resume.target = self
            return resume
        }
        let item = NSMenuItem(title: String(localized: "Mitteilungen pausieren"), action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (title, tag) in [(String(localized: "Für 1 Stunde"), 1), (String(localized: "Für 4 Stunden"), 4), (String(localized: "Bis morgen früh"), 0)] {
            let choice = NSMenuItem(title: title, action: #selector(pauseNotifications(_:)), keyEquivalent: "")
            choice.target = self
            choice.tag = tag
            submenu.addItem(choice)
        }
        item.submenu = submenu
        return item
    }

    /// The tag is the number of hours; 0 pauses until 8 o'clock in the morning.
    @objc private func pauseNotifications(_ sender: NSMenuItem) {
        settings.notificationsPausedUntil = Self.pauseEnd(hours: sender.tag, now: .now, calendar: .current)
    }

    @objc private func resumeNotifications() {
        settings.notificationsPausedUntil = nil
    }

    /// Until 8 o'clock: the coming morning while it is still night, else
    /// the next day's. Set on the clock, so a change to summer or winter
    /// time doesn't shift it.
    nonisolated static func pauseEnd(hours: Int, now: Date, calendar: Calendar) -> Date {
        if hours > 0 {
            return now.addingTimeInterval(Double(hours) * 3_600)
        }
        let isNight = calendar.component(.hour, from: now) < 5
        let day = isNight ? now : (calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) ?? day
    }

    /// "08:00" for today, "Di., 08:00" for another day.
    nonisolated static func pauseEndText(_ end: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        calendar.isDate(end, inSameDayAs: now)
            ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    /// "Ruhezeit bis 7:00", greyed out above the pause, while the quiet
    /// hours hold notifications back and no pause outlasts them.
    private func quietHoursItem() -> NSMenuItem? {
        guard case .quietHours(let end)? = settings.notificationHold() else { return nil }
        // Without an action the menu shows it greyed out, as a note.
        return NSMenuItem(title: Self.quietHoursText(until: end), action: nil, keyEquivalent: "")
    }

    /// "Ruhezeit bis 7:00": the time alone, as the quiet hours end within a day.
    nonisolated static func quietHoursText(until end: Date, calendar: Calendar = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        return String(localized: "Ruhezeit bis \(end.formatted(style))")
    }

    @objc private func showSettings() {
        openSettings()
    }

    @objc private func showUpdates() {
        checkForUpdates()
    }

    @objc private func showWelcome() {
        openWelcome()
    }

    @objc private func showStatistics() {
        openStatistics()
    }

    /// The settings or the statistics take the focus, also when their window
    /// was open already. Activation is only a request; it goes out while the
    /// popover still holds the keyboard after the click or ⌘, in it. The
    /// window's own request comes after it took the keyboard from the
    /// popover, which leaves the app, not yet active, without a key window.
    private func openWindowFromPopover(_ open: () -> Void) {
        previousApp = nil
        NSApp.activate()
        if !popover.isDetached {
            popover.performClose(nil)
        }
        open()
    }
}
