import AppKit
import Observation
import Synchronization
import SwiftUI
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

private let shop = "-Users-me-shop"
private let web = "-Users-me-web"

/// An answer in each of `projects` an hour ago: the window takes its 30 days
/// from the clock, so the answers do too.
private func answers(in projects: [String] = [shop, web]) -> [TokenUsageRecord] {
    let date: Date = Date.now.addingTimeInterval(-3_600)
    return projects.map { project in
        let name: String = String(project.dropFirst("-Users-me-".count))
        return TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: 3,
                                sessionID: name, projectKey: project, cwd: "/Users/me/\(name)")
    }
}

/// The controller lives as long as the app. While its window is closed it
/// keeps no content, so a scan or a usage reading works out none of the
/// window's numbers; the project the window shows outlives the content.
@MainActor
struct StatisticsWindowContentTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("statistics-window-content")

    /// A window that opens off screen and invisible, without asking the status page.
    private func makeController(tokenUsage: TokenUsageStore,
                                request: StatisticsProjectRequest = StatisticsProjectRequest()) throws -> StatisticsWindowController {
        let settings = AppSettings(defaults: store.defaults)
        settings.checksAnthropicStatus = false
        let controller = StatisticsWindowController(tokenUsage: tokenUsage, settings: settings, monitor: UsageMonitor(settings: settings),
                                                    projectRequest: request)
        let window = try #require(controller.window)
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        return controller
    }

    /// Drawing the window can take a while on a slow machine.
    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<12_000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Until the content came back and appeared, as the scroll view SwiftUI
    /// draws its cards in shows, and a little longer for what it does then.
    private func waitForContent(in window: NSWindow) async throws {
        try await waitUntil { Self.scrollView(in: window.contentView) != nil }
        try await Task.sleep(for: .milliseconds(300))
    }

    /// Until SwiftUI took the content of the closed window down; a scan in
    /// the same turn as the closing still reaches it.
    private func waitForNoContent(in window: NSWindow) async throws {
        try await waitUntil { Self.scrollView(in: window.contentView) == nil }
    }

    private static func scrollView(in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        if let scrollView = view as? NSScrollView { return scrollView }
        return view.subviews.lazy.compactMap { Self.scrollView(in: $0) }.first
    }

    @Test func `Lets go of its content while closed and brings it back when shown`() async throws {
        let tokenUsage = TokenUsageStore(directory: folder.url)
        tokenUsage.showPreview(records: answers())
        let controller = try makeController(tokenUsage: tokenUsage)
        let window = try #require(controller.window)
        let host = try #require(window.contentViewController as? NSHostingController<StatisticsView?>)
        // Nothing is built before the window shows.
        #expect(host.rootView == nil)

        controller.showWindow(nil)
        defer { controller.close() }
        #expect(host.rootView != nil)
        try await waitForContent(in: window)
        #expect(Self.scrollView(in: window.contentView) != nil)

        controller.close()
        // No content is left to work out the numbers again after a scan.
        #expect(host.rootView == nil)
        try await waitForNoContent(in: window)
        tokenUsage.showPreview(records: answers())
        try await Task.sleep(for: .milliseconds(300))
        #expect(host.rootView == nil)
        #expect(Self.scrollView(in: window.contentView) == nil)

        controller.showWindow(nil)
        #expect(host.rootView != nil)
        try await waitForContent(in: window)
        #expect(Self.scrollView(in: window.contentView) != nil)
    }

    @Test func `Keeps the chosen project while closed and follows each request once`() async throws {
        let tokenUsage = TokenUsageStore(directory: folder.url)
        tokenUsage.showPreview(records: answers())
        let request = StatisticsProjectRequest()
        let controller = try makeController(tokenUsage: tokenUsage, request: request)
        let window = try #require(controller.window)
        controller.showWindow(nil)
        defer { controller.close() }

        // A click on the shop's budget notification, then people choose
        // the other project in the window's menu.
        controller.showProject(shop)
        try await waitUntil { request.chosenProject == shop }
        #expect(request.chosenProject == shop)
        request.choose(web)

        // The content that comes back doesn't follow the click again.
        controller.close()
        try await waitForNoContent(in: window)
        controller.showWindow(nil)
        try await waitForContent(in: window)
        #expect(request.chosenProject == web)

        // A new click is followed, once.
        controller.showProject(shop)
        try await waitUntil { request.chosenProject == shop }
        #expect(request.chosenProject == shop)
        request.choose(web)
        controller.close()
        try await waitForNoContent(in: window)
        controller.showWindow(nil)
        try await waitForContent(in: window)
        #expect(request.chosenProject == web)
        #expect(request.followedRequests == 2)
    }

    /// Like a click on the daily budget's or a digest's notification after
    /// one on a project's budget: the window shows all projects again.
    @Test func `Shows all projects for a request without a project`() async throws {
        let tokenUsage = TokenUsageStore(directory: folder.url)
        tokenUsage.showPreview(records: answers())
        let request = StatisticsProjectRequest()
        let controller = try makeController(tokenUsage: tokenUsage, request: request)
        let window = try #require(controller.window)
        controller.showWindow(nil)
        defer { controller.close() }
        controller.showProject(shop)
        try await waitUntil { request.chosenProject == shop }
        controller.close()
        try await waitForNoContent(in: window)

        // The window first, then the request, as for a click.
        controller.showWindow(nil)
        controller.showProject(nil)
        try await waitUntil { request.chosenProject == nil }

        #expect(request.chosenProject == nil)
        #expect(request.followedRequests == 2)
    }

    /// As while the window shows, a project that lost its answers in the
    /// period doesn't take the window over again with its next answer.
    @Test func `Shows all projects once the chosen one lost its answers while closed`() async throws {
        let tokenUsage = TokenUsageStore(directory: folder.url)
        tokenUsage.showPreview(records: answers())
        let request = StatisticsProjectRequest()
        let controller = try makeController(tokenUsage: tokenUsage, request: request)
        let window = try #require(controller.window)
        controller.showWindow(nil)
        defer { controller.close() }
        try await waitForContent(in: window)
        request.choose(web)
        controller.close()
        try await waitForNoContent(in: window)

        tokenUsage.showPreview(records: answers(in: [shop]))
        controller.showWindow(nil)
        try await waitUntil { request.chosenProject == nil }

        #expect(request.chosenProject == nil)
        #expect(request.hasChosen)
    }
}

/// Each request from outside the window is followed once, also one for all
/// projects; what people choose afterwards stays.
@MainActor
struct StatisticsProjectRequestTests {
    private let projects: [ProjectFilter.Option] = [
        ProjectFilter.Option(id: shop, name: "shop", title: "shop"),
        ProjectFilter.Option(id: web, name: "web", title: "web"),
    ]

    @Test func `Follows each request once`() {
        let request = StatisticsProjectRequest()
        #expect(!request.followNewRequest(in: projects, hasScanned: true))
        #expect(!request.hasChosen)

        request.show(shop)
        #expect(request.followNewRequest(in: projects, hasScanned: true))
        #expect(request.chosenProject == shop)

        request.choose(web)
        #expect(!request.followNewRequest(in: projects, hasScanned: true))
        #expect(request.chosenProject == web)
        #expect(request.followedRequests == 1)
    }

    @Test func `Asks for all projects without a project`() {
        let request = StatisticsProjectRequest()
        request.show(shop)
        #expect(request.followNewRequest(in: projects, hasScanned: true))

        request.show(nil)
        #expect(request.followNewRequest(in: projects, hasScanned: true))

        #expect(request.chosenProject == nil)
        #expect(request.hasChosen)
    }
}

/// The window works out its numbers from the transcripts in the body of its
/// content. A usage reading, every few minutes, redraws the header and the
/// limits' cards on their own.
@MainActor
struct StatisticsContentReadingTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("statistics-content-reading")

    @Test func `Works out the transcripts' numbers again after a scan, not after a usage reading`() {
        let settings = AppSettings(defaults: store.defaults)
        let history = UsageHistory(defaults: nil)
        let monitor = UsageMonitor(settings: settings, history: history, weeklyPeaks: WeeklyPeakStore(fileURL: nil))
        let tokenUsage = TokenUsageStore(directory: folder.url)
        tokenUsage.showPreview(records: answers())
        let content = StatisticsContent(tokenUsage: tokenUsage, settings: settings, monitor: monitor)
        let changes = ChangeCounter()
        // SwiftUI draws a view again when something its body read changes;
        // called here outside a window, the body reads the same.
        withObservationTracking {
            _ = content.body
        } onChange: {
            changes.count()
        }

        let now: Date = .now
        let session = UsageWindowInfo(id: "session", usedPercent: 40, resetsAt: now.addingTimeInterval(3_600))
        let weekly = UsageWindowInfo(id: "weekly", usedPercent: 20, resetsAt: now.addingTimeInterval(86_400))
        let reading = UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: "Max 5x")
        monitor.showPreview(snapshot: reading)
        history.record(reading, at: now)
        #expect(changes.value == 0)

        tokenUsage.showPreview(records: answers())
        #expect(changes.value == 1)
    }
}

/// Counts what `withObservationTracking` reports, which may come from any thread.
private final class ChangeCounter: Sendable {
    private let changes = Mutex(0)

    var value: Int { changes.withLock { $0 } }

    func count() {
        changes.withLock { $0 += 1 }
    }
}
