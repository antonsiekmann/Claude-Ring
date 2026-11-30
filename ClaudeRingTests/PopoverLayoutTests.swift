import AppKit
import SwiftUI
import Testing
@testable import ClaudeRing

/// On a small screen the popover stays within it: the cards scroll, while
/// the header and the footer with its buttons stay in view.
@MainActor
struct PopoverLayoutTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("popover-layout")

    private func height(maxHeight: CGFloat?) -> CGFloat {
        let settings = AppSettings(defaults: store.defaults)
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 40, resetsAt: .now.addingTimeInterval(3_600)),
            weekly: UsageWindowInfo(id: "weekly", usedPercent: 60, resetsAt: .now.addingTimeInterval(3 * 86_400)),
            scopedWeekly: [], breakdown: [], planName: "Max 5x"
        ))
        let layout = PopoverLayout()
        layout.maxHeight = maxHeight
        let host = NSHostingController(rootView: UsagePopoverView(
            monitor: monitor, settings: settings, sessions: ClaudeSessionStore(directory: folder.url),
            updater: AppUpdater(settings: settings, defaults: store.defaults), openSettings: {}, layout: layout
        ))
        host.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: host)
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        return host.preferredContentSize.height
    }

    @Test func `Keeps the popover within the height it may take`() {
        let full = height(maxHeight: nil)

        #expect(full > 250)
        #expect(abs(height(maxHeight: 200) - 200) < 1)
        #expect(abs(height(maxHeight: 2_000) - full) < 1)
    }
}
