import Darwin
import Foundation

/// The terminal device (tty) of a process, such as the tab a Claude Code
/// session runs in: "/dev/ttys003", the way iTerm2 and Terminal name it.
enum TerminalDevice {
    /// NODEV from <sys/param.h>, which Swift doesn't import: no terminal.
    static let noDevice: dev_t = -1

    /// Nil for a process without a terminal and for one that is gone.
    static func path(ofPID pid: pid_t) -> String? {
        guard let info = KernelProcess.info(of: pid) else { return nil }
        return path(of: info.kp_eproc.e_tdev)
    }

    static func path(of device: dev_t) -> String? {
        guard device != noDevice else { return nil }
        var buffer = [CChar](repeating: 0, count: 64)
        guard devname_r(device, S_IFCHR, &buffer, Int32(buffer.count)) != nil else { return nil }
        let name = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        let path = "/dev/" + name
        return isTerminalPath(path) ? path : nil
    }

    /// Only names like "/dev/ttys003" reach a script, even as an argument.
    static func isTerminalPath(_ path: String) -> Bool {
        let prefix = "/dev/tty"
        guard path.hasPrefix(prefix) else { return false }
        let name = path.dropFirst(prefix.count)
        return !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// Whether a process that started by `date` still has `path` as its
    /// terminal. A tab opened later can get the same device, but all of its
    /// processes started after the notification.
    static func isHeld(_ path: String, since date: Date) -> Bool {
        guard isTerminalPath(path), let device = device(atPath: path) else { return false }
        return isHeld(startTimes: startTimes(on: device), since: date)
    }

    /// A second of leeway like `SystemProcessProbe`. Internal for tests.
    static func isHeld(startTimes: [Date], since date: Date) -> Bool {
        startTimes.contains { $0 <= date.addingTimeInterval(1) }
    }

    private static func device(atPath path: String) -> dev_t? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFCHR else { return nil }
        return info.st_rdev
    }

    /// When each process with `device` as its terminal started.
    private static func startTimes(on device: dev_t) -> [Date] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_TTY, device]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        // Room for processes that start between the two calls.
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 8)
        size = processes.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, UInt32(mib.count), &processes, &size, nil, 0) == 0 else { return [] }
        return processes.prefix(size / MemoryLayout<kinfo_proc>.stride).map(KernelProcess.startDate(of:))
    }
}
