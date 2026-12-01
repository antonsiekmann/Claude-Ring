import Foundation
import Testing
@testable import ClaudeRing

struct ProjectFilterTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    /// An answer in `project`, whose folder is `/Users/me/<project>` unless
    /// `folder` says otherwise; nil for an answer without a project folder.
    private func record(_ hoursAgo: Double, cost: Double, project: String?, folder: String? = nil,
                        model: String = "claude-opus-5-5") -> TokenUsageRecord {
        let key: String? = project.map { "-Users-me-\($0)" }
        let cwd: String? = folder ?? project.map { "/Users/me/\($0)" }
        return TokenUsageRecord(date: now.addingTimeInterval(-hoursAgo * 3_600), model: model, counts: TokenCounts(output: 10),
                                cost: cost, sessionID: "\(project ?? "none")-\(hoursAgo)", projectKey: key, cwd: cwd)
    }

    private func statistics(_ records: [TokenUsageRecord]) -> TokenStatistics {
        TokenStatistics(records: records, now: now, calendar: calendar)
    }

    @Test func `Offers the projects by cost, without the answers that name no project`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 2, project: "web"),
            record(2, cost: 5, project: "app"),
            record(3, cost: 9, project: nil),
            record(4, cost: 2, project: "api"),
        ]

        let options = ProjectFilter.options(in: statistics(records))

        // Equal costs go by name, as in the projects card.
        #expect(options.map(\.id) == ["-Users-me-app", "-Users-me-api", "-Users-me-web"])
        #expect(options.map(\.name) == ["app", "api", "web"])
        #expect(options.map(\.title) == ["app", "api", "web"])
    }

    @Test func `Tells projects of the same name apart by the folder they lie in`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 3, project: "work-api", folder: "/Volumes/Work/api"),
            record(2, cost: 2, project: "home-api", folder: "/Volumes/Home/api"),
            record(3, cost: 1, project: "web"),
        ]

        let options = ProjectFilter.options(in: statistics(records))

        #expect(options.map(\.name) == ["api", "api", "web"])
        #expect(options.map(\.title) == ["api (/Volumes/Work)", "api (/Volumes/Home)", "web"])
    }

    /// The settings offer the projects for a budget straight from the store:
    /// the same days, names and order as the window's menu.
    @Test @MainActor func `Offers the same projects from the store as the statistics' menu`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 3, project: "work-api", folder: "/Volumes/Work/api"),
            record(2, cost: 2, project: "home-api", folder: "/Volumes/Home/api"),
            record(5, cost: 4, project: "web"),
            record(6, cost: 9, project: nil),
            // 1 November, 01:00 is on the first of the 30 days; 31 October, 23:00 is before it.
            record(29 * 24 + 8, cost: 1, project: "first-day"),
            record(29 * 24 + 10, cost: 8, project: "old"),
        ]
        let store = TokenUsageStore(directory: FileManager.default.temporaryDirectory.appending(path: "project-filter-\(UUID())"))
        store.showPreview(records: records)

        let options: [ProjectFilter.Option] = ProjectFilter.options(in: store, now: now, calendar: calendar)

        #expect(options == ProjectFilter.options(in: statistics(records)))
        #expect(options.map(\.title) == ["web", "api (/Volumes/Work)", "api (/Volumes/Home)", "first-day"])
    }

    @Test func `Falls back to all projects once the chosen one has no answers in the 30 days`() {
        // 31 days back is before the first of the 30 days.
        let records: [TokenUsageRecord] = [record(1, cost: 2, project: "app"), record(31 * 24, cost: 4, project: "old")]

        let options = ProjectFilter.options(in: statistics(records))

        #expect(options.map(\.id) == ["-Users-me-app"])
        #expect(ProjectFilter.option("-Users-me-app", in: options)?.name == "app")
        #expect(ProjectFilter.option("-Users-me-old", in: options) == nil)
        #expect(ProjectFilter.option(nil, in: options) == nil)
    }

    @Test func `Keeps the chosen project's answers; those without a project count only for all`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 2, project: "app"), record(2, cost: 3, project: nil), record(3, cost: 4, project: "web"),
        ]

        #expect(ProjectFilter.records(records, of: "-Users-me-app").map(\.cost) == [2])
        #expect(ProjectFilter.records(records, of: "-Users-me-web").map(\.cost) == [4])
        #expect(ProjectFilter.records(records, of: nil).map(\.cost) == [2, 3, 4])

        let app = statistics(ProjectFilter.records(records, of: "-Users-me-app"))
        #expect(app.cost == 2)
        #expect(app.sessionCount == 1)
        #expect(app.projects.map(\.id) == ["-Users-me-app"])
    }

    @Test func `Names the project in the summary instead of the most expensive one`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 70, project: "app"), record(2, cost: 30, project: "web", model: "claude-sonnet-5-5"),
        ]
        let app = statistics(ProjectFilter.records(records, of: "-Users-me-app"))

        let summary = app.summary(planName: "Max 5x", projectName: "app")

        #expect(summary.hasPrefix("Claude Code im Projekt „app“, letzte 30 Tage: "))
        #expect(!summary.contains("Teuerstes Projekt"))
        #expect(summary.contains("Teuerstes Modell: Opus 5.5 (100"))
        #expect(summary.contains("Plan: Max 5x"))

        // Without a project, the summary stays as it was.
        let all = statistics(records).summary(planName: nil)
        #expect(all.hasPrefix("Claude Code, letzte 30 Tage: "))
        #expect(all.contains("Teuerstes Projekt: app (70"))
        #expect(all == statistics(records).summary(planName: nil, projectName: nil))
    }

    /// Two projects of one name have the folder in their title, and a
    /// project started in / is named /.
    @Test func `Makes a project's title fit a file name`() {
        #expect(ProjectFilter.fileNamePart("claude-ring") == "claude-ring")
        #expect(ProjectFilter.fileNamePart("claude-ring (~/IdeaProjects)") == "claude-ring-IdeaProjects")
        #expect(ProjectFilter.fileNamePart("Mein Projekt: Übersicht") == "Mein-Projekt-Übersicht")
        #expect(ProjectFilter.fileNamePart(".dotfiles") == "dotfiles")
        #expect(ProjectFilter.fileNamePart("/") == nil)
        #expect(ShareCardImage.fileName(for: now, calendar: calendar, project: "claude-ring (~/IdeaProjects)")
            == "claude-code-claude-ring-IdeaProjects-30-tage-2026-11-30.png")
        #expect(TokenUsageCSV.fileName(for: now, calendar: calendar, project: "/") == "claude-code-tokens-30-days-2026-11-30.csv")
    }

    @Test func `Follows a request for a project only while its answers can still come`() {
        let options: [ProjectFilter.Option] = [ProjectFilter.Option(id: "-Users-me-shop", name: "shop", title: "shop")]

        #expect(ProjectFilter.requestedChoice("-Users-me-shop", in: options, hasScanned: true) == "-Users-me-shop")
        // Before the first scan, its answers may still come.
        #expect(ProjectFilter.requestedChoice("-Users-me-old", in: options, hasScanned: false) == "-Users-me-old")
        // After one, it has none in the 30 days.
        #expect(ProjectFilter.requestedChoice("-Users-me-old", in: options, hasScanned: true) == nil)
        #expect(ProjectFilter.requestedChoice(nil, in: options, hasScanned: false) == nil)
    }

    @Test func `Names the project in the CSV file's name`() {
        #expect(TokenUsageCSV.fileName(for: now, calendar: calendar) == "claude-code-tokens-30-days-2026-11-30.csv")
        #expect(TokenUsageCSV.fileName(for: now, calendar: calendar, project: "claude-ring")
            == "claude-code-tokens-claude-ring-30-days-2026-11-30.csv")
    }
}
