import Foundation

/// usernoted brings the app forward for a notification click by opening it,
/// which the running app receives as a reopen, before or after the click's
/// response. Such a reopen must not open the settings; one from Finder,
/// Spotlight or the Dock still does, after waiting a moment for a response.
@MainActor
final class ReopenGate {
    /// How far apart a click's response and its reopen may come.
    nonisolated static let clickWindow: TimeInterval = 2
    /// How long a reopen waits for a response that follows it.
    nonisolated static let responseWait: Duration = .milliseconds(300)

    private let now: () -> Date
    private let wait: Duration
    private var lastResponse: Date?
    private var pendingReopen: Task<Void, Never>?

    init(now: @escaping () -> Date = Date.init, wait: Duration = ReopenGate.responseWait) {
        self.now = now
        self.wait = wait
    }

    /// Call for every response to a notification.
    func noteNotificationResponse() {
        lastResponse = now()
        pendingReopen?.cancel()
        pendingReopen = nil
    }

    /// Runs `open` unless the reopen came with a notification click.
    func reopen(_ open: @escaping @MainActor () -> Void) {
        guard !Self.isPartOfClick(lastResponse: lastResponse, now: now()) else { return }
        pendingReopen?.cancel()
        let wait = wait
        pendingReopen = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            self?.pendingReopen = nil
            open()
        }
    }

    /// Internal for tests.
    nonisolated static func isPartOfClick(lastResponse: Date?, now: Date) -> Bool {
        guard let lastResponse else { return false }
        return abs(now.timeIntervalSince(lastResponse)) < clickWindow
    }
}
