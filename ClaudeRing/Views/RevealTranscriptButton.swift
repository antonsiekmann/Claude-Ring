import AppKit
import SwiftUI

/// "Protokoll im Finder zeigen" in the context menu of a session's row, in
/// the popover and in the statistics. Left out without a transcript: a
/// context menu leaves out what isn't available instead of dimming it.
struct RevealTranscriptButton: View {
    /// The session's transcript, from `SessionTranscript`; nil without one.
    let transcript: URL?
    /// Called after Finder came forward with the transcript selected.
    var didReveal: () -> Void = {}

    var body: some View {
        if let transcript {
            Button("Protokoll im Finder zeigen", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([transcript])
                didReveal()
            }
        }
    }
}
