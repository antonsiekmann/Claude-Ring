import Foundation
import Observation
import OSLog

/// Reads Claude Code's transcripts (`~/.claude/projects` and the projects
/// folders of further profiles, subagents and workflows included) and keeps
/// the usage of every answer. Each scan reads only what was appended since
/// the last one; the first scan reads the files of the retention period
/// once. Prompts and other contents are never decoded: a line is only parsed
/// when it mentions both `"usage"` and `"assistant"`, and only the usage
/// fields are kept.
actor TranscriptScanner {
    /// How far each file was read: up to the end of the last complete line,
    /// and which file that was, to notice a file replaced under the same name.
    private struct Progress {
        var offset: UInt64
        var fileID: UInt64?
    }

    private var progress: [URL: Progress] = [:]
    /// Keyed by message and request, so repeated answers count once, also
    /// when two folders hold the same transcript.
    private var keyed: [String: TokenUsageRecord] = [:]
    private var unkeyed: [TokenUsageRecord] = []
    /// One copy of each branch name, shared by all answers on that branch:
    /// each line decodes its own, and a session's answers mostly name one.
    private var branchNames: Set<String> = []
    /// The scan in progress, which a second caller waits for.
    private var running: Task<Void, Never>?

    /// The projects folders, the standard one first: of an answer in two of
    /// them, the first folder's copy counts.
    private let directories: [URL]
    /// Grows only for a line longer than this.
    private static let bufferSize = 1 << 20
    private static let needles = [Array(#""usage""#.utf8), Array(#""assistant""#.utf8)]

    init(directories: [URL]) {
        self.directories = directories
    }

    /// One projects folder alone.
    init(directory: URL) {
        self.init(directories: [directory])
    }

    /// How many branch names the kept answers share. Internal for tests.
    var branchNameCount: Int { branchNames.count }

    /// Reads what is new and returns the answers since `cutoff`, oldest first.
    /// The files are read in parallel; the first scan of a few hundred
    /// megabytes takes about a second.
    func scan(since cutoff: Date) async -> [TokenUsageRecord] {
        // The actor is reentrant across the reads: a second caller waits for
        // the scan in progress rather than reading the same bytes again or
        // taking the answers read so far, which in the first scan are none.
        if let running {
            await running.value
        } else {
            let task = Task { await readNew(since: cutoff) }
            running = task
            await task.value
            running = nil
        }
        return records(since: cutoff)
    }

    /// Reads what was appended to the transcripts and keeps the answers since `cutoff`.
    private func readNew(since cutoff: Date) async {
        var pending: [(url: URL, offset: UInt64, projectKey: String?)] = []
        var current: [URL: Progress] = [:]
        var roots: Set<String> = []
        for directory in directories {
            // The enumerator lists nothing for a symbolic link, such as a
            // projects folder moved to another disk; resolved on every scan.
            let root = directory.resolvingSymlinksInPath()
            // A folder linked to one read before is read once.
            guard roots.insert(root.path).inserted else { continue }
            let rootPath = root.path + "/"
            for file in Self.transcriptFiles(in: root, modifiedSince: cutoff) where current[file.url] == nil {
                var offset = progress[file.url]?.offset ?? 0
                // A replaced or shortened file is read again from the start;
                // answers read before are recognized by their key.
                if file.size < offset || progress[file.url]?.fileID != file.id {
                    offset = 0
                }
                current[file.url] = Progress(offset: offset, fileID: file.id)
                if file.size > offset {
                    pending.append((file.url, offset, Self.projectKey(of: file.url, under: rootPath)))
                }
            }
        }

        let results = await withTaskGroup(of: (Int, UInt64, [TranscriptLine.Usage]).self) { group in
            for (index, file) in pending.enumerated() {
                group.addTask {
                    let (offset, usages) = Self.read(file.url, from: file.offset, projectKey: file.projectKey)
                    return (index, offset, usages)
                }
            }
            var results: [(Int, UInt64, [TranscriptLine.Usage])] = []
            for await result in group {
                results.append(result)
            }
            // In the order of the folders rather than as the reads finish:
            // the first folder's copy of an answer counts, on every launch.
            return results.sorted { $0.0 < $1.0 }
        }
        for (index, offset, usages) in results {
            current[pending[index].url]?.offset = offset
            for usage in usages {
                add(usage)
            }
        }
        progress = current
        let count = keyed.count + unkeyed.count
        keyed = keyed.filter { $0.value.date >= cutoff }
        unkeyed.removeAll { $0.date < cutoff }
        if keyed.count + unkeyed.count < count {
            // Names whose answers all left the period go with them.
            branchNames = Set(keyed.values.lazy.compactMap(\.gitBranch)).union(unkeyed.lazy.compactMap(\.gitBranch))
        }
    }

    private func records(since cutoff: Date) -> [TokenUsageRecord] {
        (Array(keyed.values) + unkeyed).filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
    }

    /// The first folder below the projects folder stands for the session's
    /// project, in every profile alike: the same project in two profiles is
    /// one. Both paths resolved alike: the enumerator may report /private/var
    /// where the resolved root says /var.
    private static func projectKey(of url: URL, under rootPath: String) -> String? {
        let path = url.resolvingSymlinksInPath().path
        guard path.hasPrefix(rootPath) else { return nil }
        return path.dropFirst(rootPath.count).split(separator: "/").first.map(String.init)
    }

    /// The transcripts below `directory`, a projects folder with its links
    /// resolved; none for a folder that isn't there.
    private static func transcriptFiles(in directory: URL, modifiedSince cutoff: Date) -> [(url: URL, size: UInt64, id: UInt64?)] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .fileIdentifierKey]
        guard let enumerator = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants]
        ) else { return [] }
        var result: [(url: URL, size: UInt64, id: UInt64?)] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified >= cutoff,
                  let size = values.fileSize
            else { continue }
            result.append((url, UInt64(size), values.fileIdentifier))
        }
        return result
    }

    /// Reads the complete lines after `offset`. Returns the offset after the
    /// last of them and the answers found. A line Claude Code is still
    /// writing waits for the next scan. Internal for tests.
    static func read(_ url: URL, from offset: UInt64, projectKey: String?) -> (UInt64, [TranscriptLine.Usage]) {
        let descriptor = Darwin.open(url.path, O_RDONLY)
        guard descriptor >= 0 else { return (offset, []) }
        defer { Darwin.close(descriptor) }
        guard Darwin.lseek(descriptor, off_t(offset), SEEK_SET) >= 0 else { return (offset, []) }

        let decoder = JSONDecoder()
        var usages: [TranscriptLine.Usage] = []
        // One copy of each branch name for the file's answers: the first scan
        // holds those of every file until add() keeps one copy per name, and
        // otherwise each line's own copy would wait in memory until then.
        var branches: Set<String> = []
        var consumed = offset
        // One buffer per file, reused for every read. A new chunk per read
        // left a few hundred megabytes of freed but dirty memory with the
        // app for minutes after the first scan.
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var filled = 0
        while true {
            if filled == buffer.count {
                // A line longer than the buffer: make room for the rest of it.
                buffer.append(contentsOf: repeatElement(0, count: buffer.count))
            }
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(descriptor, bytes.baseAddress! + filled, bytes.count - filled)
            }
            guard count > 0 else { break }
            filled += count
            let lineBytes = buffer.withUnsafeBytes { bytes in
                completeLines(in: UnsafeRawBufferPointer(rebasing: bytes[..<filled])) { line in
                    if var usage = TranscriptLine.usage(from: Data(line), decoder: decoder) {
                        usage.record.projectKey = projectKey
                        if let branch = usage.record.gitBranch {
                            usage.record.gitBranch = branches.insert(branch).memberAfterInsert
                        }
                        usages.append(usage)
                    }
                }
            }
            guard lineBytes > 0 else { continue }
            consumed += UInt64(lineBytes)
            // Keep the unfinished last line, at the front.
            buffer.withUnsafeMutableBytes { bytes in
                let base = bytes.baseAddress!
                _ = memmove(base, base + lineBytes, filled - lineBytes)
            }
            filled -= lineBytes
        }
        return (consumed, usages)
    }

    /// Passes every complete line that may hold usage to `body` and returns
    /// how many bytes the complete lines span.
    private static func completeLines(in buffer: UnsafeRawBufferPointer, _ body: (UnsafeRawBufferPointer) -> Void) -> Int {
        guard let base = buffer.baseAddress else { return 0 }
        var start = 0
        while start < buffer.count, let newline = memchr(base + start, 0x0A, buffer.count - start) {
            let end = base.distance(to: UnsafeRawPointer(newline))
            let line = UnsafeRawBufferPointer(rebasing: buffer[start..<end])
            if mayHoldUsage(line) {
                body(line)
            }
            start = end + 1
        }
        return start
    }

    private static func mayHoldUsage(_ line: UnsafeRawBufferPointer) -> Bool {
        guard let base = line.baseAddress else { return false }
        return needles.allSatisfy { needle in
            needle.withUnsafeBytes { memmem(base, line.count, $0.baseAddress, needle.count) != nil }
        }
    }

    private func add(_ usage: TranscriptLine.Usage) {
        if let key = usage.key, keyed[key] != nil { return }
        var record = usage.record
        if let branch = record.gitBranch {
            record.gitBranch = branchNames.insert(branch).memberAfterInsert
        }
        if let key = usage.key {
            keyed[key] = record
        } else {
            unkeyed.append(record)
        }
    }
}

/// One row of the token usage in the popover.
struct TokenUsageWindow: Identifiable, Equatable, Sendable {
    enum ID: Sendable {
        case session, today, week, sevenDays, month, thirtyDays
    }

    let id: ID
    let totals: TokenUsageTotals
    /// Today's and the week's rows: the most expensive projects, at most
    /// `projectLimit`, for the tooltip.
    var topProjects: [UsageShare] = []
    /// The week's row: what the same span a week earlier cost, which its
    /// tooltip compares with.
    var previousWeekCost: Double?
    /// Today's row: how long Claude Code worked today.
    var workingTime: TimeInterval?

    /// A few names keep the tooltip short; the statistics list them all.
    static let projectLimit = 3

    var title: String {
        switch id {
        case .session: String(localized: "Sitzung")
        case .today: String(localized: "Heute")
        case .week: String(localized: "Woche")
        case .sevenDays: String(localized: "7 Tage")
        case .month: String(localized: "Monat")
        case .thirtyDays: String(localized: "30 Tage")
        }
    }
}

/// The tokens Claude Code used on this Mac and their worth at API list
/// prices, for the popover. Reads the transcripts in the background every
/// few minutes and when the popover opens.
@MainActor
@Observable
final class TokenUsageStore {
    /// Answers of the last 30 days, oldest first.
    private(set) var records: [TokenUsageRecord] = []
    /// When the transcripts were last read; nil until the first scan is done.
    private(set) var lastScan: Date?
    /// Claude Code's projects folders, where the transcripts are read from:
    /// the standard one first, then those of the folders added under
    /// Einstellungen ▸ Claude Code. Also where a session's transcript is
    /// looked for, so the context menus follow a change of the list.
    private(set) var directories: [URL]

    /// The projects folder read whatever else is added.
    @ObservationIgnored private let standardDirectory: URL
    /// Replaced with the folders: a scanner keeps what it read of each file.
    @ObservationIgnored private var scanner: TranscriptScanner
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "tokens")

    /// The longest window shown: the calendar month so far, which on the
    /// 31st reaches back 30 days and a part of one, and an hour more where
    /// winter time starts in October.
    static let retention: TimeInterval = 32 * 86_400
    private static let pollInterval: Duration = .seconds(120)
    /// Opening the popover reads again when the last scan is older.
    private static let staleAfter: TimeInterval = 15

    /// Reads `directory` and the projects folders of `extraConfigFolders`,
    /// Claude Code config folders such as `~/.claude-work`.
    init(directory: URL = TranscriptFolders.standardProjects, extraConfigFolders: [URL] = []) {
        let directories = TranscriptFolders.projectsFolders(standardProjects: directory, extraConfigFolders: extraConfigFolders)
        standardDirectory = directory
        self.directories = directories
        scanner = TranscriptScanner(directories: directories)
    }

    /// Reads the projects folders of `configFolders` besides the standard
    /// one, such as that of a second profile. Everything is read again from
    /// scratch, so the answers of a folder taken out go with it; what read
    /// the transcripts before gets the new answers right away.
    func setExtraConfigFolders(_ configFolders: [URL]) {
        let directories = TranscriptFolders.projectsFolders(standardProjects: standardDirectory, extraConfigFolders: configFolders)
        guard directories != self.directories else { return }
        self.directories = directories
        scanner = TranscriptScanner(directories: directories)
        // A scan of the folders before must not bring back their answers.
        scanTask?.cancel()
        scanTask = nil
        guard pollingTask != nil || lastScan != nil else { return }
        Task { await scan() }
    }

    /// Reads now and then every two minutes. Safe to call more than once.
    func start() {
        guard pollingTask == nil, !AppEnvironment.isRunningTests else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await scan()
                try? await Task.sleep(for: Self.pollInterval, tolerance: .seconds(30))
            }
        }
    }

    func stop() {
        pollingTask?.cancel()
        pollingTask = nil
        // A scan in progress goes on and keeps its answers: reading switched
        // off and on again meanwhile waits for it rather than starting over.
    }

    /// For the popover: reads what is new unless that just happened.
    func refreshIfStale() {
        guard pollingTask != nil else { return }
        if let lastScan, Date.now.timeIntervalSince(lastScan) < Self.staleAfter { return }
        Task { await scan() }
    }

    /// Reads what is new in the transcripts. Waits for a scan already running
    /// instead of starting a second one.
    func scan() async {
        if let scanTask {
            await scanTask.value
            return
        }
        // Taken now: a new list of folders replaces the scanner and cancels
        // this task, which must not take the new scanner's turn meanwhile.
        let scanner = scanner
        let task = Task {
            let start = Date.now
            let found = await scanner.scan(since: start.addingTimeInterval(-Self.retention))
            guard !Task.isCancelled else { return }
            records = found
            lastScan = .now
            logger.info("Read \(found.count, privacy: .public) answers in \(Date.now.timeIntervalSince(start), format: .fixed(precision: 2), privacy: .public) s")
        }
        scanTask = task
        await task.value
        // A new list of folders may have replaced it meanwhile.
        if scanTask == task {
            scanTask = nil
        }
    }

    /// The windows the popover shows. The session and the week follow the
    /// limits' reset times, so they cover the same span as the ring and the
    /// weekly card; without them, the week is the last seven days. Today's
    /// and the week's rows also bring what their tooltips name: the most
    /// expensive projects, today's working time and what the week cost a
    /// week earlier up to the same point.
    func windows(for snapshot: UsageSnapshot?, now: Date = .now, calendar: Calendar = .current) -> [TokenUsageWindow] {
        var windows: [TokenUsageWindow] = []
        if let resetsAt = snapshot?.session?.resetsAt, resetsAt > now {
            windows.append(.init(id: .session, totals: totals(since: resetsAt.addingTimeInterval(-5 * 3_600))))
        }
        let today = calendar.startOfDay(for: now)
        windows.append(.init(id: .today, totals: totals(since: today),
                             topProjects: topProjects(since: today, limit: TokenUsageWindow.projectLimit),
                             workingTime: workingTime(since: today, now: now)))
        if let resetsAt = snapshot?.weekly?.resetsAt, resetsAt > now {
            windows.append(week(.week, since: resetsAt.addingTimeInterval(-7 * 86_400), now: now))
        } else {
            windows.append(week(.sevenDays, since: now.addingTimeInterval(-7 * 86_400), now: now))
        }
        if let month = calendar.dateInterval(of: .month, for: now)?.start {
            windows.append(.init(id: .month, totals: totals(since: month)))
        }
        windows.append(.init(id: .thirtyDays, totals: totals(since: now.addingTimeInterval(-30 * 86_400))))
        return windows
    }

    /// The week's row from `start` up to now, with its most expensive
    /// projects and what the same span a week earlier cost.
    private func week(_ id: TokenUsageWindow.ID, since start: Date, now: Date) -> TokenUsageWindow {
        TokenUsageWindow(id: id, totals: totals(since: start),
                         topProjects: topProjects(since: start, limit: TokenUsageWindow.projectLimit),
                         previousWeekCost: cost(in: WeekComparison.previousSpan(start: start, now: now)))
    }

    /// What the answers in `span` cost: from its start up to, not including, its end.
    func cost(in span: Range<Date>) -> Double {
        var cost = 0.0
        for record in records[firstIndex(atOrAfter: span.lowerBound)...] {
            guard record.date < span.upperBound else { break }
            cost += record.cost
        }
        return cost
    }

    /// How long Claude Code worked from `start` up to `now`, measured like the
    /// statistics' working time, for the tooltip of today's row.
    func workingTime(since start: Date, now: Date = .now) -> TimeInterval {
        // Only answers from a pause before the start on can reach into the span.
        let nearby = records[firstIndex(atOrAfter: start.addingTimeInterval(-WorkingTime.pauseLimit))...]
        return WorkingTime.seconds(in: DateInterval(start: start, end: max(start, now)), records: nearby)
    }

    /// What the answers of one session in `interval` cost, subagents included.
    func cost(ofSession id: String, in interval: DateInterval) -> Double {
        var cost = 0.0
        for record in records[firstIndex(atOrAfter: interval.start)...] {
            guard record.date <= interval.end else { break }
            if record.sessionID == id {
                cost += record.cost
            }
        }
        return cost
    }

    /// The index of the first answer at or after `date`, by binary search.
    private func firstIndex(atOrAfter date: Date) -> Int {
        var low = records.startIndex
        var high = records.endIndex
        while low < high {
            let middle = (low + high) / 2
            if records[middle].date < date {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// The answers from `start` up to now, only those of one project if
    /// `project` names the key of its transcripts folder.
    func totals(since start: Date, project: String? = nil) -> TokenUsageTotals {
        // Binary search for the first answer at or after `start`.
        var low = records.startIndex
        var high = records.endIndex
        while low < high {
            let middle = (low + high) / 2
            if records[middle].date < start {
                low = middle + 1
            } else {
                high = middle
            }
        }
        guard let project else { return TokenUsageTotals(records: records[low...]) }
        return TokenUsageTotals(records: records[low...].lazy.filter { $0.projectKey == project })
    }

    /// The most expensive projects from `start` up to now, at most `limit`,
    /// for the tooltips of today's and the week's rows. Named like in the
    /// statistics window, after the shortest working folder among these answers.
    func topProjects(since start: Date, limit: Int) -> [UsageShare] {
        var projects: [String: UsageShare] = [:]
        var total = 0.0
        for record in records[firstIndex(atOrAfter: start)...] {
            let key = record.projectKey ?? ""
            var project = projects[key] ?? UsageShare(id: key, name: "", counts: TokenCounts(), cost: 0, share: 0)
            project.counts += record.counts
            project.cost += record.cost
            project.includesEstimates = project.includesEstimates || record.isEstimate
            if let folder = record.cwd, !folder.isEmpty, TokenStatistics.isShorter(folder, than: project.path) {
                project.path = folder
            }
            projects[key] = project
            total += record.cost
        }
        let named = projects.values.map { project in
            var project = project
            project.name = TokenStatistics.projectName(key: project.id, folder: project.path)
            project.share = total > 0 ? project.cost / total : 0
            return project
        }
        return Array(named.sorted(by: UsageShare.isMoreExpensive).prefix(limit))
    }

    #if DEBUG
    /// Shows fixed answers, for previews and snapshot tests.
    func showPreview(records: [TokenUsageRecord]) {
        self.records = records.sorted { $0.date < $1.date }
        lastScan = .now
    }
    #endif
}
