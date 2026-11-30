import Foundation
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

private var berlin: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}

/// Midday in Berlin on a day of 2026.
private func day(_ month: Int, _ day: Int, hour: Int = 12) -> Date {
    berlin.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
}

private func record(_ date: Date, cost: Double, tokens: Int = 1_000) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: .init(output: tokens), cost: cost)
}

@MainActor
struct CostLedgerTests {
    private let folder = TemporaryFolder("cost-ledger")

    @Test func `Keeps the days a scan covers in full`() {
        let ledger = CostLedger(fileURL: nil)
        let records = [
            record(day(11, 1, hour: 6), cost: 50),   // the day the scan begins on: partly there
            record(day(11, 2), cost: 3), record(day(11, 2, hour: 20), cost: 2),
            record(day(11, 3), cost: 4, tokens: 500),
        ]

        ledger.update(from: records, coveredSince: day(11, 1, hour: 5), now: day(11, 3, hour: 23), calendar: berlin)

        #expect(ledger.days == ["2026-11-02": .init(cost: 5, tokens: 2_000), "2026-11-03": .init(cost: 4, tokens: 500)])
        #expect(ledger.coveredSince == "2026-11-02")
    }

    @Test func `Keeps a day's highest value when transcripts are gone`() {
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: [record(day(11, 2), cost: 8)], coveredSince: day(11, 1), now: day(11, 3), calendar: berlin)

        // Later, part of the day's transcripts were deleted; and today grows.
        ledger.update(from: [record(day(11, 2), cost: 3), record(day(11, 3), cost: 1)], coveredSince: day(11, 1),
                      now: day(11, 3, hour: 13), calendar: berlin)
        ledger.update(from: [record(day(11, 2), cost: 3), record(day(11, 3), cost: 1), record(day(11, 3, hour: 14), cost: 2)],
                      coveredSince: day(11, 1), now: day(11, 3, hour: 15), calendar: berlin)

        #expect(ledger.days["2026-11-02"]?.cost == 8)
        #expect(ledger.days["2026-11-03"]?.cost == 3)
    }

    @Test func `Sums months and knows which are complete`() {
        let ledger = CostLedger(fileURL: nil)
        let records = [record(day(10, 20), cost: 10), record(day(11, 5), cost: 30), record(day(11, 20), cost: 12), record(day(12, 1), cost: 2)]

        ledger.update(from: records, coveredSince: day(10, 18), now: day(12, 1, hour: 18), calendar: berlin)
        let months = ledger.months(calendar: berlin)

        #expect(months.map(\.cost) == [2, 42, 10])
        #expect(months.map(\.isComplete) == [true, true, false])
        #expect(months.first?.start == berlin.date(from: DateComponents(year: 2026, month: 12, day: 1)))
    }

    @Test func `Forgets what is older than a year and a month`() {
        let ledger = CostLedger(fileURL: nil)
        let now = day(11, 30)
        let old = now.addingTimeInterval(-Double(CostLedger.keptDays + 5) * 86_400)

        ledger.update(from: [record(old, cost: 1), record(day(11, 29), cost: 2)], coveredSince: old.addingTimeInterval(-86_400 * 2),
                      now: now, calendar: berlin)

        #expect(ledger.days.keys.sorted() == ["2026-11-29"])
    }

    @Test func `Remembers the days across launches`() {
        let file = folder.url.appending(path: "daily-costs.json")
        CostLedger(fileURL: file).update(from: [record(day(11, 2), cost: 4)], coveredSince: day(11, 1), now: day(11, 3), calendar: berlin)

        let again = CostLedger(fileURL: file)

        #expect(again.days == ["2026-11-02": .init(cost: 4, tokens: 1_000)])
        #expect(again.coveredSince == "2026-11-02")
    }
}

@MainActor
struct MonthlyDigestTests {
    private let store = TestDefaults()

    private func ledger(coveredSince: Date) -> CostLedger {
        let ledger = CostLedger(fileURL: nil)
        ledger.update(from: [record(day(11, 3), cost: 1_000, tokens: 2_000_000), record(day(11, 28), cost: 840, tokens: 300_000)],
                      coveredSince: coveredSince, now: day(12, 1), calendar: berlin)
        return ledger
    }

    @Test func `Sums up the month before once, next to the subscription`() throws {
        let full = ledger(coveredSince: day(10, 20))

        let summary = try #require(MonthlyDigest.endedMonth(in: full, monthlyPrice: 100, now: day(12, 1), calendar: berlin,
                                                            defaults: store.defaults))

        #expect(summary.cost == 1_840)
        #expect(summary.multiple == 18.4)
        #expect(MonthlyDigest.endedMonth(in: full, monthlyPrice: 100, now: day(12, 2), calendar: berlin, defaults: store.defaults) == nil)
        let text = MonthlyDigest.text(for: summary)
        #expect(text.title == "November mit Claude Code")
        #expect(text.body.contains("zu API-Preisen"))
        #expect(text.body.hasSuffix("das 18-Fache deines Abos"))
    }

    @Test func `Leaves out a month it doesn't know from its start`() {
        let partial = ledger(coveredSince: day(11, 2))

        #expect(MonthlyDigest.endedMonth(in: partial, monthlyPrice: 100, now: day(12, 1), calendar: berlin, defaults: store.defaults) == nil)
    }

    @Test func `The notifier sends it only when asked to`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let delivered = Delivered()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { delivered.requests.append($0) })
        await notifier.refreshAuthorization()
        let summary = MonthlyDigest.Summary(month: day(11, 1, hour: 0), cost: 1_840, tokens: 2_300_000, multiple: nil)

        notifier.announceMonthlyDigest(summary)
        #expect(delivered.requests.isEmpty)
        settings.notifiesMonthlyDigest = true
        notifier.announceMonthlyDigest(summary)

        #expect(delivered.requests.map(\.identifier) == [MonthlyDigest.notificationID])
        #expect(settings.readsTokenUsage)
    }

    private final class Delivered {
        var requests: [UNNotificationRequest] = []
    }
}
