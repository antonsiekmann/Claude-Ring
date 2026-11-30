import AppKit
import SwiftUI
import Testing
@testable import ClaudeRing

/// Measures the Claude Code card at the width it has in the popover.
@MainActor
struct ClaudeSessionsCardTests {
    private static let width = 340 - 2 * UsagePopoverView.padding

    private func session(
        _ index: Int, project: String = "projekt", isBackground: Bool = false,
        activity: ClaudeActivity = .working, since: Date = .now.addingTimeInterval(-600)
    ) -> ClaudeSession {
        ClaudeSession(id: "\(index)", pid: Int32(100 + index), projectName: project, workingFolderName: nil,
                      isBackground: isBackground, activity: activity, since: since, sessionID: "session-\(index)")
    }

    /// Answers for each session with the widest values: a four-digit cost
    /// and a full context.
    private func tokenUsage(for sessions: [ClaudeSession], model: String = "claude-opus-5-5") -> TokenUsageStore {
        let store = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        store.showPreview(records: sessions.compactMap(\.sessionID).map { id in
            TokenUsageRecord(date: .now, model: model, counts: TokenCounts(input: 1_000_000, output: 9_000),
                             cost: 8_888.88, sessionID: id)
        })
        return store
    }

    private func height(ofSessions count: Int, withUsage: Bool = false, model: String = "claude-opus-5-5") -> CGFloat {
        let sessions = (0..<count).map { session($0) }
        let card = ClaudeSessionsCard(sessions: sessions, tokenUsage: withUsage ? tokenUsage(for: sessions, model: model) : nil)
        return NSHostingController(rootView: card)
            .sizeThatFits(in: CGSize(width: Self.width, height: .greatestFiniteMagnitude)).height
    }

    /// The popover doesn't scroll, so its footer must stay on the screen.
    @Test func `Lists a limited number of sessions and counts the rest`() {
        let full = height(ofSessions: ClaudeSessionsCard.maxRows)
        let capped = height(ofSessions: ClaudeSessionsCard.maxRows + 1)

        #expect(capped > full)
        #expect(height(ofSessions: 40) == capped)
    }

    /// Cost and context sit at the ends of the two lines a session has anyway.
    @Test func `Keeps two lines per session next to cost and context`() {
        #expect(height(ofSessions: 3, withUsage: true) == height(ofSessions: 3))
        #expect(height(ofSessions: 40, withUsage: true) == height(ofSessions: 40))
    }

    private func idealWidth(of session: ClaudeSession, withUsage: Bool = false, model: String = "claude-opus-5-5") -> CGFloat {
        let card = ClaudeSessionsCard(sessions: [session], tokenUsage: withUsage ? tokenUsage(for: [session], model: model) : nil)
        return NSHostingController(rootView: card.fixedSize())
            .sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width
    }

    /// The model only takes the room the name leaves: however long its name,
    /// the row keeps its width and its two lines.
    @Test func `Leaves the model out of the row's size`() {
        let background = session(1, project: "claude-ring", isBackground: true)
        let gateway = "an-unknown-model-with-a-very-long-name-from-a-gateway"

        #expect(idealWidth(of: background, withUsage: true, model: gateway) == idealWidth(of: background, withUsage: true))
        #expect(height(ofSessions: 3, withUsage: true, model: gateway) == height(ofSessions: 3))
    }

    /// A waiting background session has the longest status. A long project
    /// name is cut in the middle instead.
    @Test func `Has room for the full status of a session`() {
        let longWait = Date.now.addingTimeInterval(-(23 * 3600 + 59 * 60 + 30))
        let background = session(1, project: "claude-ring", isBackground: true, activity: .waiting, since: longWait)
        let longName = session(2, project: String(repeating: "projekt-", count: 12), activity: .waiting, since: longWait)

        #expect(idealWidth(of: background) <= Self.width)
        #expect(idealWidth(of: longName) > Self.width)
    }

    /// Only next to a wait of hours does the context lose its label; the
    /// status keeps its room in any case.
    @Test func `Has room for cost and context next to the status`() {
        let longWork = Date.now.addingTimeInterval(-(23 * 3600 + 59 * 60 + 30))
        let working = session(1, project: "claude-ring", isBackground: true, activity: .working, since: longWork)
        let waiting = session(2, project: "claude-ring", isBackground: true, activity: .waiting, since: .now.addingTimeInterval(-(59 * 60 + 30)))
        let longName = session(3, project: String(repeating: "projekt-", count: 12), activity: .waiting, since: longWork)

        #expect(idealWidth(of: working, withUsage: true) <= Self.width)
        #expect(idealWidth(of: waiting, withUsage: true) <= Self.width)
        #expect(idealWidth(of: longName, withUsage: true) > Self.width)
    }

    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private var usage: SessionUsage {
        SessionUsage(
            counts: TokenCounts(input: 2_000, output: 48_000, cacheWrite5m: 150_000, cacheRead: 1_000_000), cost: 4.2,
            context: .init(tokens: 450_000, window: 1_000_000, model: "claude-opus-5-5", date: now)
        )
    }

    @Test func `Reads cost, tokens, model and context in a session's label`() {
        let background = session(1, project: "claude-ring", isBackground: true, since: now.addingTimeInterval(-190))
        let duration = CompactDuration.until(now, from: background.since) ?? ""

        let label = ClaudeSessionsCard.accessibilityLabel(for: background, usage: usage, at: now)

        let cost = 4.2.formatted(.currency(code: "USD"))
        let tokens = 1_200_000.formatted(.number.notation(.compactName))
        #expect(label == "claude-ring, Hintergrund, Arbeitet seit \(duration), \(cost) zu API-Preisen, \(tokens) Tokens, Opus 5.5, Kontext 45 %")
    }

    @Test func `Labels a session without token data as before`() {
        let waiting = ClaudeSession(id: "1", pid: 101, projectName: "shop-app", workingFolderName: "ios",
                                    isBackground: false, activity: .waiting, since: now.addingTimeInterval(-30))

        #expect(ClaudeSessionsCard.accessibilityLabel(for: waiting, usage: nil, at: now) == "shop-app, Wartet auf Antwort, ios")
    }

    @Test func `Names the app, the tokens and the context in the tooltip`() {
        let cost = 4.2.formatted(.currency(code: "USD"))
        let tokens = 1_200_000.formatted(.number.notation(.compactName))
        let inContext = 450_000.formatted(.number.notation(.compactName))
        let window = 1_000_000.formatted(.number.notation(.compactName))

        #expect(ClaudeSessionsCard.help(action: "In Terminal zeigen", usage: usage) == """
            In Terminal zeigen
            \(tokens) Tokens · \(cost) zu API-Preisen
            Kontext: \(inContext) von \(window) Tokens (Opus 5.5)
            """)
        #expect(ClaudeSessionsCard.help(action: "In Terminal zeigen", usage: nil) == "In Terminal zeigen")
        #expect(ClaudeSessionsCard.help(action: nil, usage: nil) == nil)
    }
}
