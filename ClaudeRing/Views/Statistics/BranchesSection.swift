import SwiftUI

/// The cost per git branch, laid out like the projects card: the most
/// expensive branches with their share, tokens and cost, the rest in one row
/// and the answers without a branch last. Below, how an answer is counted.
struct BranchesSection: View {
    let branches: BranchCosts
    /// How many branches get a row of their own.
    var limit = 6

    var body: some View {
        UsageShareSection(title: "Branches", entries: branches.rows(limit: limit), notes: notes)
    }

    private var notes: [Text] {
        var notes = [
            Text("Jede Antwort zählt für den Branch, den Claude Code beim Antworten sah; eine Sitzung, die den Branch gewechselt hat, zählt anteilig bei jedem."),
        ]
        if branches.withoutBranch != nil {
            notes.append(Text("„Ohne Branch“: Antworten, zu denen Claude Code keinen Branch protokolliert hat, etwa außerhalb eines Git-Repositorys oder bei losgelöstem HEAD."))
        }
        return notes
    }
}
