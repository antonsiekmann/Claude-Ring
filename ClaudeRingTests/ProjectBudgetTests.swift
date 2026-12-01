import Foundation
import Synchronization
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

/// Months in Berlin, where a month starts at local midnight on the first.
private enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    /// A time in 2026; 1 December is a Tuesday.
    static func date(month: Int = 12, day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
}

private let claudeRing = "-Users-me-claude-ring"
private let shop = "-Users-me-shop"

/// An answer in a project, or without one for nil.
private func answer(_ date: Date, cost: Double, project: String? = claudeRing) -> TokenUsageRecord {
    TokenUsageRecord(date: date, model: "claude-opus-5-5", counts: TokenCounts(output: 10_000), cost: cost,
                     sessionID: "main", projectKey: project)
}

private func budget(_ project: String = claudeRing, name: String = "claude-ring", amount: Double = 200) -> ProjectBudget {
    ProjectBudget(project: project, name: name, amount: amount)
}

struct ProjectBudgetAlertTests {
    private let store = TestDefaults()

    private func due(_ records: [TokenUsageRecord], budgets: [ProjectBudget] = [budget()], at date: Date) -> [ProjectBudgetAlert.Due] {
        ProjectBudgetAlert.due(budgets: budgets, records: records, now: date, calendar: Berlin.calendar, defaults: store.defaults)
    }

    @Test func `Tells once a month when a project's cost passes its budget`() {
        let early: [TokenUsageRecord] = [answer(Berlin.date(day: 1, hour: 10), cost: 150)]
        #expect(due(early, at: Berlin.date(day: 1, hour: 11)).isEmpty)

        let passed: [TokenUsageRecord] = early + [answer(Berlin.date(day: 3, hour: 10), cost: 62)]
        let told: [ProjectBudgetAlert.Due] = due(passed, at: Berlin.date(day: 3, hour: 11))
        #expect(told == [.init(budget: budget(), cost: 212)])
        #expect(due(passed, at: Berlin.date(day: 3, hour: 13)).isEmpty)

        let later: [TokenUsageRecord] = passed + [answer(Berlin.date(day: 20, hour: 10), cost: 300)]
        #expect(due(later, at: Berlin.date(day: 20, hour: 11)).isEmpty)
    }

    /// Half an hour after midnight on the first in Berlin is still November
    /// in UTC; it counts for December all the same, half an hour before
    /// midnight for November.
    @Test func `Tells again in a new month, counted from midnight on the first`() {
        let november: [TokenUsageRecord] = [
            answer(Berlin.date(month: 11, day: 20, hour: 10), cost: 250),
            answer(Berlin.date(month: 11, day: 30, hour: 23, minute: 30), cost: 150),
        ]
        #expect(due(november, at: Berlin.date(month: 11, day: 30, hour: 23, minute: 45)).count == 1)

        let december: [TokenUsageRecord] = november + [answer(Berlin.date(day: 1, hour: 0, minute: 30), cost: 120)]
        #expect(due(december, at: Berlin.date(day: 1, hour: 1)).isEmpty)

        let more: [TokenUsageRecord] = december + [answer(Berlin.date(day: 2, hour: 9), cost: 90)]
        let told: [ProjectBudgetAlert.Due] = due(more, at: Berlin.date(day: 2, hour: 10))
        #expect(told == [.init(budget: budget(), cost: 210)])
    }

    @Test func `Tells a project again after its budget was raised, not after it was lowered`() {
        let records: [TokenUsageRecord] = [answer(Berlin.date(day: 2, hour: 10), cost: 212)]
        #expect(due(records, at: Berlin.date(day: 2, hour: 11)) == [.init(budget: budget(), cost: 212)])

        // Raised above what the project had cost: news once it passes that too.
        #expect(due(records, budgets: [budget(amount: 300)], at: Berlin.date(day: 3, hour: 11)).isEmpty)
        let more: [TokenUsageRecord] = records + [answer(Berlin.date(day: 10, hour: 10), cost: 100)]
        let raised: [ProjectBudgetAlert.Due] = due(more, budgets: [budget(amount: 300)], at: Berlin.date(day: 10, hour: 11))
        #expect(raised == [.init(budget: budget(amount: 300), cost: 312)])

        // Told at 300 already: a lower budget doesn't bring it up again.
        #expect(due(more, budgets: [budget(amount: 100)], at: Berlin.date(day: 10, hour: 12)).isEmpty)
        #expect(due(more, budgets: [budget(amount: 250)], at: Berlin.date(day: 10, hour: 13)).isEmpty)
    }

    @Test func `Doesn't tell a project again when its budget is raised to less than it had cost`() {
        let records: [TokenUsageRecord] = [answer(Berlin.date(day: 2, hour: 10), cost: 260)]
        #expect(due(records, at: Berlin.date(day: 2, hour: 11)) == [.init(budget: budget(), cost: 260)])

        // Raised for fewer notifications: the project was past 250 dollars when it was told.
        #expect(due(records, budgets: [budget(amount: 250)], at: Berlin.date(day: 2, hour: 12)).isEmpty)
        let more: [TokenUsageRecord] = records + [answer(Berlin.date(day: 4, hour: 10), cost: 20)]
        let raised: [ProjectBudgetAlert.Due] = due(more, budgets: [budget(amount: 270)], at: Berlin.date(day: 4, hour: 11))
        #expect(raised == [.init(budget: budget(amount: 270), cost: 280)])
    }

    /// Answers of the month before, of another project and without a
    /// project don't count for it.
    @Test func `Says nothing for a project without answers this month`() {
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(month: 11, day: 28, hour: 10), cost: 500),
            answer(Berlin.date(day: 2, hour: 10), cost: 400, project: shop),
            answer(Berlin.date(day: 2, hour: 11), cost: 300, project: nil),
        ]

        #expect(due(records, at: Berlin.date(day: 2, hour: 12)).isEmpty)
        #expect(due([], at: Berlin.date(day: 2, hour: 12)).isEmpty)
    }

    @Test func `Weighs each project against its own budget`() {
        let budgets: [ProjectBudget] = [budget(), budget(shop, name: "shop", amount: 50)]
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(day: 2, hour: 10), cost: 120),
            answer(Berlin.date(day: 2, hour: 11), cost: 60, project: shop),
        ]

        let told: [ProjectBudgetAlert.Due] = due(records, budgets: budgets, at: Berlin.date(day: 2, hour: 12))

        #expect(told == [.init(budget: budgets[1], cost: 60)])
    }

    @Test func `Says nothing without budgets or for an amount of nothing`() {
        let records: [TokenUsageRecord] = [answer(Berlin.date(day: 2, hour: 10), cost: 500)]

        #expect(due(records, budgets: [], at: Berlin.date(day: 2, hour: 11)).isEmpty)
        #expect(due(records, budgets: [budget(amount: 0)], at: Berlin.date(day: 2, hour: 11)).isEmpty)
        // Nothing was used up meanwhile.
        #expect(due(records, at: Berlin.date(day: 2, hour: 12)) == [.init(budget: budget(), cost: 500)])
    }

    @Test func `Names the project, its cost this month and its budget`() {
        let text = ProjectBudgetAlert.text(for: .init(budget: budget(), cost: 212.4))

        let cost: String = 212.4.formatted(.currency(code: "USD"))
        let limit: String = 200.0.formatted(.currency(code: "USD").precision(.fractionLength(0...2)))
        #expect(text.title == "Projektbudget überschritten")
        #expect(text.body == "„claude-ring“ hat diesen Monat schon \(cost) zu API-Preisen gekostet, mehr als \(limit).")
    }

    /// For the tooltip of the project's row in the statistics' projects card.
    @Test func `Tells what each project used of its budget this month`() {
        let budgets: [ProjectBudget] = [budget(), budget(shop, name: "shop", amount: 50.5)]
        let records: [TokenUsageRecord] = [
            answer(Berlin.date(month: 11, day: 30, hour: 22), cost: 99),
            answer(Berlin.date(day: 1, hour: 9), cost: 150),
            answer(Berlin.date(day: 2, hour: 9), cost: 62.3),
            answer(Berlin.date(month: 11, day: 30, hour: 9), cost: 40, project: shop),
        ]

        let texts: [String: String] = ProjectBudget.usageTexts(budgets, records: records, now: Berlin.date(day: 2, hour: 12),
                                                                calendar: Berlin.calendar)

        let limit: String = 200.0.formatted(.currency(code: "USD").precision(.fractionLength(0...2)))
        let shopLimit: String = 50.5.formatted(.currency(code: "USD").precision(.fractionLength(0...2)))
        #expect(texts == [
            claudeRing: "Budget: 212 von \(limit) in diesem Monat",
            shop: "Budget: 0 von \(shopLimit) in diesem Monat",
        ])
        #expect(ProjectBudget.usageTexts([], records: records, now: Berlin.date(day: 2, hour: 12), calendar: Berlin.calendar).isEmpty)
    }
}

/// Stands in for the answer of macOS about the permission, which can change.
private final class Permission: @unchecked Sendable {
    private let lock: Mutex<UNAuthorizationStatus>

    init(_ status: UNAuthorizationStatus) {
        lock = Mutex(status)
    }

    var status: UNAuthorizationStatus {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}

/// A project's budget goes through the notifier once a month, and only
/// while the notification can go out, so nothing uses it up before.
@MainActor
struct ProjectBudgetNotifierTests {
    private let store = TestDefaults()
    private let collected = Collected()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    /// 212 dollars in claude-ring and 30 in the shop on the first two days of December.
    private let records: [TokenUsageRecord] = [
        answer(Berlin.date(day: 1, hour: 10), cost: 150),
        answer(Berlin.date(day: 2, hour: 10), cost: 62),
        answer(Berlin.date(day: 2, hour: 11), cost: 30, project: shop),
    ]

    private func makeSettings(budgets: [ProjectBudget] = [budget()]) -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.projectBudgets = budgets
        return settings
    }

    private func makeNotifier(_ settings: AppSettings, permission: Permission? = nil) async -> UsageNotifier {
        let collected = collected
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults,
                                     authorizationStatus: { permission?.status ?? .authorized },
                                     deliver: { collected.requests.append($0) })
        await notifier.refreshAuthorization()
        return notifier
    }

    private func check(_ notifier: UsageNotifier, at date: Date) {
        notifier.checkProjectBudgets(records: records, now: date, calendar: Berlin.calendar)
    }

    private var identifiers: [String] { collected.requests.map(\.identifier) }

    @Test func `Sends a project's budget once, with the project, its cost and the budget`() async throws {
        let settings = makeSettings(budgets: [])
        let notifier = await makeNotifier(settings)

        check(notifier, at: Berlin.date(day: 2, hour: 12))
        #expect(collected.requests.isEmpty)

        settings.projectBudgets = [budget(), budget(shop, name: "shop", amount: 100)]
        check(notifier, at: Berlin.date(day: 2, hour: 12, minute: 2))
        check(notifier, at: Berlin.date(day: 2, hour: 12, minute: 4))

        let request = try #require(collected.requests.first)
        let cost: String = 212.0.formatted(.currency(code: "USD"))
        let limit: String = 200.0.formatted(.currency(code: "USD").precision(.fractionLength(0...2)))
        #expect(identifiers == [ProjectBudgetAlert.notificationPrefix + claudeRing])
        #expect(request.content.title == "Projektbudget überschritten")
        #expect(request.content.body == "„claude-ring“ hat diesen Monat schon \(cost) zu API-Preisen gekostet, mehr als \(limit).")
        #expect(request.content.userInfo["project"] as? String == claudeRing)
    }

    @Test func `Keeps the month for after a pause`() async {
        let settings = makeSettings()
        let notifier = await makeNotifier(settings)

        settings.notificationsPausedUntil = Berlin.date(day: 2, hour: 13)
        check(notifier, at: Berlin.date(day: 2, hour: 12))
        #expect(collected.requests.isEmpty)

        // The pause is over. (Sending checks it against the real clock, so it's lifted here.)
        settings.notificationsPausedUntil = nil
        check(notifier, at: Berlin.date(day: 2, hour: 13, minute: 1))
        check(notifier, at: Berlin.date(day: 2, hour: 13, minute: 3))

        #expect(identifiers == [ProjectBudgetAlert.notificationPrefix + claudeRing])
    }

    @Test func `Keeps the month while notifications are off or not allowed`() async {
        let settings = makeSettings()
        settings.notificationsEnabled = false
        let permission = Permission(.denied)
        let notifier = await makeNotifier(settings, permission: permission)

        check(notifier, at: Berlin.date(day: 2, hour: 12))
        settings.notificationsEnabled = true
        check(notifier, at: Berlin.date(day: 2, hour: 12, minute: 2))
        #expect(collected.requests.isEmpty)

        permission.status = .authorized
        await notifier.refreshAuthorization()
        check(notifier, at: Berlin.date(day: 2, hour: 12, minute: 4))

        #expect(identifiers == [ProjectBudgetAlert.notificationPrefix + claudeRing])
    }

    @Test func `Doesn't send the same month again after a relaunch`() async {
        let notifier = await makeNotifier(makeSettings())
        check(notifier, at: Berlin.date(day: 2, hour: 12))

        let relaunched = await makeNotifier(AppSettings(defaults: store.defaults))
        check(relaunched, at: Berlin.date(day: 5, hour: 9))

        #expect(identifiers == [ProjectBudgetAlert.notificationPrefix + claudeRing])
    }

    @Test func `Opens the statistics with the project when clicked`() {
        let notifier = UsageNotifier(settings: AppSettings(defaults: store.defaults), defaults: store.defaults)
        var openedProjects: [String] = []
        var openedStatistics = 0
        notifier.openProjectStatistics = { openedProjects.append($0) }
        notifier.openStatistics = { openedStatistics += 1 }

        notifier.showProjectBudget(claudeRing)
        // A notification that names no project still opens the statistics.
        notifier.showProjectBudget(nil)

        #expect(openedProjects == [claudeRing])
        #expect(openedStatistics == 1)
    }
}

@MainActor
struct ProjectBudgetSettingsTests {
    private let store = TestDefaults()

    @Test func `Keeps the project budgets across launches`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.projectBudgets.isEmpty)

        settings.projectBudgets = [budget(), budget(shop, name: "shop", amount: 75.5)]
        settings.projectBudgets[0].amount = 250
        #expect(AppSettings(defaults: store.defaults).projectBudgets == [budget(amount: 250), budget(shop, name: "shop", amount: 75.5)])

        settings.projectBudgets.removeAll { $0.project == claudeRing }
        #expect(AppSettings(defaults: store.defaults).projectBudgets == [budget(shop, name: "shop", amount: 75.5)])
    }

    @Test func `Starts without budgets when the stored ones can't be read`() {
        store.defaults.set(Data("kaputt".utf8), forKey: "projectBudgets")

        #expect(AppSettings(defaults: store.defaults).projectBudgets.isEmpty)
    }

    /// JSON has no infinity: writing nothing would remove every budget.
    @Test func `Keeps the stored budgets when an amount can't be written`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.projectBudgets = [budget(), budget(shop, name: "shop", amount: 300)]

        settings.projectBudgets[1].amount = .infinity

        #expect(AppSettings(defaults: store.defaults).projectBudgets == [budget(), budget(shop, name: "shop", amount: 300)])
    }

    @Test func `Reads the transcripts for project budgets only with notifications on`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.showsTokenUsage = false
        settings.projectBudgets = [budget()]
        settings.notificationsEnabled = false
        #expect(!settings.readsTokenUsage)

        settings.notificationsEnabled = true
        #expect(settings.readsTokenUsage)
        settings.projectBudgets = []
        #expect(!settings.readsTokenUsage)
    }
}

/// What the amount fields under Einstellungen ▸ Kosten keep.
struct BudgetAmountTests {
    /// "1e309" or "∞" typed into a field parse as infinity.
    @Test func `Keeps an amount typed as infinity finite`() throws {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
        let typed: Double = try format.parseStrategy.parse("1e309")

        #expect(BudgetAmount.clamped(typed) == 1_000_000)
        #expect(BudgetAmount.clamped(.infinity) == 1_000_000)
        #expect(BudgetAmount.clamped(-.infinity) == 1)
        #expect(BudgetAmount.clamped(.nan) == 1)
    }

    @Test func `Keeps amounts from 1 to 1,000,000 dollars as they are`() {
        #expect(BudgetAmount.clamped(250.5) == 250.5)
        #expect(BudgetAmount.clamped(1_000_000) == 1_000_000)
        #expect(BudgetAmount.clamped(0) == 1)
        #expect(BudgetAmount.clamped(2_500_000) == 1_000_000)
    }
}
