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
        #expect(ledger.coveredSinceDate(calendar: berlin) == day(11, 2, hour: 0))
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
        let months = ledger.months(now: day(12, 1, hour: 18), calendar: berlin)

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

        let limit = CostLedger.key(for: now.addingTimeInterval(-Double(CostLedger.keptDays) * 86_400), calendar: berlin)
        #expect(ledger.days.keys.allSatisfy { $0 >= limit })
        #expect(ledger.days["2026-11-29"]?.cost == 2)
        #expect(ledger.days.values.reduce(0) { $0 + $1.cost } == 2)
    }

    @Test func `Remembers the days across launches`() {
        let file = folder.url.appending(path: "daily-costs.json")
        CostLedger(fileURL: file).update(from: [record(day(11, 2), cost: 4)], coveredSince: day(11, 1), now: day(11, 3), calendar: berlin)

        let again = CostLedger(fileURL: file)

        #expect(again.days == ["2026-11-02": .init(cost: 4, tokens: 1_000), "2026-11-03": .init(cost: 0, tokens: 0)])
    }

    @Test func `Shows a gap between scans as an incomplete month`() {
        let ledger = CostLedger(fileURL: nil)
        // Scans on 10 Dec and 20 Feb only: most of December and January were never seen.
        ledger.update(from: [record(day(12, 5), cost: 5)], coveredSince: day(11, 10), now: day(12, 10), calendar: berlin)
        ledger.update(from: [record(day(2, 1).addingTimeInterval(365 * 86_400), cost: 7)],
                      coveredSince: day(1, 20).addingTimeInterval(365 * 86_400), now: day(2, 20).addingTimeInterval(365 * 86_400),
                      calendar: berlin)

        let months = ledger.months(now: day(2, 20).addingTimeInterval(365 * 86_400), calendar: berlin)
        let december = months.first { berlin.component(.month, from: $0.start) == 12 }
        let january = months.first { berlin.component(.month, from: $0.start) == 1 }

        #expect(december?.isComplete == false)
        #expect(january?.isComplete == false)
    }

    /// „Gesammelte Daten löschen“ in the general settings. The hook script
    /// lives in the same folder and must stay.
    @Test func `Forgets every day on request and deletes only its file`() throws {
        let file = folder.url.appending(path: "daily-costs.json")
        let script = folder.url.appending(path: "claude-ring-hook.sh")
        try Data("#!/bin/sh\n".utf8).write(to: script)
        let ledger = CostLedger(fileURL: file)
        ledger.update(from: [record(day(11, 2), cost: 4)], coveredSince: day(11, 1), now: day(11, 3), calendar: berlin)
        #expect(FileManager.default.fileExists(atPath: file.path))

        ledger.removeAll()

        #expect(ledger.days.isEmpty)
        #expect(ledger.months(now: day(11, 3), calendar: berlin).isEmpty)
        #expect(ledger.coveredSinceDate(calendar: berlin) == nil)
        #expect(FileManager.default.fileExists(atPath: script.path))
        #expect(CostLedger(fileURL: file).days.isEmpty)
        // Again, without a file: nothing to do.
        ledger.removeAll()
        #expect(ledger.days.isEmpty)
    }

    @Test func `Collects only the days after forgetting`() {
        let file = folder.url.appending(path: "daily-costs.json")
        let ledger = CostLedger(fileURL: file)
        ledger.update(from: [record(day(11, 2), cost: 8)], coveredSince: day(11, 1), now: day(11, 3), calendar: berlin)
        ledger.removeAll(now: day(11, 3, hour: 12))

        // The transcripts still hold 2 and 3 Nov, but the days were deleted on 3 Nov.
        let again = [record(day(11, 2), cost: 3), record(day(11, 3, hour: 14), cost: 1)]
        ledger.update(from: again, coveredSince: day(11, 1), now: day(11, 3, hour: 15), calendar: berlin)
        #expect(ledger.days.isEmpty)

        // From the next day on, days count again, also after a relaunch.
        ledger.update(from: again + [record(day(11, 4), cost: 2)], coveredSince: day(11, 1), now: day(11, 4, hour: 15),
                      calendar: berlin)
        #expect(ledger.days == ["2026-11-04": .init(cost: 2, tokens: 1_000)])
        #expect(CostLedger(fileURL: file).days == ledger.days)
        let relaunched = CostLedger(fileURL: file)
        relaunched.update(from: again, coveredSince: day(11, 1), now: day(11, 4, hour: 16), calendar: berlin)
        #expect(relaunched.days["2026-11-02"] == nil)
    }

    @Test func `Counts the days anew after a change of time zone`() {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let ledger = CostLedger(fileURL: nil)
        // 01:00 in Berlin on 3 Nov is 19:00 in New York on 2 Nov.
        let evening = [record(day(11, 3, hour: 1), cost: 6)]

        ledger.update(from: evening, coveredSince: day(10, 20), now: day(11, 3, hour: 12), calendar: berlin)
        ledger.update(from: evening, coveredSince: day(10, 20), now: day(11, 3, hour: 12), calendar: newYork)

        #expect(ledger.days.values.reduce(0) { $0 + $1.cost } == 6)
        #expect(ledger.days["2026-11-02"]?.cost == 6)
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
        let text = MonthlyDigest.text(for: summary, calendar: berlin)
        #expect(text.title == "November mit Claude Code")
        #expect(text.body.contains("zu API-Preisen"))
        #expect(text.body.hasSuffix("das 18-Fache deines Abos"))
    }

    @Test func `Leaves out a month it doesn't know from its start`() {
        let partial = ledger(coveredSince: day(11, 2))

        #expect(MonthlyDigest.endedMonth(in: partial, monthlyPrice: 100, now: day(12, 1), calendar: berlin, defaults: store.defaults) == nil)
    }

    @Test func `Comes only in the first week of the month`() {
        #expect(MonthlyDigest.endedMonth(in: ledger(coveredSince: day(10, 20)), monthlyPrice: 100, now: day(12, 9), calendar: berlin,
                                         defaults: store.defaults) == nil)
    }

    @Test func `Waits while it can't go out, without using it up`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let delivered = Delivered()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { .authorized },
                                     deliver: { delivered.requests.append($0) })
        await notifier.refreshAuthorization()
        let full = ledger(coveredSince: day(10, 20))
        let morning = day(12, 1, hour: 7)

        notifier.checkMonthlyDigest(ledger: full, monthlyPrice: 100, now: morning, calendar: berlin)
        settings.notifiesMonthlyDigest = true
        settings.notificationsPausedUntil = day(12, 1, hour: 8)
        notifier.checkMonthlyDigest(ledger: full, monthlyPrice: 100, now: morning, calendar: berlin)
        #expect(delivered.requests.isEmpty)

        // The pause is over. (Sending checks it against the real clock, so it's lifted here.)
        settings.notificationsPausedUntil = nil
        notifier.checkMonthlyDigest(ledger: full, monthlyPrice: 100, now: day(12, 1, hour: 9), calendar: berlin)
        notifier.checkMonthlyDigest(ledger: full, monthlyPrice: 100, now: day(12, 1, hour: 10), calendar: berlin)
        #expect(delivered.requests.map(\.identifier) == [MonthlyDigest.notificationID])
    }

    @Test func `Reads the transcripts for summaries only with notifications on`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.showsTokenUsage = false
        settings.notifiesMonthlyDigest = true
        settings.notificationsEnabled = false
        #expect(!settings.readsTokenUsage)
        settings.notificationsEnabled = true
        #expect(settings.readsTokenUsage)
    }

    private final class Delivered {
        var requests: [UNNotificationRequest] = []
    }
}
