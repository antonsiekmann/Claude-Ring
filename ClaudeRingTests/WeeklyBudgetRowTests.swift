import Foundation
import Testing
@testable import ClaudeRing

/// Times in Berlin; 1 December 2026 is a Tuesday.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func date(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
}

private func answer(_ date: Date, cost: Double) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: cost,
                     sessionID: "main", projectKey: "-Users-me-shop")
}

private func snapshot(weekly: UsageWindowInfo?) -> UsageSnapshot {
    UsageSnapshot(session: nil, weekly: weekly, scopedWeekly: [], breakdown: [], planName: "Max")
}

/// The token card's "Wochenbudget" bar counts the week the weekly budget's
/// notification checks, which isn't always the week's row.
@MainActor
struct WeeklyBudgetRowTests {
    /// The weekly limit started over at 10:00.
    private let reset: Date = Berlin.date(day: 1, hour: 10)
    private let now: Date = Berlin.date(day: 1, hour: 10, minute: 20)

    /// 240 dollars in the week that ended, 3 in the new one.
    private func store() -> TokenUsageStore {
        var records: [TokenUsageRecord] = []
        records.append(answer(reset.addingTimeInterval(-6 * 86_400), cost: 60))
        records.append(answer(reset.addingTimeInterval(-3 * 86_400), cost: 80))
        records.append(answer(reset.addingTimeInterval(-3_600), cost: 100))
        records.append(answer(reset.addingTimeInterval(600), cost: 3))
        let store = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        store.showPreview(records: records)
        return store
    }

    /// A new week reads without a reset time until it is used, so the week's
    /// row falls back to the last 7 days, mostly the week before.
    @Test func `Counts the new week after a reset, also before the week is used`() throws {
        let tokens = store()
        let unused = UsageWindowInfo(id: "weekly", usedPercent: 0, resetsAt: nil)
        let windows: [TokenUsageWindow] = tokens.windows(for: snapshot(weekly: unused), now: now, calendar: Berlin.calendar)
        let row = try #require(windows.first { $0.id == .sevenDays })

        let cost: Double? = TokenUsageCard.weeklyBudgetCost(tokens, weeklyReset: nil, lastReset: reset, now: now)

        #expect(row.totals.cost == 243)
        #expect(cost == 3)
        // What the notification counts at the same time.
        let week = try #require(WeeklyBudgetAlert.checkedWeek(weeklyReset: nil, lastReset: reset, now: now))
        #expect(cost == tokens.totals(since: week.start).cost)
    }

    @Test func `Counts the limit's week like the week's row while its reset lies ahead`() throws {
        let tokens = store()
        let next: Date = reset.addingTimeInterval(7 * 86_400)
        let used = UsageWindowInfo(id: "weekly", usedPercent: 1, resetsAt: next)
        let windows: [TokenUsageWindow] = tokens.windows(for: snapshot(weekly: used), now: now, calendar: Berlin.calendar)
        let row = try #require(windows.first { $0.id == .week })

        let cost: Double? = TokenUsageCard.weeklyBudgetCost(tokens, weeklyReset: next, lastReset: next, now: now)

        #expect(row.totals.cost == 3)
        #expect(cost == row.totals.cost)
    }

    /// Started over early with the new week still unused, so the reset seen
    /// last lies ahead: the week before it would be the one that ended.
    @Test func `Leaves the bar out while the weekly budget's notification waits`() {
        let ahead: Date = now.addingTimeInterval(2 * 86_400)

        #expect(TokenUsageCard.weeklyBudgetCost(store(), weeklyReset: nil, lastReset: ahead, now: now) == nil)
    }

    @Test func `Counts the last 7 days like their row when no weekly reset was ever seen`() throws {
        let tokens = store()
        let windows: [TokenUsageWindow] = tokens.windows(for: nil, now: now, calendar: Berlin.calendar)
        let row = try #require(windows.first { $0.id == .sevenDays })

        let cost: Double? = TokenUsageCard.weeklyBudgetCost(tokens, weeklyReset: nil, lastReset: nil, now: now)

        #expect(cost == row.totals.cost)
    }
}
