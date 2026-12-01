import Foundation
import Testing
@testable import ClaudeRing

/// The statistics' cost per git branch, for all projects and for one.
struct BranchCostsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// 30 Nov 2026, 09:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_025_600)

    /// An answer on `branch` in `project`, whose folder is `/Users/me/<project>`
    /// unless `folder` says otherwise; nil for an answer without a project folder.
    private func record(
        _ hoursAgo: Double, cost: Double, branch: String?, project: String? = "claude-ring", folder: String? = nil,
        session: String = "session", isEstimate: Bool = false
    ) -> TokenUsageRecord {
        let key: String? = project.map { "-Users-me-\($0)" }
        let cwd: String? = folder ?? project.map { "/Users/me/\($0)" }
        let counts = TokenCounts(input: 10, output: 1_000, cacheRead: 100_000)
        return TokenUsageRecord(date: now.addingTimeInterval(-hoursAgo * 3_600), model: "claude-opus-5-5", counts: counts,
                                cost: cost, isEstimate: isEstimate, sessionID: session, projectKey: key, cwd: cwd, gitBranch: branch)
    }

    private func statistics(_ records: [TokenUsageRecord]) -> TokenStatistics {
        TokenStatistics(records: records, now: now, calendar: calendar)
    }

    private func costs(_ records: [TokenUsageRecord], namesProjects: Bool = true) -> BranchCosts {
        BranchCosts(records: records, statistics: statistics(records), namesProjects: namesProjects)
    }

    @Test func `Names each branch with its project for all projects, the most expensive first`() throws {
        let records: [TokenUsageRecord] = [
            record(1, cost: 4, branch: "main"),
            record(2, cost: 3, branch: "feature/branches"),
            record(3, cost: 5, branch: "main", project: "shop"),
            record(4, cost: 2, branch: "main"),
            record(5, cost: 1.5, branch: nil, project: "shop"),
            record(6, cost: 0.5, branch: nil),
        ]

        let costs = costs(records)

        // "main" of each project is a branch of its own.
        #expect(costs.branches.map(\.name) == ["claude-ring · main", "shop · main", "claude-ring · feature/branches"])
        #expect(costs.branches.map(\.cost) == [6, 5, 3])
        #expect(costs.branches.map(\.share) == [0.375, 0.3125, 0.1875])
        #expect(costs.branches.map(\.counts.output) == [2_000, 1_000, 1_000])
        #expect(costs.branches.map(\.path) == ["/Users/me/claude-ring", "/Users/me/shop", "/Users/me/claude-ring"])
        #expect(Set(costs.branches.map(\.id)).count == 3)
        #expect(costs.branches.allSatisfy { !$0.isRemainder })
        // The answers without a branch of both projects together.
        let without = try #require(costs.withoutBranch)
        #expect(without.name == "Ohne Branch")
        #expect(without.cost == 2)
        #expect(without.share == 0.125)
        #expect(without.counts.output == 2_000)
        #expect(without.isRemainder)
        #expect(!costs.isEmpty)
        // The shares add up to the statistics' cost.
        let total: Double = costs.branches.reduce(without.cost) { $0 + $1.cost }
        #expect(total == statistics(records).cost)
    }

    @Test func `Shows only the chosen project's branches, named alone`() throws {
        let records: [TokenUsageRecord] = [
            record(1, cost: 4, branch: "main"),
            record(2, cost: 3, branch: "feature/branches"),
            record(3, cost: 5, branch: "main", project: "shop"),
            record(4, cost: 1, branch: nil),
            record(5, cost: 9, branch: "release", project: nil, folder: "/Users/me/scratch"),
        ]
        let project: [TokenUsageRecord] = ProjectFilter.records(records, of: "-Users-me-claude-ring")

        let costs = BranchCosts(records: project, statistics: statistics(project), namesProjects: false)

        #expect(costs.branches.map(\.name) == ["main", "feature/branches"])
        #expect(costs.branches.map(\.cost) == [4, 3])
        #expect(costs.branches.map(\.share) == [0.5, 0.375])
        // The window's subtitle names the project already.
        #expect(costs.branches.allSatisfy { $0.path == nil })
        let without = try #require(costs.withoutBranch)
        #expect(without.cost == 1)
        #expect(without.share == 0.125)
    }

    @Test func `Counts a session that switched branches on each, with its answers there`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 2, branch: "main", session: "switching"),
            record(2, cost: 3, branch: "fix/menu-bar", session: "switching"),
            record(3, cost: 1, branch: "main", session: "switching"),
            record(4, cost: 4, branch: "fix/menu-bar", session: "other"),
        ]

        let costs = costs(records, namesProjects: false)

        #expect(costs.branches.map(\.name) == ["fix/menu-bar", "main"])
        #expect(costs.branches.map(\.cost) == [7, 3])
        #expect(costs.withoutBranch == nil)
    }

    @Test func `Shows six branches, the rest in one row and the answers without a branch last`() throws {
        var records: [TokenUsageRecord] = []
        for index in 0..<9 {
            records.append(record(Double(index + 1), cost: Double(10 - index), branch: "branch-\(index)"))
        }
        // More than any branch, but no branch to rank.
        records.append(record(12, cost: 30, branch: nil))
        records.append(record(13, cost: 1, branch: "estimated", isEstimate: true))

        let rows = costs(records, namesProjects: false).rows(limit: 6)

        #expect(rows.count == 8)
        #expect(rows.prefix(6).map(\.name) == (0..<6).map { "branch-\($0)" })
        let rest = rows[6]
        #expect(rest.isRemainder)
        #expect(rest.name == "4 weitere Branches")
        #expect(rest.cost == 4 + 3 + 2 + 1)
        #expect(rest.includesEstimates)
        let without = try #require(rows.last)
        #expect(without.name == "Ohne Branch")
        #expect(without.cost == 30)
        // A single branch more stays as it is.
        #expect(costs(Array(records.prefix(7)), namesProjects: false).rows(limit: 6).map(\.isRemainder) == Array(repeating: false, count: 7))
    }

    @Test func `Counts only the answers of the statistics' 30 days`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 2, branch: "main"),
            // Before the first of the 30 days, and at midnight after today.
            record(31 * 24, cost: 50, branch: "old"),
            record(-15, cost: 60, branch: "main"),
        ]

        let costs = costs(records)

        #expect(costs.branches.map(\.name) == ["claude-ring · main"])
        #expect(costs.branches.map(\.cost) == [2])
        #expect(costs.branches.map(\.share) == [1])
    }

    @Test func `Has nothing to show when no answer names a branch`() throws {
        let unbranched = costs([record(1, cost: 2, branch: nil), record(2, cost: 1, branch: nil, project: "shop")])

        #expect(unbranched.isEmpty)
        #expect(unbranched.branches.isEmpty)
        let without = try #require(unbranched.withoutBranch)
        #expect(without.share == 1)

        let nothing = costs([])
        #expect(nothing.isEmpty)
        #expect(nothing.withoutBranch == nil)
        #expect(nothing.rows(limit: 6).isEmpty)
    }

    @Test func `Names projects as the window does, namesakes with their folder`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 3, branch: "main", project: "work-api", folder: "/Volumes/Work/api"),
            record(2, cost: 2, branch: "main", project: "home-api", folder: "/Volumes/Home/api"),
            record(3, cost: 1.5, branch: "main", project: nil, folder: "/Users/me/scratch"),
            // A worktree of the shop, named after the shop's shortest folder.
            record(4, cost: 1, branch: "feature/x", project: "shop", folder: "/Users/me/shop/.claude/worktrees/x"),
            record(5, cost: 0.5, branch: "main", project: "shop"),
        ]

        let costs = costs(records)

        #expect(costs.branches.map(\.name) == [
            "api (/Volumes/Work) · main", "api (/Volumes/Home) · main", "scratch · main", "shop · feature/x", "shop · main",
        ])
        #expect(costs.branches.map(\.path) == [
            "/Volumes/Work/api", "/Volumes/Home/api", "/Users/me/scratch", "/Users/me/shop", "/Users/me/shop",
        ])
    }

    @Test func `Orders branches of equal cost by name, whatever order the answers come in`() {
        let records: [TokenUsageRecord] = [
            record(1, cost: 2, branch: "b"), record(2, cost: 2, branch: "a"), record(3, cost: 1, branch: nil),
        ]

        #expect(costs(records).branches.map(\.name) == ["claude-ring · a", "claude-ring · b"])
        #expect(costs(records.reversed()) == costs(records))
    }
}
