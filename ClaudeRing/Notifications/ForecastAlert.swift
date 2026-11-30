import Foundation

/// Tells ahead of time that the session limit will be reached at the pace so
/// far: about half an hour before, at most once per session window, and only
/// when that happens before the reset. `UsageNotifier` asks with every new
/// snapshot and sends what comes back.
@MainActor
struct ForecastAlert {
    struct Alert: Equatable {
        let id: String
        let title: String
        let body: String
    }

    /// How long before the expected time the notification comes. It is
    /// checked with every new reading, so it may come up to one refresh
    /// interval later, while the session is in use.
    static let leadTime: TimeInterval = 30 * 60
    static let notificationID = "session-forecast"
    /// The reset time of the window last announced, so the notification
    /// comes once per window, also across launches.
    private static let announcedKey = "forecastAlertWindow"

    /// Where the forecast comes from; nil sends nothing.
    var history: UsageHistory?

    init(history: UsageHistory? = AppEnvironment.isRunningTests ? nil : .standard) {
        self.history = history
    }

    /// The notification due for this snapshot, if any.
    func alert(for snapshot: UsageSnapshot, isEnabled: Bool, defaults: UserDefaults, now: Date) -> Alert? {
        guard isEnabled, let session = snapshot.session, let resetsAt = session.resetsAt,
              let forecast = history?.forecast(for: session, now: now),
              let limitTime = Self.announcedTime(of: forecast, now: now)
        else { return nil }
        if let announced = defaults.object(forKey: Self.announcedKey) as? Date,
           abs(announced.timeIntervalSince(resetsAt)) <= UsageSample.Reading.resetTolerance {
            return nil
        }
        defaults.set(resetsAt, forKey: Self.announcedKey)

        let remaining = Int(session.remainingPercent.rounded())
        let resetText = String(localized: "Reset \(resetsAt.formatted(date: .omitted, time: .shortened))")
        return Alert(
            id: Self.notificationID,
            title: String(localized: "Sitzungslimit voraussichtlich um \(limitTime.formatted(date: .omitted, time: .shortened)) erreicht"),
            body: String(localized: "Noch \(remaining) % übrig. \(resetText)")
        )
    }

    /// The expected time of the limit, once it is no further away than the
    /// lead time. A session that lasts until its reset needs no warning.
    static func announcedTime(of forecast: UsageForecast, now: Date) -> Date? {
        guard case .runsOut(let date) = forecast, date.timeIntervalSince(now) <= leadTime else { return nil }
        return date
    }
}
