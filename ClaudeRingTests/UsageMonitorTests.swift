import Foundation
import Observation
import Synchronization
import Testing
@preconcurrency import UserNotifications
@testable import ClaudeRing

// MARK: - Classification

struct UsageProblemTests {
    @Test func `Sorts failures by what they mean for the person`() {
        #expect(UsageProblem(CredentialError.notFound).isSignIn)
        #expect(UsageProblem(CredentialError.expired).isSignIn)
        #expect(UsageProblem(CredentialError.malformed).isSignIn)
        #expect(UsageProblem(UsageAPIError.unauthorized).isSignIn)
        #expect(UsageProblem(UsageAPIError.rateLimited(retryAfter: nil)) == .rateLimited)
        #expect(UsageProblem(URLError(.notConnectedToInternet)) == .offline)
        #expect(UsageProblem(URLError(.timedOut)) == .offline)
        #expect(UsageProblem(UsageAPIError.httpStatus(500)) == .serverError(500))
        #expect(UsageProblem(UsageAPIError.httpStatus(529)) == .serverError(529))
        #expect(UsageProblem(UsageAPIError.httpStatus(404)) == .other(UsageAPIError.httpStatus(404).localizedDescription))
        #expect(UsageProblem(CredentialError.timedOut) == .other(CredentialError.timedOut.localizedDescription))
    }

    @Test func `Asks for attention only when the person can do something`() {
        #expect(UsageProblem.signIn("x").needsAttention)
        #expect(UsageProblem.other("x").needsAttention)
        #expect(!UsageProblem.rateLimited.needsAttention)
        #expect(!UsageProblem.offline.needsAttention)
        #expect(!UsageProblem.serverError(503).needsAttention)
    }
}

// MARK: - Schedule

struct RefreshDueTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func `Is due once the interval since the last data is over`() {
        let due = RefreshSchedule.nextDue(lastUpdated: now.addingTimeInterval(-60), interval: .seconds(300), backoffUntil: nil)
        #expect(due == now.addingTimeInterval(240))
    }

    @Test func `Waits for a longer backoff`() {
        let due = RefreshSchedule.nextDue(
            lastUpdated: now.addingTimeInterval(-600), interval: .seconds(300), backoffUntil: now.addingTimeInterval(1_800)
        )
        #expect(due == now.addingTimeInterval(1_800))
    }

    @Test func `Is due right away without any data`() {
        #expect(RefreshSchedule.nextDue(lastUpdated: nil, interval: .seconds(300), backoffUntil: nil) <= now)
    }

    @Test func `Calls data outdated after three intervals, at least 15 minutes`() {
        #expect(!RefreshSchedule.isOutdated(lastUpdated: now.addingTimeInterval(-14 * 60), interval: .seconds(60), now: now))
        #expect(RefreshSchedule.isOutdated(lastUpdated: now.addingTimeInterval(-16 * 60), interval: .seconds(60), now: now))
        #expect(!RefreshSchedule.isOutdated(lastUpdated: now.addingTimeInterval(-25 * 60), interval: .seconds(600), now: now))
        #expect(RefreshSchedule.isOutdated(lastUpdated: now.addingTimeInterval(-31 * 60), interval: .seconds(600), now: now))
        #expect(RefreshSchedule.isOutdated(lastUpdated: nil, interval: .seconds(300), now: now))
    }
}

// MARK: - Reset

struct UsageResetTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func snapshot(sessionReset: Date, weeklyReset: Date) -> UsageSnapshot {
        UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 97, resetsAt: sessionReset),
            weekly: UsageWindowInfo(id: "weekly", usedPercent: 60, resetsAt: weeklyReset),
            scopedWeekly: [],
            breakdown: [.init(key: "claude_code", displayName: "Claude Code", percent: 40)],
            planName: "Max"
        )
    }

    @Test func `Shows a window as reset once its reset time has passed`() {
        let data = snapshot(sessionReset: now.addingTimeInterval(-1), weeklyReset: now.addingTimeInterval(86_400))

        let shown = data.resettingExpiredWindows(at: now)

        #expect(shown.session?.usedPercent == 0)
        #expect(shown.session?.resetsAt == nil)
        #expect(shown.weekly == data.weekly)
        #expect(shown.breakdown == data.breakdown)
    }

    @Test func `Drops the weekly breakdown together with the weekly window`() {
        let data = snapshot(sessionReset: now.addingTimeInterval(3_600), weeklyReset: now.addingTimeInterval(-1))

        #expect(data.resettingExpiredWindows(at: now).breakdown.isEmpty)
    }

    @Test func `Knows the next reset ahead`() {
        let data = snapshot(sessionReset: now.addingTimeInterval(3_600), weeklyReset: now.addingTimeInterval(86_400))

        #expect(data.nextReset(after: now) == now.addingTimeInterval(3_600))
        #expect(data.nextReset(after: now.addingTimeInterval(4_000)) == now.addingTimeInterval(86_400))
    }
}

// MARK: - Expired token

private actor ScriptedKeychain: KeychainReading {
    private var results: [Result<Data, CredentialError>]
    private(set) var reads = 0

    init(_ results: [Result<Data, CredentialError>]) {
        self.results = results
    }

    func set(_ results: [Result<Data, CredentialError>]) {
        self.results = results
    }

    func readSecret() async throws -> Data {
        reads += 1
        return try (results.count > 1 ? results.removeFirst() : results[0]).get()
    }
}

private func credentialsJSON(token: String, expiresAt: Date?) -> Data {
    let expiry = expiresAt.map { ", \"expiresAt\": \(Int($0.timeIntervalSince1970 * 1000))" } ?? ""
    return Data("""
    { "claudeAiOauth": { "accessToken": "\(token)"\(expiry), "subscriptionType": "max" } }
    """.utf8)
}

private let noFallbackFile = URL(filePath: "/nonexistent/credentials.json")

struct ExpiredTokenTests {
    @Test func `Reports an expired token instead of sending it`() async throws {
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "old", expiresAt: .now.addingTimeInterval(-3_600)))])
        let provider = CredentialProvider(keychain: keychain, fallbackFileURL: noFallbackFile)

        await #expect(throws: CredentialError.expired) { try await provider.credentials() }
        // Asked again within the reload interval: still expired, without reading the keychain again.
        await #expect(throws: CredentialError.expired) { try await provider.credentials() }
        #expect(await keychain.reads == 1)
    }
}

// MARK: - Monitor

/// Answers the usage requests of one test with scripted responses.
final class StubUsageServer: URLProtocol, @unchecked Sendable {
    enum Answer {
        case status(Int, body: String = "{}", headers: [String: String] = [:])
        case failure(URLError.Code)
    }

    private static let state = Mutex<(answers: [Answer], requests: Int)>(([], 0))

    static func reset(_ answers: [Answer]) {
        state.withLock { $0 = (answers, 0) }
    }

    static var requests: Int { state.withLock { $0.requests } }

    static let usageBody = #"{ "limits": [ { "kind": "session", "percent": 13, "resets_at": "2099-01-01T00:00:00Z" } ] }"#

    static func makeClient() -> UsageAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubUsageServer.self]
        return UsageAPIClient(session: URLSession(configuration: configuration))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let answer = Self.state.withLock { state -> Answer in
            state.requests += 1
            return state.answers.count > 1 ? state.answers.removeFirst() : state.answers.first ?? .status(500)
        }
        switch answer {
        case .status(let code, let body, let headers):
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        }
    }
}

private final class SwitchableLoginChecker: LoginChecking, @unchecked Sendable {
    private let value = Mutex(false)
    var hasLoginValue: Bool {
        get { value.withLock { $0 } }
        set { value.withLock { $0 = newValue } }
    }
    func hasLogin() async -> Bool { hasLoginValue }
}

/// Hands out the account profile a test sets, or fails like an unreadable file.
private final class ScriptedProfiles: AccountProfileReading, @unchecked Sendable {
    struct Unreadable: Error {}

    private let value = Mutex<Result<ClaudeAccountProfile?, Unreadable>>(.success(nil))

    func set(_ result: Result<ClaudeAccountProfile?, Unreadable>) {
        value.withLock { $0 = result }
    }

    func profile() async throws -> ClaudeAccountProfile? {
        try value.withLock { $0 }.get()
    }
}

@MainActor
@Suite(.serialized)
struct UsageMonitorTests {
    private let store = TestDefaults()

    private func makeMonitor(
        keychain: ScriptedKeychain,
        loginChecker: SwitchableLoginChecker = SwitchableLoginChecker(),
        profiles: ScriptedProfiles = ScriptedProfiles()
    ) -> UsageMonitor {
        UsageMonitor(
            settings: AppSettings(defaults: store.defaults),
            credentials: CredentialProvider(keychain: keychain, fallbackFileURL: noFallbackFile, minimumReloadInterval: .zero),
            apiClient: StubUsageServer.makeClient(),
            cache: nil,
            loginChecker: loginChecker,
            profileReader: profiles
        )
    }

    @Test func `Shows the plan Claude Code fetched from the account, also while throttled`() async {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody), .status(429)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let profiles = ScriptedProfiles()
        let monitor = makeMonitor(keychain: keychain, profiles: profiles)

        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.planName == "Max")

        profiles.set(.success(ClaudeAccountProfile(
            planDisplayName: "Ultra", organizationType: "claude_max", rateLimitTier: "default_claude_max_20x"
        )))
        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem == .rateLimited)
        #expect(monitor.planName == "Ultra")
        #expect(monitor.snapshot?.session?.usedPercent == 13)
    }

    @Test func `Shows the plan before any usage data arrived`() async {
        StubUsageServer.reset([.status(429)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let profiles = ScriptedProfiles()
        profiles.set(.success(ClaudeAccountProfile(planDisplayName: nil, organizationType: "claude_max", rateLimitTier: "default_claude_max_20x")))
        let monitor = makeMonitor(keychain: keychain, profiles: profiles)

        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.snapshot == nil)
        #expect(monitor.planName == "Max 20x")
    }

    @Test func `Reads the token again after Claude Code switched accounts`() async {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody), .status(200, body: StubUsageServer.usageBody), .status(429)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let profiles = ScriptedProfiles()
        profiles.set(.success(ClaudeAccountProfile(organizationType: "claude_max", accountID: "a", organizationID: "o1")))
        let monitor = makeMonitor(keychain: keychain, profiles: profiles)

        _ = await monitor.refreshAndScheduleNext()
        _ = await monitor.refreshAndScheduleNext()
        #expect(await keychain.reads == 1)

        profiles.set(.success(ClaudeAccountProfile(organizationType: "claude_pro", accountID: "b", organizationID: "o2")))
        _ = await monitor.refreshAndScheduleNext()

        #expect(await keychain.reads == 2)
        #expect(monitor.planName == "Pro")
        // The old account's numbers don't stay on screen under the new plan.
        #expect(monitor.snapshot == nil)
        #expect(monitor.needsAttention)
    }

    @Test func `Forgets the old account's data after a switch it didn't see`() async {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody), .status(429)])
        let profiles = ScriptedProfiles()
        profiles.set(.success(ClaudeAccountProfile(organizationType: "claude_max", accountID: "a", organizationID: "o1")))
        let cache = UsageSnapshotCache(defaults: store.defaults)
        let history = UsageHistory(defaults: nil)
        let weeklyPeaks = WeeklyPeakStore(fileURL: nil)
        func monitor() -> UsageMonitor {
            let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
            return UsageMonitor(
                settings: AppSettings(defaults: store.defaults),
                credentials: CredentialProvider(keychain: keychain, fallbackFileURL: noFallbackFile, minimumReloadInterval: .zero),
                apiClient: StubUsageServer.makeClient(), cache: cache, history: history, weeklyPeaks: weeklyPeaks,
                loginChecker: SwitchableLoginChecker(), profileReader: profiles
            )
        }
        _ = await monitor().refreshAndScheduleNext()
        // A week of the old account that ended yesterday.
        let reset: Date = .now.addingTimeInterval(-86_400)
        let ended = UsageSample(date: reset.addingTimeInterval(-3_600), session: nil, weekly: .init(usedPercent: 70, resetsAt: reset))
        weeklyPeaks.recordEndedWeeks(in: [ended], planName: "Max 20x")
        #expect(!history.samples.isEmpty)
        #expect(cache.load() != nil)
        #expect(!weeklyPeaks.weeks.isEmpty)

        // Another account signed in while Claude Ring wasn't running.
        profiles.set(.success(ClaudeAccountProfile(organizationType: "claude_pro", accountID: "b", organizationID: "o2")))
        let next = monitor()
        #expect(next.snapshot != nil)
        _ = await next.refreshAndScheduleNext()

        #expect(next.snapshot == nil)
        #expect(history.samples.isEmpty)
        #expect(weeklyPeaks.weeks.isEmpty)
        #expect(cache.load() == nil)
        // A hash, not the account's IDs.
        #expect(cache.account == UsageMonitor.fingerprint(of: "b/o2"))
        #expect(cache.account?.contains("o2") == false)
    }

    @Test func `Notices a switch across a sign-out`() async {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody), .status(200, body: StubUsageServer.usageBody), .status(429)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let profiles = ScriptedProfiles()
        profiles.set(.success(ClaudeAccountProfile(organizationType: "claude_max", accountID: "a", organizationID: "o1")))
        let history = UsageHistory(defaults: nil)
        let monitor = UsageMonitor(
            settings: AppSettings(defaults: store.defaults),
            credentials: CredentialProvider(keychain: keychain, fallbackFileURL: noFallbackFile, minimumReloadInterval: .zero),
            apiClient: StubUsageServer.makeClient(), cache: nil, history: history,
            loginChecker: SwitchableLoginChecker(), profileReader: profiles
        )
        _ = await monitor.refreshAndScheduleNext()

        profiles.set(.success(nil))
        _ = await monitor.refreshAndScheduleNext()
        profiles.set(.success(ClaudeAccountProfile(organizationType: "claude_pro", accountID: "b", organizationID: "o2")))
        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.snapshot == nil)
        #expect(history.samples.isEmpty)
        #expect(await keychain.reads == 2)
    }

    @Test func `Keeps the plan while Claude Code's file can't be read`() async {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let profiles = ScriptedProfiles()
        profiles.set(.success(ClaudeAccountProfile(planDisplayName: "Ultra", organizationType: "claude_max", rateLimitTier: nil)))
        let monitor = makeMonitor(keychain: keychain, profiles: profiles)

        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.snapshot?.planName == "Ultra")
        profiles.set(.failure(.init()))
        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem == nil)
        #expect(monitor.planName == "Ultra")
    }

    @Test func `Waits for the login without backing off and fetches once it appears`() async throws {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody)])
        let keychain = ScriptedKeychain([.failure(.notFound)])
        let login = SwitchableLoginChecker()
        let monitor = makeMonitor(keychain: keychain, loginChecker: login)

        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem?.isSignIn == true)
        #expect(monitor.needsAttention)
        #expect(monitor.nextAttempt == nil)
        #expect(StubUsageServer.requests == 0)

        await keychain.set([.success(credentialsJSON(token: "fresh", expiresAt: .now.addingTimeInterval(3_600)))])
        login.hasLoginValue = true
        await monitor.checkSignIn()
        try await waitUntil { monitor.snapshot != nil }

        #expect(monitor.problem == nil)
        #expect(monitor.snapshot?.session?.usedPercent == 13)
        #expect(StubUsageServer.requests == 1)
    }

    @Test func `Does not send a token the API has already turned down`() async {
        StubUsageServer.reset([.status(401)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "rejected", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()
        let afterFirst = StubUsageServer.requests
        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem?.isSignIn == true)
        #expect(afterFirst == 1)
        #expect(StubUsageServer.requests == afterFirst)
    }

    @Test func `Keeps the last data without alarm while Anthropic throttles`() async {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody), .status(429)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()
        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem == .rateLimited)
        #expect(!monitor.needsAttention)
        #expect(monitor.snapshot?.session?.usedPercent == 13)
        #expect(monitor.nextAttempt != nil)
    }

    @Test func `Retries soon without counting a missing connection as a failure`() async throws {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody), .failure(.notConnectedToInternet)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()
        let delay = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem == .offline)
        #expect(!monitor.needsAttention)
        #expect(delay <= RefreshSchedule.offlineRetry)
    }

    @Test func `Asks for attention when there is no data at all`() async {
        StubUsageServer.reset([.status(429)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem == .rateLimited)
        #expect(monitor.needsAttention)
    }

    @Test func `Sends a turned-down token once more when asked to refresh`() async throws {
        StubUsageServer.reset([.status(401)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)
        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.problem?.isSignIn == true)

        // The rejection has passed; the keychain still holds the same token.
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody)])
        monitor.refreshNow()
        try await waitUntil { monitor.problem == nil }

        #expect(StubUsageServer.requests == 1)
        #expect(monitor.snapshot?.session?.usedPercent == 13)
    }

    @Test func `Tries a turned-down token again after a while`() async throws {
        StubUsageServer.reset([.status(401), .status(200, body: StubUsageServer.usageBody)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()
        try await Task.sleep(for: .milliseconds(500))
        // Held back, which must not restart the wait.
        _ = await monitor.refreshAndScheduleNext()
        #expect(StubUsageServer.requests == 1)

        monitor.rejectedTokenRetry = .milliseconds(400)
        _ = await monitor.refreshAndScheduleNext()

        #expect(StubUsageServer.requests == 2)
        #expect(monitor.problem == nil)
    }

    private static let revokedBody = #"{"type":"error","error":{"type":"permission_error","message":"OAuth token has been revoked. Please obtain a new token."}}"#

    @Test func `Takes a 403 for a block on the way unless the token was revoked`() async throws {
        StubUsageServer.reset([.status(403, body: "<html>Access denied</html>", headers: ["Retry-After": "120"])])
        do {
            _ = try await StubUsageServer.makeClient().fetchUsage(accessToken: "t")
            Issue.record("A 403 must not count as data")
        } catch UsageAPIError.forbidden(let retryAfter) {
            #expect(retryAfter == .seconds(120))
        }

        StubUsageServer.reset([.status(403, body: Self.revokedBody)])
        do {
            _ = try await StubUsageServer.makeClient().fetchUsage(accessToken: "t")
            Issue.record("A 403 must not count as data")
        } catch UsageAPIError.unauthorized {}
    }

    @Test func `Keeps using the token after a 403 that isn't about it`() async {
        StubUsageServer.reset([
            .status(200, body: StubUsageServer.usageBody),
            .status(403, body: "<html>Access denied</html>"),
            .status(200, body: StubUsageServer.usageBody),
        ])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()
        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.problem == .blocked)
        #expect(!monitor.needsAttention)
        #expect(monitor.nextAttempt != nil)

        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.problem == nil)
        #expect(StubUsageServer.requests == 3)
    }

    @Test func `Holds back a revoked token`() async {
        StubUsageServer.reset([.status(403, body: Self.revokedBody)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()
        _ = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem?.isSignIn == true)
        #expect(StubUsageServer.requests == 1)
    }

    @Test func `Backs off quietly while Anthropic's servers fail`() async {
        StubUsageServer.reset([.status(200, body: StubUsageServer.usageBody), .status(503)])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let monitor = makeMonitor(keychain: keychain)

        _ = await monitor.refreshAndScheduleNext()
        let delay = await monitor.refreshAndScheduleNext()

        #expect(monitor.problem == .serverError(503))
        #expect(!monitor.needsAttention)
        #expect(monitor.snapshot?.session?.usedPercent == 13)
        #expect(delay > RefreshInterval.minutes5.duration)
        #expect(monitor.nextAttempt != nil)
    }

    @Test func `Marks the data as outdated in time, also while waiting long`() async throws {
        StubUsageServer.reset([.status(429, headers: ["Retry-After": "3600"])])
        let keychain = ScriptedKeychain([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        let cache = UsageSnapshotCache(defaults: store.defaults)
        let data = UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 13, resetsAt: nil),
            weekly: nil, scopedWeekly: [], breakdown: [], planName: nil
        )
        // Two seconds short of outdated: 15 minutes at the default interval.
        cache.save(data, fetchedAt: .now.addingTimeInterval(2 - RefreshSchedule.outdatedAfter.timeInterval))
        let monitor = UsageMonitor(
            settings: AppSettings(defaults: store.defaults),
            credentials: CredentialProvider(keychain: keychain, fallbackFileURL: noFallbackFile, minimumReloadInterval: .zero),
            apiClient: StubUsageServer.makeClient(),
            cache: cache,
            loginChecker: SwitchableLoginChecker()
        )

        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.problem == .rateLimited)
        #expect(!monitor.needsAttention)

        try await waitUntil(timeout: .seconds(10)) { monitor.needsAttention }

        #expect(monitor.needsAttention)
        #expect(StubUsageServer.requests == 1)
    }

    @Test func `Watches for the login again after another problem in between`() async throws {
        StubUsageServer.reset([.status(429), .status(401), .status(200, body: StubUsageServer.usageBody)])
        let keychain = ScriptedKeychain([.failure(.notFound)])
        let login = SwitchableLoginChecker()
        let monitor = makeMonitor(keychain: keychain, loginChecker: login)
        monitor.signInCheckInterval = .milliseconds(20)

        // No login: the watch starts.
        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.problem?.isSignIn == true)

        // A login, but Anthropic throttles: the watch ends.
        await keychain.set([.success(credentialsJSON(token: "t", expiresAt: .now.addingTimeInterval(3_600)))])
        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.problem == .rateLimited)
        try await Task.sleep(for: .milliseconds(300))

        // The token is turned down and the login is gone: a new watch …
        await keychain.set([.failure(.notFound)])
        _ = await monitor.refreshAndScheduleNext()
        #expect(monitor.problem?.isSignIn == true)

        // … fetches as soon as the login is back.
        await keychain.set([.success(credentialsJSON(token: "new", expiresAt: .now.addingTimeInterval(3_600)))])
        login.hasLoginValue = true
        try await waitUntil(timeout: .seconds(5)) { monitor.problem == nil }

        #expect(monitor.problem == nil)
        #expect(monitor.snapshot?.session?.usedPercent == 13)
    }

    /// Counted in tries, not by the clock: in a full, parallel run the main
    /// actor can stall longer than any deadline. `timeout` only scales them.
    private func waitUntil(timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool) async throws {
        let tries = max(3_000, Int(timeout.components.seconds) * 100)
        for _ in 0..<tries where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

// MARK: - Notification permission

private final class PermissionBox: @unchecked Sendable {
    private let lock = Mutex(UNAuthorizationStatus.denied)
    var status: UNAuthorizationStatus {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}

@MainActor
struct NotificationPermissionTests {
    private let store = TestDefaults()

    @Test func `Notices permission given in System Settings meanwhile`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let box = PermissionBox()
        let notifier = UsageNotifier(settings: settings, defaults: store.defaults, authorizationStatus: { box.status })
        await notifier.refreshAuthorization()
        #expect(notifier.authorization == .denied)

        box.status = .authorized
        notifier.evaluate(UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 5, resetsAt: nil),
            weekly: nil, scopedWeekly: [], breakdown: [], planName: nil
        ))
        for _ in 0..<3_000 where notifier.authorization != .authorized {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(notifier.authorization == .authorized)
    }
}

// MARK: - Notifications

/// Collects what the notifier hands to macOS.
@MainActor
private final class DeliveredNotifications {
    private(set) var requests: [UNNotificationRequest] = []

    var titles: [String] { requests.map(\.content.title) }

    func append(_ request: UNNotificationRequest) {
        requests.append(request)
    }
}

/// Stands in for the updater's newest release.
@MainActor
@Observable
private final class AvailableVersion {
    var version: AppVersion?
}

@MainActor
struct UsageNotifierTests {
    private let store = TestDefaults()
    private let delivered = DeliveredNotifications()

    private func makeNotifier(_ settings: AppSettings, permission: PermissionBox? = nil) async -> UsageNotifier {
        let delivered = delivered
        let notifier = UsageNotifier(
            settings: settings, defaults: store.defaults,
            authorizationStatus: { permission?.status ?? .authorized },
            deliver: { delivered.append($0) }
        )
        await notifier.refreshAuthorization()
        return notifier
    }

    private func snapshot(weekly: Double, opus: Double) -> UsageSnapshot {
        let resetsAt = Date.now.addingTimeInterval(3 * 86_400)
        return UsageSnapshot(
            session: UsageWindowInfo(id: "session", usedPercent: 10, resetsAt: .now.addingTimeInterval(3600)),
            weekly: UsageWindowInfo(id: "weekly", usedPercent: weekly, resetsAt: resetsAt),
            scopedWeekly: [UsageWindowInfo(id: "weekly_scoped_opus", modelName: "Opus", usedPercent: opus, resetsAt: resetsAt)],
            breakdown: [], planName: nil
        )
    }

    @Test func `Warns about the weekly limit of a single model by its name`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let notifier = await makeNotifier(settings)

        notifier.evaluate(snapshot(weekly: 60, opus: 85))
        notifier.evaluate(snapshot(weekly: 60, opus: 96))

        #expect(delivered.requests.map(\.identifier) == ["weekly_scoped_opus-warning", "weekly_scoped_opus-critical"])
        #expect(delivered.titles == ["Claude-Limit „Woche (Opus)“ zu 85 % genutzt", "Claude-Limit „Woche (Opus)“ fast aufgebraucht"])
    }

    @Test func `Leaves the limits of single models to the weekly switch`() async {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.notifiesForWeekly = false
        let notifier = await makeNotifier(settings)

        notifier.evaluate(snapshot(weekly: 97, opus: 97))

        #expect(delivered.requests.isEmpty)
    }

    @Test func `Announces a version that arrived while notifications were off once they are switched on`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        let notifier = await makeNotifier(settings)
        let available = AvailableVersion()
        available.version = AppVersion("1.2.9")
        let task = Task { await notifier.announceUpdates(of: { available.version }) }
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(delivered.requests.isEmpty)

        settings.notificationsEnabled = true
        try await waitUntil { !delivered.requests.isEmpty }
        #expect(delivered.titles == ["Claude Ring 1.2.9 ist verfügbar"])

        // Switching off and on again doesn't repeat it; a newer version comes.
        settings.notificationsEnabled = false
        settings.notificationsEnabled = true
        try await Task.sleep(for: .milliseconds(100))
        available.version = AppVersion("1.2.10")
        try await waitUntil { delivered.requests.count > 1 }
        #expect(delivered.titles == ["Claude Ring 1.2.9 ist verfügbar", "Claude Ring 1.2.10 ist verfügbar"])
    }

    @Test func `Announces a waiting version as soon as notifications are allowed`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let permission = PermissionBox()
        permission.status = .notDetermined
        let notifier = await makeNotifier(settings, permission: permission)
        let available = AvailableVersion()
        available.version = AppVersion("1.2.9")
        let task = Task { await notifier.announceUpdates(of: { available.version }) }
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(delivered.requests.isEmpty)

        permission.status = .authorized
        await notifier.refreshAuthorization()
        try await waitUntil { !delivered.requests.isEmpty }
        #expect(delivered.titles == ["Claude Ring 1.2.9 ist verfügbar"])
    }

    /// Remembered as announced only once it goes out: posting during the
    /// pause would drop it for good.
    @Test func `Announces a version that arrived during a pause once it is lifted`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.notificationsPausedUntil = Date.now.addingTimeInterval(3_600)
        let notifier = await makeNotifier(settings)
        let available = AvailableVersion()
        available.version = AppVersion("1.2.9")
        let task = Task { await notifier.announceUpdates(of: { available.version }) }
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(delivered.requests.isEmpty)

        settings.notificationsPausedUntil = nil
        try await waitUntil { !delivered.requests.isEmpty }
        #expect(delivered.titles == ["Claude Ring 1.2.9 ist verfügbar"])
    }

    /// Nothing changes when a pause runs out; it comes all the same.
    @Test func `Announces a version that arrived during a pause when the pause runs out`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        let pauseEnd: Date = Date.now.addingTimeInterval(1)
        settings.notificationsPausedUntil = pauseEnd
        let notifier = await makeNotifier(settings)
        let available = AvailableVersion()
        available.version = AppVersion("1.2.9")
        let task = Task { await notifier.announceUpdates(of: { available.version }) }
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        // Only while it still runs: a busy machine may only get here later.
        if Date.now < pauseEnd {
            #expect(delivered.requests.isEmpty)
        }

        try await waitUntil { !delivered.requests.isEmpty }
        #expect(delivered.titles == ["Claude Ring 1.2.9 ist verfügbar"])
    }

    @Test func `Announces a version the quiet hours held as soon as they are switched off`() async throws {
        let settings = AppSettings(defaults: store.defaults)
        settings.notificationsEnabled = true
        settings.quietHoursEnabled = true
        // Around the real clock, which the announcement goes by.
        let minute: Int = QuietHours.minute(of: .now)
        settings.quietHoursStart = (minute + QuietHours.minutesPerDay - 60) % QuietHours.minutesPerDay
        settings.quietHoursEnd = (minute + 60) % QuietHours.minutesPerDay
        let notifier = await makeNotifier(settings)
        let available = AvailableVersion()
        available.version = AppVersion("1.2.9")
        let task = Task { await notifier.announceUpdates(of: { available.version }) }
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        #expect(delivered.requests.isEmpty)

        settings.quietHoursEnabled = false
        try await waitUntil { !delivered.requests.isEmpty }
        #expect(delivered.titles == ["Claude Ring 1.2.9 ist verfügbar"])
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<3_000 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
