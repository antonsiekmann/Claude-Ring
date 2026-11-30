import Foundation

/// The calendar month's total at the pace so far, for the tooltip of the
/// token card's "Monat" row and the running month in the statistics: what
/// the month cost up to now, divided by the share of the month that has
/// passed. Pure, so it is easy to test.
enum MonthProjection {
    /// The first two days of a month get no projection: there is too little
    /// to tell, and a busy or a quiet first evening would decide the month.
    static let skippedDays = 2

    /// The month's projected cost at the pace from its start up to `now`.
    /// The share passed is measured in time, from the month's start to its
    /// end in the calendar and its time zone, so months of 28 to 31 days and
    /// the hour a clock change takes or gives count with their real length.
    /// Nil during the first two days of a month, without any cost so far,
    /// and for a cost that isn't a finite number.
    static func cost(soFar cost: Double, now: Date, calendar: Calendar) -> Double? {
        guard cost > 0, cost.isFinite, calendar.component(.day, from: now) > skippedDays,
              let month = calendar.dateInterval(of: .month, for: now)
        else { return nil }
        let elapsed = now.timeIntervalSince(month.start)
        guard elapsed > 0 else { return nil }
        // Multiplied first, so whole hours stay exact.
        return cost * month.duration / elapsed
    }

    /// The ledger's running month at its pace so far, only when the ledger
    /// knows every one of its days: with a gap, as after deleting the
    /// collected data, the pace would come out too low. Nil for any other month.
    static func cost(of month: CostLedger.Month, now: Date, calendar: Calendar) -> Double? {
        guard month.isComplete, calendar.isDate(month.start, equalTo: now, toGranularity: .month) else { return nil }
        return cost(soFar: month.cost, now: now, calendar: calendar)
    }

    /// Two significant digits, like "1.900 $": the pace of a few days or
    /// weeks is no more precise than that.
    static var style: FloatingPointFormatStyle<Double>.Currency {
        .currency(code: "USD").precision(.significantDigits(1...2))
    }

    static func formatted(_ cost: Double) -> String {
        cost.formatted(style)
    }
}
