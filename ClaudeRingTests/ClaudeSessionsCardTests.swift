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
                      isBackground: isBackground, activity: activity, since: since)
    }

    private func height(ofSessions count: Int) -> CGFloat {
        let card = ClaudeSessionsCard(sessions: (0..<count).map { session($0) })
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

    private func idealWidth(of session: ClaudeSession) -> CGFloat {
        NSHostingController(rootView: ClaudeSessionsCard(sessions: [session]).fixedSize())
            .sizeThatFits(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)).width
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
}
