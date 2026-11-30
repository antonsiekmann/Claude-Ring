import Foundation

/// The usage as the Shortcuts action returns it: a few sentences to read or
/// show, and every value on its own for further steps.
struct UsageReport: Equatable, Sendable {
    var sessionUsedPercent: Int?
    var sessionRemainingPercent: Int?
    var sessionResetsAt: Date?
    var weeklyUsedPercent: Int?
    var weeklyRemainingPercent: Int?
    var weeklyResetsAt: Date?
    /// When Claude Ring fetched the data.
    var updatedAt: Date?
    var summary: String

    /// - Parameter showsUsed: Speaks of the used share, like the menu bar
    ///   set to "Genutzt"; otherwise of what is left.
    init(snapshot: UsageSnapshot, updatedAt: Date?, showsUsed: Bool, now: Date = .now, calendar: Calendar = .current) {
        // Rounded each on its own, like the popover shows them.
        sessionUsedPercent = snapshot.session.map { Int($0.usedPercent.rounded()) }
        sessionRemainingPercent = snapshot.session.map { Int($0.remainingPercent.rounded()) }
        sessionResetsAt = snapshot.session?.resetsAt
        weeklyUsedPercent = snapshot.weekly.map { Int($0.usedPercent.rounded()) }
        weeklyRemainingPercent = snapshot.weekly.map { Int($0.remainingPercent.rounded()) }
        weeklyResetsAt = snapshot.weekly?.resetsAt
        self.updatedAt = updatedAt

        func shown(_ info: UsageWindowInfo) -> Int {
            Int((showsUsed ? info.usedPercent : info.remainingPercent).rounded())
        }
        // Written out, since Siri may read it aloud.
        var sentences: [String] = []
        if let session = snapshot.session {
            let percent = shown(session)
            sentences.append(showsUsed
                ? String(localized: "Sitzung: \(percent) % genutzt")
                : String(localized: "Sitzung: \(percent) % übrig"))
            if let resetsAt = session.resetsAt {
                let seconds = resetsAt.timeIntervalSince(now)
                sentences.append(seconds < 60
                    ? String(localized: "Reset gleich")
                    : String(localized: "Reset in \(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 2)))"))
            }
        }
        if let weekly = snapshot.weekly {
            let percent = shown(weekly)
            sentences.append(showsUsed
                ? String(localized: "Woche: \(percent) % genutzt")
                : String(localized: "Woche: \(percent) % übrig"))
            if let resetsAt = weekly.resetsAt {
                sentences.append(String(localized: "Reset \(resetsAt.formatted(.dateTime.weekday(.wide).hour().minute()))"))
            }
        }
        if let updatedAt {
            // The day too for data from before today, such as stored data
            // after a launch.
            let time = calendar.isDate(updatedAt, inSameDayAs: now)
                ? updatedAt.formatted(date: .omitted, time: .shortened)
                : updatedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute())
            sentences.append(String(localized: "Stand \(time)"))
        }
        summary = sentences.map { $0 + "." }.joined(separator: " ")
    }
}

/// How far back the cost goes; the same spans as the token card in the popover.
enum CostPeriod: String, CaseIterable, Sendable {
    case today
    case sevenDays
    case thisMonth
    case thirtyDays

    func start(now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .today: calendar.startOfDay(for: now)
        case .sevenDays: now.addingTimeInterval(-7 * 86_400)
        case .thisMonth: calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        case .thirtyDays: now.addingTimeInterval(-30 * 86_400)
        }
    }
}

/// What Claude Code's tokens of a period would cost on the API.
struct CostReport: Equatable, Sendable {
    /// US dollars at API list prices.
    var cost: Double
    var tokens: Int
    var summary: String

    init(totals: TokenUsageTotals, period: CostPeriod) {
        cost = totals.cost
        tokens = totals.counts.total
        let amount = totals.cost.formatted(.currency(code: "USD"))
        let count = totals.counts.total.formatted(.number.notation(.compactName))
        summary = switch period {
        case .today:
            String(localized: "Claude Code heute: \(amount) zu API-Listenpreisen, \(count) Tokens.")
        case .sevenDays:
            String(localized: "Claude Code in den letzten 7 Tagen: \(amount) zu API-Listenpreisen, \(count) Tokens.")
        case .thisMonth:
            String(localized: "Claude Code diesen Monat: \(amount) zu API-Listenpreisen, \(count) Tokens.")
        case .thirtyDays:
            String(localized: "Claude Code in den letzten 30 Tagen: \(amount) zu API-Listenpreisen, \(count) Tokens.")
        }
    }
}
