import AppKit
import Foundation
import Synchronization
import SwiftUI
import Testing
@testable import ClaudeRing

/// The catalog of the statistics' cards: every card once, with a title
/// that English systems show in English too.
struct StatisticsCardCatalogTests {
    @Test func `Gives every card an id and a title of its own`() {
        let cards: [StatisticsCardID] = StatisticsCardID.allCases

        #expect(Set(cards.map(\.id)).count == cards.count)
        #expect(Set(cards.map(\.title.key)).count == cards.count)
    }

    @Test func `Has every card's title in the catalog with English`() throws {
        let url: URL = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "ClaudeRing/Localizable.xcstrings")
        let catalog: [String: Any] = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings: [String: Any] = try #require(catalog["strings"] as? [String: Any])

        for card in StatisticsCardID.allCases {
            let key: String = card.title.key
            let entry: [String: Any]? = strings[key] as? [String: Any]
            let localizations: [String: Any]? = entry?["localizations"] as? [String: Any]
            let english: [String: Any]? = (localizations?["en"] as? [String: Any])?["stringUnit"] as? [String: Any]
            let value: String = english?["value"] as? String ?? ""
            #expect(english?["state"] as? String == "translated", "No English for \(key)")
            #expect(!value.isEmpty, "No English for \(key)")
        }
    }
}

/// The cards hidden from the statistics window stay hidden across launches.
@MainActor
struct StatisticsCardSettingsTests {
    private let store = TestDefaults()

    @Test func `Keeps hidden cards across launches`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.hiddenStatisticsCards.isEmpty)

        settings.hiddenStatisticsCards = [.months, .incidents]
        #expect(AppSettings(defaults: store.defaults).hiddenStatisticsCards == [.months, .incidents])

        settings.hiddenStatisticsCards.remove(.months)
        #expect(AppSettings(defaults: store.defaults).hiddenStatisticsCards == [.incidents])
        settings.hiddenStatisticsCards = []
        #expect(AppSettings(defaults: store.defaults).hiddenStatisticsCards.isEmpty)
    }

    @Test func `Leaves out a card it doesn't know`() {
        store.defaults.set(["weeks", "a-card-of-a-later-version"], forKey: "hiddenStatisticsCards")

        #expect(AppSettings(defaults: store.defaults).hiddenStatisticsCards == [.weeks])
    }

    @Test func `Asks for Claude's incidents only while their card is shown`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.asksForIncidents)

        settings.hiddenStatisticsCards = [.incidents]
        #expect(!settings.asksForIncidents)
        settings.hiddenStatisticsCards = [.months]
        #expect(settings.asksForIncidents)
        settings.checksAnthropicStatus = false
        #expect(!settings.asksForIncidents)
    }
}

/// A hidden card draws nothing, takes no room and isn't in the header's
/// menu; the others are listed in the window's order.
/// Counts how often a card's content was built.
@MainActor
private final class BuildCounter {
    private(set) var value = 0

    func count() {
        value += 1
    }
}

@MainActor
struct StatisticsCardVisibilityTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("statistics-cards")

    /// Hosts `view` in an offscreen window, so that it draws as in the app.
    private func show(_ view: some View) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: host)
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        host.view.layoutSubtreeIfNeeded()
        return window
    }

    /// Drawing the whole window can take a while on a slow machine.
    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<12_000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func height(of cards: [StatisticsCardID], hiding hidden: Set<StatisticsCardID>) -> CGFloat {
        NSHostingController(rootView: CardStack(cards: cards).environment(\.hiddenStatisticsCards, hidden))
            .sizeThatFits(in: CGSize(width: 400, height: CGFloat.greatestFiniteMagnitude)).height
    }

    /// The window draws after every scan: a hidden card's numbers would be
    /// worked out only to be dropped.
    @Test func `Works out a card's numbers only while it is shown`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.hiddenStatisticsCards = [.whatIf]
        let shown = ShownStatisticsCards()
        let counter = BuildCounter()
        let stack = VStack {
            ShownStatisticsCard(.whatIf) {
                let _ = counter.count()
                StatisticsCard(.whatIf) { Text(verbatim: "numbers") }
            }
            StatisticsCard(.models) { Text(verbatim: "models") }
        }
        let window = show(stack.statisticsCards(hiddenIn: settings, shownIn: shown))
        defer { window.orderOut(nil) }

        try await waitUntil { !shown.cards.isEmpty }
        #expect(shown.cards == [.models])
        #expect(counter.value == 0)

        settings.hiddenStatisticsCards = []
        try await waitUntil { shown.cards.count == 2 }
        #expect(counter.value > 0)
    }

    @Test func `Draws the first scan's spinner also with its card hidden`() {
        let hidden: Set<StatisticsCardID> = [.dailyCost]
        let size = CGSize(width: 400, height: CGFloat.greatestFiniteMagnitude)
        let placeholder = NSHostingController(rootView: StatisticsCard(.dailyCost, isPlaceholder: true) { Text(verbatim: "…") }
            .environment(\.hiddenStatisticsCards, hidden))
        let card = NSHostingController(rootView: StatisticsCard(.dailyCost) { Text(verbatim: "…") }
            .environment(\.hiddenStatisticsCards, hidden))

        #expect(placeholder.sizeThatFits(in: size).height > 0)
        #expect(card.sizeThatFits(in: size).height == 0)
    }

    @Test func `Draws nothing for a hidden card, not even room`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.hiddenStatisticsCards = [.months]
        let shown = ShownStatisticsCards()
        let window = show(CardStack(cards: [.dailyCost, .months, .incidents]).statisticsCards(hiddenIn: settings, shownIn: shown))
        defer { window.orderOut(nil) }

        try await waitUntil { !shown.cards.isEmpty }
        #expect(shown.cards == [.dailyCost, .incidents])
        #expect(height(of: [.dailyCost, .months, .incidents], hiding: [.months]) == height(of: [.dailyCost, .incidents], hiding: []))

        settings.hiddenStatisticsCards = []
        try await waitUntil { shown.cards.count == 3 }
        #expect(shown.cards == [.dailyCost, .months, .incidents])
    }

    /// With answers of a few days, the daily totals, the limits' history and
    /// the status page every card has something to show, in the catalog's
    /// order. Built step by step for the CI's compiler.
    @Test func `Leaves hidden cards out of the window and its menu`() async throws {
        var calendar: Calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        // The window takes its 30 days from the clock.
        let now: Date = .now
        let records: [TokenUsageRecord] = Self.records(before: now)
        let settings = AppSettings(defaults: store.defaults)
        let monitor = UsageMonitor(settings: settings, history: UsageHistory(defaults: nil), weeklyPeaks: WeeklyPeakStore(fileURL: nil))
        let tokens = TokenUsageStore(directory: folder.url)
        tokens.showPreview(records: records)
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: records, coveredSince: now.addingTimeInterval(-10 * 86_400), now: now, calendar: calendar)
        let incidents = IncidentHistoryStore()
        incidents.showPreview(incidents: [], fetchedAt: now)
        let content = StatisticsContent(tokenUsage: tokens, settings: settings, monitor: monitor, ledger: ledger, incidents: incidents)
        let shown = ShownStatisticsCards()
        let window = show(content.environment(\.calendar, calendar).frame(width: 720).statisticsCards(hiddenIn: settings, shownIn: shown))
        defer { window.orderOut(nil) }

        let all: [StatisticsCardID] = StatisticsCardID.allCases
        try await waitUntil { shown.cards.count == all.count }
        #expect(shown.cards == all)

        let hidden: Set<StatisticsCardID> = [.subscription, .months, .whatIf, .incidents]
        settings.hiddenStatisticsCards = hidden
        try await waitUntil { shown.cards.count == all.count - hidden.count }
        #expect(shown.cards == all.filter { !hidden.contains($0) })

        settings.hiddenStatisticsCards = []
        try await waitUntil { shown.cards.count == all.count }
        #expect(shown.cards == all)
    }

    /// The menu scrolls the window to a card by the card's id, as with the
    /// window's own scroll view.
    @Test func `Scrolls the window to a card`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        let tokens = TokenUsageStore(directory: folder.url)
        tokens.showPreview(records: Self.records(before: .now))
        let reader = ScrollReader()
        let window = show(ScrollViewReader { proxy in
            ScrollView {
                StatisticsContent(tokenUsage: tokens, settings: settings, monitor: UsageMonitor(settings: settings))
                    .padding(20)
            }
            .onAppear { reader.proxy = proxy }
        }
        .frame(width: 720, height: 500))
        defer { window.orderOut(nil) }

        let scrollView: NSScrollView = try #require(Self.scrollView(in: window.contentView))
        try await waitUntil { reader.proxy != nil }
        #expect(scrollView.contentView.bounds.minY == 0)

        // Asked again while nothing moves: on a slow machine the card may
        // not be laid out yet when the first request comes.
        try await waitUntil {
            if scrollView.contentView.bounds.minY == 0 {
                reader.proxy?.scrollTo(StatisticsCardID.activity, anchor: .top)
            }
            return scrollView.contentView.bounds.minY > 0
        }
        let atActivity: CGFloat = scrollView.contentView.bounds.minY
        #expect(atActivity > 500)
        // The first card, below the header.
        try await waitUntil {
            if scrollView.contentView.bounds.minY >= atActivity {
                reader.proxy?.scrollTo(StatisticsCardID.dailyCost, anchor: .top)
            }
            return scrollView.contentView.bounds.minY < atActivity
        }
        #expect(scrollView.contentView.bounds.minY > 0)
        #expect(scrollView.contentView.bounds.minY < 300)
    }

    /// The window coming to the front asks nothing for a hidden card; the
    /// card asks once it shows again.
    @Test func `Asks for Claude's incidents once their card shows again`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.hiddenStatisticsCards = [.incidents]
        let statusPage = StatusPage()
        let incidents = IncidentHistoryStore(isEnabled: { settings.asksForIncidents }, fetch: { statusPage.answer() })
        let window = show(IncidentsSection(store: incidents).frame(width: 520)
            .statisticsCards(hiddenIn: settings, shownIn: ShownStatisticsCards()))
        defer { window.orderOut(nil) }

        incidents.refreshIfStale()
        try await Task.sleep(for: .milliseconds(300))
        #expect(statusPage.requests == 0)
        #expect(incidents.answer == nil)

        settings.hiddenStatisticsCards = []
        try await waitUntil { incidents.answer != nil }
        #expect(statusPage.requests == 1)
    }

    /// The scroll view SwiftUI draws a `ScrollView` with.
    private static func scrollView(in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        if let scrollView = view as? NSScrollView { return scrollView }
        return view.subviews.lazy.compactMap { Self.scrollView(in: $0) }.first
    }

    /// Two projects on each of the last three days, ten answers a minute
    /// apart in a session on a branch, oldest first.
    private static func records(before now: Date) -> [TokenUsageRecord] {
        var records: [TokenUsageRecord] = []
        let projects: [String] = ["claude-ring", "shop-app"]
        for day in (0..<3).reversed() {
            for (index, project) in projects.enumerated() {
                let start: Date = now.addingTimeInterval(Double(-day * 86_400 - 4 * 3_600 + index * 3_600))
                for minute in 0..<10 {
                    let counts = TokenCounts(input: 600, output: 3_000, cacheWrite5m: 9_000, cacheRead: 250_000)
                    records.append(TokenUsageRecord(
                        date: start.addingTimeInterval(Double(minute * 60)), model: "claude-opus-5-5", counts: counts, cost: 0.8,
                        sessionID: "\(day)-\(project)", projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)",
                        gitBranch: "main"
                    ))
                }
            }
        }
        return records
    }
}

/// Cards with a line each, one below the other as in the window.
private struct CardStack: View {
    let cards: [StatisticsCardID]

    var body: some View {
        VStack(spacing: 16) {
            ForEach(cards) { card in
                StatisticsCard(card) {
                    Text(verbatim: "1.618,62 $")
                }
            }
        }
        .frame(width: 400)
    }
}

/// Keeps the proxy of a scroll view, which the window hands to the menu.
@MainActor
private final class ScrollReader {
    var proxy: ScrollViewProxy?
}

/// Answers every request without incidents and counts the requests.
private final class StatusPage: Sendable {
    private let count = Mutex(0)

    var requests: Int { count.withLock { $0 } }

    func answer() -> [IncidentHistory.Incident] {
        count.withLock { $0 += 1 }
        return []
    }
}
