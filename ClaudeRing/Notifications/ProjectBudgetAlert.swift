import Foundation

/// A monthly budget for one project: US dollars at API list prices per
/// calendar month, from Settings ▸ Mitteilungen ▸ Kosten.
struct ProjectBudget: Codable, Equatable, Sendable, Identifiable {
    /// The key of the project's transcripts folder, as in the statistics'
    /// project menu.
    var project: String
    /// The project's title in that menu when the budget was added. It names
    /// the project in the notification, and in the settings while the project
    /// has no answers in the last 30 days.
    var name: String
    /// US dollars per calendar month.
    var amount: Double

    var id: String { project }

    /// What a budget starts with when it is added.
    static let defaultAmount: Double = 200

    /// What each of `projects` cost in the calendar month of `now`, from
    /// local midnight on the first on; a project without answers in that
    /// month is left out. The store's 32 days reach back to the start of
    /// any month.
    static func monthCosts(of projects: Set<String>, in records: [TokenUsageRecord], now: Date,
                           calendar: Calendar) -> [String: Double] {
        guard !projects.isEmpty, let month = calendar.dateInterval(of: .month, for: now) else { return [:] }
        var costs: [String: Double] = [:]
        for record in records where record.date >= month.start && record.date < month.end {
            guard let project = record.projectKey, projects.contains(project) else { continue }
            costs[project, default: 0] += record.cost
        }
        return costs
    }

    /// For the statistics' projects card: a line for the tooltip of each
    /// budgeted project's row, by project, with what it cost this month.
    static func usageTexts(_ budgets: [ProjectBudget], records: [TokenUsageRecord], now: Date,
                           calendar: Calendar) -> [String: String] {
        guard !budgets.isEmpty else { return [:] }
        let costs = monthCosts(of: Set(budgets.map(\.project)), in: records, now: now, calendar: calendar)
        var texts: [String: String] = [:]
        for budget in budgets {
            texts[budget.project] = usageText(cost: costs[budget.project] ?? 0, amount: budget.amount)
        }
        return texts
    }

    /// "Budget: 212 von 200 $ in diesem Monat": whole dollars are enough
    /// to see how far along a project is; the budget as it was entered.
    static func usageText(cost: Double, amount: Double) -> String {
        let spent = cost.formatted(.number.precision(.fractionLength(0)))
        let budget = amount.formatted(.currency(code: "USD").precision(.fractionLength(0...2)))
        return String(localized: "Budget: \(spent) von \(budget) in diesem Monat")
    }
}

/// Tells once per project and calendar month when a project's cost at API
/// list prices since the first of the month passes its budget.
///
/// The month is the one of the user's calendar, as in the statistics'
/// months card. The projects told are kept in the defaults with the month,
/// the budget they passed and what they had cost then, so a relaunch, such
/// as after an update, repeats none. As with `SessionCostAlert`, a budget
/// raised above what the project had cost when it was told can be passed
/// anew in the same month; a lowered one tells nothing new.
enum ProjectBudgetAlert {
    /// A project that just passed its budget, with what it cost this month.
    struct Due: Equatable {
        let budget: ProjectBudget
        let cost: Double
    }

    /// Followed by the project's key: each project has a notification of its own.
    static let notificationPrefix = "project-budget-"
    /// The projects told this month, each with the budget it passed and its cost then.
    static let announcedKey = "projectBudgetAlertAnnounced"

    private struct Announcement: Codable {
        /// Such as "2026-12": a new month starts over.
        let month: String
        let amount: Double
        /// What the project had cost then: a budget raised to no more than
        /// that is no news about it.
        let cost: Double
    }

    /// The budgets whose projects passed them this month and weren't told
    /// this month at that amount or a higher one, or with a cost of at least
    /// that much, yet. A project without answers this month has cost nothing.
    ///
    /// Call only while the notification can go out: the projects returned
    /// count as announced from here on.
    static func due(budgets: [ProjectBudget], records: [TokenUsageRecord], now: Date, calendar: Calendar,
                    defaults: UserDefaults) -> [Due] {
        let budgets = budgets.filter { $0.amount > 0 }
        guard !budgets.isEmpty, let start = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        let month = String(CostLedger.key(for: start, calendar: calendar).prefix(7))
        let costs = ProjectBudget.monthCosts(of: Set(budgets.map(\.project)), in: records, now: now, calendar: calendar)
        var announced = load(from: defaults)
        var due: [Due] = []
        for budget in budgets {
            guard let cost = costs[budget.project], cost >= budget.amount else { continue }
            if let previous = announced[budget.project], previous.month == month,
               max(previous.amount, previous.cost) >= budget.amount {
                continue
            }
            announced[budget.project] = Announcement(month: month, amount: budget.amount, cost: cost)
            due.append(Due(budget: budget, cost: cost))
        }
        guard !due.isEmpty else { return [] }
        // What was told in the months before tells nothing about this one.
        save(announced.filter { $0.value.month == month }, to: defaults)
        return due
    }

    /// The notification's title and text: the cost to the cent, the budget
    /// as it was entered.
    static func text(for due: Due) -> (title: String, body: String) {
        let cost = due.cost.formatted(.currency(code: "USD"))
        let budget = due.budget.amount.formatted(.currency(code: "USD").precision(.fractionLength(0...2)))
        return (String(localized: "Projektbudget überschritten"),
                String(localized: "„\(due.budget.name)“ hat diesen Monat schon \(cost) zu API-Preisen gekostet, mehr als \(budget)."))
    }

    private static func load(from defaults: UserDefaults) -> [String: Announcement] {
        guard let data = defaults.data(forKey: announcedKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Announcement].self, from: data)) ?? [:]
    }

    private static func save(_ announced: [String: Announcement], to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(announced), forKey: announcedKey)
    }
}
