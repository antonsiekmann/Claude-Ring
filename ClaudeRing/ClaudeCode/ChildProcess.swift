import Foundation

/// One run of a command-line tool whose output Claude Ring reads, such as
/// osascript or tmux. `Process` isn't Sendable, but its methods may be
/// called from any thread.
final class ChildProcess: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()

    /// - Parameter environment: Nil passes on Claude Ring's own.
    init(executable: URL, arguments: [String], environment: [String: String]? = nil) {
        process.executableURL = executable
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
    }

    /// What the tool printed, without the whitespace around it; nil when it
    /// couldn't start, failed, or was stopped after `timeout` or because the
    /// task was cancelled.
    func run(timeout: Duration) async -> String? {
        await withTaskCancellationHandler {
            await runToEnd(timeout: timeout)
        } onCancel: {
            stop()
        }
    }

    func stop() {
        if process.isRunning { process.terminate() }
    }

    private func runToEnd(timeout: Duration) async -> String? {
        let exit = ExitStatus()
        process.terminationHandler = { finished in
            exit.finish(succeeded: finished.terminationReason == .exit && finished.terminationStatus == 0)
        }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            return nil
        }
        // Cancelled while it started: the handler found nothing to stop yet.
        if Task.isCancelled { stop() }
        // Stops a tool that hangs, such as osascript while nobody answers
        // macOS's question.
        let timer = Task.detached { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
        defer { timer.cancel() }
        // Read while it runs, as a full pipe would make it wait forever. The
        // read ends once it exited: launching closed this process's end.
        let data = await readOutput()
        guard await exit.succeeded else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A blocking read, so on a thread of its own rather than one of the
    /// threads Swift's tasks share.
    private func readOutput() async -> Data {
        let handle = output.fileHandleForReading
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: (try? handle.readToEnd()) ?? Data())
            }
        }
    }
}

/// How a child process ended, which may be known before anyone asks.
private final class ExitStatus: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Bool?
    private var waiter: CheckedContinuation<Bool, Never>?

    func finish(succeeded: Bool) {
        let waiter = lock.withLock {
            result = succeeded
            defer { self.waiter = nil }
            return self.waiter
        }
        waiter?.resume(returning: succeeded)
    }

    var succeeded: Bool {
        get async {
            await withCheckedContinuation { continuation in
                let known = lock.withLock {
                    if result == nil { waiter = continuation }
                    return result
                }
                if let known { continuation.resume(returning: known) }
            }
        }
    }
}
