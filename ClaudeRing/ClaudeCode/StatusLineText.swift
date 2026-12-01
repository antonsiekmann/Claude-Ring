import Foundation

/// Claude Ring's line in Claude Code's status line, such as
/// "Sitzung 42 % (Reset in 1:23) · Woche 61 % · heute 12,40 $": the session
/// and the week as left or used, as the menu bar shows them, the session's
/// reset while the line has room for it, and today's cost while the app
/// reads Claude Code's logs.
struct StatusLineText: Equatable, Sendable {
    /// Empty while there is nothing to show yet.
    var text: String
    /// Whether the text counts down to the session's reset, so it changes
    /// every minute.
    var countsDown: Bool

    /// The longest line that still names the session's reset. The line sits
    /// under the prompt, often next to other things, so a longer one leaves
    /// the reset out rather than grow.
    static let maximumLength = 60

    /// How often the file is written again while nothing changes, well
    /// within the script's ten minutes, so the line keeps showing.
    static let rewriteInterval: TimeInterval = 5 * 60

    /// - Parameters:
    ///   - showsUsed: The menu bar shows the used share instead of what is left.
    ///   - hasError: The usage data may be out of date; marked like in the
    ///     menu bar.
    ///   - costToday: What Claude Code used today at API list prices; nil
    ///     while the app doesn't read the logs.
    ///   - now: For the countdown to the session's reset.
    static func make(
        snapshot: UsageSnapshot?,
        showsUsed: Bool,
        hasError: Bool,
        costToday: Double?,
        now: Date,
        locale: Locale = .current,
        maximumLength: Int = maximumLength
    ) -> StatusLineText {
        func share(_ info: UsageWindowInfo) -> String {
            let percent = Int((showsUsed ? info.usedPercent : info.remainingPercent).rounded())
            return (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
        }

        let weekly: String? = snapshot?.weekly.map { String(localized: "Woche \(share($0))") }
        var session: String?
        var countingSession: String?
        if let info = snapshot?.session {
            let value = share(info)
            session = String(localized: "Sitzung \(value)")
            // Like the menu bar's countdown: only while the session runs.
            if let resetsAt = info.resetsAt, let countdown = MenuBarDisplay.Countdown(until: resetsAt, from: now) {
                countingSession = String(localized: "Sitzung \(value) (Reset in \(countdown.text(locale: locale)))")
            }
        }
        let cost: String? = costToday.map { String(localized: "heute \($0.formatted(.currency(code: "USD").locale(locale)))") }

        func line(session: String?) -> String {
            var limits = [session, weekly].compactMap { $0 }
            if hasError, let last = limits.indices.last {
                limits[last] += " !"
            }
            return (limits + [cost].compactMap { $0 }).joined(separator: " · ")
        }

        if let countingSession {
            let counting = line(session: countingSession)
            if counting.count <= maximumLength {
                return StatusLineText(text: counting, countsDown: true)
            }
        }
        return StatusLineText(text: line(session: session), countsDown: false)
    }

    /// When the file is written next if nothing else changes: at the next
    /// minute while the line counts down, otherwise after the rewrite
    /// interval.
    func nextRefresh(after now: Date, calendar: Calendar = .current) -> Date {
        if countsDown, let minute = calendar.dateInterval(of: .minute, for: now) {
            return minute.end
        }
        return now.addingTimeInterval(Self.rewriteInterval)
    }
}
