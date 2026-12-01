import Foundation

/// The statistics window can show the answers of one project instead of all
/// of them. A project is the folder of its transcripts under
/// `~/.claude/projects`, as in the projects card; answers without one count
/// only for all projects together.
enum ProjectFilter {
    /// A project to choose in the window's menu.
    struct Option: Equatable, Sendable, Identifiable {
        /// The key of the project's transcripts folder.
        let id: String
        /// The project's name, as in the projects card.
        let name: String
        /// What the menu shows: the name, and where two projects share it,
        /// the folder each of them lies in.
        let title: String
    }

    /// The projects with answers in the period, the most expensive first as
    /// in the projects card.
    static func options(in statistics: TokenStatistics) -> [Option] {
        options(of: statistics.projects)
    }

    /// The same projects as the window's menu offers for `dayCount` days,
    /// summed up from the store: for the settings and the Shortcuts action,
    /// which need no more of the statistics, whatever period the window shows.
    @MainActor
    static func options(in store: TokenUsageStore, dayCount: Int = TokenStatistics.dayCount, now: Date = .now,
                        calendar: Calendar = .current) -> [Option] {
        let today = calendar.startOfDay(for: now)
        let firstDay = calendar.date(byAdding: .day, value: 1 - dayCount, to: today) ?? today
        return options(of: store.topProjects(since: firstDay, limit: .max))
    }

    private static func options(of projects: [UsageShare]) -> [Option] {
        let projects = projects.filter { !$0.id.isEmpty }
        var namesakes: [String: Int] = [:]
        for project in projects {
            namesakes[project.name, default: 0] += 1
        }
        return projects.map { project in
            let isShared = namesakes[project.name, default: 0] > 1
            return Option(id: project.id, name: project.name,
                          title: isShared ? "\(project.name) (\(place(of: project)))" : project.name)
        }
    }

    /// The chosen project while it has answers in the period; nil, which
    /// stands for all projects, once it has none left.
    static func option(_ id: String?, in options: [Option]) -> Option? {
        guard let id else { return nil }
        return options.first { $0.id == id }
    }

    /// What to choose for a request from outside the window, such as a
    /// budget notification's click: the project asked for, unless a scan
    /// has shown it has no answers in the period. Before the first scan its
    /// answers may still be on their way; after one, a project chosen unseen
    /// would take over the window with its next answer.
    static func requestedChoice(_ project: String?, in options: [Option], hasScanned: Bool) -> String? {
        guard let project else { return nil }
        return hasScanned && !options.contains(where: { $0.id == project }) ? nil : project
    }

    /// The answers of one project, or all of them for nil.
    static func records(_ records: [TokenUsageRecord], of project: String?) -> [TokenUsageRecord] {
        guard let project else { return records }
        return records.filter { $0.projectKey == project }
    }

    /// A project's title for a file name: letters, digits, dots and
    /// underscores, anything else as one dash, so "claude-ring
    /// (~/IdeaProjects)" becomes "claude-ring-IdeaProjects" and no slash or
    /// colon gets in. Nil when nothing is left, as for a project named "/".
    static func fileNamePart(_ title: String) -> String? {
        var part = ""
        for character in title {
            if character.isLetter || character.isNumber || character == "." || character == "_" {
                part.append(character)
            } else if !part.hasSuffix("-") {
                part.append("-")
            }
        }
        // A leading dot would hide the file.
        let trimmed = part.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The folder a project's folder lies in, with ~ for the home folder, or
    /// the key of its transcripts when the answers named no folder.
    private static func place(of project: UsageShare) -> String {
        guard let path = project.path else { return project.id }
        return ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
    }
}
