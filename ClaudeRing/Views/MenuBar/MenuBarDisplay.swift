import Foundation
import Observation

/// Everything the menu bar item shows, derived from the current state.
/// Equatable, so the status item redraws only when something visible changes.
struct MenuBarDisplay: Equatable, Sendable {
    struct Gauge: Equatable, Sendable {
        /// Filled share, 0...1.
        var fraction: Double
        /// Nil while no data is available; then only the track is drawn.
        var level: UsageLevel?
    }

    enum Graphic: Equatable, Sendable {
        case ring(Gauge)
        case bars(top: Gauge, bottom: Gauge)
        case none

        var isRing: Bool {
            if case .ring = self { true } else { false }
        }
    }

    var graphic: Graphic
    var text: String
    /// Whether the ring or bars use the level colors. The text never does.
    var colorsGauge: Bool
    /// The Claude Code status dot, or nil to hide it.
    var activity: ClaudeActivity?
    var accessibilityLabel: String

    /// The image can be a template (tinted by the system, as the HIG prefers)
    /// only when nothing in it carries color.
    var isTemplate: Bool { !colorsGauge && activity == nil }

    struct Preferences: Equatable, Sendable {
        var style: MenuBarStyle
        var limit: MenuBarLimit
        var value: MenuBarValue
        var colorsRing: Bool
        var showsStatusDot: Bool
        var thresholds: UsageThresholds = .standard
    }

    /// - Parameters:
    ///   - costToday: What Claude Code used today at API prices, for
    ///     `MenuBarValue.costToday`; nil while the transcripts are read.
    ///   - sessionCost: What it used since the current session began, for
    ///     `MenuBarValue.sessionCost`; nil while the transcripts are read.
    ///   - workingTimeToday: Seconds Claude Code worked today, for
    ///     `MenuBarValue.workingTimeToday`; nil while the transcripts are read.
    ///   - now: For the countdowns to the resets and whether a session runs.
    static func make(
        snapshot: UsageSnapshot?,
        hasError: Bool,
        preferences: Preferences,
        activity: ClaudeActivity?,
        costToday: Double? = nil,
        sessionCost: Double? = nil,
        workingTimeToday: TimeInterval? = nil,
        now: Date = .now,
        locale: Locale = .current
    ) -> MenuBarDisplay {
        let session = snapshot?.session
        let weekly = snapshot?.weekly
        let primary = switch preferences.limit {
        case .session: session ?? weekly
        case .weekly: weekly ?? session
        }
        let showsUsed = preferences.value == .used
        let dot = preferences.showsStatusDot ? activity : nil

        func gauge(_ info: UsageWindowInfo?) -> Gauge {
            guard let info else { return Gauge(fraction: 0, level: nil) }
            let shown = showsUsed ? info.usedPercent : info.remainingPercent
            return Gauge(fraction: shown / 100, level: info.level(preferences.thresholds))
        }

        func number(_ info: UsageWindowInfo) -> Int {
            Int((showsUsed ? info.usedPercent : info.remainingPercent).rounded())
        }

        let graphic: Graphic = switch preferences.style {
        case .ring: .ring(gauge(primary))
        case .bars: .bars(top: gauge(session), bottom: gauge(weekly))
        case .numbers: .none
        }

        // A countdown follows its own window, whichever limit the ring shows.
        // Without a reset ahead there is nothing to count down; the share
        // shows instead.
        let countdown = countdownWindow(for: preferences.value, in: snapshot)?.resetsAt
            .flatMap { Countdown(until: $0, from: now) }
        // The costs come from Claude Code's transcripts, so today's shows
        // even without usage data. The session's needs a running session;
        // without one the share shows, as it does for the countdowns.
        let sessionRuns = session?.resetsAt.map { $0 > now } ?? false
        let cost: Double? = switch preferences.value {
        case .costToday: costToday
        case .sessionCost: sessionRuns ? sessionCost : nil
        case .remaining, .used, .sessionReset, .weeklyReset, .workingTimeToday: nil
        }
        let showsCost = preferences.value == .costToday || (preferences.value == .sessionCost && sessionRuns)
        var text: String
        if showsCost {
            // "…" while the transcripts are read.
            text = cost.map { compactCost($0, locale: locale) } ?? "…"
            if hasError, cost != nil { text += " !" }
        } else if preferences.value == .workingTimeToday {
            // From the transcripts like today's cost, so also without usage data.
            text = workingTimeToday.map { compactWorkingTime($0, locale: locale) } ?? "…"
            if hasError, workingTimeToday != nil { text += " !" }
        } else if let countdown {
            text = countdown.text(locale: locale)
            if hasError { text += " !" }
        } else if let primary {
            text = switch preferences.style {
            case .ring, .bars:
                (Double(number(primary)) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
            case .numbers:
                [session, weekly].compactMap { $0 }.map { String(number($0)) }.joined(separator: " · ")
            }
            // Mark stale data when the last refresh failed.
            if hasError { text += " !" }
        } else {
            text = hasError ? "–" : "…"
        }

        // "In 3 Tagen" would need the dative, which the duration formats
        // lack, so the week's countdown is spoken as what is left.
        let spokenValue: String? = switch preferences.value {
        case .costToday: cost.map { String(localized: "API-Kosten heute \(compactCost($0, locale: locale))") }
        case .sessionCost: cost.map { String(localized: "API-Kosten der Sitzung \(compactCost($0, locale: locale))") }
        case .sessionReset: countdown.map { String(localized: "Reset der Sitzung in \($0.spokenText(locale: locale))") }
        case .weeklyReset: countdown.map { String(localized: "noch \($0.spokenText(locale: locale)) bis zum Reset der Woche") }
        case .workingTimeToday: workingTimeToday.map { String(localized: "Arbeitszeit heute \(spokenWorkingTime($0, locale: locale))") }
        case .remaining, .used: nil
        }

        return MenuBarDisplay(
            graphic: graphic,
            text: text,
            colorsGauge: preferences.colorsRing && preferences.style != .numbers,
            activity: dot,
            accessibilityLabel: accessibilityLabel(
                session: session, weekly: weekly, showsUsed: showsUsed, hasError: hasError, activity: dot,
                extra: spokenValue
            )
        )
    }

    /// The window a countdown counts down to, whichever limit the ring
    /// follows; nil for the other values.
    private static func countdownWindow(for value: MenuBarValue, in snapshot: UsageSnapshot?) -> UsageWindowInfo? {
        switch value {
        case .sessionReset: snapshot?.session
        case .weeklyReset: snapshot?.weekly
        case .remaining, .used, .costToday, .sessionCost, .workingTimeToday: nil
        }
    }

    private static func accessibilityLabel(
        session: UsageWindowInfo?,
        weekly: UsageWindowInfo?,
        showsUsed: Bool,
        hasError: Bool,
        activity: ClaudeActivity?,
        extra: String?
    ) -> String {
        var parts: [String] = []
        if let session {
            let percent = Int((showsUsed ? session.usedPercent : session.remainingPercent).rounded())
            parts.append(showsUsed
                ? String(localized: "Sitzung \(percent) Prozent genutzt")
                : String(localized: "Sitzung \(percent) Prozent übrig"))
        }
        if let weekly {
            let percent = Int((showsUsed ? weekly.usedPercent : weekly.remainingPercent).rounded())
            parts.append(showsUsed
                ? String(localized: "Woche \(percent) Prozent genutzt")
                : String(localized: "Woche \(percent) Prozent übrig"))
        }
        if parts.isEmpty {
            parts.append(hasError ? String(localized: "Keine Nutzungsdaten") : String(localized: "Lade Nutzungsdaten"))
        } else if hasError {
            parts.append(String(localized: "Daten veraltet"))
        }
        if let extra {
            parts.append(extra)
        }
        if let activity {
            parts.append(activity.accessibilityDescription)
        }
        return String(localized: "Claude-Nutzung: \(parts.joined(separator: ", "))")
    }

    /// Whole dollars from 10 $ on, cents below, so the menu bar stays
    /// narrow: "264 $", "3,49 $", and "0 $" before the first answer of the day.
    static func compactCost(_ cost: Double, locale: Locale = .current) -> String {
        let cents = (cost * 100).rounded()
        let digits = cents == 0 || cents >= 1_000 ? 0 : 2
        return cost.formatted(.currency(code: "USD").precision(.fractionLength(digits)).locale(locale))
    }

    /// Hours and minutes like the countdown to the session's reset, "1:19",
    /// rounded to the minute like the working time in the token card's
    /// tooltip. Never days: sessions side by side each count on their own,
    /// so a day can add up to more than 24 hours.
    static func compactWorkingTime(_ seconds: TimeInterval, locale: Locale = .current) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: .hourMinute).locale(locale))
    }

    /// "1 Stunde und 19 Minuten", for VoiceOver.
    private static func spokenWorkingTime(_ seconds: TimeInterval, locale: Locale) -> String {
        Duration.seconds(max(0, seconds)).formatted(
            .units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 2).locale(locale)
        )
    }

    /// The time left until a reset: to the minute under a day, to the hour
    /// from a day on.
    struct Countdown: Equatable, Sendable {
        let duration: Duration

        /// Nil once the reset time has passed.
        init?(until end: Date, from now: Date) {
            let seconds = end.timeIntervalSince(now)
            guard seconds > 0 else { return nil }
            duration = .seconds(seconds)
        }

        /// Days and hours from a full day on, counted after rounding to the
        /// minute like the shorter text, so it never reads "24:00".
        var showsDays: Bool {
            (duration / .seconds(60)).rounded(.toNearestOrEven) >= 24 * 60
        }

        /// "1:23", or "3d 4h" from a day on. Rounded to the minute like the
        /// popover's "Reset in" countdown, so both show the same time; days
        /// and hours round to the hour.
        func text(locale: Locale) -> String {
            showsDays
                ? duration.formatted(.units(allowed: [.days, .hours], width: .narrow, maximumUnitCount: 2).locale(locale))
                : duration.formatted(.time(pattern: .hourMinute).locale(locale))
        }

        /// "1 Stunde und 23 Minuten" or "3 Tage und 4 Stunden", for VoiceOver.
        func spokenText(locale: Locale) -> String {
            let units: Set<Duration.UnitsFormatStyle.Unit> = showsDays ? [.days, .hours] : [.hours, .minutes]
            return duration.formatted(.units(allowed: units, width: .wide, maximumUnitCount: 2).locale(locale))
        }

        /// From a day on, the time left in seconds below which the text
        /// changes next: half an hour before each whole hour, as it rounds,
        /// and half a minute before a day, where it switches to hours and
        /// minutes. Nil under a day, where it changes every minute.
        var changesBelow: TimeInterval? {
            guard showsDays else { return nil }
            let hours = (duration / .seconds(3_600)).rounded(.toNearestOrEven)
            return max((hours - 0.5) * 3_600, 24 * 3_600 - 30)
        }
    }

    /// When time alone changes what the menu bar shows: a countdown at every
    /// minute, or from a day on when its rounded hours drop; today's cost and
    /// working time at midnight. Nil when nothing depends on it.
    static func nextChange(value: MenuBarValue, snapshot: UsageSnapshot?, after now: Date, calendar: Calendar = .current) -> Date? {
        switch value {
        case .remaining, .used:
            return nil
        case .sessionCost:
            // Changes with the transcripts; the session's end comes with the snapshot.
            return nil
        case .costToday, .workingTimeToday:
            // Otherwise they change with the transcripts only.
            return calendar.dateInterval(of: .day, for: now)?.end
        case .sessionReset, .weeklyReset:
            // At the reset itself the usage monitor updates the snapshot.
            guard let resetsAt = countdownWindow(for: value, in: snapshot)?.resetsAt,
                  let countdown = Countdown(until: resetsAt, from: now)
            else { return nil }
            // The menu bar computes from the start of each minute, so wake at
            // the first minute with less left than where the text changes;
            // under a day, that is the next minute.
            let change = countdown.changesBelow.map { resetsAt.addingTimeInterval(-$0) } ?? now
            return calendar.dateInterval(of: .minute, for: change)?.end
        }
    }
}

// MARK: - App state

extension MenuBarDisplay.Preferences {
    @MainActor
    init(settings: AppSettings) {
        self.init(
            style: settings.menuBarStyle,
            limit: settings.menuBarLimit,
            value: settings.menuBarValue,
            colorsRing: settings.colorsRing,
            showsStatusDot: settings.showsStatusDot,
            thresholds: settings.thresholds
        )
    }
}

extension MenuBarDisplay {
    /// The menu bar as the app's state and settings describe it, for the
    /// status item and the live preview in the settings alike.
    @MainActor
    static func make(
        monitor: UsageMonitor,
        settings: AppSettings,
        activity: ClaudeActivity?,
        tokenUsage: TokenUsageStore?,
        now: Date,
        calendar: Calendar = .current
    ) -> MenuBarDisplay {
        make(
            snapshot: monitor.snapshot,
            hasError: monitor.needsAttention,
            preferences: Preferences(settings: settings),
            activity: activity,
            // Read only while shown; otherwise every scan of the transcripts
            // would make the menu bar check for changes.
            costToday: settings.menuBarValue == .costToday ? costToday(in: tokenUsage, now: now, calendar: calendar) : nil,
            sessionCost: settings.menuBarValue == .sessionCost
                ? sessionCost(in: tokenUsage, snapshot: monitor.snapshot, now: now) : nil,
            workingTimeToday: settings.menuBarValue == .workingTimeToday
                ? workingTimeToday(in: tokenUsage, now: now, calendar: calendar) : nil,
            now: now
        )
    }

    /// What Claude Code used since midnight, at API list prices; nil until
    /// the transcripts have been read.
    @MainActor
    static func costToday(in store: TokenUsageStore?, now: Date, calendar: Calendar = .current) -> Double? {
        guard let store, store.lastScan != nil else { return nil }
        return store.totals(since: calendar.startOfDay(for: now)).cost
    }

    /// What Claude Code used since the current session began, at API list
    /// prices, over the same span as the token card's "Sitzung" row; nil
    /// until the transcripts have been read and while no session runs.
    @MainActor
    static func sessionCost(in store: TokenUsageStore?, snapshot: UsageSnapshot?, now: Date) -> Double? {
        guard let store, store.lastScan != nil,
              let session = snapshot?.session, let resetsAt = session.resetsAt, resetsAt > now,
              let duration = session.duration
        else { return nil }
        return store.totals(since: resetsAt.addingTimeInterval(-duration)).cost
    }

    /// How long Claude Code worked since midnight, measured like the
    /// statistics' working time; nil until the transcripts have been read.
    @MainActor
    static func workingTimeToday(in store: TokenUsageStore?, now: Date, calendar: Calendar = .current) -> TimeInterval? {
        guard let store, store.lastScan != nil, let today = calendar.dateInterval(of: .day, for: now) else { return nil }
        // Up to midnight rather than `now`, the start of the menu bar's
        // minute: an answer within this minute counts already, as for the cost.
        return store.workingTime(since: today.start, now: today.end)
    }
}


/// Wakes the menu bar when time alone changes what it shows. Reading `now`
/// subscribes to these wake-ups. It is the current minute, as a
/// `TimelineView(.everyMinute)` sees it, so the countdowns in the menu bar
/// and in the popover agree.
@MainActor
@Observable
final class MenuBarClock {
    private var tick = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let currentDate: @Sendable () -> Date
    @ObservationIgnored private let calendar: Calendar

    init(calendar: Calendar = .current, currentDate: @escaping @Sendable () -> Date = { .now }) {
        self.calendar = calendar
        self.currentDate = currentDate
    }

    var now: Date {
        _ = tick
        let date = currentDate()
        return calendar.dateInterval(of: .minute, for: date)?.start ?? date
    }

    /// Wakes up once at `date`, replacing the wake-up planned before; nil
    /// plans none.
    func wake(at date: Date?) {
        task?.cancel()
        task = nil
        guard let date else { return }
        let delay = max(0, date.timeIntervalSince(currentDate()))
        task = Task { [weak self] in
            // The continuous clock keeps counting while the Mac sleeps, so
            // the countdown is right again as soon as it wakes.
            try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.tick += 1
        }
    }
}
