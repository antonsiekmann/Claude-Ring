import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import ClaudeRing

/// The footer's shortcuts reach the popover's window before the main menu,
/// as long as the popover is the key window.
@MainActor
struct PopoverShortcutTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("popover-shortcuts")

    @Test func `Opens the settings with ⌘, from the popover`() throws {
        let settings = AppSettings(defaults: store.defaults)
        var openedSettings = 0
        let host = NSHostingController(rootView: UsagePopoverView(
            monitor: UsageMonitor(settings: settings),
            settings: settings,
            sessions: ClaudeSessionStore(directory: folder.url),
            updater: AppUpdater(settings: settings, defaults: store.defaults),
            openSettings: { openedSettings += 1 }
        ))
        let window = NSWindow(contentViewController: host)
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.2))

        let comma = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: ",", charactersIgnoringModifiers: ",", isARepeat: false, keyCode: UInt16(kVK_ANSI_Comma)
        ))
        let other = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "j", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: UInt16(kVK_ANSI_J)
        ))

        #expect(window.performKeyEquivalent(with: comma))
        #expect(openedSettings == 1)
        #expect(!window.performKeyEquivalent(with: other))
        #expect(openedSettings == 1)
    }

    /// The key window turns Esc into `cancelOperation:` unless a view claims
    /// Esc as its key equivalent, and NSPopover closes on that. (Tests can't
    /// make the popover key without activating the app.)
    @Test func `Closes with Esc`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let anchor = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 120, height: 24), styleMask: [.borderless], backing: .buffered, defer: false
        )
        anchor.orderFrontRegardless()
        defer { anchor.orderOut(nil) }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: UsagePopoverView(
            monitor: UsageMonitor(settings: settings),
            settings: settings,
            sessions: ClaudeSessionStore(directory: folder.url),
            updater: AppUpdater(settings: settings, defaults: store.defaults),
            openSettings: {}
        ))
        let anchorView = try #require(anchor.contentView)
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        defer { popover.performClose(nil) }
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        #expect(popover.isShown)

        let window = try #require(popover.contentViewController?.view.window)
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: UInt16(kVK_Escape)
        ))
        #expect(!window.performKeyEquivalent(with: escape))
        let handled = window.firstResponder?.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil) ?? false
        let deadline = Date.now.addingTimeInterval(2)
        while popover.isShown, Date.now < deadline {
            RunLoop.main.run(until: .now.addingTimeInterval(0.05))
        }

        #expect(handled)
        #expect(!popover.isShown)
    }
}

/// A link in the popover opens in the browser and closes the popover, as a
/// session row does: with the browser in front already, neither an app
/// switch nor a click elsewhere follows to close it.
@MainActor
struct PopoverLinkTests {
    /// Opens its link as soon as it shows, the way a `Link` does when clicked.
    private struct LinkProbe: View {
        let url: URL
        @Environment(\.openURL) private var openURL

        var body: some View {
            Color.clear
                .frame(width: 40, height: 20)
                .onAppear { openURL(url) }
        }
    }

    @Test func `Opens a link below with the popover's opener, then closes the popover`() async throws {
        var steps: [String] = []
        let url = try #require(URL(string: "https://status.claude.com"))
        let host = NSHostingController(rootView: LinkProbe(url: url)
            .opensLinks(with: { steps.append("open \($0.absoluteString)") }, thenCloses: { steps.append("close") })
            // Only reached if the popover's opener were missing; never the browser.
            .environment(\.openURL, OpenURLAction { _ in
                steps.append("opened elsewhere")
                return .handled
            }))
        let window = NSWindow(contentViewController: host)
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for _ in 0..<3_000 where steps.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(steps == ["open https://status.claude.com", "close"])
    }
}
