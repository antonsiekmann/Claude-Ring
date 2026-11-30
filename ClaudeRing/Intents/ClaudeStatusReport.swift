import Foundation

/// Claude's status as the Shortcuts action reports it: a few sentences to
/// read or show, like the popover's note, and every part on its own for
/// further steps.
struct ClaudeStatusReport: Equatable, Sendable {
    /// The overall state in a word or two, such as "Teilweise Störung".
    var state: String
    /// The headline of the popover's note, or that all is well.
    var headline: String
    /// Newest first, in English as Anthropic writes them.
    var incidentNames: [String]
    /// When the status page gave this answer.
    var updatedAt: Date
    var summary: String

    init(status: AnthropicStatus, updatedAt: Date, now: Date) {
        state = switch status.indicator {
        case .operational: String(localized: "Normal")
        case .maintenance: String(localized: "Wartungsarbeiten")
        case .minor: String(localized: "Teilweise Störung")
        case .major: String(localized: "Teilweiser Ausfall")
        case .critical: String(localized: "Größerer Ausfall")
        }
        // The status's own headline speaks of a disturbance even for an
        // operational page, as the popover shows a note only then.
        headline = status.isDisturbed ? status.headline : String(localized: "Claude: alles normal")
        incidentNames = status.incidents.map(\.name)
        self.updatedAt = updatedAt

        // Written out, since Siri may read it aloud.
        var sentences: [String] = []
        if status.isDisturbed {
            sentences.append(status.headline)
            // What the note shows: the newest incident, its phase and how
            // many more there are.
            if let incident = status.incidents.first {
                sentences.append(incident.name)
                if let phase = incident.phaseLabel {
                    sentences.append(phase)
                }
                switch status.incidents.count - 1 {
                case 0: break
                case 1: sentences.append(String(localized: "Dazu ein weiterer Vorfall"))
                case let more: sentences.append(String(localized: "Dazu \(more) weitere Vorfälle"))
                }
            }
        } else {
            sentences.append(String(localized: "Bei Claude läuft alles normal"))
        }
        // An older answer, kept while the page can't be reached, says when
        // it is from; a fresh one needs no time.
        if now.timeIntervalSince(updatedAt) >= AnthropicStatusStore.minimumGap {
            sentences.append(String(localized: "Stand \(updatedAt.formatted(date: .omitted, time: .shortened))"))
        }
        summary = sentences.map(Self.sentence).joined(separator: " ")
    }

    /// Ends a text with a period, unless it already ends a sentence, as an
    /// incident's name may.
    private static func sentence(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = text.last, !".!?…".contains(last) else { return text }
        return text + "."
    }
}

extension ClaudeStatusReport {
    /// What the action answers. The running app's answer counts while it is
    /// less than a minute old, like for the popover, which asks again when it
    /// opens later; otherwise the page is asked once. If it can't be reached,
    /// the app's answer still counts as long as the popover would show it.
    /// - Parameters:
    ///   - stored: The running app's latest answer; nil while its check is
    ///     switched off and before its first answer.
    ///   - storedAt: When the page gave that answer.
    ///   - fetch: Asks the status page.
    static func current(
        stored: AnthropicStatus?,
        storedAt: Date?,
        now: Date,
        fetch: @Sendable () async throws -> AnthropicStatus
    ) async throws(ClaudeRingIntentError) -> ClaudeStatusReport {
        /// The app's answer if its age lies in `ages`; a clock set back
        /// makes it count as old.
        func storedReport(within ages: some RangeExpression<TimeInterval>) -> ClaudeStatusReport? {
            guard let stored, let storedAt, ages.contains(now.timeIntervalSince(storedAt)) else { return nil }
            return ClaudeStatusReport(status: stored, updatedAt: storedAt, now: now)
        }

        if let report = storedReport(within: 0..<AnthropicStatusStore.minimumGap) {
            return report
        }
        do {
            return ClaudeStatusReport(status: try await fetch(), updatedAt: now, now: now)
        } catch {
            guard let report = storedReport(within: 0...AnthropicStatusStore.maximumAge) else {
                throw .statusPageUnreachable
            }
            return report
        }
    }
}
