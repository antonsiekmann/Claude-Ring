import Foundation
import Observation
import OSLog

/// Claude Code's cost and tokens per day, kept for about a year, so months
/// can be compared beyond the 30 days of answers the app holds in memory.
/// Filled after every scan from the days the scan covers in full. A day
/// keeps its highest value: Claude Code deletes old transcripts, so a later
/// scan may see less of a day than an earlier one did.
@MainActor
@Observable
final class CostLedger {
    struct Day: Codable, Equatable, Sendable {
        var cost: Double
        var tokens: Int
    }

    /// The totals of a calendar month or week.
    struct Period: Equatable, Sendable, Identifiable {
        /// Midnight of its first day.
        let start: Date
        let cost: Double
        let tokens: Int
        /// Whether the ledger knows every one of its days up to today.
        let isComplete: Bool

        var id: Date { start }
    }

    typealias Month = Period
    typealias Week = Period

    /// Local dates as "2026-11-30"; days without answers are there with zero.
    private(set) var days: [String: Day] = [:]
    /// The time zone the days were counted in.
    @ObservationIgnored private var timeZone: String?
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "ledger")

    /// A year and a month, for twelve full months to compare.
    static let keptDays = 400
    /// How far back a scan counts. Claude Code deletes transcripts after 30
    /// days by default, so the first day counted lies just inside that.
    static let coverage: TimeInterval = 30 * 86_400

    static let standard = CostLedger(fileURL: AppEnvironment.isRunningTests
        ? nil : HookInstaller.Paths.standard.appSupport.appending(path: "daily-costs.json"))

    private struct Stored: Codable {
        var timeZone: String?
        /// When the person deleted the collected days: only later ones count.
        var collectingSince: Date?
        var days: [String: Day]
    }

    /// After "Gesammelte Daten löschen", days are collected again from the
    /// day after; the transcripts would otherwise bring back 30 days at once.
    @ObservationIgnored private var collectingSince: Date?

    init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            days = stored.days
            timeZone = stored.timeZone
            collectingSince = stored.collectingSince
        }
    }

    /// Takes in the answers of a scan that reaches back to `start`, by
    /// default `coverage` before now. Every day from the first full one to
    /// today gets an entry, zero without answers, so a gap between scans
    /// shows as missing days. The answers must be sorted oldest first.
    func update(
        from records: some Sequence<TokenUsageRecord>, coveredSince start: Date? = nil, now: Date = .now,
        calendar: Calendar = .current
    ) {
        var start = start ?? now.addingTimeInterval(-Self.coverage)
        if let collectingSince, collectingSince > start {
            start = collectingSince
        }
        guard let firstFullDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: start)) else { return }
        var sums: [String: Day] = [:]
        var day = calendar.startOfDay(for: firstFullDay)
        while day <= now {
            sums[Self.key(for: day, calendar: calendar)] = Day(cost: 0, tokens: 0)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        // The key changes at midnight only; working it out for every answer
        // took a quarter of a second per scan for a busy month.
        var dayStart = Date.distantFuture
        var nextDay = Date.distantPast
        var key = ""
        for record in records where record.date >= firstFullDay && record.date <= now {
            if record.date < dayStart || record.date >= nextDay {
                dayStart = calendar.startOfDay(for: record.date)
                nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? record.date.addingTimeInterval(86_400)
                key = Self.key(for: dayStart, calendar: calendar)
            }
            var sum = sums[key] ?? Day(cost: 0, tokens: 0)
            sum.cost += record.cost
            sum.tokens += record.counts.total
            sums[key] = sum
        }

        // In another time zone the days fall elsewhere: those of this scan
        // are counted anew instead of keeping their highest value.
        let zone = calendar.timeZone.identifier
        let zoneChanged = timeZone != nil && timeZone != zone
        var changed = timeZone != zone
        timeZone = zone
        for (key, sum) in sums {
            let known = days[key]
            let merged = zoneChanged
                ? sum
                : Day(cost: max(sum.cost, known?.cost ?? 0), tokens: max(sum.tokens, known?.tokens ?? 0))
            if merged != known {
                days[key] = merged
                changed = true
            }
        }
        if let oldest = calendar.date(byAdding: .day, value: -Self.keptDays, to: now) {
            let limit = Self.key(for: oldest, calendar: calendar)
            if days.keys.contains(where: { $0 < limit }) {
                days = days.filter { $0.key >= limit }
                changed = true
            }
        }
        if changed {
            save()
        }
    }

    /// Totals per calendar month, the latest first. A month is complete when
    /// every one of its days up to today has an entry.
    func months(now: Date = .now, calendar: Calendar = .current) -> [Month] {
        periods(of: .month, now: now, calendar: calendar)
    }

    /// Totals per calendar week, the latest first, complete like the months.
    /// A week starts on the calendar's first weekday: Monday in Germany,
    /// Sunday in the US.
    func weeks(now: Date = .now, calendar: Calendar = .current) -> [Week] {
        periods(of: .weekOfYear, now: now, calendar: calendar)
    }

    /// The days summed per month or week, for the periods the ledger has at
    /// least one day of.
    private func periods(of component: Calendar.Component, now: Date, calendar: Calendar) -> [Period] {
        var sums: [Date: (day: Day, entries: Int)] = [:]
        for (key, day) in days {
            guard let date = Self.date(for: key, calendar: calendar),
                  let start = calendar.dateInterval(of: component, for: date)?.start
            else { continue }
            var period = sums[start] ?? (Day(cost: 0, tokens: 0), 0)
            period.day.cost += day.cost
            period.day.tokens += day.tokens
            period.entries += 1
            sums[start] = period
        }
        let today = calendar.startOfDay(for: now)
        return sums
            .map { start, sum in
                let end = min(calendar.date(byAdding: component, value: 1, to: start) ?? start,
                              calendar.date(byAdding: .day, value: 1, to: today) ?? today)
                // Counted in days, not hours: a week with a clock change has 167 or 169 of them.
                let expected = calendar.dateComponents([.day], from: start, to: end).day ?? 0
                return Period(start: start, cost: sum.day.cost, tokens: sum.day.tokens, isComplete: sum.entries >= expected)
            }
            .sorted { $0.start > $1.start }
    }

    /// The first day the ledger knows, as a date.
    func coveredSinceDate(calendar: Calendar = .current) -> Date? {
        days.keys.min().flatMap { Self.date(for: $0, calendar: calendar) }
    }

    /// Forgets every day; the file then only keeps when that was, nothing
    /// else in its folder changes (the hook script lives there too). Later
    /// scans collect the days from the next one on, not the 30 days Claude
    /// Code's transcripts would still bring back.
    func removeAll(now: Date = .now) {
        days = [:]
        timeZone = nil
        collectingSince = now
        save()
    }

    nonisolated static func key(for date: Date, calendar: Calendar) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// The midnight a key like "2026-11-30" stands for in the calendar.
    nonisolated static func date(for key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Stored(timeZone: timeZone, collectingSince: collectingSince, days: days))
                .write(to: fileURL, options: .atomic)
        } catch {
            logger.error("Could not save the daily costs: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// At the start of a month: what Claude Code cost in the month before at
/// API prices, next to the price of the subscription.
enum MonthlyDigest {
    struct Summary: Equatable {
        /// Midnight of the month's first day.
        let month: Date
        let cost: Double
        let tokens: Int
        let multiple: Double?
    }

    static let notificationID = "monthly-digest"
    /// The month last reported, so each comes once, also across launches.
    static let reportedKey = "monthlyDigestMonth"

    /// The month before `now`'s, once, when the ledger knows all of it, in
    /// the first week of the new month.
    @MainActor
    static func endedMonth(
        in ledger: CostLedger, monthlyPrice: Double?, now: Date, calendar: Calendar, defaults: UserDefaults
    ) -> Summary? {
        // Late in the month the summary would be old news.
        guard calendar.component(.day, from: now) <= 7,
              let thisMonth = calendar.dateInterval(of: .month, for: now)?.start,
              let previous = calendar.date(byAdding: .month, value: -1, to: thisMonth),
              let month = ledger.months(now: now, calendar: calendar).first(where: { $0.start == previous }), month.isComplete
        else { return nil }
        let key = String(CostLedger.key(for: previous, calendar: calendar).prefix(7))
        guard defaults.string(forKey: reportedKey) != key else { return nil }
        defaults.set(key, forKey: reportedKey)
        return Summary(month: previous, cost: month.cost, tokens: month.tokens,
                       multiple: SubscriptionValue.multiple(of: month.cost, monthlyPrice: monthlyPrice))
    }

    /// The month is named in the calendar's time zone, where its start was
    /// worked out; in another, its first midnight belongs to the month before.
    static func text(for summary: Summary, calendar: Calendar = .current) -> (title: String, body: String) {
        var monthStyle = Date.FormatStyle.dateTime.month(.wide)
        monthStyle.timeZone = calendar.timeZone
        let name = summary.month.formatted(monthStyle)
        let cost = summary.cost.formatted(.currency(code: "USD").precision(.fractionLength(0)))
        let tokens = summary.tokens.formatted(.number.notation(.compactName))
        var body = String(localized: "\(cost) zu API-Preisen, \(tokens) Tokens")
        if let multiple = summary.multiple {
            if multiple >= 1 {
                let factor = multiple.formatted(.number.precision(.fractionLength(multiple < 3 ? 1 : 0)))
                body += " – " + String(localized: "das \(factor)-Fache deines Abos")
            } else {
                body += " – " + String(localized: "\(multiple.formatted(.percent.precision(.fractionLength(0)))) deines Abos")
            }
        }
        return (String(localized: "\(name) mit Claude Code"), body)
    }
}

/// The months as CSV for spreadsheets, like the other exports: one line per
/// month, the oldest first, with dot decimals and fields quoted where needed.
enum MonthsCSV {
    static let header = ["month", "cost_usd", "tokens", "complete"]

    /// Months are named like `2026-11` in the calendar's time zone, where
    /// their starts were worked out. `complete` is true only for a month that
    /// is over and known from its first day on: the running month still grows.
    /// ISO year and month where the calendar's months are the Gregorian
    /// ones, also for the Japanese, Buddhist and ROC calendars, whose years
    /// would read as 0008 or 2569; the calendar's own year and month for the
    /// others, whose months don't line up with Gregorian ones.
    static func label(for start: Date, calendar: Calendar) -> String {
        switch calendar.identifier {
        case .gregorian, .iso8601, .buddhist, .japanese, .republicOfChina:
            start.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month())
        default:
            String(CostLedger.key(for: start, calendar: calendar).prefix(7))
        }
    }

    static func make(_ months: [CostLedger.Month], now: Date, calendar: Calendar) -> String {
        // Without a month to compare with, no month claims to be complete.
        let thisMonth = calendar.dateInterval(of: .month, for: now)?.start ?? .distantPast
        var lines = [header.joined(separator: ",")]
        for month in months.sorted(by: { $0.start < $1.start }) {
            let fields = [
                label(for: month.start, calendar: calendar), TokenUsageCSV.decimal(month.cost), String(month.tokens),
                String(month.isComplete && month.start < thisMonth),
            ]
            lines.append(fields.map(TokenUsageCSV.escape).joined(separator: ","))
        }
        return lines.map { $0 + "\r\n" }.joined()
    }

    /// `claude-code-months-2026-11-30.csv`
    static func fileName(for date: Date, calendar: Calendar) -> String {
        "claude-code-months-\(date.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())).csv"
    }
}
