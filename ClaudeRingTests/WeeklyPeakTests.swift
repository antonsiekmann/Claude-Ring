import Foundation
import Testing
@testable import ClaudeRing

/// Weeks of the weekly limit that reset on Fridays at 10:00 in Berlin.
private enum Weeks {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// Friday, 27 November 2026, 10:00: the end of the last complete week.
    static let end: Date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 10))!

    /// Tuesday, 1 December 2026, 15:00, in the week that ends on Friday the 4th.
    static let now: Date = end.addingTimeInterval(4 * 86_400 + 5 * 3_600)

    /// The end of the week `offset` weeks after the last complete one.
    static func end(_ offset: Int) -> Date {
        end.addingTimeInterval(Double(offset) * 7 * 86_400)
    }
}

/// A weekly reading at `date`, of the week that resets at `reset`.
private func reading(_ date: Date, _ used: Double, resetsAt reset: Date?) -> UsageSample {
    UsageSample(date: date, session: nil, weekly: .init(usedPercent: used, resetsAt: reset))
}

private func snapshot(weekly used: Double, resetsAt reset: Date?) -> UsageSnapshot {
    UsageSnapshot(session: nil, weekly: UsageWindowInfo(id: "weekly", usedPercent: used, resetsAt: reset),
                  scopedWeekly: [], breakdown: [], planName: nil)
}

/// A week the store kept, `offset` weeks after the last complete one.
private func week(_ offset: Int, _ peak: Double, plan: String? = nil) -> WeeklyPeakStore.Week {
    WeeklyPeakStore.Week(end: Weeks.end(offset), peak: peak, planName: plan)
}

@MainActor
struct WeeklyPeakStoreTests {
    private let folder = TemporaryFolder("weekly-peaks")
    private let store = TestDefaults()

    private var file: URL { folder.url.appending(path: "weekly-peaks.json") }

    /// The last complete week: 40 % three days before its reset, 87.4 % an
    /// hour before with the reset a few seconds off, then the next week's
    /// first reading.
    private static let samples: [UsageSample] = [
        reading(Weeks.end.addingTimeInterval(-3 * 86_400), 40, resetsAt: Weeks.end),
        reading(Weeks.end.addingTimeInterval(-3_600), 87.4, resetsAt: Weeks.end.addingTimeInterval(2)),
        reading(Weeks.end.addingTimeInterval(1_800), 3, resetsAt: Weeks.end(1)),
    ]

    @Test func `Records a week once its reset has passed`() {
        let peaks = WeeklyPeakStore(fileURL: nil)
        peaks.recordEndedWeeks(in: Array(Self.samples.prefix(2)), planName: "Max 5x", now: Weeks.end.addingTimeInterval(-60))
        #expect(peaks.weeks.isEmpty)

        peaks.recordEndedWeeks(in: Self.samples, planName: "Max 5x", now: Weeks.end.addingTimeInterval(3_600))

        #expect(peaks.weeks == [WeeklyPeakStore.Week(end: Weeks.end, peak: 87.4, planName: "Max 5x", lastReading: Weeks.end.addingTimeInterval(-3_600))])
        #expect(peaks.weeks.first?.reachedLimit == false)
    }

    @Test func `Records each week once, with its highest value`() {
        let peaks = WeeklyPeakStore(fileURL: file)
        peaks.recordEndedWeeks(in: Self.samples, planName: "Max 5x", now: Weeks.end.addingTimeInterval(3_600))
        // At every later reading of the new week.
        let later: [UsageSample] = Self.samples + [reading(Weeks.end.addingTimeInterval(7_200), 4, resetsAt: Weeks.end(1))]
        peaks.recordEndedWeeks(in: later, planName: "Max 5x", now: Weeks.end.addingTimeInterval(7_200))
        // A reading of the same week with its reset a few seconds before.
        let off: [UsageSample] = [reading(Weeks.end.addingTimeInterval(-60), 91, resetsAt: Weeks.end.addingTimeInterval(-3))]
        peaks.recordEndedWeeks(in: off, planName: "Max 5x", now: Weeks.end.addingTimeInterval(7_200))
        let latest: Date = Weeks.end.addingTimeInterval(-60)
        #expect(peaks.weeks == [WeeklyPeakStore.Week(end: Weeks.end, peak: 91, planName: "Max 5x", lastReading: latest)])

        // After a relaunch, under another plan: still the same week.
        let relaunched = WeeklyPeakStore(fileURL: file)
        relaunched.recordEndedWeeks(in: Self.samples, planName: "Max 20x", now: Weeks.end.addingTimeInterval(86_400))

        #expect(relaunched.weeks == [WeeklyPeakStore.Week(end: Weeks.end, peak: 91, planName: "Max 5x", lastReading: latest)])
    }

    @Test func `Records a week that ended while Claude Ring wasn't running`() {
        // Readings every hour until two days before the reset; then the Mac stayed off.
        let history = UsageHistory(defaults: store.defaults)
        let stop: Date = Weeks.end.addingTimeInterval(-2 * 86_400)
        var date: Date = Weeks.end.addingTimeInterval(-5 * 86_400)
        var used: Double = 30
        var highest: Double = 0
        while date <= stop {
            history.record(snapshot(weekly: used, resetsAt: Weeks.end), at: date)
            highest = used
            used += 0.5
            date.addTimeInterval(3_600)
        }
        let peaks = WeeklyPeakStore(fileURL: file)
        peaks.recordEndedWeeks(in: history.samples, planName: "Pro", now: stop)
        #expect(peaks.weeks.isEmpty)

        // Launched again three days after the reset, before the first new reading.
        let launch: Date = Weeks.end.addingTimeInterval(3 * 86_400)
        let relaunchedHistory = UsageHistory(defaults: store.defaults)
        let relaunched = WeeklyPeakStore(fileURL: file)
        relaunched.recordEndedWeeks(in: relaunchedHistory.samples, planName: "Pro", now: launch)
        #expect(relaunched.weeks == [WeeklyPeakStore.Week(end: Weeks.end, peak: highest, planName: "Pro", lastReading: stop)])
        // Seen until two days before its reset: its peak is only what it reached at least.
        #expect(relaunched.weeks.first?.isSeenToTheEnd == false)

        // The new week's first reading leaves it as it is.
        relaunchedHistory.record(snapshot(weekly: 2, resetsAt: Weeks.end(1)), at: launch.addingTimeInterval(60))
        relaunched.recordEndedWeeks(in: relaunchedHistory.samples, planName: "Pro", now: launch.addingTimeInterval(60))
        #expect(WeeklyPeakStore(fileURL: file).weeks == [WeeklyPeakStore.Week(end: Weeks.end, peak: highest, planName: "Pro", lastReading: stop)])
    }

    /// „Gesammelte Daten löschen“ in the general settings. The hook script
    /// lives in the same folder and must stay.
    @Test func `Forgets every week on request and deletes only its file`() throws {
        let script = folder.url.appending(path: "claude-ring-hook.sh")
        try Data("#!/bin/sh\n".utf8).write(to: script)
        let peaks = WeeklyPeakStore(fileURL: file)
        peaks.recordEndedWeeks(in: Self.samples, planName: nil, now: Weeks.end.addingTimeInterval(3_600))
        #expect(FileManager.default.fileExists(atPath: file.path))

        peaks.removeAll()

        #expect(peaks.weeks.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: script.path))
        #expect(WeeklyPeakStore(fileURL: file).weeks.isEmpty)
        // Again, without a file: nothing to do.
        peaks.removeAll()
        #expect(peaks.weeks.isEmpty)
    }

    @Test func `Starts empty with a broken file and replaces it`() throws {
        try Data(#"{"weeks": [{"end": "#.utf8).write(to: file)
        let peaks = WeeklyPeakStore(fileURL: file)
        #expect(peaks.weeks.isEmpty)

        peaks.recordEndedWeeks(in: Self.samples, planName: "Max 20x", now: Weeks.end.addingTimeInterval(3_600))

        let lastReading: Date = Weeks.end.addingTimeInterval(-3_600)
        #expect(WeeklyPeakStore(fileURL: file).weeks == [WeeklyPeakStore.Week(end: Weeks.end, peak: 87.4, planName: "Max 20x", lastReading: lastReading)])
    }

    @Test func `Starts empty without a file and creates none before a week ends`() {
        let peaks = WeeklyPeakStore(fileURL: file)
        peaks.recordEndedWeeks(in: Array(Self.samples.prefix(2)), planName: nil, now: Weeks.end.addingTimeInterval(-60))

        #expect(peaks.weeks.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func `Forgets weeks older than a year`() {
        let peaks = WeeklyPeakStore(fileURL: nil)
        let old: Date = Weeks.end(-54)
        let lastYear: Date = Weeks.end(-52)
        peaks.recordEndedWeeks(in: [reading(old.addingTimeInterval(-3_600), 50, resetsAt: old)], planName: nil,
                               now: old.addingTimeInterval(3_600))
        peaks.recordEndedWeeks(in: [reading(lastYear.addingTimeInterval(-3_600), 60, resetsAt: lastYear)], planName: nil,
                               now: lastYear.addingTimeInterval(3_600))
        #expect(peaks.weeks.count == 2)

        peaks.recordEndedWeeks(in: Self.samples, planName: nil, now: Weeks.end.addingTimeInterval(3_600))

        #expect(peaks.weeks.map(\.end) == [lastYear, Weeks.end])
    }

    @Test func `Takes the highest reading of each ended week`() {
        let previous: Date = Weeks.end(-1)
        let samples: [UsageSample] = [
            // A week used up; its readings carry reset times a few seconds apart.
            reading(previous.addingTimeInterval(-2 * 86_400), 70, resetsAt: previous),
            reading(previous.addingTimeInterval(-86_400), 99.6, resetsAt: previous.addingTimeInterval(1)),
            reading(previous.addingTimeInterval(-3_600), 99.6, resetsAt: previous.addingTimeInterval(-1)),
            // A week with a small dip, and a reading without a reset time,
            // which belongs to no week.
            reading(Weeks.end.addingTimeInterval(-5 * 86_400), 20, resetsAt: Weeks.end),
            reading(Weeks.end.addingTimeInterval(-3 * 86_400), 64, resetsAt: Weeks.end),
            reading(Weeks.end.addingTimeInterval(-2 * 86_400), 70, resetsAt: nil),
            reading(Weeks.end.addingTimeInterval(-3_600), 63.8, resetsAt: Weeks.end),
            // The running week.
            reading(Weeks.end.addingTimeInterval(86_400), 12, resetsAt: Weeks.end(1)),
        ]

        let ended: [WeeklyPeakStore.Week] = WeeklyPeakStore.endedWeeks(in: samples, now: Weeks.now)

        #expect(ended.map(\.end) == [previous.addingTimeInterval(-1), Weeks.end])
        #expect(ended.map(\.peak) == [99.6, 64])
        #expect(ended.map(\.reachedLimit) == [true, false])
        #expect(WeeklyPeakStore.runningWeek(in: samples, now: Weeks.now) == WeeklyPeakStore.Week(end: Weeks.end(1), peak: 12))
    }

    /// Upgraded from Pro to Max 5x on Tuesday: that week's readings were
    /// measured against two limits, the next week's against one.
    @Test func `Marks a week with a change of plan and keeps the plan of its days`() {
        let peaks = WeeklyPeakStore(fileURL: nil)
        peaks.notePlan("Pro", now: Weeks.end.addingTimeInterval(-10 * 86_400))
        peaks.notePlan("Max 5x", now: Weeks.end.addingTimeInterval(-3 * 86_400))
        let lastWeek: [UsageSample] = [
            reading(Weeks.end.addingTimeInterval(-4 * 86_400), 100, resetsAt: Weeks.end),
            reading(Weeks.end.addingTimeInterval(-3_600), 21, resetsAt: Weeks.end),
        ]
        let nextWeek: [UsageSample] = [reading(Weeks.end(1).addingTimeInterval(-3_600), 30, resetsAt: Weeks.end(1))]

        peaks.recordEndedWeeks(in: lastWeek + nextWeek, planName: "Max 5x", now: Weeks.end(1).addingTimeInterval(60))

        #expect(peaks.weeks.map(\.hasMixedPlans) == [true, false])
        #expect(peaks.weeks.map(\.planName) == ["Pro", "Max 5x"])
    }

    @Test func `Keeps when a week's last reading was taken`() {
        let peaks = WeeklyPeakStore(fileURL: nil)
        // Seen up to an hour before its reset, and the next week up to two days before.
        let samples: [UsageSample] = [
            reading(Weeks.end.addingTimeInterval(-3_600), 30, resetsAt: Weeks.end),
            reading(Weeks.end(1).addingTimeInterval(-2 * 86_400), 21, resetsAt: Weeks.end(1)),
        ]

        peaks.recordEndedWeeks(in: samples, planName: "Max 20x", now: Weeks.end(1).addingTimeInterval(60))

        #expect(peaks.weeks.map(\.isSeenToTheEnd) == [true, false])
        #expect(peaks.weeks.first?.lastReading == Weeks.end.addingTimeInterval(-3_600))
    }

    @Test func `Notes a plan only when it changes`() {
        let peaks = WeeklyPeakStore(fileURL: nil)
        peaks.notePlan("Max 5x", now: Weeks.end)
        peaks.notePlan("Max 5x", now: Weeks.end.addingTimeInterval(60))
        peaks.notePlan(nil, now: Weeks.end.addingTimeInterval(120))
        // The first plan seen was noted at a launch, not when it began.
        #expect(peaks.currentPlanSince == nil)

        peaks.notePlan("Max 20x", now: Weeks.end.addingTimeInterval(180))

        #expect(peaks.plans.map(\.planName) == ["Max 5x", "Max 20x"])
        #expect(peaks.currentPlanSince == Weeks.end.addingTimeInterval(180))
    }

    @Test func `Keeps the plans in its file and forgets them with the weeks`() {
        let peaks = WeeklyPeakStore(fileURL: file)
        peaks.notePlan("Pro", now: Weeks.end)
        peaks.notePlan("Max 5x", now: Weeks.end.addingTimeInterval(86_400))

        let reloaded = WeeklyPeakStore(fileURL: file)
        #expect(reloaded.plans.map(\.planName) == ["Pro", "Max 5x"])
        reloaded.removeAll()
        #expect(reloaded.plans.isEmpty)
    }

    /// Upgraded on Tuesday: the readings before were measured against the
    /// smaller limit.
    @Test func `Counts the running week from a change of plan`() {
        let samples: [UsageSample] = [
            reading(Weeks.end.addingTimeInterval(86_400), 100, resetsAt: Weeks.end(1)),
            reading(Weeks.now.addingTimeInterval(-3_600), 22, resetsAt: Weeks.end(1)),
        ]
        let change: Date = Weeks.now.addingTimeInterval(-7_200)

        #expect(WeeklyPeakStore.runningWeek(in: samples, now: Weeks.now)?.peak == 100)
        #expect(WeeklyPeakStore.runningWeek(in: samples, now: Weeks.now, planSince: change)?.peak == 22)
    }

    @Test func `Knows the running week only while its reset lies ahead`() {
        let samples: [UsageSample] = [
            reading(Weeks.end.addingTimeInterval(-86_400), 30, resetsAt: Weeks.end),
            reading(Weeks.end.addingTimeInterval(-3_600), 45, resetsAt: Weeks.end),
        ]
        let running = WeeklyPeakStore.runningWeek(in: samples, now: Weeks.end.addingTimeInterval(-1_800))
        // Later readings don't count yet.
        let earlier = WeeklyPeakStore.runningWeek(in: samples, now: Weeks.end.addingTimeInterval(-7_200))
        // After the reset, before the next reading.
        let afterReset = WeeklyPeakStore.runningWeek(in: samples, now: Weeks.end.addingTimeInterval(60))
        // A week without use has no reset time yet.
        let unused: [UsageSample] = samples + [reading(Weeks.end.addingTimeInterval(3_600), 0, resetsAt: nil)]

        #expect(running == WeeklyPeakStore.Week(end: Weeks.end, peak: 45))
        #expect(earlier == WeeklyPeakStore.Week(end: Weeks.end, peak: 30))
        #expect(afterReset == nil)
        #expect(WeeklyPeakStore.runningWeek(in: unused, now: Weeks.end.addingTimeInterval(7_200)) == nil)
        #expect(WeeklyPeakStore.runningWeek(in: [], now: Weeks.now) == nil)
    }
}

struct WeeklyLimitPerWeekTests {
    /// The running week so far.
    private static let running: [UsageSample] = [
        reading(Weeks.end.addingTimeInterval(3_600), 2, resetsAt: Weeks.end(1)),
        reading(Weeks.now.addingTimeInterval(-3_600), 31, resetsAt: Weeks.end(1)),
    ]

    @Test func `Shows the recorded weeks oldest first and the running week last`() {
        let recorded: [WeeklyPeakStore.Week] = [week(0, 64), week(-2, 100), week(-1, 40, plan: "Pro")]

        let perWeek = WeeklyLimitPerWeek(recorded: recorded, samples: Self.running, now: Weeks.now)

        #expect(perWeek.weeks.map(\.end) == [Weeks.end(-2), Weeks.end(-1), Weeks.end, Weeks.end(1)])
        #expect(perWeek.weeks.map(\.peak) == [100, 40, 64, 31])
        #expect(perWeek.weeks.map(\.isRunning) == [false, false, false, true])
        #expect(perWeek.weeks.map(\.reachedLimit) == [true, false, false, false])
        #expect(perWeek.weeks.map(\.planName) == [nil, "Pro", nil, nil])
    }

    @Test func `Leaves a place for each week Claude Ring didn't record`() {
        let perWeek = WeeklyLimitPerWeek(recorded: [week(-3, 50), week(0, 64)], samples: Self.running, now: Weeks.now)

        #expect(perWeek.weeks.map(\.end) == [Weeks.end(-3), Weeks.end(-2), Weeks.end(-1), Weeks.end, Weeks.end(1)])
        #expect(perWeek.weeks.map(\.peak) == [50, nil, nil, 64, 31])
        #expect(perWeek.weeks.map(\.isComplete) == [true, false, false, true, false])
    }

    @Test func `Takes the shorter week after an early reset for no gap`() {
        // The limit started over two days early, so the next week ended five days after the one before.
        let early: Date = Weeks.end(-1).addingTimeInterval(5 * 86_400)
        let recorded: [WeeklyPeakStore.Week] = [week(-1, 40), WeeklyPeakStore.Week(end: early, peak: 20)]

        let perWeek = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)

        #expect(perWeek.weeks.map(\.end) == [Weeks.end(-1), early])
    }

    @Test func `Shows the latest twelve weeks at most`() {
        var recorded: [WeeklyPeakStore.Week] = []
        for offset in -20...0 {
            recorded.append(week(offset, Double(50 + offset)))
        }

        let withRunning = WeeklyLimitPerWeek(recorded: recorded, samples: Self.running, now: Weeks.now)
        let without = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)

        #expect(withRunning.weeks.count == 12)
        #expect(withRunning.weeks.first?.end == Weeks.end(-10))
        #expect(withRunning.weeks.last?.isRunning == true)
        #expect(without.weeks.count == 12)
        #expect(without.weeks.first?.end == Weeks.end(-11))
        #expect(without.weeks.last?.end == Weeks.end)
    }

    @Test func `Fills a long gap only up to the limit`() {
        // Claude Ring didn't run for most of a year.
        let perWeek = WeeklyLimitPerWeek(recorded: [week(-40, 70), week(0, 64)], samples: [], now: Weeks.now)
        let peaks: [Double?] = Array(repeating: nil, count: 11) + [64]

        #expect(perWeek.weeks.count == 12)
        #expect(perWeek.weeks.first?.end == Weeks.end(-11))
        #expect(perWeek.weeks.map(\.peak) == peaks)
    }

    @Test func `Has no weeks without any data`() {
        #expect(WeeklyLimitPerWeek(recorded: [], samples: [], now: Weeks.now).weeks.isEmpty)
    }
}

struct WeeklyLimitPlanHintTests {
    /// The complete weeks up to the last one, oldest first, and the running week.
    private static func perWeek(_ peaks: [Double], plan: String? = nil, running: Double? = nil) -> WeeklyLimitPerWeek {
        var recorded: [WeeklyPeakStore.Week] = []
        for (index, peak) in peaks.enumerated() {
            recorded.append(week(index - peaks.count + 1, peak, plan: plan))
        }
        var samples: [UsageSample] = []
        if let running {
            samples.append(reading(Weeks.now.addingTimeInterval(-3_600), running, resetsAt: Weeks.end(1)))
        }
        return WeeklyLimitPerWeek(recorded: recorded, samples: samples, now: Weeks.now)
    }

    @Test func `Suggests Max 5x when every week on Max 20x stayed under 25 percent`() {
        let hint = WeeklyLimitPlanHint(perWeek: Self.perWeek([12, 24.4, 8, 19], running: 60), planName: "Max 20x")

        #expect(hint == .smallerPlanWouldDo(.max5x, highestPercent: 24))
        #expect(hint?.text == "Max 5x hätte in diesen Wochen wohl gereicht: höchstens 24 % deines Wochenlimits")
    }

    @Test func `Doesn't suggest Max 5x once a week on Max 20x reached 25 percent`() {
        // 24.6 % shows as 25 % on its bar.
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([12, 24.6, 8, 19]), planName: "Max 20x") == nil)
    }

    @Test func `Suggests Pro when every week on Max 5x stayed under 20 percent`() {
        let hint = WeeklyLimitPlanHint(perWeek: Self.perWeek([3, 19.4, 11, 7, 15]), planName: "Max 5x")

        #expect(hint == .smallerPlanWouldDo(.pro, highestPercent: 19))
        #expect(hint?.text == "Pro hätte in diesen Wochen wohl gereicht: höchstens 19 % deines Wochenlimits")
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([3, 20, 11, 7]), planName: "Max 5x") == nil)
    }

    @Test func `Suggests Max 5x after the limit on Pro was reached in two weeks`() {
        let hint = WeeklyLimitPlanHint(perWeek: Self.perWeek([100, 64, 99.5, 80, 42, 71]), planName: "Pro")

        #expect(hint == .largerPlanHasMore(.max5x, factor: 5, reached: 2, weeks: 6))
        #expect(hint?.text == "Wochenlimit in 2 der letzten 6 Wochen erreicht; Max 5x hat etwa das 5-Fache")
    }

    @Test func `Suggests Max 20x after the limit on Max 5x was reached in two weeks`() {
        let hint = WeeklyLimitPlanHint(perWeek: Self.perWeek([100, 64, 100, 100, 42]), planName: "Max 5x")

        #expect(hint == .largerPlanHasMore(.max20x, factor: 4, reached: 3, weeks: 5))
        #expect(hint?.text == "Wochenlimit in 3 der letzten 5 Wochen erreicht; Max 20x hat etwa das 4-Fache")
    }

    @Test func `Says nothing after a single week at the limit`() {
        // 99.4 % shows as 99 %: not used up.
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([100, 64, 99.4, 80]), planName: "Pro") == nil)
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([100, 64, 21, 80]), planName: "Max 5x") == nil)
    }

    @Test func `Suggests nothing beyond Max 20x and below Pro`() {
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([100, 100, 100, 100]), planName: "Max 20x") == nil)
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([1, 2, 3, 4]), planName: "Pro") == nil)
    }

    @Test func `Needs four complete weeks`() {
        // Three weeks, a running week at the limit and a week not recorded don't make four.
        let recorded: [WeeklyPeakStore.Week] = [week(-3, 100), week(-1, 100), week(0, 100)]
        let samples: [UsageSample] = [reading(Weeks.now.addingTimeInterval(-3_600), 100, resetsAt: Weeks.end(1))]
        let three = WeeklyLimitPerWeek(recorded: recorded, samples: samples, now: Weeks.now)
        #expect(three.weeks.count == 5)
        #expect(WeeklyLimitPlanHint(perWeek: three, planName: "Pro") == nil)

        let four = WeeklyLimitPerWeek(recorded: recorded + [week(-4, 100)], samples: samples, now: Weeks.now)
        #expect(WeeklyLimitPlanHint(perWeek: four, planName: "Pro") == .largerPlanHasMore(.max5x, factor: 5, reached: 4, weeks: 4))
    }

    @Test(arguments: [nil, "Ultra", "Team", "Enterprise"] as [String?])
    func `Says nothing for other plans`(plan: String?) {
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([1, 2, 3, 4]), planName: plan) == nil)
        #expect(WeeklyLimitPlanHint(perWeek: Self.perWeek([100, 100, 100, 100]), planName: plan) == nil)
    }

    @Test func `Leaves weeks with a change of plan out`() {
        var recorded: [WeeklyPeakStore.Week] = [week(-3, 12, plan: "Max 20x"), week(-2, 18, plan: "Max 20x"), week(-1, 9, plan: "Max 20x")]
        var mixed: WeeklyPeakStore.Week = week(0, 100, plan: "Max 20x")
        mixed.hasMixedPlans = true
        recorded.append(mixed)
        let perWeek = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)
        // Three weeks without a change say too little.
        #expect(WeeklyLimitPlanHint(perWeek: perWeek, planName: "Max 20x") == nil)

        recorded.insert(week(-4, 20, plan: "Max 20x"), at: 0)
        let more = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)

        #expect(WeeklyLimitPlanHint(perWeek: more, planName: "Max 20x") == .smallerPlanWouldDo(.max5x, highestPercent: 20))
    }

    /// The Mac was off from Tuesday until the reset each week: the weeks may
    /// have used more than the 21 % Claude Ring saw.
    @Test func `Doesn't suggest a smaller plan from weeks seen in part`() {
        var recorded: [WeeklyPeakStore.Week] = []
        for offset in -3...0 {
            let end: Date = Weeks.end(offset)
            recorded.append(WeeklyPeakStore.Week(end: end, peak: 21, planName: "Max 20x", lastReading: end.addingTimeInterval(-3 * 86_400)))
        }
        let partly = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)
        #expect(partly.weeks.map(\.isSeenToTheEnd) == [false, false, false, false])
        #expect(WeeklyLimitPlanHint(perWeek: partly, planName: "Max 20x") == nil)

        // A used-up limit is real also when it was seen early.
        var full: [WeeklyPeakStore.Week] = []
        for offset in -3...0 {
            let end: Date = Weeks.end(offset)
            let peak: Double = offset < -1 ? 100 : 40
            full.append(WeeklyPeakStore.Week(end: end, peak: peak, planName: "Pro", lastReading: end.addingTimeInterval(-3 * 86_400)))
        }
        let early = WeeklyLimitPerWeek(recorded: full, samples: [], now: Weeks.now)
        #expect(WeeklyLimitPlanHint(perWeek: early, planName: "Pro") == .largerPlanHasMore(.max5x, factor: 5, reached: 2, weeks: 4))
    }

    /// Four weeks seen to their end, and one whose last days went unseen
    /// at "≥ 22 %": the hint can't say "höchstens 18 %" below that bar.
    @Test func `Needs every week seen to its end for a smaller plan`() {
        var recorded: [WeeklyPeakStore.Week] = []
        for (offset, peak) in [(-4, 10.0), (-3, 12.0), (-2, 15.0), (-1, 18.0)] {
            recorded.append(week(offset, peak, plan: "Max 20x"))
        }
        let unseenEnd: Date = Weeks.end(0)
        recorded.append(WeeklyPeakStore.Week(end: unseenEnd, peak: 22, planName: "Max 20x",
                                             lastReading: unseenEnd.addingTimeInterval(-3 * 86_400)))
        let perWeek = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)

        #expect(perWeek.weeks.last?.isAtLeast == true)
        #expect(WeeklyLimitPlanHint(perWeek: perWeek, planName: "Max 20x") == nil)
    }

    /// Used up on Tuesday, then the Mac slept past the reset: 100 % is all
    /// there is, not "≥ 100 %".
    @Test func `Shows a used-up week without "at least"`() {
        let end: Date = Weeks.end(0)
        let usedUp = WeeklyPeakStore.Week(end: end, peak: 100, planName: "Pro", lastReading: end.addingTimeInterval(-3 * 86_400))
        let perWeek = WeeklyLimitPerWeek(recorded: [usedUp], samples: [], now: Weeks.now)

        #expect(perWeek.weeks.last?.isSeenToTheEnd == false)
        #expect(perWeek.weeks.last?.isAtLeast == false)
    }

    @Test func `Counts only the weeks of the current plan`() {
        // Upgraded from Pro to Max 5x: the weeks on Pro were measured against its smaller limit.
        var recorded: [WeeklyPeakStore.Week] = [week(-7, 100, plan: "Pro"), week(-6, 100, plan: "Pro"), week(-5, 100, plan: "Pro")]
        recorded += [week(-3, 34, plan: "Max 5x"), week(-2, 52, plan: "Max 5x"), week(0, 41, plan: "max 5×")]
        let afterUpgrade = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)
        #expect(WeeklyLimitPlanHint(perWeek: afterUpgrade, planName: "Max 5x") == nil)

        // A week recorded before the plan was known counts for the current one.
        recorded += [week(-4, 100), week(-1, 100, plan: "Max 5x")]
        let later = WeeklyLimitPerWeek(recorded: recorded, samples: [], now: Weeks.now)
        #expect(WeeklyLimitPlanHint(perWeek: later, planName: "Max 5x") == .largerPlanHasMore(.max20x, factor: 4, reached: 2, weeks: 5))
    }
}

struct SubscriptionPlanTests {
    @Test(arguments: [
        ("Pro", SubscriptionPlan.pro), ("Max 5x", .max5x), ("Max 20x", .max20x), ("max 20×", .max20x), ("Claude Max 5x", .max5x),
    ])
    func `Knows the plans by their names`(name: String, plan: SubscriptionPlan) {
        #expect(SubscriptionPlan(planName: name) == plan)
        #expect(SubscriptionPlan(planName: plan.name) == plan)
    }

    @Test(arguments: ["Ultra", "Team", "Max", "Enterprise", "Pro 5x", ""])
    func `Knows no other plans`(name: String) {
        #expect(SubscriptionPlan(planName: name) == nil)
        #expect(SubscriptionPlan(planName: nil) == nil)
    }

    @Test func `Orders the plans by their weekly limits`() {
        #expect(SubscriptionPlan.allCases.map(\.weeklyLimit) == [1, 5, 20])
        #expect(SubscriptionPlan.pro.smaller == nil)
        #expect(SubscriptionPlan.pro.larger == .max5x)
        #expect(SubscriptionPlan.max5x.smaller == .pro)
        #expect(SubscriptionPlan.max5x.larger == .max20x)
        #expect(SubscriptionPlan.max20x.smaller == .max5x)
        #expect(SubscriptionPlan.max20x.larger == nil)
    }
}
