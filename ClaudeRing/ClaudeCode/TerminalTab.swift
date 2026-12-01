import Foundation

/// Selects the window and tab of a terminal session by its tty, in the two
/// terminals whose scripting dictionaries can do that. The terms come from
/// their sdef files: iTerm2 has windows of tabs of sessions, each session a
/// `tty`, and `select` for all three; Terminal has windows of tabs, each tab
/// a `tty` and `selected`, each window `frontmost`. Windows are addressed by
/// `id`, as raising one reorders the list. The tty reaches the run handler
/// as an argument, never inside the script's text, and a script doesn't
/// launch its app if it quit meanwhile.
enum TerminalTab {
    static let iTermBundleID = "com.googlecode.iterm2"
    static let terminalBundleID = "com.apple.Terminal"

    /// The script for an app; nil for other terminals and editors, which
    /// only come to the front.
    static func script(forBundleID bundleID: String?) -> String? {
        switch bundleID {
        case iTermBundleID: iTermScript
        case terminalBundleID: terminalScript
        default: nil
        }
    }

    private static let iTermScript = """
        on run argv
        	set wanted to item 1 of argv
        	if application id "com.googlecode.iterm2" is not running then return "missing"
        	tell application id "com.googlecode.iterm2"
        		repeat with aWindow in windows
        			set tabNumber to 0
        			repeat with aTab in tabs of aWindow
        				set tabNumber to tabNumber + 1
        				set sessionNumber to 0
        				repeat with aSession in sessions of aTab
        					set sessionNumber to sessionNumber + 1
        					if tty of aSession is wanted then
        						set theWindow to window id (id of aWindow)
        						if miniaturized of theWindow then set miniaturized of theWindow to false
        						select theWindow
        						select tab tabNumber of theWindow
        						select session sessionNumber of tab tabNumber of theWindow
        						return "found"
        					end if
        				end repeat
        			end repeat
        		end repeat
        	end tell
        	return "missing"
        end run
        """

    private static let terminalScript = """
        on run argv
        	set wanted to item 1 of argv
        	if application id "com.apple.Terminal" is not running then return "missing"
        	tell application id "com.apple.Terminal"
        		repeat with aWindow in windows
        			set tabNumber to 0
        			repeat with aTab in tabs of aWindow
        				set tabNumber to tabNumber + 1
        				if tty of aTab is wanted then
        					set theWindow to window id (id of aWindow)
        					set selected of tab tabNumber of theWindow to true
        					if miniaturized of theWindow then set miniaturized of theWindow to false
        					set frontmost of theWindow to true
        					return "found"
        				end if
        			end repeat
        		end repeat
        	end tell
        	return "missing"
        end run
        """
}

/// Runs an AppleScript whose arguments go to its run handler; tests record
/// the calls instead.
protocol ScriptRunning: Sendable {
    /// What the script returned; nil when it failed, was cancelled or took
    /// longer than `timeout`.
    func run(_ source: String, arguments: [String], timeout: Duration) async -> String?
}

/// Runs AppleScript in /usr/bin/osascript, a child process. `NSAppleScript`
/// may only be used on the main thread (Threading Programming Guide), where
/// the first Apple Event to an app waits until people answer macOS's
/// question; for scripts built into an app Apple points to `Process`
/// (NSUserAppleScriptTask). macOS asks on behalf of Claude Ring, the
/// responsible process, with its NSAppleEventsUsageDescription.
struct OSAScriptRunner: ScriptRunning {
    func run(_ source: String, arguments: [String], timeout: Duration) async -> String? {
        // Tests never send Apple Events.
        guard !AppEnvironment.isRunningTests, !Task.isCancelled else { return nil }
        let script = ScriptProcess(arguments: ["-e", source] + arguments)
        return await withTaskCancellationHandler {
            await script.run(timeout: timeout)
        } onCancel: {
            script.stop()
        }
    }
}

/// One run of osascript. `Process` isn't Sendable, but its methods may be
/// called from any thread.
private final class ScriptProcess: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()

    init(arguments: [String]) {
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
    }

    func run(timeout: Duration) async -> String? {
        await withCheckedContinuation { continuation in
            // Stops osascript when nobody answers macOS's question.
            let timer = Task.detached { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                self?.stop()
            }
            let output = output
            process.terminationHandler = { finished in
                timer.cancel()
                // A few bytes, so the pipe never filled up while it ran.
                let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let succeeded = finished.terminationReason == .exit && finished.terminationStatus == 0
                continuation.resume(returning: succeeded ? text : nil)
            }
            do {
                try process.run()
            } catch {
                timer.cancel()
                process.terminationHandler = nil
                continuation.resume(returning: nil)
            }
        }
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }
}
