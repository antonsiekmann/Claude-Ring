import Foundation

/// How far back the statistics window looks into the transcripts: the last
/// 7 or the last 30 days, today included. Every card built from the answers
/// follows it, and so do the summary, the picture to share and the exports;
/// the cards from other sources, such as the months or the limits, keep their
/// own spans. The settings store the number of days.
enum StatisticsPeriod: Int, CaseIterable, Identifiable, Sendable {
    case sevenDays = 7
    case thirtyDays = 30

    var id: Int { rawValue }

    /// Today and the days before it. The store keeps the answers of the
    /// longer period, `TokenStatistics.dayCount`.
    var dayCount: Int { rawValue }

    /// "7 Tage", in the window's switch.
    var label: LocalizedStringResource { "\(dayCount) Tage" }

    /// "7-tage", the period as part of the file name of a report or a
    /// picture: lower case and without spaces in every language. The CSV
    /// files say "7-days" whatever the language, like their other words.
    static func fileNamePart(dayCount: Int) -> String {
        String(localized: "\(dayCount)-tage")
    }

    /// Whether a chart of `dayCount` days labels each of them, as the wide
    /// bars of a week leave room. A longer period labels every seventh day
    /// back from today, as labels for all would run into each other.
    static func labelsEveryDay(dayCount: Int) -> Bool {
        dayCount <= 7
    }
}
