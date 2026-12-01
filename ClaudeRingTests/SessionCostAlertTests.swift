import Foundation
import Synchronization
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

/// Monday, 30 November 2026, 08:00 UTC.
private let now = Date(timeIntervalSince1970: 1_796_025_600)

struct SessionCostAlertTests {
    private let store = TestDefaults()

    private func due(_ costs: [String: Double], amount: Double? = 50, at date: Date = now) -> [SessionCostAlert.Due] {
        SessionCostAlert.due(costs: costs, amount: amount, now: date, defaults: store.defaults)
    }

    @Test func `Tells once per session when its cost passes the amount`() {
        #expect(due(["a": 49.99]).isEmpty)

        let passed: [SessionCostAlert.Due] = due(["a": 52, "b": 10], at: now.addingTimeInterval(120))
        #expect(passed == [.init(sessionID: "a", cost: 52)])
        let later: [SessionCostAlert.Due] = due(["a": 80, "b": 50], at: now.addingTimeInterval(240))
        #expect(later == [.init(sessionID: "b", cost: 50)])
        #expect(due(["a": 90, "b": 60], at: now.addingTimeInterval(360)).isEmpty)
    }

    @Test func `Tells a session again after the amount was raised, not after it was lowered`() {
        #expect(due(["a": 52]) == [.init(sessionID: "a", cost: 52)])

        #expect(due(["a": 60], amount: 100).isEmpty)
        #expect(due(["a": 101], amount: 100) == [.init(sessionID: "a", cost: 101)])
        // Told at 100 already: a lower amount doesn't bring it up again.
        #expect(due(["a": 110, "b": 35], amount: 30) == [.init(sessionID: "b", cost: 35)])
        #expect(due(["a": 120], amount: 50).isEmpty)
    }

    @Test func `Doesn't tell a session again when the amount is raised to less than it had cost`() {
        #expect(due(["a": 61]) == [.init(sessionID: "a", cost: 61)])

        // Raised for fewer notifications: the session was past 55 dollars when it was told.
        #expect(due(["a": 62], amount: 55).isEmpty)
        #expect(due(["a": 70], amount: 65) == [.init(sessionID: "a", cost: 70)])
    }

    @Test func `Says nothing without an amount`() {
        #expect(due(["a": 500], amount: nil).isEmpty)
        #expect(due(["a": 500], amount: 0).isEmpty)
        // Nothing was used up meanwhile.
        #expect(due(["a": 500]) == [.init(sessionID: "a", cost: 500)])
    }

    @Test func `Keeps only the newest announcements`() {
        for index in 0...SessionCostAlert.rememberedCount {
            let date: Date = now.addingTimeInterval(Double(index) * 60)
            _ = due(["session-\(index)": 60], at: date)
        }
        let newest = "session-\(SessionCostAlert.rememberedCount)"
        let afterwards: Date = now.addingTimeInterval(86_400)

        let again: [SessionCostAlert.Due] = due(["session-0": 70, newest: 70], at: afterwards)

        #expect(again == [.init(sessionID: "session-0", cost: 70)])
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

/// Expensive sessions go through the notifier once each, and only while the
/// notification can go out, so nothing uses them up before.
@MainActor
struct SessionCostNotifierTests {
    private let store = TestDefaults()
    private let collected = Collected()

    private final class Collected {
        var requests: [UNNotificationRequest] = []
    }

    private func makeSettings(amount: Double? = 50) -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.expensiveSessionAmount = amount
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

    private func session(_ id: String?, project: String, pid: Int32 = 4_242) -> ClaudeSession {
        ClaudeSession(id: "\(pid)-\(id ?? "none")", pid: pid, projectName: project, workingFolderName: nil,
                      isBackground: false, activity: .working, since: now, sessionID: id)
    }

    private func usage(_ costs: [String: Double]) -> [String: SessionUsage] {
        var usage: [String: SessionUsage] = [:]
        for (id, cost) in costs {
            usage[id] = SessionUsage(cost: cost)
        }
        return usage
    }

    /// The identifier of a session's notification.
    private func identifier(_ sessionID: String, pid: Int32 = 4_242) -> String {
        SessionCostAlert.notificationPrefix + "\(pid)-\(sessionID)"
    }

    private var identifiers: [String] { collected.requests.map(\.identifier) }
    private var titles: [String] { collected.requests.map(\.content.title) }
    private var bodies: [String] { collected.requests.map(\.content.body) }

    @Test func `Sends an expensive session once, with the project and the cost`() async throws {
        let settings = makeSettings(amount: nil)
        let notifier = await makeNotifier(settings)
        let sessions: [ClaudeSession] = [session("a", project: "claude-ring"), session("b", project: "Ticketverkauf", pid: 4_343)]

        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 52.5]), now: now)
        #expect(collected.requests.isEmpty)

        settings.expensiveSessionAmount = 50
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 30, "b": 4]), now: now)
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 52.5, "b": 6]), now: now.addingTimeInterval(120))
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 80, "b": 8]), now: now.addingTimeInterval(240))

        let request = try #require(collected.requests.first)
        let cost = 52.5.formatted(.currency(code: "USD"))
        #expect(titles == ["Teure Sitzung"])
        #expect(request.content.body == "„claude-ring“ hat schon \(cost) zu API-Preisen gekostet.")
        #expect(request.identifier == identifier("a"))
        #expect(request.content.userInfo["pid"] as? Int == 4_242)

        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 90, "b": 51]), now: now.addingTimeInterval(360))
        #expect(identifiers == [identifier("a"), identifier("b", pid: 4_343)])
        #expect(bodies.last?.contains("Ticketverkauf") == true)
    }

    /// The sessions told are kept across launches: none comes again, but one
    /// that passed the amount while the app wasn't running is told while it runs.
    @Test func `Tells at launch only sessions that weren't told before`() async {
        let notifier = await makeNotifier(makeSettings())
        let sessions: [ClaudeSession] = [session("a", project: "claude-ring"), session("b", project: "Ticketverkauf", pid: 4_343)]
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 52, "b": 20]), now: now)

        let relaunched = await makeNotifier(AppSettings(defaults: store.defaults))
        relaunched.sessionCostChanged(sessions: sessions, usage: usage(["a": 70, "b": 55]), now: now.addingTimeInterval(3_600))
        relaunched.sessionCostChanged(sessions: sessions, usage: usage(["a": 75, "b": 60]), now: now.addingTimeInterval(3_720))

        #expect(identifiers == [identifier("a"), identifier("b", pid: 4_343)])
    }

    @Test func `Keeps a session for after a pause`() async {
        let settings = makeSettings()
        let notifier = await makeNotifier(settings)
        let sessions: [ClaudeSession] = [session("a", project: "claude-ring")]

        settings.notificationsPausedUntil = now.addingTimeInterval(3_600)
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 60]), now: now)
        #expect(collected.requests.isEmpty)

        // The pause is over. (Sending checks it against the real clock, so it's lifted here.)
        settings.notificationsPausedUntil = nil
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 65]), now: now.addingTimeInterval(7_200))
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 70]), now: now.addingTimeInterval(7_320))

        #expect(titles == ["Teure Sitzung"])
        #expect(bodies.first?.contains(65.0.formatted(.currency(code: "USD"))) == true)
    }

    @Test func `Keeps a session while notifications are off or not allowed`() async {
        let settings = makeSettings()
        settings.notificationsEnabled = false
        let permission = Permission(.denied)
        let notifier = await makeNotifier(settings, permission: permission)
        let sessions: [ClaudeSession] = [session("a", project: "claude-ring")]

        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 60]), now: now)
        settings.notificationsEnabled = true
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 60]), now: now.addingTimeInterval(120))
        #expect(collected.requests.isEmpty)

        permission.status = .authorized
        await notifier.refreshAuthorization()
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 60]), now: now.addingTimeInterval(240))

        #expect(titles == ["Teure Sitzung"])
    }

    @Test func `Tells again when the amount was raised, not when it was lowered`() async {
        let settings = makeSettings()
        let notifier = await makeNotifier(settings)
        let sessions: [ClaudeSession] = [session("a", project: "claude-ring"), session("b", project: "Ticketverkauf", pid: 4_343)]
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 52, "b": 10]), now: now)

        settings.expensiveSessionAmount = 100
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 60, "b": 12]), now: now.addingTimeInterval(120))
        #expect(collected.requests.count == 1)
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 101, "b": 14]), now: now.addingTimeInterval(240))
        #expect(collected.requests.count == 2)
        #expect(bodies.last?.contains(101.0.formatted(.currency(code: "USD"))) == true)

        settings.expensiveSessionAmount = 10
        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 110, "b": 15]), now: now.addingTimeInterval(360))

        #expect(collected.requests.count == 3)
        #expect(bodies.last?.contains("Ticketverkauf") == true)
    }

    /// Hook records of older versions name no session, and a session's first
    /// answer may still be missing from the transcripts.
    @Test func `Skips sessions without an ID or without answers`() async {
        let notifier = await makeNotifier(makeSettings())
        let sessions: [ClaudeSession] = [
            session(nil, project: "Ohne ID", pid: 4_141), session("new", project: "Neu", pid: 4_040),
            session("a", project: "claude-ring"),
        ]

        notifier.sessionCostChanged(sessions: sessions, usage: usage(["a": 60]), now: now)

        #expect(identifiers == [identifier("a")])
    }

    @Test func `Counts the subagents towards a session's cost`() async {
        let notifier = await makeNotifier(makeSettings())
        let sessions: [ClaudeSession] = [session("a", project: "claude-ring")]
        let main = TokenUsageRecord(date: now.addingTimeInterval(-600), model: "claude-opus-5-5",
                                    counts: .init(output: 1_000), cost: 30, sessionID: "a")
        let subagent = TokenUsageRecord(date: now.addingTimeInterval(-300), model: "claude-opus-5-5",
                                        counts: .init(output: 1_000), cost: 25, sessionID: "a", isSidechain: true)
        let records: [TokenUsageRecord] = [main, subagent]
        let sessionIDs: Set<String> = ["a"]

        let measured: [String: SessionUsage] = SessionUsage.bySession(records, sessionIDs: sessionIDs)
        notifier.sessionCostChanged(sessions: sessions, usage: measured, now: now)

        let cost: String = 55.0.formatted(.currency(code: "USD"))
        let expected: String = "„claude-ring“ hat schon \(cost) zu API-Preisen gekostet."
        #expect(bodies == [expected])
    }

    /// The pid of a session that ended may belong to another program by now.
    @Test func `Opens the statistics for a session that ended`() {
        let notifier = UsageNotifier(settings: AppSettings(defaults: store.defaults), defaults: store.defaults)
        var openedStatistics = 0
        var openedPopover = false
        notifier.openStatistics = { openedStatistics += 1 }
        notifier.showSessions = { openedPopover = true }

        notifier.showExpensiveSession(SessionNotificationInfo(), deliveredAt: now)
        // This process started after the notification, so it stands for another program.
        notifier.showExpensiveSession(SessionNotificationInfo(pid: getpid(), tty: "/dev/ttys001", hostBundleID: TerminalTab.iTermBundleID),
                                      deliveredAt: .distantPast)

        #expect(openedStatistics == 2)
        #expect(!openedPopover)
    }
}

@MainActor
struct ExpensiveSessionSettingsTests {
    private let store = TestDefaults()

    @Test func `Keeps the amount across launches`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.expensiveSessionAmount == nil)

        settings.expensiveSessionAmount = 75.5
        #expect(AppSettings(defaults: store.defaults).expensiveSessionAmount == 75.5)

        settings.expensiveSessionAmount = nil
        #expect(AppSettings(defaults: store.defaults).expensiveSessionAmount == nil)
    }

    @Test func `Reads the transcripts for expensive sessions only with notifications on`() {
        let settings = AppSettings(defaults: store.defaults)
        settings.showsTokenUsage = false
        settings.expensiveSessionAmount = 50
        settings.notificationsEnabled = false
        #expect(!settings.readsTokenUsage)

        settings.notificationsEnabled = true
        #expect(settings.readsTokenUsage)
        settings.expensiveSessionAmount = nil
        #expect(!settings.readsTokenUsage)
    }
}
