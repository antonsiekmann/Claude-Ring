import Foundation
import Testing
@testable import ClaudeRing

/// What the Shortcuts actions answer, from the data the app has.
struct UsageReportTests {
    /// 2026-11-30, 00:53:20 UTC.
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func snapshot(session: UsageWindowInfo?, weekly: UsageWindowInfo?) -> UsageSnapshot {
        UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil)
    }

    @Test func `Sums up session and week in a few sentences`() {
        let weeklyReset = now.addingTimeInterval(300_000)
        let fetched = now.addingTimeInterval(-120)
        let report = UsageReport(
            snapshot: snapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 13.4, resetsAt: now.addingTimeInterval(8_040)),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: weeklyReset)
            ),
            updatedAt: fetched, showsUsed: false, now: now
        )

        let expected = [
            "Sitzung: 87 % übrig.",
            "Reset in 2 Stunden und 14 Minuten.",
            "Woche: 36 % übrig.",
            "Reset \(weeklyReset.formatted(.dateTime.weekday(.wide).hour().minute())).",
            "Stand \(fetched.formatted(date: .omitted, time: .shortened)).",
        ]
        #expect(report.summary == expected.joined(separator: " "))
    }

    @Test func `Gives every value on its own`() {
        let sessionReset = now.addingTimeInterval(8_040)
        let report = UsageReport(
            snapshot: snapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 12.5, resetsAt: sessionReset),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: nil)
            ),
            updatedAt: now, showsUsed: false, now: now
        )

        // Rounded each on its own, like the popover shows them.
        #expect(report.sessionUsedPercent == 13)
        #expect(report.sessionRemainingPercent == 88)
        #expect(report.sessionResetsAt == sessionReset)
        #expect(report.weeklyUsedPercent == 64)
        #expect(report.weeklyRemainingPercent == 36)
        #expect(report.weeklyResetsAt == nil)
        #expect(report.updatedAt == now)
    }

    @Test func `Speaks of the used share like the menu bar set to it`() {
        let report = UsageReport(
            snapshot: snapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 96, resetsAt: now.addingTimeInterval(30)),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 40, resetsAt: nil)
            ),
            updatedAt: nil, showsUsed: true, now: now
        )

        #expect(report.summary == "Sitzung: 96 % genutzt. Reset gleich. Woche: 40 % genutzt.")
    }

    @Test func `Names the day of data from before today`() {
        let fetched = now.addingTimeInterval(-2 * 86_400)
        let report = UsageReport(
            snapshot: snapshot(session: nil, weekly: UsageWindowInfo(id: "weekly", usedPercent: 10, resetsAt: nil)),
            updatedAt: fetched, showsUsed: false, now: now
        )

        let day = fetched.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        #expect(report.summary.hasSuffix("Stand \(day)."))
    }

    @Test func `Leaves out what the data lacks`() {
        let report = UsageReport(
            snapshot: snapshot(session: nil, weekly: UsageWindowInfo(id: "weekly", usedPercent: 10, resetsAt: nil)),
            updatedAt: nil, showsUsed: false, now: now
        )

        #expect(report.summary == "Woche: 90 % übrig.")
        #expect(report.sessionUsedPercent == nil)
        #expect(report.sessionRemainingPercent == nil)
    }
}

struct CostReportTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    @Test func `Sums up the cost and tokens of a period`() {
        let records = [
            TokenUsageRecord(date: now, model: "claude-opus-5-5", counts: TokenCounts(input: 200_000, output: 1_000_000, cacheRead: 2_000_000), cost: 10.5),
            TokenUsageRecord(date: now, model: "claude-fable-5-2", counts: TokenCounts(output: 100_000), cost: 1.84),
        ]

        let today = CostReport(totals: TokenUsageTotals(records: records), period: .today)
        let month = CostReport(totals: TokenUsageTotals(records: records), period: .thirtyDays)

        #expect(today.cost == 12.34)
        #expect(today.tokens == 3_300_000)
        #expect(today.summary == "Claude Code heute: 12,34\u{00A0}$ zu API-Listenpreisen, 3,3\u{00A0}Mio. Tokens.")
        #expect(month.summary.hasPrefix("Claude Code in den letzten 30 Tagen: 12,34\u{00A0}$"))
    }

    @Test func `Reports nothing used as zero`() {
        let report = CostReport(totals: TokenUsageTotals(records: []), period: .sevenDays)

        #expect(report.cost == 0)
        #expect(report.tokens == 0)
        #expect(report.summary == "Claude Code in den letzten 7 Tagen: 0,00\u{00A0}$ zu API-Listenpreisen, 0 Tokens.")
    }

    @Test func `Covers the same spans as the token card`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!

        #expect(CostPeriod.today.start(now: now, calendar: calendar) == now.addingTimeInterval(-(53 * 60 + 20)))
        #expect(CostPeriod.sevenDays.start(now: now) == now.addingTimeInterval(-7 * 86_400))
        #expect(CostPeriod.thirtyDays.start(now: now) == now.addingTimeInterval(-30 * 86_400))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let monthStart = utc.dateInterval(of: .month, for: now)?.start
        #expect(CostPeriod.thisMonth.start(now: now, calendar: utc) == monthStart)
        #expect(CostReport(totals: TokenUsageTotals(records: []), period: .thisMonth).summary.hasPrefix("Claude Code diesen Monat: "))
    }
}

/// The values Shortcuts shows one by one.
struct IntentEntityTests {
    @Test func `Hands every usage value to Shortcuts`() {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let report = UsageReport(
            snapshot: UsageSnapshot(
                session: UsageWindowInfo(id: "session", usedPercent: 13, resetsAt: now.addingTimeInterval(600)),
                weekly: UsageWindowInfo(id: "weekly", usedPercent: 64, resetsAt: nil),
                scopedWeekly: [], breakdown: [], planName: nil
            ),
            updatedAt: now, showsUsed: false, now: now
        )

        let entity = ClaudeUsageEntity(report)

        #expect(entity.sessionUsedPercent == 13)
        #expect(entity.sessionRemainingPercent == 87)
        #expect(entity.sessionResetsAt == now.addingTimeInterval(600))
        #expect(entity.weeklyUsedPercent == 64)
        #expect(entity.weeklyRemainingPercent == 36)
        #expect(entity.weeklyResetsAt == nil)
        #expect(entity.updatedAt == now)
        #expect(entity.summary == report.summary)
    }

    @Test func `Hands cost and tokens to Shortcuts`() {
        let report = CostReport(
            totals: TokenUsageTotals(records: [
                TokenUsageRecord(date: .now, model: "claude-opus-5-5", counts: TokenCounts(output: 5_000), cost: 0.1),
            ]),
            period: .today
        )

        let entity = ClaudeCodeCostEntity(report)

        #expect(entity.cost == 0.1)
        #expect(entity.tokens == 5_000)
        #expect(entity.summary == report.summary)
    }
}
