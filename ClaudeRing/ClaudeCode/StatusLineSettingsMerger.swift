import Foundation

/// Adds and removes this app's status line in Claude Code's settings,
/// leaving every other setting exactly as it was. Claude Code has a single
/// status line, so one that someone else set up is never replaced.
enum StatusLineSettingsMerger {
    /// Runs the script only if it exists, so a deleted app leaves an empty
    /// status line instead of an error.
    static let command = #"S="$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh"; [ -x "$S" ] && "$S"; exit 0"#

    /// The commands earlier versions of the app wrote, letter for letter, so
    /// an update brings them up to date. None yet: this is the first. When
    /// `command` changes, its old text goes here.
    static let earlierCommands: [String] = []

    /// Claude Code runs the command on its own events only; once a minute
    /// keeps the countdown and the freshness check current while it waits
    /// for input.
    static let refreshInterval = 60

    static let entry: OrderedJSON = .object([
        ("type", .string("command")),
        ("command", .string(command)),
        ("refreshInterval", .number(String(refreshInterval))),
    ])

    enum State: Equatable {
        /// No status line at all.
        case none
        case ours
        /// A status line someone else set up.
        case foreign
    }

    /// - Parameter earlierCommands: For tests; the commands of earlier
    ///   versions.
    static func state(in settings: OrderedJSON, earlierCommands: [String] = earlierCommands) -> State {
        guard let value = settings["statusLine"], value != .null else { return .none }
        return isOurs(value, earlierCommands: earlierCommands) ? .ours : .foreign
    }

    /// Adds our status line where there is none and brings the command of
    /// ours up to date; someone else's stays as it is.
    static func installing(into settings: OrderedJSON, earlierCommands: [String] = earlierCommands) -> OrderedJSON {
        var settings = settings
        if case .null = settings { settings = .object([]) }
        switch state(in: settings, earlierCommands: earlierCommands) {
        case .foreign:
            return settings
        case .none:
            settings.set("statusLine", entry)
        case .ours:
            // Keeps what people changed in ours, such as its padding.
            var ours = settings["statusLine"] ?? entry
            ours.set("type", .string("command"))
            ours.set("command", .string(command))
            settings.set("statusLine", ours)
        }
        return settings
    }

    /// Takes out our status line; any other stays.
    static func removing(from settings: OrderedJSON, earlierCommands: [String] = earlierCommands) -> OrderedJSON {
        guard state(in: settings, earlierCommands: earlierCommands) == .ours else { return settings }
        var result = settings
        result.set("statusLine", nil)
        return result
    }

    /// Ours only with exactly a command the app writes. A status line of
    /// someone's own that also runs our script, for example after another
    /// tool in the same command, is theirs: it is never changed or removed.
    private static func isOurs(_ value: OrderedJSON, earlierCommands: [String]) -> Bool {
        guard let command = value["command"]?.stringValue else { return false }
        return command == Self.command || earlierCommands.contains(command)
    }
}
