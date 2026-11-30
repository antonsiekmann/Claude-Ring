import Foundation
import Testing
@testable import ClaudeRing

/// The day of the built-in API prices, as the statistics and the popover
/// tell it.
struct PriceDateTests {
    private static let day = DateComponents(year: 2026, month: 11, day: 30)

    @Test func `Writes the day out in the long date style of the locale`() {
        #expect(APIPricing.pricesAsOfText(Self.day, locale: Locale(identifier: "de_DE")) == "30. November 2026")
        #expect(APIPricing.pricesAsOfText(Self.day, locale: Locale(identifier: "en_US")) == "November 30, 2026")
        #expect(APIPricing.pricesAsOfText(Self.day, locale: Locale(identifier: "en_GB")) == "30 November 2026")
    }

    /// The day is a Gregorian one; a locale with another calendar writes it
    /// in its own years instead of reading 2026 as one of them.
    @Test func `Keeps the day in a locale with another calendar`() {
        let buddhist: String = APIPricing.pricesAsOfText(Self.day, locale: Locale(identifier: "th_TH@calendar=buddhist"))
        #expect(buddhist.hasPrefix("30 "))
        #expect(buddhist.hasSuffix(" 2569"))
    }

    @Test func `Names the day in a sentence`() {
        let note: String = APIPricing.pricesAsOfNote(Self.day, locale: Locale(identifier: "de_DE"))
        #expect(note == "Listenpreise vom 30. November 2026")
    }

    /// One day for the whole table: every listed model has its price from
    /// it, and the pricing page it came from can't be from the future.
    @Test func `Dates the whole price table with one past day`() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let asOf: DateComponents = APIPricing.pricesAsOf
        let date: Date = try #require(utc.date(from: asOf))
        // A day that exists: 31 November would quietly turn into 1 December.
        let written: DateComponents = utc.dateComponents([.year, .month, .day], from: date)
        #expect(written.year == asOf.year)
        #expect(written.month == asOf.month)
        #expect(written.day == asOf.day)

        // The day the table was last compared with the pricing page; a typo
        // like 2062 would date the prices in the future.
        let checked: Date = try #require(utc.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        #expect(date <= checked, "After the reference: if the prices were checked again, move it along with pricesAsOf.")

        #expect(!APIPricing.models.isEmpty)
        for model in APIPricing.models.keys {
            #expect(!APIPricing.pricing(for: model).isEstimate, "\(model) isn't found under its own id")
        }
        #expect(APIPricing.pageURL?.host() == "platform.claude.com")
    }
}
