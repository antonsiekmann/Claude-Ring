import Foundation
import Testing
import UserNotifications
@testable import ClaudeRing

private let start = Date(timeIntervalSince1970: 1_000_000)

private func session(
    _ id: String, _ activity: ClaudeActivity, at offset: TimeInterval, isBackground: Bool = false
) -> ClaudeSession {
    ClaudeSession(id: id, pid: 100, projectName: "claude-ring", workingFolderName: nil,
                  isBackground: isBackground, activity: activity, since: start.addingTimeInterval(offset))
}

struct DoneAlertTrackerTests {
    @Test func `Reports a turn that worked long enough once the session is idle again`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        #expect(tracker.update([session("a", .idle, at: 1)], minimumWork: 60) == .init())
        #expect(tracker.update([session("a", .working, at: 10)], minimumWork: 60) == .init())

        let idle = session("a", .idle, at: 730)
        #expect(tracker.update([idle], minimumWork: 60).finished == [.init(session: idle, worked: 720, startedAt: start.addingTimeInterval(10))])
        // The same idle state in the next update is not new.
        #expect(tracker.update([idle], minimumWork: 60) == .init())
    }

    @Test func `Leaves out turns shorter than the minimum`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: 10)], minimumWork: 60)

        #expect(tracker.update([session("a", .idle, at: 50)], minimumWork: 60) == .init())
    }

    @Test func `Counts the work around a wait but not the wait itself`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: 0)], minimumWork: 60)
        _ = tracker.update([session("a", .waiting, at: 40)], minimumWork: 60)
        _ = tracker.update([session("a", .working, at: 640)], minimumWork: 60)

        let idle = session("a", .idle, at: 670)
        #expect(tracker.update([idle], minimumWork: 60).finished == [.init(session: idle, worked: 70, startedAt: start)])
    }

    @Test func `Leaves a turn that ends in a wait or with the session to others`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: 0), session("b", .working, at: 0)], minimumWork: 60)
        _ = tracker.update([session("a", .waiting, at: 300), session("b", .working, at: 0)], minimumWork: 60)

        // A wait that ends in idle, such as Esc at a question, and a session
        // that quit in the middle of its work.
        #expect(tracker.update([session("a", .idle, at: 320)], minimumWork: 60) == .init())
    }

    @Test func `Skips turns that began before the app was watching`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: -600)], minimumWork: 60)
        _ = tracker.update([session("a", .waiting, at: 100)], minimumWork: 60)
        _ = tracker.update([session("a", .working, at: 120)], minimumWork: 60)

        #expect(tracker.update([session("a", .idle, at: 900)], minimumWork: 60) == .init())
        // The next turn is seen whole.
        _ = tracker.update([session("a", .working, at: 1_000)], minimumWork: 60)
        #expect(tracker.update([session("a", .idle, at: 1_100)], minimumWork: 60).finished.count == 1)
    }

    @Test func `Skips background sessions`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: 0, isBackground: true)], minimumWork: 60)

        #expect(tracker.update([session("a", .idle, at: 600, isBackground: true)], minimumWork: 60) == .init())
    }

    @Test func `Takes an announcement back when the session goes on or ends`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: 0), session("b", .working, at: 0)], minimumWork: 60)
        _ = tracker.update([session("a", .idle, at: 600), session("b", .idle, at: 600)], minimumWork: 60)

        #expect(tracker.update([session("a", .working, at: 700), session("b", .idle, at: 600)], minimumWork: 60)
            == .init(outdated: ["a"]))
        #expect(tracker.update([session("a", .working, at: 700)], minimumWork: 60) == .init(outdated: ["b"]))
        // Nothing announced, nothing to take back.
        #expect(tracker.update([], minimumWork: 60) == .init())
    }

    /// A notification that waits for tmux checks this before it goes out.
    @Test func `Counts an announcement as due until the session goes on or ends`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: 0), session("b", .working, at: 0)], minimumWork: 60)
        #expect(!tracker.isAnnounced("a"))

        _ = tracker.update([session("a", .idle, at: 600), session("b", .idle, at: 30)], minimumWork: 60)
        #expect(tracker.isAnnounced("a"))
        // Too short for an announcement.
        #expect(!tracker.isAnnounced("b"))

        _ = tracker.update([session("a", .working, at: 700)], minimumWork: 60)
        #expect(!tracker.isAnnounced("a"))
        _ = tracker.update([session("a", .idle, at: 1_400)], minimumWork: 60)
        _ = tracker.update([], minimumWork: 60)
        #expect(!tracker.isAnnounced("a"))
    }

    @Test func `Starts over when the end of a turn fell between two updates`() {
        var tracker = DoneAlertTracker(watchingSince: start)
        _ = tracker.update([session("a", .working, at: 0)], minimumWork: 60)
        // Idle at 500 and a new prompt at 590 were never seen.
        _ = tracker.update([session("a", .working, at: 590)], minimumWork: 60)

        let idle = session("a", .idle, at: 640)
        #expect(tracker.update([idle], minimumWork: 30).finished == [.init(session: idle, worked: 50, startedAt: start.addingTimeInterval(590))])
    }

    @Test func `Writes short and long durations`() {
        #expect(DoneAlertTracker.durationText(45) == "45 Sek.")
        #expect(DoneAlertTracker.durationText(12 * 60 + 10) == "12 Min.")
        #expect(DoneAlertTracker.durationText(65 * 60) == "1 Std., 5 Min.")
    }
}

struct TurnEndingTests {
    private let folder = TemporaryFolder("turn-ending")

    private func write(_ json: String, id: String = "100-s") throws {
        try Data(json.utf8).write(to: folder.url.appending(path: "\(id).json"))
    }

    @Test func `Tells a finished turn from one cut short by an error`() throws {
        try write(#"{"pid":100,"event":"Stop","session":"s"}"#)
        #expect(TurnEnding.read(sessionID: "100-s", in: folder.url) == .finished)

        try write(#"{"pid":100,"event":"StopFailure","session":"s","error":"rate_limit"}"#)
        #expect(TurnEnding.read(sessionID: "100-s", in: folder.url) == .usageLimit)

        try write(#"{"pid":100,"event":"StopFailure","session":"s","error":"server_error"}"#)
        #expect(TurnEnding.read(sessionID: "100-s", in: folder.url) == .failed)
    }

    @Test func `Knows no ending for an interrupted turn or a missing file`() throws {
        // Claude Code marks a turn interrupted with Esc idle a minute later.
        try write(#"{"pid":100,"event":"Notification","session":"s","ntype":"idle_prompt"}"#)
        #expect(TurnEnding.read(sessionID: "100-s", in: folder.url) == nil)
        #expect(TurnEnding.read(sessionID: "200-s", in: folder.url) == nil)
    }
}

/// Collects what the notifier hands to macOS and takes back.
@MainActor
private final class NotificationLog {
    private(set) var delivered: [UNNotificationRequest] = []
    private(set) var withdrawn: [String] = []

    func deliver(_ request: UNNotificationRequest) {
        delivered.append(request)
    }

    func withdraw(_ identifiers: [String]) {
        withdrawn += identifiers
    }
}

@MainActor
struct DoneNotificationTests {
    private let store = TestDefaults()
    private let log = NotificationLog()

    private func makeNotifier(
        _ settings: AppSettings, ending: TurnEnding? = .finished, delay: Duration = .zero, inFront: Bool = false
    ) async -> UsageNotifier {
        let log = log
        let notifier = UsageNotifier(
            settings: settings, defaults: store.defaults,
            authorizationStatus: { .authorized },
            deliver: { log.deliver($0) }
        )
        notifier.turnEnding = { _ in ending }
        notifier.isInFront = { _ in inFront }
        notifier.sessionInfo = { SessionNotificationInfo(pid: $0.pid, tty: "/dev/ttys001", hostBundleID: TerminalTab.iTermBundleID) }
        notifier.withdrawDelivered = { log.withdraw($0) }
        notifier.doneDelay = delay
        await notifier.refreshAuthorization()
        return notifier
    }

    private func enabledSettings() -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        return settings
    }

    private func session(_ id: String, _ activity: ClaudeActivity, since: Date) -> ClaudeSession {
        ClaudeSession(id: id, pid: 4_242, projectName: "claude-ring", workingFolderName: nil,
                      isBackground: false, activity: activity, since: since)
    }

    /// A session that starts working now and stops after `seconds`.
    private func runTurn(_ notifier: UsageNotifier, id: String = "100-s", seconds: TimeInterval) {
        let begin = Date.now.addingTimeInterval(1)
        notifier.sessionsChanged([session(id, .working, since: begin)])
        notifier.sessionsChanged([session(id, .idle, since: begin.addingTimeInterval(seconds))])
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<3_000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func `Announces a finished turn with its project and how long it worked`() async throws {
        let notifier = await makeNotifier(enabledSettings())

        runTurn(notifier, seconds: 12 * 60 + 5)
        try await waitUntil { !log.delivered.isEmpty }

        let request = try #require(log.delivered.first)
        #expect(log.delivered.count == 1)
        #expect(request.identifier == "done-100-s")
        #expect(request.content.title == "Claude Code ist fertig")
        #expect(request.content.body == "claude-ring · nach 12 Min.")
        #expect(request.content.userInfo["pid"] as? Int == 4_242)
    }

    /// A click after the session ended still finds the terminal and its tab.
    @Test func `Remembers the session's terminal and tab for a click`() async throws {
        let notifier = await makeNotifier(enabledSettings())

        runTurn(notifier, seconds: 120)
        try await waitUntil { !log.delivered.isEmpty }

        let request = try #require(log.delivered.first)
        #expect(SessionNotificationInfo(userInfo: request.content.userInfo)
            == SessionNotificationInfo(pid: 4_242, tty: "/dev/ttys001", hostBundleID: TerminalTab.iTermBundleID))
    }

    @Test func `Names what the turn cost at API prices`() async throws {
        let notifier = await makeNotifier(enabledSettings())
        var asked: DateInterval?
        notifier.turnCost = { _, interval in
            asked = interval
            return 4.2
        }

        runTurn(notifier, seconds: 12 * 60 + 5)
        try await waitUntil { !log.delivered.isEmpty }

        #expect(log.delivered.first?.content.body == "claude-ring · nach 12 Min. · \(4.2.formatted(.currency(code: "USD"))) zu API-Preisen")
        #expect(abs((asked?.duration ?? 0) - (12 * 60 + 5)) < 1)
    }

    @Test func `Leaves out a cost below a cent`() async throws {
        let notifier = await makeNotifier(enabledSettings())
        notifier.turnCost = { _, _ in 0.004 }

        runTurn(notifier, seconds: 120)
        try await waitUntil { !log.delivered.isEmpty }

        #expect(log.delivered.first?.content.body == "claude-ring · nach 2 Min.")
    }

    @Test func `Names the usage limit when it cut the turn short`() async throws {
        let notifier = await makeNotifier(enabledSettings(), ending: .usageLimit)

        runTurn(notifier, seconds: 300)
        try await waitUntil { !log.delivered.isEmpty }

        #expect(log.delivered.map(\.content.title) == ["Claude Code hat das Nutzungslimit erreicht"])
    }

    @Test func `Stays quiet while the session's terminal is in front`() async throws {
        let notifier = await makeNotifier(enabledSettings(), inFront: true)

        runTurn(notifier, seconds: 300)
        try await Task.sleep(for: .milliseconds(100))

        #expect(log.delivered.isEmpty)
    }

    @Test func `Stays quiet after an interruption`() async throws {
        let notifier = await makeNotifier(enabledSettings(), ending: nil)

        runTurn(notifier, seconds: 300)
        try await Task.sleep(for: .milliseconds(100))

        #expect(log.delivered.isEmpty)
    }

    @Test func `Follows the switch and the minimum in the settings`() async throws {
        let settings = enabledSettings()
        settings.doneAlertMinimum = .minutes5
        let notifier = await makeNotifier(settings)

        runTurn(notifier, id: "1-s", seconds: 200)
        settings.notifiesWhenDone = false
        runTurn(notifier, id: "2-s", seconds: 900)
        settings.notifiesWhenDone = true
        settings.notificationsEnabled = false
        runTurn(notifier, id: "3-s", seconds: 900)
        try await Task.sleep(for: .milliseconds(100))

        #expect(log.delivered.isEmpty)
    }

    @Test func `Takes the announcement back once the session goes on`() async throws {
        let notifier = await makeNotifier(enabledSettings())
        runTurn(notifier, seconds: 120)
        try await waitUntil { !log.delivered.isEmpty }
        #expect(log.withdrawn.isEmpty)

        notifier.sessionsChanged([session("100-s", .working, since: .now.addingTimeInterval(200))])

        #expect(log.withdrawn == ["done-100-s"])
    }

    /// Such as a Stop hook that sends Claude back to work.
    @Test func `Says nothing when the session goes on right away`() async throws {
        let notifier = await makeNotifier(enabledSettings(), delay: .milliseconds(200))
        runTurn(notifier, seconds: 120)

        notifier.sessionsChanged([session("100-s", .working, since: .now.addingTimeInterval(200))])
        try await Task.sleep(for: .milliseconds(400))

        #expect(log.delivered.isEmpty)
    }
}

@MainActor
struct AlertSettingsTests {
    private let store = TestDefaults()

    @Test func `Starts with the done notification and the status check on and remembers changes`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.notifiesWhenDone)
        #expect(settings.doneAlertMinimum == .minute1)
        #expect(settings.checksAnthropicStatus)
        #expect(!settings.notifiesAboutIncidents)
        #expect(settings.dismissedStatusNote == nil)

        settings.notifiesWhenDone = false
        settings.doneAlertMinimum = .seconds30
        settings.checksAnthropicStatus = false
        settings.notifiesAboutIncidents = true
        settings.dismissedStatusNote = "2|a"

        let reloaded = AppSettings(defaults: store.defaults)
        #expect(!reloaded.notifiesWhenDone)
        #expect(reloaded.doneAlertMinimum == .seconds30)
        #expect(!reloaded.checksAnthropicStatus)
        #expect(reloaded.notifiesAboutIncidents)
        #expect(reloaded.dismissedStatusNote == "2|a")
    }
}
