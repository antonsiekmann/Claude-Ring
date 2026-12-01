import Foundation

/// How long a turn must have worked before its end is announced.
enum DoneAlertMinimum: Int, CaseIterable, Identifiable, Sendable {
    case seconds30 = 30
    case minute1 = 60
    case minutes2 = 120
    case minutes5 = 300

    var id: Int { rawValue }
    var timeInterval: TimeInterval { TimeInterval(rawValue) }

    var label: LocalizedStringResource {
        switch self {
        case .seconds30: "30 Sekunden"
        case .minute1: "1 Minute"
        case .minutes2: "2 Minuten"
        case .minutes5: "5 Minuten"
        }
    }
}

/// Decides which turns of Claude Code sessions get a notification when they
/// are done: the session went from working back to idle after working long
/// enough that people may have turned to something else.
///
/// A turn runs from leaving idle until coming back to it. Waits for an answer
/// in between don't count as work, and a turn that ends in a wait is left to
/// the waiting notification. Left out are turns that began before the app was
/// watching, so a restart doesn't announce work it only saw the end of, and
/// background sessions, which report to Claude Code's agent view.
struct DoneAlertTracker {
    struct Finished: Equatable {
        let session: ClaudeSession
        /// Time spent working in this turn, without the waits.
        let worked: TimeInterval
        /// When the turn began; it ended at `session.since`.
        let startedAt: Date

        var interval: DateInterval {
            DateInterval(start: startedAt, end: max(startedAt, session.since))
        }
    }

    struct Changes: Equatable {
        /// Sessions that finished a turn of at least the minimum work.
        var finished: [Finished] = []
        /// Sessions announced before that started another turn or ended:
        /// their announcement is out of date.
        var outdated: [String] = []
    }

    private struct Turn {
        /// Work in the stretches before the latest wait.
        var worked: TimeInterval = 0
        /// Start of the stretch of work going on; nil while waiting.
        var workingSince: Date?
        /// Began before the app was watching, so its length is unknown.
        var isPartial: Bool
        var startedAt: Date
    }

    private struct State {
        var activity: ClaudeActivity
        var since: Date
        /// Nil while idle.
        var turn: Turn?
        var isAnnounced: Bool
    }

    private let watchingSince: Date
    private var states: [String: State] = [:]

    init(watchingSince: Date = .now) {
        self.watchingSince = watchingSince
    }

    /// Call with every new list of sessions.
    mutating func update(_ sessions: [ClaudeSession], minimumWork: TimeInterval) -> Changes {
        var changes = Changes()
        var updated: [String: State] = [:]
        for session in sessions {
            let previous = states[session.id]
            if let previous, previous.activity == session.activity, previous.since == session.since {
                updated[session.id] = previous
                continue
            }
            var state = State(activity: session.activity, since: session.since, isAnnounced: previous?.isAnnounced ?? false)
            switch session.activity {
            case .idle:
                if previous?.activity == .working, let turn = previous?.turn, !turn.isPartial,
                   let start = turn.workingSince {
                    let worked = turn.worked + session.since.timeIntervalSince(start)
                    if worked >= minimumWork, !session.isBackground {
                        changes.finished.append(Finished(session: session, worked: worked, startedAt: turn.startedAt))
                        state.isAnnounced = true
                    }
                }
            case .working:
                if previous?.activity == .waiting, var turn = previous?.turn {
                    // Back at work after an answer.
                    turn.workingSince = session.since
                    state.turn = turn
                } else {
                    // A new turn. Working since another moment means the end
                    // of the last one fell between two updates.
                    state.turn = Turn(workingSince: session.since, isPartial: session.since < watchingSince, startedAt: session.since)
                }
            case .waiting:
                if var turn = previous?.turn {
                    if previous?.activity == .working, let start = turn.workingSince {
                        turn.worked += session.since.timeIntervalSince(start)
                    }
                    turn.workingSince = nil
                    state.turn = turn
                } else {
                    state.turn = Turn(isPartial: session.since < watchingSince, startedAt: session.since)
                }
            }
            if session.activity != .idle, state.isAnnounced {
                changes.outdated.append(session.id)
                state.isAnnounced = false
            }
            updated[session.id] = state
        }
        changes.outdated += states.filter { updated[$0.key] == nil && $0.value.isAnnounced }.map(\.key)
        changes.outdated.sort()
        changes.finished.sort { $0.session.since < $1.session.since }
        states = updated
        return changes
    }

    /// True from the end of a turn that gets an announcement until the
    /// session goes on or ends, which makes the announcement out of date.
    /// - Parameter id: The session's `id`, as in `outdated`.
    func isAnnounced(_ id: String) -> Bool {
        states[id]?.isAnnounced == true
    }

    /// "45 Sek." below a minute, otherwise like "12 Min." or "1 Std., 5 Min.".
    static func durationText(_ seconds: TimeInterval) -> String {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        return CompactDuration.until(start.addingTimeInterval(seconds), from: start)
            ?? Duration.seconds(max(1, Int(seconds.rounded()))).formatted(.units(allowed: [.seconds], width: .abbreviated))
    }
}

/// How a turn of Claude Code ended, as far as its notification cares.
enum TurnEnding: Equatable, Sendable {
    /// Claude finished its answer.
    case finished
    /// The usage limit cut the turn short.
    case usageLimit
    /// Another API error cut the turn short.
    case failed

    /// Reads the latest hook event of a session from its file.
    ///
    /// - Returns: Nil when the turn ended otherwise. Claude Code reports a
    ///   turn interrupted with Esc only as idle a minute later, which is no
    ///   news to the person who interrupted it.
    static func read(sessionID: String, in directory: URL) -> TurnEnding? {
        guard let data = try? Data(contentsOf: directory.appending(path: "\(sessionID).json")),
              let record = try? JSONDecoder().decode(HookEventRecord.self, from: data)
        else { return nil }
        switch record.event {
        case "Stop": return .finished
        case "StopFailure": return record.error == "rate_limit" ? .usageLimit : .failed
        default: return nil
        }
    }
}
