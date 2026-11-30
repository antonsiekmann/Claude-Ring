import AppKit
import Testing
@testable import ClaudeRing

/// Unlike the other windows, the statistics can be made larger, but not so
/// small that the chart and the lists get cramped.
@MainActor
struct StatisticsWindowTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("statistics-window")

    @Test func `Opens a resizable window with a minimum size`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let tokenUsage = TokenUsageStore(directory: folder.url)
        let controller = StatisticsWindowController(tokenUsage: tokenUsage, settings: settings, monitor: UsageMonitor(settings: settings))
        let window = try #require(controller.window)

        #expect(window.title == "Statistik")
        #expect(window.styleMask.contains(.resizable))
        #expect(window.contentMinSize == StatisticsView.minimumSize)
        #expect(window.contentRect(forFrameRect: window.frame).width >= StatisticsView.minimumSize.width)
        // Creating the window reads nothing; showing it does.
        #expect(tokenUsage.lastScan == nil)
    }

    @Test func `Offers the statistics in the window menu`() throws {
        let target = NSObject()
        let menu = MainMenu.make(settingsAction: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                 statisticsAction: #selector(NSApplication.hide(_:)), target: target)
        let windowMenu = try #require(menu.items.last?.submenu)
        let item = try #require(windowMenu.items.first { $0.title == "Statistik …" })

        #expect(item.action == #selector(NSApplication.hide(_:)))
        #expect(item.target === target)
    }
}
