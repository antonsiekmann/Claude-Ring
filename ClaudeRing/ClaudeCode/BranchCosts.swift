import Foundation

/// Claude Code's cost per git branch, for the statistics' card "Branches".
/// Each answer counts for the branch Claude Code saw when it came, so a
/// session that switched branches counts on each with its answers there.
/// With all projects a branch is one of its project and named with it, like
/// "claude-ring · main", as "main" exists in many; with one project it is
/// named alone. Answers without a branch count together. One pass over the
/// answers of the statistics' period; pure, so it is easy to test.
struct BranchCosts: Equatable, Sendable {
    /// The branches, the most expensive first.
    let branches: [UsageShare]
    /// The answers without a branch together, styled like the remainder row;
    /// nil when every answer had one.
    let withoutBranch: UsageShare?

    /// No answer named a branch, so the card would have nothing to tell.
    var isEmpty: Bool { branches.isEmpty }

    /// Sums up the answers the statistics cover, so the shares are of their
    /// cost. With `namesProjects` false, `records` are those of one project.
    init(records: some Sequence<TokenUsageRecord>, statistics: TokenStatistics, namesProjects: Bool) {
        let start = min(statistics.days.first ?? statistics.end, statistics.end)
        let period = start..<statistics.end
        var sums: [Branch: Sum] = [:]
        var withoutBranch = Sum()
        var total = 0.0

        for record in records where period.contains(record.date) {
            total += record.cost
            guard let name = record.gitBranch else {
                withoutBranch.add(record)
                continue
            }
            // One project's key would only cost time to hash.
            let project = namesProjects ? record.projectKey ?? "" : ""
            sums[Branch(project: project, name: name), default: Sum()].add(record)
        }

        // Projects are named as in the projects card, namesakes as in the
        // window's menu, with the folder they lie in.
        var projects: [String: UsageShare] = [:]
        if namesProjects {
            for project in statistics.projects {
                projects[project.id] = project
            }
            for option in ProjectFilter.options(in: statistics) {
                projects[option.id]?.name = option.title
            }
        }

        branches = sums
            .map { branch, sum in
                var name = branch.name
                var path: String?
                if namesProjects {
                    let project = projects[branch.project]
                    name = "\(project?.name ?? TokenStatistics.projectName(key: branch.project, folder: nil)) · \(branch.name)"
                    // The project's folder for the tooltip, as in the projects card.
                    path = project?.path
                }
                return UsageShare(
                    id: "\(branch.project)\n\(branch.name)", name: name, path: path, counts: sum.counts, cost: sum.cost,
                    share: Self.share(sum.cost, of: total), includesEstimates: sum.isEstimate
                )
            }
            .sorted(by: UsageShare.isMoreExpensive)
        self.withoutBranch = withoutBranch.answers == 0 ? nil : UsageShare(
            id: "\u{1}without-branch", name: String(localized: "Ohne Branch"), counts: withoutBranch.counts,
            cost: withoutBranch.cost, share: Self.share(withoutBranch.cost, of: total),
            includesEstimates: withoutBranch.isEstimate, isRemainder: true
        )
    }

    /// The card's rows: the first `limit` branches, one row for the rest,
    /// then the answers without a branch, which aren't a branch to rank.
    func rows(limit: Int) -> [UsageShare] {
        UsageShare.top(branches, limit: limit) { String(localized: "\($0) weitere Branches") } + (withoutBranch.map { [$0] } ?? [])
    }

    private static func share(_ cost: Double, of total: Double) -> Double {
        total > 0 ? cost / total : 0
    }

    /// A branch of a project; the project is empty when only one is shown.
    private struct Branch: Hashable {
        var project: String
        var name: String
    }

    private struct Sum {
        var answers = 0
        var counts = TokenCounts()
        var cost = 0.0
        var isEstimate = false

        mutating func add(_ record: TokenUsageRecord) {
            answers += 1
            counts += record.counts
            cost += record.cost
            isEstimate = isEstimate || record.isEstimate
        }
    }
}
