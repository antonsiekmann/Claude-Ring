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
    /// A click on the status item while the popover is open first closes the
    /// transient popover on mouse-down; the action on mouse-up must then not
    /// open it again.
    private var popoverClosedAt: Date?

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
            openSettings: { [weak self] in self?.openSettingsFromPopover() },
            // A session row brought its terminal forward, which keeps the focus.
            closePopover: { [weak self] in
                self?.previousApp = nil
                self?.popover.performClose(nil)
            },
            installer: installer,
            tokenUsage: tokenUsage,
            launchAtLogin: launchAtLogin,
            anthropicStatus: anthropicStatus,
            layout: popoverLayout,
            openStatistics: { [weak self] in
                self?.popover.performClose(nil)
                self?.openStatistics()
            }
        ))
        hostingController.sizingOptions = .preferredContentSize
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
        } else {
            togglePopover()
        }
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
        if let screen = button.window?.screen ?? NSScreen.main {
            popoverLayout.maxHeight = screen.visibleFrame.height - Self.popoverScreenMargin
        }
        let frontmost = NSWorkspace.shared.frontmostApplication
        previousApp = frontmost == .current ? nil : frontmost
        // An accessory app must be active, or clicks outside won't close the popover.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        button.highlight(true)
    }

    /// Whether people can see the icon. A full menu bar on a Mac with a notch
    /// hides items behind it without telling the app; such an item's window
    /// is not visible on any screen. A heuristic, but errs on the safe side.
    var isIconVisible: Bool {
        guard statusItem.isVisible, let window = statusItem.button?.window else { return false }
        return window.occlusionState.contains(.visible)
            && NSScreen.screens.contains { $0.frame.contains(window.frame) }
    }

    func popoverWillClose(_ notification: Notification) {
        // Esc, or a shortcut such as ⌘, in the popover.
        if NSApp.currentEvent?.type == .keyDown {
            closesByKeyboard = true
        }
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = .now
        statusItem.button?.highlight(false)
        let previous = previousApp
        let byKeyboard = closesByKeyboard
        previousApp = nil
        closesByKeyboard = false
        // A click elsewhere already moved the focus. After the keyboard it
        // goes back to where it was, unless the popover opened a window,
        // which shows by the next turn of the run loop.
        guard byKeyboard, let previous else { return }
        DispatchQueue.main.async {
            guard NSApp.isActive, !previous.isTerminated,
                  !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) })
            else { return }
            HostApp.activate(previous)
        }
    }

    /// Opens the statistics window; set by the app delegate.
    var openStatistics: () -> Void = {}

    /// macOS 27 menus show icons only for a few standard items, so these
    /// items have none.
    private func showMenu() {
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
                title: String(localized: "Mitteilungen fortsetzen (pausiert bis \(until.formatted(date: .omitted, time: .shortened)))"),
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

    /// The tag is the number of hours; 0 pauses until 8 o'clock tomorrow.
    @objc private func pauseNotifications(_ sender: NSMenuItem) {
        settings.notificationsPausedUntil = Self.pauseEnd(hours: sender.tag, now: .now, calendar: .current)
    }

    @objc private func resumeNotifications() {
        settings.notificationsPausedUntil = nil
    }

    nonisolated static func pauseEnd(hours: Int, now: Date, calendar: Calendar) -> Date {
        if hours > 0 {
            return now.addingTimeInterval(Double(hours) * 3_600)
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(byAdding: .hour, value: 8, to: tomorrow) ?? tomorrow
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

    private func openSettingsFromPopover() {
        popover.performClose(nil)
        openSettings()
    }
}
