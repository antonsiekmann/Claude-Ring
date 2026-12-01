import Foundation
import Synchronization
import Testing
@testable import ClaudeRing

private func record(
    _ event: String, pid: Int32 = 100, tool: String? = nil, ntype: String? = nil,
    source: String? = nil, error: String? = nil, cwd: String? = "/Users/me/projekt"
) -> HookEventRecord {
    HookEventRecord(pid: pid, event: event, session: "s", cwd: cwd, tool: tool, ntype: ntype,
                    source: source, reason: nil, error: error)
}

struct SessionReducerTests {
    @Test(arguments: [
        (record("SessionStart", source: "startup"), ClaudeActivity?.some(.idle)),
        (record("SessionStart", source: "resume"), .idle),
        (record("UserPromptSubmit"), .working),
        (record("PreToolUse", tool: "AskUserQuestion"), .waiting),
        (record("PreToolUse", tool: "ExitPlanMode"), .waiting),
        (record("PreToolUse", tool: "Bash"), .working),
        (record("PermissionRequest", tool: "Bash"), .working),
        (record("PermissionRequest", tool: "AskUserQuestion"), .waiting),
        (record("PostToolUse", tool: "Bash"), .working),
        (record("PostToolUseFailure", tool: "Bash"), .working),
        (record("Elicitation"), .waiting),
        (record("ElicitationResult"), .working),
        (record("Notification", ntype: "permission_prompt"), .waiting),
        (record("Notification", ntype: "elicitation_dialog"), .waiting),
        (record("Notification", ntype: "agent_needs_input"), .waiting),
        (record("Notification", ntype: "idle_prompt"), .idle),
        (record("Stop"), .idle),
        (record("StopFailure", error: "rate_limit"), .idle),
        (record("SessionEnd"), nil),
    ])
    func `Maps each hook event`(record: HookEventRecord, expected: ClaudeActivity?) {
        #expect(SessionReducer.activity(after: record, previous: .working) == expected)
    }

    @Test func `Keeps the previous state for events without meaning`() {
        #expect(SessionReducer.activity(after: record("Notification", ntype: "auth_success"), previous: .waiting) == .waiting)
        #expect(SessionReducer.activity(after: record("SessionStart", source: "compact"), previous: .working) == .working)
        #expect(SessionReducer.activity(after: record("CwdChanged"), previous: nil) == .idle)
    }

    @Test func `Clears a stuck state with the idle notification`() {
        #expect(SessionReducer.activity(after: record("Notification", ntype: "idle_prompt"), previous: .waiting) == .idle)
    }

    /// Nothing reports the approval, so the request alone would keep the
    /// session waiting while the approved tool runs.
    @Test func `Counts a permission prompt as a wait only once Claude Code reports it open`() {
        let request = record("PermissionRequest", tool: "Bash")
        #expect(SessionReducer.activity(after: request, previous: .working) == .working)
        #expect(SessionReducer.activity(after: request, previous: .idle) == .working)
        #expect(SessionReducer.activity(after: request, previous: nil) == .working)
        // Another prompt is still open.
        #expect(SessionReducer.activity(after: request, previous: .waiting) == .waiting)

        #expect(SessionReducer.activity(after: record("Notification", ntype: "permission_prompt"), previous: .working) == .waiting)
    }
}

private final class FakeProbe: ProcessProbing {
    private let alive: Mutex<Set<Int32>>

    init(alive: Set<Int32>) {
        self.alive = Mutex(alive)
    }

    func kill(_ pid: Int32) {
        _ = alive.withLock { $0.remove(pid) }
    }

    func isAlive(pid: Int32, recordedAt date: Date) -> Bool {
        alive.withLock { $0.contains(pid) }
    }
}

@MainActor
struct ClaudeSessionStoreTests {
    private let folder = TemporaryFolder("sessions")
    private let directory: URL
    private let probe = FakeProbe(alive: [100, 200, 300])
    private let store: ClaudeSessionStore

    init() throws {
        directory = folder.url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = ClaudeSessionStore(directory: directory, processProbe: probe)
    }

    private func write(_ json: String, pid: Int32 = 100, session: String = "s1", modified: Date = .now) throws {
        let url = directory.appending(path: "\(pid)-\(session).json")
        // Atomic like the hook script's mv, which is what the folder watcher sees.
        try Data(json.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    private func event(_ name: String, pid: Int32 = 100, cwd: String = "/Users/me/app", extra: String = "") -> String {
        #"{"v":1,"pid":\#(pid),"event":"\#(name)","session":"s","cwd":"\#(cwd)"\#(extra)}"#
    }

    /// What Claude Code sends while a permission prompt stays unanswered.
    private static let permissionPrompt = #","ntype":"permission_prompt""#

    @Test func `Shows one session per running process with its project`() throws {
        try write(event("UserPromptSubmit"))
        store.reloadNow()

        #expect(store.sessions.map(\.projectName) == ["app"])
        #expect(store.aggregate == .working)
        #expect(store.lastEventDate != nil)
    }

    @Test func `Marks sessions that run in the background`() throws {
        try write(event("SessionStart", pid: 100, extra: #","kind":"bg""#), pid: 100)
        try write(event("UserPromptSubmit", pid: 200), pid: 200)
        store.reloadNow()

        let background = Dictionary(uniqueKeysWithValues: store.sessions.map { ($0.pid, $0.isBackground) })
        #expect(background == [100: true, 200: false])
    }

    @Test func `Prefers waiting over working over idle`() throws {
        try write(event("Stop", pid: 100, cwd: "/a"), pid: 100)
        try write(event("UserPromptSubmit", pid: 200, cwd: "/b"), pid: 200)
        try write(event("Notification", pid: 300, cwd: "/c", extra: Self.permissionPrompt), pid: 300)
        store.reloadNow()

        #expect(store.aggregate == .waiting)
        #expect(store.sessions.map(\.activity) == [.waiting, .working, .idle])
    }

    /// The hook's `cwd` follows `cd` and subagents; the folder the session
    /// started in stays put.
    @Test(arguments: [
        (#","project":"/Users/me/shop-app""#, "/Users/me/shop-app/ios", "shop-app", String?.some("ios")),
        (#","project":"/Users/me/shop-app""#, "/Users/me/shop-app", "shop-app", nil),
        (#","project":"""#, "/Users/me/shop-app", "shop-app", nil),
        // Written by the hook script before version 4.
        ("", "/Users/me/shop-app/ios", "ios", nil),
    ])
    func `Names a session after the folder it started in`(project: String, cwd: String, name: String, folder: String?) throws {
        try write(event("PostToolUse", cwd: cwd, extra: project))
        store.reloadNow()

        let session = try #require(store.sessions.first)
        #expect(session.projectName == name)
        #expect(session.workingFolderName == folder)
    }

    @Test func `Keeps sessions with the same state and project in a stable order`() throws {
        let pids: [Int32] = [104, 101, 103, 100, 102, 105]
        let store = ClaudeSessionStore(directory: directory, processProbe: FakeProbe(alive: Set(pids)))
        let start = Date.now.addingTimeInterval(-60)
        for pid in pids {
            // The one working longest comes first, the others by process.
            try write(event("UserPromptSubmit", pid: pid), pid: pid, modified: pid == 105 ? start.addingTimeInterval(-60) : start)
        }

        for _ in 0..<10 {
            store.reloadNow()
            #expect(store.sessions.map(\.pid) == [105, 100, 101, 102, 103, 104])
        }
    }

    @Test func `Has no aggregate without sessions`() {
        store.reloadNow()
        #expect(store.sessions.isEmpty)
        #expect(store.aggregate == nil)
    }

    @Test func `Removes ended sessions and their files`() throws {
        try write(event("SessionEnd"))
        store.reloadNow()

        #expect(store.sessions.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test func `Drops sessions whose process is gone`() throws {
        try write(event("UserPromptSubmit"))
        store.reloadNow()
        #expect(store.aggregate == .working)

        probe.kill(100)
        store.reloadNow()

        #expect(store.sessions.isEmpty)
    }

    @Test func `Keeps only the newest file of a process`() throws {
        try write(event("Stop"), session: "old", modified: .now.addingTimeInterval(-600))
        try write(event("UserPromptSubmit"), session: "new")
        store.reloadNow()

        #expect(store.sessions.map(\.id) == ["100-new"])
        #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "100-old.json").path))
    }

    @Test func `Keeps the start time while the activity stays the same`() throws {
        let start = Date.now.addingTimeInterval(-120)
        try write(event("UserPromptSubmit"), modified: start)
        store.reloadNow()
        try write(event("PostToolUse"), modified: .now)
        store.reloadNow()

        let since = try #require(store.sessions.first?.since)
        #expect(abs(since.timeIntervalSince(start)) < 1)
    }

    @Test func `Keeps the state for an event without meaning`() throws {
        try write(event("Notification", extra: Self.permissionPrompt), modified: .now.addingTimeInterval(-5))
        store.reloadNow()
        try write(event("Notification", extra: #","ntype":"auth_success""#))
        store.reloadNow()

        #expect(store.aggregate == .waiting)
    }

    /// Approving fires no event, and the approved tool may run for minutes.
    @Test func `Waits and notifies only while a permission prompt stays unanswered`() throws {
        var alerts = WaitingAlertTracker(watchingSince: .distantPast)
        try write(event("PermissionRequest", extra: #","tool":"Bash""#), modified: .now.addingTimeInterval(-300))
        store.reloadNow()
        #expect(store.aggregate == .working)
        #expect(alerts.update(store.sessions).started.isEmpty)

        // The next prompt stays open, which Claude Code reports after 6 s.
        try write(event("PermissionRequest", extra: #","tool":"Bash""#), modified: .now.addingTimeInterval(-20))
        store.reloadNow()
        #expect(alerts.update(store.sessions).started.isEmpty)
        try write(event("Notification", extra: Self.permissionPrompt), modified: .now.addingTimeInterval(-14))
        store.reloadNow()
        #expect(store.aggregate == .waiting)
        #expect(alerts.update(store.sessions).started.map(\.id) == ["100-s1"])

        try write(event("PostToolUse", extra: #","tool":"Bash""#))
        store.reloadNow()
        #expect(alerts.update(store.sessions).ended == ["100-s1"])
    }

    @Test func `Keeps a question waiting through its permission request`() throws {
        let asked = Date.now.addingTimeInterval(-20)
        try write(event("PreToolUse", extra: #","tool":"AskUserQuestion""#), modified: asked)
        store.reloadNow()
        try write(event("PermissionRequest", extra: #","tool":"AskUserQuestion""#), modified: asked.addingTimeInterval(1))
        store.reloadNow()

        let session = try #require(store.sessions.first)
        #expect(session.activity == .waiting)
        // The wait keeps its start, and with it the notification's timer.
        #expect(abs(session.since.timeIntervalSince(asked)) < 1)
    }

    @Test func `Removes temporary files left behind by killed hooks`() throws {
        let old = directory.appending(path: ".tmp.111")
        let fresh = directory.appending(path: ".tmp.222")
        try Data("{}".utf8).write(to: old)
        try Data("{}".utf8).write(to: fresh)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-120)], ofItemAtPath: old.path)
        store.reloadNow()

        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
    }

    @Test func `Ignores hidden temporary files and broken records`() throws {
        try Data(event("UserPromptSubmit").utf8).write(to: directory.appending(path: ".tmp.123"))
        try Data("garbage".utf8).write(to: directory.appending(path: "100-x.json"))
        store.reloadNow()

        #expect(store.sessions.isEmpty)
    }

    @Test func `Reports a fresh rate limit failure`() throws {
        let calls = Mutex(0)
        store.onRateLimited = { calls.withLock { $0 += 1 } }
        try write(event("StopFailure", extra: #","error":"rate_limit""#))
        store.reloadNow()
        store.reloadNow()

        #expect(calls.withLock { $0 } == 1)
    }

    @Test func `Keeps watching after a restart that interrupted a pending reload`() async throws {
        store.start()
        try write(event("UserPromptSubmit"), session: "a")
        try await Task.sleep(for: .milliseconds(20)) // the event arrived, its reload is pending
        store.stop()
        store.start()
        try write(event("Notification", extra: Self.permissionPrompt), session: "a")

        for _ in 0..<600 where store.aggregate != .waiting {
            try await Task.sleep(for: .milliseconds(50))
        }
        store.stop()
        #expect(store.aggregate == .waiting)
    }

    @Test func `Picks up new files through the folder watcher`() async throws {
        store.start()
        defer { store.stop() }
        try write(event("UserPromptSubmit"))

        for _ in 0..<600 where store.aggregate == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(store.aggregate == .working)
    }
}

struct SystemProcessProbeTests {
    @Test func `Knows the running test process`() {
        #expect(SystemProcessProbe().isAlive(pid: getpid(), recordedAt: .now))
    }

    @Test func `Rejects launchd, the kernel and missing processes`() {
        let probe = SystemProcessProbe()
        #expect(!probe.isAlive(pid: 1, recordedAt: .now))
        #expect(!probe.isAlive(pid: 0, recordedAt: .now))
        #expect(!probe.isAlive(pid: 99_999, recordedAt: .now))
    }

    @Test func `Detects a reused process ID`() {
        // A record written before this process started belongs to another one.
        #expect(!SystemProcessProbe().isAlive(pid: getpid(), recordedAt: .now.addingTimeInterval(-86_400)))
    }
}
