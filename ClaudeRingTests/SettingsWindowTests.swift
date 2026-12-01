import AppKit
import SwiftUI
import Testing
@testable import ClaudeRing

/// The settings window follows the selected tab right away and to the exact
/// height, in a single animation. Before, it lagged behind by a switch or
/// kept the size of an earlier tab.
@MainActor
struct SettingsWindowTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("settings-window")

    private func makeController() -> SettingsWindowController {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let notifier = UsageNotifier(settings: settings, defaults: defaults)
        let hookInstaller = HookInstaller(paths: .init(home: folder.url))
        let launchAtLogin = LaunchAtLogin()
        return SettingsWindowController(
            settings: settings,
            monitor: UsageMonitor(settings: settings),
            launchAtLogin: launchAtLogin,
            notifier: notifier,
            sessions: ClaudeSessionStore(directory: folder.url.appending(path: "Sessions")),
            hookInstaller: hookInstaller,
            statusLine: StatusLineInstaller(settings: settings, paths: .init(home: folder.url)),
            uninstaller: AppUninstaller(
                footprint: AppFootprint(home: folder.url, bundleIdentifier: "test", executableName: "test"),
                hookInstaller: hookInstaller, launchAtLogin: launchAtLogin, notifier: notifier
            ),
            updater: AppUpdater(settings: settings, defaults: defaults)
        )
    }

    @Test func `Fits the window to every tab right after switching`() throws {
        let controller = makeController()
        let window = try #require(controller.window)
        let tabs = try #require(window.contentViewController as? NSTabViewController)
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        spin(0.3)

        for index in [1, 2, 3, 4, 5, 0, 5, 4, 1, 2, 3, 0] {
            tabs.selectedTabViewItemIndex = index
            spin(0.35) // the animation takes 0.2 s
            let expected = fitted(try #require(tabs.tabViewItems[index].viewController).preferredContentSize.height, in: window)
            let actual = window.contentRect(forFrameRect: window.frame).height
            #expect(abs(actual - expected) < 1, "Tab \(index): window \(actual), tab \(expected)")
        }
    }

    @Test func `Ends at the last tab when clicking through quickly`() throws {
        let controller = makeController()
        let window = try #require(controller.window)
        let tabs = try #require(window.contentViewController as? NSTabViewController)
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        spin(0.3)

        for index in [1, 3, 0, 5, 2, 4, 1, 2] {
            tabs.selectedTabViewItemIndex = index
            spin(0.04) // faster than the animation
        }
        spin(0.4)

        let expected = fitted(try #require(tabs.tabViewItems[2].viewController).preferredContentSize.height, in: window)
        #expect(abs(window.contentRect(forFrameRect: window.frame).height - expected) < 1)
    }

    /// A tab taller than the screen allows: the window stays on the screen,
    /// and the tab scrolls inside it.
    @Test func `Keeps a tall tab on a small screen and lets it scroll`() throws {
        let controller = makeController()
        let window = try #require(controller.window)
        let tabs = try #require(window.contentViewController as? SettingsTabViewController)
        let screen = NSRect(x: 0, y: 0, width: 1_470, height: 640)
        tabs.visibleFrame = { screen }
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        tabs.selectedTabViewItemIndex = SettingsWindowController.Tab.notifications.rawValue
        spin(0.4)

        let content = window.contentRect(forFrameRect: window.frame)
        let chrome = window.frame.height - content.height
        let tab = try #require(tabs.tabViewItems[3].viewController)
        // The tab reports only what fits, so the window can't be pushed taller.
        #expect(abs(tab.preferredContentSize.height - content.height) < 1)
        #expect(abs(content.height - SettingsTabViewController.maximumContentHeight(chrome: chrome, visible: screen)) < 1)
        #expect(window.frame.minY >= screen.minY && window.frame.maxY <= screen.maxY)
        let scrollView = try #require(Self.firstScrollView(in: tab.view))
        let documentHeight = try #require(scrollView.documentView).frame.height
        #expect(documentHeight > scrollView.contentView.bounds.height + 50, "The form doesn't scroll")
    }

    @Test func `Moves a window up that would reach below the screen`() {
        let screen = NSRect(x: 0, y: 0, width: 1_470, height: 900)
        let low = NSRect(x: 100, y: 100, width: 520, height: 300)

        let rect = SettingsTabViewController.contentRect(for: NSSize(width: 520, height: 700), current: low, chrome: 52, visible: screen)

        #expect(rect.height == 700)
        #expect(rect.minY == SettingsTabViewController.screenMargin)
        #expect(rect.maxY + 52 <= screen.maxY)
    }

    /// The height the window gets for a tab: all of it, or what the screen allows.
    private func fitted(_ height: CGFloat, in window: NSWindow) -> CGFloat {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return height }
        let chrome = window.frame.height - window.contentRect(forFrameRect: window.frame).height
        return min(height, SettingsTabViewController.maximumContentHeight(chrome: chrome, visible: visible))
    }

    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView, scrollView.documentView != nil {
            return scrollView
        }
        for subview in view.subviews {
            if let found = firstScrollView(in: subview) {
                return found
            }
        }
        return nil
    }

    @Test func `Shows every tab in the toolbar and marks the selected one`() throws {
        let controller = makeController()
        let window = try #require(controller.window)
        let tabs = try #require(window.contentViewController as? NSTabViewController)
        window.alphaValue = 0
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        tabs.selectedTabViewItemIndex = 4
        spin(0.3)

        let toolbar = try #require(window.toolbar)
        #expect(toolbar.items.map(\.label) == ["Allgemein", "Menüleiste", "Popover", "Mitteilungen", "Kosten", "Claude Code"])
        #expect(toolbar.selectedItemIdentifier == toolbar.items[4].itemIdentifier)
        // All of them fit the window's width, none in an overflow menu.
        #expect(toolbar.visibleItems?.count == toolbar.items.count)
    }

    /// Notifications and buttons open a tab by its case, so each case has to
    /// match the tab's place in the toolbar.
    @Test func `Opens each tab by its case`() throws {
        let controller = makeController()
        let window = try #require(controller.window)
        let tabs = try #require(window.contentViewController as? SettingsTabViewController)
        let toolbar = try #require(window.toolbar)
        let expected: [(SettingsWindowController.Tab, String)] = [
            (.general, "Allgemein"), (.menuBar, "Menüleiste"), (.popover, "Popover"),
            (.notifications, "Mitteilungen"), (.costs, "Kosten"), (.claudeCode, "Claude Code"),
        ]

        #expect(tabs.tabViewItems.count == expected.count)
        for (tab, label) in expected {
            tabs.select(tab)
            #expect(tabs.tabViewItems[tabs.selectedTabViewItemIndex].label == label)
            #expect(toolbar.selectedItemIdentifier == toolbar.items[tab.rawValue].itemIdentifier)
        }
    }

    /// With notifications off, the note in the Kosten tab leads to the
    /// Mitteilungen tab, where they get switched on.
    @Test func `Leads from the cost tab to the switch for notifications`() throws {
        let controller = makeController()
        let window = try #require(controller.window)
        let tabs = try #require(window.contentViewController as? SettingsTabViewController)
        tabs.select(.costs)
        let item = tabs.tabViewItems[SettingsWindowController.Tab.costs.rawValue]
        let costs = try #require(item.viewController as? NSHostingController<SettingsTabContent<CostSettingsView>>)

        costs.rootView.content.openNotifications()

        let notifications = SettingsWindowController.Tab.notifications.rawValue
        #expect(tabs.selectedTabViewItemIndex == notifications)
        #expect(window.toolbar?.selectedItemIdentifier == window.toolbar?.items[notifications].itemIdentifier)
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: .now.addingTimeInterval(seconds))
    }
}
