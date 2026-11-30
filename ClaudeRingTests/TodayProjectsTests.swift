import Foundation
import Testing
@testable import ClaudeRing

/// Today's most expensive projects, in the tooltip of the token card's
/// "Heute" row.
@MainActor
struct TodayProjectsTests {
    private var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 30 November 2026 in Berlin.
    private func today(hour: Int, minute: Int = 0) -> Date {
        berlin.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: hour, minute: minute))!
    }

    private var midnight: Date { today(hour: 0) }

    private func record(_ date: Date, cost: Double, project: String?, cwd: String?) -> TokenUsageRecord {
        TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: cost,
                         projectKey: project, cwd: cwd)
    }

    private func store(_ records: [TokenUsageRecord]) -> TokenUsageStore {
        let store = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        store.showPreview(records: records)
        return store
    }

    @Test func `Lists today's three most expensive projects, named after their folder`() {
        var records: [TokenUsageRecord] = []
        // The most expensive project of the evening before doesn't count.
        records.append(record(midnight.addingTimeInterval(-60), cost: 100, project: "-Users-me-website", cwd: "/Users/me/website"))
        // First in a subfolder, then in the folder the session started in.
        records.append(record(midnight, cost: 5, project: "-Users-me-shop", cwd: "/Users/me/shop/ios"))
        records.append(record(today(hour: 9), cost: 7, project: "-Users-me-shop", cwd: "/Users/me/shop"))
        records.append(record(today(hour: 10), cost: 9, project: "-Users-me-claude-ring", cwd: "/Users/me/claude-ring"))
        records.append(record(today(hour: 11), cost: 3, project: "-Users-me-notes", cwd: "/Users/me/notes"))
        records.append(record(today(hour: 12), cost: 2, project: "-Users-me-dotfiles", cwd: "/Users/me/dotfiles"))

        let projects = store(records).topProjects(since: midnight, limit: 3)

        #expect(projects.map(\.name) == ["shop", "claude-ring", "notes"])
        #expect(projects.map(\.cost) == [12, 9, 3])
        #expect(projects.first?.path == "/Users/me/shop")
        #expect(projects.first?.share == 12.0 / 26.0)
    }

    @Test func `Names projects without a folder like the statistics window`() {
        var records: [TokenUsageRecord] = []
        records.append(record(today(hour: 9), cost: 4, project: "-Users-me-api", cwd: nil))
        records.append(record(today(hour: 10), cost: 2, project: nil, cwd: nil))
        records.append(record(today(hour: 11), cost: 2, project: "-Users-me-app", cwd: ""))

        let projects = store(records).topProjects(since: midnight, limit: 3)

        // Without a working folder, the key of the transcripts folder stands in; equal costs go by name.
        let unknown = TokenStatistics.projectName(key: "", folder: nil)
        #expect(projects.map(\.name) == ["-Users-me-api", "-Users-me-app", unknown])
    }

    @Test func `Finds no projects before the day's first answer`() {
        let yesterday = [record(midnight.addingTimeInterval(-60), cost: 5, project: "-Users-me-shop", cwd: "/Users/me/shop")]

        #expect(store(yesterday).topProjects(since: midnight, limit: 3).isEmpty)
        #expect(store([]).topProjects(since: midnight, limit: 3).isEmpty)
    }

    @Test func `Adds today's projects to the tooltip of today's row only`() {
        var records: [TokenUsageRecord] = []
        records.append(record(today(hour: 9), cost: 12, project: "-Users-me-shop", cwd: "/Users/me/shop"))
        records.append(record(today(hour: 10), cost: 3, project: "-Users-me-notes", cwd: "/Users/me/notes"))
        let totals = TokenUsageTotals(records: records)
        let projects = store(records).topProjects(since: midnight, limit: TokenUsageCard.projectLimit)

        let todayRow = TokenUsageCard.details(TokenUsageWindow(id: .today, totals: totals), todayProjects: projects)
        let monthRow = TokenUsageCard.details(TokenUsageWindow(id: .month, totals: totals), todayProjects: projects)

        let shop = 12.0.formatted(.currency(code: "USD"))
        let notes = 3.0.formatted(.currency(code: "USD"))
        #expect(todayRow.hasSuffix("""
            Teuerste Projekte heute:
            shop: \(shop)
            notes: \(notes)
            """))
        #expect(monthRow == TokenUsageCard.details(TokenUsageWindow(id: .month, totals: totals)))
        #expect(!TokenUsageCard.details(TokenUsageWindow(id: .today, totals: totals)).contains("Teuerste Projekte"))
    }

    @Test func `Compares only the month with the subscription`() {
        let totals = TokenUsageTotals(records: [record(today(hour: 9), cost: 300, project: "-Users-me-shop", cwd: "/Users/me/shop")])

        let monthRow = TokenUsageCard.details(TokenUsageWindow(id: .month, totals: totals), monthlyPrice: 100)
        let thirtyDaysRow = TokenUsageCard.details(TokenUsageWindow(id: .thirtyDays, totals: totals), monthlyPrice: 100)

        #expect(monthRow.contains("deines Abos"))
        #expect(!thirtyDaysRow.contains("deines Abos"))
    }
}
