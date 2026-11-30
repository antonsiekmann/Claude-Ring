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
    ///   - now: For the countdown to the session reset.
    static func make(
        snapshot: UsageSnapshot?,
        hasError: Bool,
        preferences: Preferences,
        activity: ClaudeActivity?,
        costToday: Double? = nil,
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

        // Without a running session there is nothing to count down; the
        // share shows instead.
        let countdown = preferences.value == .sessionReset
            ? session?.resetsAt.flatMap { Countdown(until: $0, from: now) } : nil
        var text: String
        if preferences.value == .costToday {
            // From Claude Code's transcripts, so shown even without usage data.
            text = costToday.map { compactCost($0, locale: locale) } ?? "…"
            if hasError, costToday != nil { text += " !" }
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

        return MenuBarDisplay(
            graphic: graphic,
            text: text,
            colorsGauge: preferences.colorsRing && preferences.style != .numbers,
            activity: dot,
            accessibilityLabel: accessibilityLabel(
                session: session, weekly: weekly, showsUsed: showsUsed, hasError: hasError, activity: dot,
                extra: preferences.value == .costToday
                    ? costToday.map { String(localized: "API-Kosten heute \(compactCost($0, locale: locale))") }
                    : countdown.map { String(localized: "Reset der Sitzung in \($0.spokenText(locale: locale))") }
            )
        )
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

    /// The time left until the session resets, to the minute.
    struct Countdown: Equatable, Sendable {
        let duration: Duration

        /// Nil once the reset time has passed.
        init?(until end: Date, from now: Date) {
            let seconds = end.timeIntervalSince(now)
            guard seconds > 0 else { return nil }
            duration = .seconds(seconds)
        }

        /// "1:23". Rounded to the minute like the popover's "Reset in"
        /// countdown, so both show the same time.
        func text(locale: Locale) -> String {
            duration.formatted(.time(pattern: .hourMinute).locale(locale))
        }

        /// "1 Stunde, 23 Minuten", for VoiceOver.
        func spokenText(locale: Locale) -> String {
            duration.formatted(
                .units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 2).locale(locale)
            )
        }
    }

    /// When time alone changes what the menu bar shows: the countdown at
    /// every minute, today's cost at midnight. Nil when nothing depends on it.
    static func nextChange(value: MenuBarValue, snapshot: UsageSnapshot?, after now: Date, calendar: Calendar = .current) -> Date? {
        switch value {
        case .remaining, .used:
            return nil
        case .costToday:
            return calendar.dateInterval(of: .day, for: now)?.end
        case .sessionReset:
            // At the reset itself the usage monitor updates the snapshot.
            guard let resetsAt = snapshot?.session?.resetsAt, resetsAt > now else { return nil }
            return calendar.dateInterval(of: .minute, for: now)?.end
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
