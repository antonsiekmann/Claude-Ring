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

/// Tells ahead of time that the weekly limit will be reached before its
/// reset at the pace so far: up to a day before, at most once per week. Being
/// locked out for days hurts more than a session, so it comes much earlier.
@MainActor
struct WeeklyForecastAlert {
    static let leadTime: TimeInterval = 24 * 3_600
    static let notificationID = "weekly-forecast"
    /// The reset time of the week last announced, also across launches.
    private static let announcedKey = "weeklyForecastAlertWindow"

    /// Where the forecast comes from; nil sends nothing.
    var history: UsageHistory?

    init(history: UsageHistory? = AppEnvironment.isRunningTests ? nil : .standard) {
        self.history = history
    }

    /// The notification due for this snapshot, if any. Within the lead time
    /// the expected time is today or tomorrow, and the title says which.
    func alert(
        for snapshot: UsageSnapshot, isEnabled: Bool, defaults: UserDefaults, now: Date, calendar: Calendar = .current
    ) -> ForecastAlert.Alert? {
        guard isEnabled, let weekly = snapshot.weekly, let resetsAt = weekly.resetsAt,
              case .runsOut(let limitTime)? = history?.forecast(for: weekly, now: now),
              limitTime.timeIntervalSince(now) <= Self.leadTime
        else { return nil }
        if let announced = defaults.object(forKey: Self.announcedKey) as? Date,
           abs(announced.timeIntervalSince(resetsAt)) <= UsageSample.Reading.resetTolerance {
            return nil
        }
        defaults.set(resetsAt, forKey: Self.announcedKey)

        let time = limitTime.formatted(date: .omitted, time: .shortened)
        let remaining = Int(weekly.remainingPercent.rounded())
        let resetText = String(localized: "Reset \(resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
        return ForecastAlert.Alert(
            id: Self.notificationID,
            title: calendar.isDate(limitTime, inSameDayAs: now)
                ? String(localized: "Wochenlimit voraussichtlich heute um \(time) erreicht")
                : String(localized: "Wochenlimit voraussichtlich morgen um \(time) erreicht"),
            body: String(localized: "Noch \(remaining) % übrig. \(resetText)")
        )
    }
}
