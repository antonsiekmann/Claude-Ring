import Foundation

/// The shell script Claude Code runs for its status line once the app has
/// added it there, and the lines for people with a status line of their own.
///
/// It prints the first line of the file the app keeps current, and only
/// while that file changed within the last ten minutes, so the line of an
/// app that has quit doesn't linger. It reads nothing else, not even the
/// session data Claude Code passes on stdin, needs nothing but the shell,
/// `stat` and `date` of macOS, never waits for anything and always exits 0.
enum StatusLineScript {
    static let version = 1

    /// How old the file may be, in seconds, for its line to show.
    static let freshness = 600

    static let contents = #"""
    #!/bin/sh
    # claude-ring-statusline v\#(version), installed and managed by Claude Ring
    # (ClaudeRing.app). Prints the line Claude Ring keeps for Claude Code's
    # status line while the app keeps it fresh, else nothing. Reads nothing
    # but that file and always exits 0.
    exec 2>/dev/null
    FILE="$HOME/Library/Application Support/ClaudeRing/statusline.txt"
    # A regular file only: reading a pipe could block.
    [ -f "$FILE" ] || exit 0
    now=$(/bin/date +%s)
    changed=$(/usr/bin/stat -f %m "$FILE")
    case "$now" in ''|*[!0-9]*) exit 0 ;; esac
    case "$changed" in ''|*[!0-9]*) exit 0 ;; esac
    # An older file means the app has stopped writing it. A minute ahead
    # still counts, for a clock that was just set back.
    age=$((now - changed))
    [ "$age" -le \#(freshness) ] && [ "$age" -ge -60 ] || exit 0
    IFS= read -r line < "$FILE"
    [ -n "$line" ] && printf '%s\n' "$line"
    exit 0

    """#

    /// For a status line of one's own, in a sh, bash or zsh script: added at
    /// its end, it prints Claude Ring's line below the script's own, and
    /// nothing once the app has removed its script. The line break before
    /// it ends a last line printed without one, as `printf '%s'` does;
    /// after `echo` it makes an empty line, which Claude Code leaves out
    /// (it trims every line and drops empty ones). The variable's name is
    /// unlikely to be taken in someone's script.
    static let snippet = #"""
    claude_ring="$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh"
    if [ -x "$claude_ring" ]; then printf '\n'; "$claude_ring"; fi
    """#
}
