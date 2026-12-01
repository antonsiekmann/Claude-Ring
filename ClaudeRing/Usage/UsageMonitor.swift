import CryptoKit
import Foundation
import Observation
import OSLog

/// What a failed refresh means for the person looking at the menu bar.
enum UsageProblem: Equatable, Sendable {
    /// No Claude Code login, or its token expired or was turned down. Fixed
    /// by running `claude`; the app watches the keychain instead of retrying.
    case signIn(String)
    /// Anthropic throttles the usage endpoint. Nothing to do; the last data stays.
    case rateLimited
    /// Something on the way, such as a VPN or firewall, turned the request
    /// down (HTTP 403). Handled like throttling, but named.
    case blocked
    /// No connection right now.
    case offline
    /// Anthropic's servers fail (HTTP 5xx). Nothing to do; the last data stays.
    case serverError(Int)
    /// Anything else, such as an unexpected answer.
    case other(String)

    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
        .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff,
    ]

    init(_ error: Error) {
        switch error {
        case CredentialError.notFound, CredentialError.expired, CredentialError.malformed, UsageAPIError.unauthorized:
            self = .signIn(error.localizedDescription)
        case UsageAPIError.rateLimited:
            self = .rateLimited
        case UsageAPIError.forbidden:
            self = .blocked
        case let error as URLError where Self.offlineCodes.contains(error.code):
            self = .offline
        case UsageAPIError.httpStatus(let code) where code >= 500:
            self = .serverError(code)
        default:
            self = .other(error.localizedDescription)
        }
    }

    var isSignIn: Bool {
        if case .signIn = self { true } else { false }
    }

    /// Something the person can or should act on. Throttling, failing
    /// servers and a short time offline are not; the last data stays in view
    /// without alarm until it is outdated.
    var needsAttention: Bool {
        switch self {
        case .signIn, .other: true
        case .rateLimited, .blocked, .offline, .serverError: false
        }
    }

    var message: String {
        switch self {
        case .signIn(let message), .other(let message):
            message
        case .rateLimited:
            String(localized: "Anthropic drosselt die Abfragen gerade.")
        case .blocked:
            String(localized: "Die Abfrage wurde abgewiesen, etwa von einem VPN oder einer Firewall.")
        case .offline:
            String(localized: "Gerade keine Internetverbindung.")
        case .serverError(let code):
            String(localized: "Anthropic hat gerade Serverprobleme (HTTP \(code)).")
        }
    }
}

/// Owns the polling loop and the latest usage data for the UI.
///
/// Polling is deliberately frugal: it follows the interval from the settings
/// with timer tolerance, backs off after failures, honors `Retry-After`, and
/// pauses while the Mac sleeps, the screen is locked or the displays are off.
/// A missing or expired login doesn't back off: the app watches the keychain
/// instead and fetches as soon as Claude Code has signed in again.
@MainActor
@Observable
final class UsageMonitor {
    /// Last successfully fetched data. Kept around when a refresh fails so the
    /// menu bar keeps showing the most recent known value. Windows past their
    /// reset time show as reset.
    private(set) var snapshot: UsageSnapshot?
    /// Why the most recent refresh failed, if it did.
    private(set) var problem: UsageProblem?
    /// Data too old to show without a hint (see `RefreshSchedule.isOutdated`).
    private(set) var isOutdated = false
    private(set) var isRefreshing = false
    private(set) var lastUpdated: Date?
    /// Expiry of the token used for the last request, for the settings window.
    private(set) var tokenExpiry: Date?
    /// When the next request happens after a failure.
    private(set) var nextAttempt: Date?
    /// What Claude Code last stored about the account's plan. Read before
    /// every request, whatever its outcome, and kept when the file can't be
    /// read for a moment, so the plan tag doesn't flicker.
    private(set) var profile: ClaudeAccountProfile?

    var errorMessage: String? { problem?.message }

    /// The plan for the tag in the popover and the settings. Follows Claude
    /// Code's account profile even while the usage endpoint throttles; the
    /// plan stored with the usage data is the fallback.
    var planName: String? {
        PlanName.make(profile: profile, subscriptionType: nil, rateLimitTier: nil) ?? snapshot?.planName
    }

    /// Whether the menu bar marks the data and the popover warns: for problems
    /// the person can fix, for outdated data, and when there is no data at all.
    var needsAttention: Bool {
        guard let problem else { return false }
        return problem.needsAttention || isOutdated || snapshot == nil
    }

    /// What blocks requests while `problem` is `.signIn`.
    private enum SignInIssue: Equatable {
        /// No usable login in the keychain.
        case missing
        /// The API turned this token down at that time; another one is
        /// needed, or the time in `rejectedTokenRetry` has to pass.
        case rejected(token: String, at: Date)
    }

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let credentials: CredentialProvider
    @ObservationIgnored private let apiClient: UsageAPIClient
    @ObservationIgnored private let loginChecker: any LoginChecking
    @ObservationIgnored private let profileReader: any AccountProfileReading
    @ObservationIgnored private let activity = SystemActivityObserver()
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var settingsTask: Task<Void, Never>?
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var resetTask: Task<Void, Never>?
    @ObservationIgnored private var outdatedTask: Task<Void, Never>?
    /// A replaced refresh may still be winding down while the next one runs.
    @ObservationIgnored private var activeRefreshes = 0 {
        didSet { isRefreshing = activeRefreshes > 0 }
    }
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private var retryAfter: Duration?
    @ObservationIgnored private var isRateLimited = false
    @ObservationIgnored private var signInIssue: SignInIssue?
    @ObservationIgnored private let cache: UsageSnapshotCache?
    /// Every successful reading, for the forecast and the history chart.
    @ObservationIgnored let history: UsageHistory?
    /// Each week's highest weekly usage beyond the history's eight days,
    /// for the statistics.
    @ObservationIgnored let weeklyPeaks: WeeklyPeakStore?
    /// While backing off after failures, automatic triggers must not fetch.
    @ObservationIgnored private var backoffUntil: Date?
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "usage")

    /// How often the keychain is checked while waiting for a login; nil turns
    /// the watch off, as in tests that don't ask for it. Internal for tests.
    @ObservationIgnored var signInCheckInterval: Duration? = AppEnvironment.isRunningTests ? nil : .seconds(30)
    /// How long a token the API turned down is held back before automatic
    /// refreshes send it again, in case the rejection was a passing one.
    /// Claude Code waits an hour too; a click sends it at once. Internal for tests.
    @ObservationIgnored var rejectedTokenRetry: Duration = .seconds(60 * 60)
    /// Automatic triggers leave data this young alone.
    private static let minimumAutomaticAge: TimeInterval = 60
    /// The account the data shown and the history belong to, as a
    /// fingerprint. Kept across launches and sign-outs, so a switch counts
    /// whenever it happened.
    @ObservationIgnored private var knownAccount: String?

    init(
        settings: AppSettings,
        credentials: CredentialProvider = CredentialProvider(),
        apiClient: UsageAPIClient = UsageAPIClient(),
        cache: UsageSnapshotCache? = AppEnvironment.isRunningTests ? nil : UsageSnapshotCache(defaults: .standard),
        history: UsageHistory? = AppEnvironment.isRunningTests ? nil : .standard,
        weeklyPeaks: WeeklyPeakStore? = AppEnvironment.isRunningTests ? nil : .standard,
        loginChecker: any LoginChecking = SecurityToolLoginChecker(),
        profileReader: any AccountProfileReading = ClaudeConfigProfileReader()
    ) {
        self.settings = settings
        self.credentials = credentials
        self.apiClient = apiClient
        self.cache = cache
        self.history = history
        self.weeklyPeaks = weeklyPeaks
        self.loginChecker = loginChecker
        self.profileReader = profileReader
        knownAccount = cache?.account
        if let cached = cache?.load() {
            lastUpdated = cached.fetchedAt
            show(cached.snapshot)
        }
    }

    /// Starts polling and the sleep/lock observation. Safe to call more than once.
    func start() {
        guard settingsTask == nil, !AppEnvironment.isRunningTests else { return }

        activity.onChange = { [weak self] isPaused in
            guard let self else { return }
            if isPaused {
                logger.info("Polling paused")
                stopPolling()
            } else {
                logger.info("Polling resumed")
                // Give the network a moment, but keep any wait that failures
                // or the server's Retry-After asked for.
                startPolling(after: max(.seconds(3), durationUntilDue()))
            }
        }
        activity.start()

        let settings = settings
        settingsTask = Task { [weak self] in
            // The first value is the current interval and starts polling; a
            // changed interval only moves the next request.
            var isFirst = true
            for await _ in Observations({ settings.refreshInterval }) {
                guard let self else { return }
                startPolling(after: isFirst ? .zero : durationUntilDue())
                isFirst = false
            }
        }
    }

    #if DEBUG
    /// Shows fixed data without network access, for previews and snapshot tests.
    func showPreview(snapshot: UsageSnapshot?, problem: UsageProblem? = nil, nextAttempt: Date? = nil) {
        self.snapshot = snapshot
        self.problem = problem
        self.nextAttempt = nextAttempt
        lastUpdated = snapshot == nil ? nil : .now
    }
    #endif

    /// Stops polling and every observation for good.
    func stop() {
        settingsTask?.cancel()
        settingsTask = nil
        activity.onChange = nil
        activity.stop()
        stopPolling()
        signInTask?.cancel()
        signInTask = nil
        resetTask?.cancel()
        resetTask = nil
        outdatedTask?.cancel()
        outdatedTask = nil
    }

    /// Called when the popover opens: refreshes data older than a few
    /// minutes, or checks right away whether the missing login is there now.
    func refreshIfStale() {
        if problem?.isSignIn == true {
            Task { await checkSignIn() }
            return
        }
        guard RefreshSchedule.isStale(lastUpdated: lastUpdated, now: .now) else { return }
        refreshUnlessBackingOff()
    }

    /// For automatic triggers: fetches now unless earlier failures (or the
    /// server's Retry-After) asked to wait, a request is running already or
    /// the data is only a minute old. A manual refresh ignores this.
    func refreshUnlessBackingOff() {
        if let backoffUntil, backoffUntil > .now { return }
        guard activeRefreshes == 0 else { return }
        if let lastUpdated, Date.now.timeIntervalSince(lastUpdated) < Self.minimumAutomaticAge { return }
        startPolling(after: .zero)
    }

    /// Fetches now and restarts the timer from here. A token the API turned
    /// down is sent once more, since the rejection may have passed; another
    /// rejection holds it back again.
    func refreshNow() {
        if case .rejected = signInIssue { signInIssue = nil }
        startPolling(after: .zero)
    }

    /// Looks only at the keychain, without a request: is there a usable login
    /// now? If so, fetches right away. Reading the secret is limited to once a
    /// minute by `CredentialProvider`; whether a login exists at all is asked
    /// without the secret, which never shows a password dialog.
    func checkSignIn() async {
        guard problem?.isSignIn == true, let issue = signInIssue else { return }
        let isReady: Bool
        switch issue {
        case .missing:
            if await loginChecker.hasLogin() {
                isReady = await credentials.availableCredentials() != nil
            } else {
                isReady = false
            }
        case .rejected(let token, _):
            isReady = ((try? await credentials.credentials(replacingRejected: token)) ?? nil) != nil
        }
        guard isReady, problem?.isSignIn == true else { return }
        logger.info("Login available again")
        refreshNow()
    }

    private func startPolling(after initialDelay: Duration) {
        pollingTask?.cancel()
        guard !activity.isPaused else { return }
        pollingTask = Task { [weak self] in
            if initialDelay > .zero {
                try? await Task.sleep(for: initialDelay)
            }
            while !Task.isCancelled {
                guard let delay = await self?.refreshAndScheduleNext() else { return }
                do {
                    try await Task.sleep(for: delay, tolerance: RefreshSchedule.tolerance(for: delay))
                } catch {
                    return // cancelled
                }
            }
        }
    }

    private func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    private func durationUntilDue(now: Date = .now) -> Duration {
        let due = RefreshSchedule.nextDue(lastUpdated: lastUpdated, interval: settings.refreshInterval.duration, backoffUntil: backoffUntil)
        return .seconds(max(0, due.timeIntervalSince(now)))
    }

    /// Internal for tests.
    func refreshAndScheduleNext() async -> Duration {
        await refresh()
        let interval = settings.refreshInterval.duration
        let delay: Duration
        switch problem {
        case .offline:
            delay = min(interval, RefreshSchedule.offlineRetry)
        case .signIn:
            // The keychain watch fetches as soon as the login is back.
            delay = interval
        case .rateLimited, .blocked, .serverError, .other, nil:
            delay = RefreshSchedule.delay(
                interval: interval,
                consecutiveFailures: consecutiveFailures,
                isRateLimited: isRateLimited,
                retryAfter: retryAfter
            )
        }
        let backsOff = switch problem {
        case .rateLimited, .blocked, .serverError, .other: true
        case .offline, .signIn, nil: false
        }
        backoffUntil = backsOff ? .now.addingTimeInterval(delay.timeInterval) : nil
        nextAttempt = problem == nil || problem?.isSignIn == true ? nil : .now.addingTimeInterval(delay.timeInterval)
        if let problem {
            logger.info("Next attempt in \(Int(delay.timeInterval), privacy: .public) s after \(String(describing: problem), privacy: .public) (Retry-After: \(self.retryAfter.map { String(Int($0.timeInterval)) } ?? "none", privacy: .public))")
        }
        return delay
    }

    private func refresh() async {
        activeRefreshes += 1
        defer { activeRefreshes -= 1 }
        await loadProfile()

        var sentToken: String?
        do {
            var oauth = try await credentials.credentials()
            if case .rejected(let rejected, let rejectedAt) = signInIssue, oauth.accessToken == rejected,
               Date.now.timeIntervalSince(rejectedAt) < rejectedTokenRetry.timeInterval {
                // Don't send a token the API has just turned down. Thrown
                // without `sentToken`, so the rejection keeps its time.
                guard let fresh = try await credentials.credentials(replacingRejected: rejected) else {
                    throw UsageAPIError.unauthorized
                }
                oauth = fresh
            }
            let response: UsageResponse
            do {
                sentToken = oauth.accessToken
                response = try await apiClient.fetchUsage(accessToken: oauth.accessToken)
            } catch UsageAPIError.unauthorized {
                // Claude Code may have refreshed the token in the meantime.
                guard let fresh = try await credentials.credentials(replacingRejected: oauth.accessToken) else {
                    throw UsageAPIError.unauthorized
                }
                oauth = fresh
                sentToken = oauth.accessToken
                response = try await apiClient.fetchUsage(accessToken: oauth.accessToken)
            }
            let fetched = UsageSnapshot(response: response, credentials: oauth, profile: profile)
            let now = Date.now
            tokenExpiry = oauth.expiryDate
            lastUpdated = now
            show(fetched)
            problem = nil
            isOutdated = false
            outdatedTask?.cancel()
            outdatedTask = nil
            consecutiveFailures = 0
            retryAfter = nil
            isRateLimited = false
            signInIssue = nil
            stopWatchingSignIn()
            cache?.save(fetched, fetchedAt: now)
            history?.record(fetched, at: now)
            logger.info("Usage refreshed, session \(self.snapshot?.session?.usedPercent ?? -1, privacy: .public) % used")
        } catch is CancellationError {
            // A newer refresh replaced this one.
        } catch let error as URLError where error.code == .cancelled {
            // Same, surfaced by URLSession.
        } catch {
            let problem = UsageProblem(error)
            self.problem = problem
            switch problem {
            case .signIn:
                // A local problem: no backoff, the keychain is watched instead.
                if case UsageAPIError.unauthorized = error {
                    // Without `sentToken` the token was held back and stays
                    // rejected since the time it was turned down.
                    if let sentToken { signInIssue = .rejected(token: sentToken, at: .now) }
                } else {
                    signInIssue = .missing
                }
                retryAfter = nil
                isRateLimited = false
                startWatchingSignIn()
            case .rateLimited, .blocked:
                consecutiveFailures += 1
                switch error {
                case UsageAPIError.rateLimited(let serverDelay), UsageAPIError.forbidden(let serverDelay):
                    retryAfter = serverDelay
                default:
                    break
                }
                isRateLimited = true
            case .offline:
                retryAfter = nil
                isRateLimited = false
            case .serverError, .other:
                consecutiveFailures += 1
                retryAfter = nil
                isRateLimited = false
            }
            isOutdated = RefreshSchedule.isOutdated(lastUpdated: lastUpdated, interval: settings.refreshInterval.duration, now: .now)
            scheduleOutdatedMark()
            logger.error("Usage refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Plan

    private func loadProfile() async {
        let fresh: ClaudeAccountProfile?
        do {
            fresh = try await profileReader.profile()
        } catch {
            logger.error("Could not read Claude Code's account profile: \(error.localizedDescription, privacy: .public)")
            return
        }
        // After a switch to another account, the cached token still belongs
        // to the old one until it expires; read the new one now. The account
        // is remembered across launches and sign-outs, so a switch while the
        // app wasn't running, or after signing out, counts as well.
        if let identity = fresh?.identity {
            let account = Self.fingerprint(of: identity)
            if let knownAccount, knownAccount != account {
                logger.info("Claude Code switched accounts")
                await credentials.invalidate()
                forgetAccountData()
            }
            if knownAccount != account {
                knownAccount = account
                cache?.account = account
            }
        }
        profile = fresh
    }

    /// Enough of a hash to tell accounts apart, without keeping their IDs.
    nonisolated static func fingerprint(of identity: String) -> String {
        SHA256.hash(data: Data(identity.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// The usage shown and the failures counted belong to the previous
    /// account; none of it may appear under the new account's plan, also
    /// not its weeks.
    private func forgetAccountData() {
        show(nil)
        cache?.clear()
        history?.removeAll()
        weeklyPeaks?.removeAll()
        lastUpdated = nil
        tokenExpiry = nil
        isOutdated = false
        nextAttempt = nil
        consecutiveFailures = 0
        retryAfter = nil
        isRateLimited = false
        backoffUntil = nil
        signInIssue = nil
        outdatedTask?.cancel()
        outdatedTask = nil
    }

    // MARK: - Waiting for a login

    private func startWatchingSignIn() {
        guard signInTask == nil, let interval = signInCheckInterval else { return }
        signInTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval, tolerance: interval / 6)
                guard !Task.isCancelled, let self else { return }
                guard self.problem?.isSignIn == true else {
                    // Let go, so the next sign-in problem starts a new watch.
                    // Not cancelled, so no newer watch has replaced this one.
                    self.signInTask = nil
                    return
                }
                await self.checkSignIn()
            }
        }
    }

    private func stopWatchingSignIn() {
        signInTask?.cancel()
        signInTask = nil
    }

    // MARK: - Outdated data

    /// Marks the data in view as outdated once it is, also during a long
    /// wait (a 429 backoff or `Retry-After`) in which no request fails.
    private func scheduleOutdatedMark() {
        outdatedTask?.cancel()
        outdatedTask = nil
        guard problem != nil, !isOutdated, let lastUpdated else { return }
        let interval = settings.refreshInterval.duration
        let outdatedAt = lastUpdated.addingTimeInterval(max(RefreshSchedule.outdatedAfter, interval * 3).timeInterval)
        outdatedTask = Task { [weak self] in
            // A second past the limit, so `isOutdated` below agrees.
            try? await Task.sleep(for: .seconds(max(0, outdatedAt.timeIntervalSinceNow) + 1), tolerance: .seconds(1))
            guard !Task.isCancelled, let self, self.problem != nil else { return }
            self.isOutdated = RefreshSchedule.isOutdated(
                lastUpdated: self.lastUpdated, interval: self.settings.refreshInterval.duration, now: .now
            )
            // Not yet when a longer interval was chosen meanwhile.
            self.scheduleOutdatedMark()
        }
    }

    // MARK: - Resets

    /// Shows the data with windows past their reset time as reset, and wakes
    /// up at the next reset to do so again.
    private func show(_ data: UsageSnapshot?) {
        snapshot = data?.resettingExpiredWindows(at: .now)
        resetTask?.cancel()
        resetTask = nil
        guard let next = snapshot?.nextReset(after: .now) else { return }
        let delay = next.timeIntervalSinceNow + 1
        resetTask = Task { [weak self] in
            // The continuous clock keeps counting while the Mac sleeps.
            try? await Task.sleep(for: .seconds(delay), tolerance: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            self.show(self.snapshot)
            self.refreshUnlessBackingOff()
        }
    }
}
