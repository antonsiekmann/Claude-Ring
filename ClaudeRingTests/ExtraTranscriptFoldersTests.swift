import AppKit
import Foundation
import SwiftUI
import Testing
@testable import ClaudeRing

/// Two Claude Code profiles in miniature: the standard config folder
/// `.claude` and a second one, `.claude-work`, as `CLAUDE_CONFIG_DIR` would
/// name it, each with a folder per project in its `projects` folder.
private struct Profiles {
    let folder = TemporaryFolder("ClaudeRingProfiles")

    var standardConfig: URL { folder.url.appending(path: ".claude", directoryHint: .isDirectory) }
    var standard: URL { TranscriptFolders.projects(in: standardConfig) }
    var work: URL { folder.url.appending(path: ".claude-work", directoryHint: .isDirectory) }
    var workProjects: URL { TranscriptFolders.projects(in: work) }

    func write(_ lines: [String], to path: String, in projects: URL) throws {
        let url = projects.appending(path: path, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
    }
}

/// An answer of the API as Claude Code logs it; without a message id it has
/// no key that would tell a repetition.
private func answer(_ id: String?, at date: Date, session: String = "s1", cwd: String = "/Users/me/app") -> String {
    let timestamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true).format(date)
    let messageID = id.map { #""id":"\#($0)","# } ?? ""
    return #"{"type":"assistant","sessionId":"\#(session)","cwd":"\#(cwd)","message":{"model":"claude-opus-5-5",\#(messageID)"role":"assistant","usage":{"input_tokens":10,"output_tokens":20}},"requestId":"req_1","timestamp":"\#(timestamp)"}"#
}

// MARK: - Scanning

struct ExtraTranscriptFolderScanTests {
    private let profiles = Profiles()
    private let now = Date.now

    @Test func `Reads the transcripts of every folder`() async throws {
        try profiles.write([answer("msg_1", at: now)], to: "-Users-me-app/s1.jsonl", in: profiles.standard)
        try profiles.write([answer("msg_2", at: now, session: "s2")], to: "-Users-me-api/s2.jsonl", in: profiles.workProjects)

        let records = await TranscriptScanner(directories: [profiles.standard, profiles.workProjects])
            .scan(since: now.addingTimeInterval(-3_600))

        #expect(records.count == 2)
        #expect(Set(records.compactMap(\.projectKey)) == ["-Users-me-app", "-Users-me-api"])
        #expect(Set(records.compactMap(\.sessionID)) == ["s1", "s2"])
    }

    /// Like a transcript copied to the other profile, or a profile synced
    /// with another Mac. The project keeps its folder's name in either.
    @Test func `Counts an answer once when two folders hold its transcript, and merges the project`() async throws {
        let shared = [answer("msg_1", at: now.addingTimeInterval(-60)), answer("msg_2", at: now.addingTimeInterval(-30))]
        try profiles.write(shared, to: "-Users-me-app/s1.jsonl", in: profiles.standard)
        try profiles.write(shared, to: "-Users-me-app/s1.jsonl", in: profiles.workProjects)
        try profiles.write([answer("msg_3", at: now, session: "s2")], to: "-Users-me-app/s2.jsonl", in: profiles.workProjects)

        let records = await TranscriptScanner(directories: [profiles.standard, profiles.workProjects])
            .scan(since: now.addingTimeInterval(-3_600))

        #expect(records.count == 3)
        #expect(Set(records.compactMap(\.projectKey)) == ["-Users-me-app"])
    }

    /// Of an answer in two folders, the copy in the folder listed first
    /// counts, whichever file is read faster.
    @Test func `Takes the first folder's copy of an answer`() async throws {
        let line = answer("msg_1", at: now)
        try profiles.write([line], to: "-Users-me-app/s1.jsonl", in: profiles.standard)
        try profiles.write([line], to: "-Users-me-copy/s1.jsonl", in: profiles.workProjects)

        let first = await TranscriptScanner(directories: [profiles.standard, profiles.workProjects]).scan(since: .distantPast)
        let reversed = await TranscriptScanner(directories: [profiles.workProjects, profiles.standard]).scan(since: .distantPast)

        #expect(first.map(\.projectKey) == ["-Users-me-app"])
        #expect(reversed.map(\.projectKey) == ["-Users-me-copy"])
    }

    /// Such as a profile's folder on a disk that isn't connected, or one
    /// whose first session hasn't run yet.
    @Test func `Reads the other folders while one is missing`() async throws {
        try profiles.write([answer("msg_1", at: now)], to: "-Users-me-app/s1.jsonl", in: profiles.standard)
        let scanner = TranscriptScanner(directories: [profiles.workProjects, profiles.standard])

        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 1)

        try profiles.write([answer("msg_2", at: now)], to: "-Users-me-api/s1.jsonl", in: profiles.workProjects)
        #expect(await scanner.scan(since: now.addingTimeInterval(-3_600)).count == 2)
    }

    /// Answers without a key would count twice if the folder was read twice.
    @Test func `Reads a folder listed twice or linked once`() async throws {
        try profiles.write([answer(nil, at: now)], to: "-Users-me-app/s1.jsonl", in: profiles.standard)
        let link = profiles.folder.url.appending(path: "linked-projects")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: profiles.standard)

        let records = await TranscriptScanner(directories: [profiles.standard, profiles.standard, link])
            .scan(since: now.addingTimeInterval(-3_600))

        #expect(records.count == 1)
    }
}

// MARK: - The store

@MainActor
struct ExtraTranscriptFolderStoreTests {
    private let profiles = Profiles()

    @Test func `Lists the standard folder first and every folder once`() {
        let other = profiles.folder.url.appending(path: ".claude-other", directoryHint: .isDirectory)

        let store = TokenUsageStore(directory: profiles.standard,
                                    extraConfigFolders: [profiles.work, profiles.standardConfig, other, profiles.work])

        #expect(store.directories == [profiles.standard, profiles.workProjects, TranscriptFolders.projects(in: other)])
    }

    @Test func `Reads everything again when the folders change`() async throws {
        let now = Date.now
        try profiles.write([answer("msg_1", at: now.addingTimeInterval(-60))], to: "-Users-me-app/s1.jsonl", in: profiles.standard)
        try profiles.write([answer("msg_2", at: now, session: "s2")], to: "-Users-me-api/s2.jsonl", in: profiles.workProjects)
        let store = TokenUsageStore(directory: profiles.standard)
        await store.scan()
        #expect(store.records.count == 1)

        store.setExtraConfigFolders([profiles.work])
        await store.scan()

        #expect(store.directories == [profiles.standard, profiles.workProjects])
        #expect(store.records.map(\.projectKey) == ["-Users-me-app", "-Users-me-api"])

        // Taken out again, its answers go with it.
        store.setExtraConfigFolders([])
        await store.scan()
        #expect(store.records.map(\.projectKey) == ["-Users-me-app"])
    }

    /// What reads the transcripts, such as the popover or the statistics,
    /// shows the new folder's answers without waiting for the next scan.
    @Test func `Rescans by itself once the folders change`() async throws {
        let now = Date.now
        try profiles.write([answer("msg_1", at: now)], to: "-Users-me-app/s1.jsonl", in: profiles.standard)
        try profiles.write([answer("msg_2", at: now, session: "s2")], to: "-Users-me-api/s2.jsonl", in: profiles.workProjects)
        let store = TokenUsageStore(directory: profiles.standard)
        await store.scan()

        store.setExtraConfigFolders([profiles.work])

        // Counted in tries, not seconds: early in a full run the main actor
        // can stall for several seconds, which would use up a deadline.
        for _ in 0..<3_000 where store.records.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.records.count == 2)
    }
}

// MARK: - Transcripts in Finder

@MainActor
struct ExtraTranscriptFolderLookupTests {
    private let profiles = Profiles()

    @Test func `Finds a session's transcript in the second folder`() throws {
        try profiles.write(["{}"], to: "-Users-me-app/7b2e.jsonl", in: profiles.standard)
        try profiles.write(["{}"], to: "-Users-me-api/9f1c.jsonl", in: profiles.workProjects)
        let store = TokenUsageStore(directory: profiles.standard, extraConfigFolders: [profiles.work])
        let expected = profiles.workProjects.appending(path: "-Users-me-api/9f1c.jsonl").resolvingSymlinksInPath().path

        for projectKey in ["-Users-me-api", nil] {
            let url = SessionTranscript.url(ofSession: "9f1c", projectKey: projectKey, in: store.directories)
            #expect(url?.resolvingSymlinksInPath().path == expected)
        }
        #expect(SessionTranscript.url(ofSession: "9f1c", projectKey: nil, in: [profiles.standard]) == nil)
    }

    @Test func `Shows the first folder's copy of a transcript`() throws {
        try profiles.write(["{}"], to: "-Users-me-app/9f1c.jsonl", in: profiles.standard)
        try profiles.write(["{}"], to: "-Users-me-app/9f1c.jsonl", in: profiles.workProjects)
        let expected = profiles.standard.appending(path: "-Users-me-app/9f1c.jsonl").resolvingSymlinksInPath().path

        for projectKey in ["-Users-me-app", nil] {
            let url = SessionTranscript.url(ofSession: "9f1c", projectKey: projectKey, in: [profiles.standard, profiles.workProjects])
            #expect(url?.resolvingSymlinksInPath().path == expected)
        }
    }

    /// The popover keeps the transcripts it found; a folder taken out of the
    /// list mustn't leave its transcript in the context menu.
    @Test func `Forgets the transcripts of a folder taken out`() throws {
        try profiles.write(["{}"], to: "-Users-me-api/9f1c.jsonl", in: profiles.workProjects)
        let cache = SessionTranscriptCache()
        let sessions: [(id: String, projectKey: String?)] = [(id: "9f1c", projectKey: "-Users-me-api")]

        #expect(cache.transcripts(of: sessions, in: [profiles.standard, profiles.workProjects])["9f1c"] != nil)
        #expect(cache.transcripts(of: sessions, in: [profiles.standard]).isEmpty)
    }
}

// MARK: - Settings

@MainActor
struct ExtraTranscriptFolderSettingsTests {
    private let store = TestDefaults()
    private let profiles = Profiles()

    @Test func `Keeps the extra folders across launches`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.extraTranscriptFolders.isEmpty)
        let other = URL(filePath: "/Volumes/Archiv/claude profile", directoryHint: .isDirectory)

        settings.extraTranscriptFolders = [profiles.work, other]
        #expect(AppSettings(defaults: store.defaults).extraTranscriptFolders == [profiles.work, other])

        settings.extraTranscriptFolders.removeAll { $0 == profiles.work }
        #expect(AppSettings(defaults: store.defaults).extraTranscriptFolders == [other])
    }

    /// The open panel reports folders with a trailing slash; the standard
    /// folder is read in any case.
    @Test func `Adds each chosen folder once and leaves out the standard one`() {
        let other = profiles.folder.url.appending(path: ".claude-other", directoryHint: .isDirectory)
        let chosen = [URL(filePath: profiles.work.path + "/"), profiles.standardConfig, other, other]

        let folders = TranscriptFolders.adding(chosen, to: [profiles.work], standardConfigFolder: profiles.standardConfig)

        #expect(folders.map(\.path) == [profiles.work.path, other.path])
    }

    @Test func `Tells a folder with transcripts from one without and a missing one`() throws {
        try FileManager.default.createDirectory(at: profiles.workProjects, withIntermediateDirectories: true)
        let empty = profiles.folder.url.appending(path: ".claude-empty", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        // A file named like the folder doesn't count either.
        let odd = profiles.folder.url.appending(path: ".claude-odd", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: odd, withIntermediateDirectories: true)
        try Data().write(to: odd.appending(path: "projects"))

        #expect(TranscriptFolders.status(of: profiles.work) == .ready)
        #expect(TranscriptFolders.status(of: empty) == .withoutProjects)
        #expect(TranscriptFolders.status(of: odd) == .withoutProjects)
        #expect(TranscriptFolders.status(of: profiles.folder.url.appending(path: "gone")) == .missing)
    }
}

// MARK: - The settings section

@MainActor
struct ExtraTranscriptFoldersSectionTests {
    private let store = TestDefaults()
    private let profiles = Profiles()

    private func height(of folders: [URL]) -> CGFloat {
        let settings = AppSettings(defaults: store.defaults)
        settings.extraTranscriptFolders = folders
        // Outside a form, which takes all the height offered, the rows stand
        // one below the other at their own height.
        let section = VStack(alignment: .leading) { TranscriptFoldersSection(settings: settings) }
        return NSHostingController(rootView: section)
            .sizeThatFits(in: CGSize(width: 520, height: CGFloat.greatestFiniteMagnitude)).height
    }

    @Test func `Shows a row per folder and a warning under one without transcripts`() throws {
        try FileManager.default.createDirectory(at: profiles.workProjects, withIntermediateDirectories: true)
        let empty = profiles.folder.url.appending(path: ".claude-empty", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)

        let none = height(of: [])
        let ready = height(of: [profiles.work])
        let warned = height(of: [empty])

        #expect(ready > none)
        #expect(warned > ready)
    }

    /// The Claude Code tab with a folder of each kind: with transcripts,
    /// without a projects folder and not there.
    @Test(.enabled(if: ViewSnapshotTests.directory != nil))
    func `Render the extra transcript folders`() throws {
        try FileManager.default.createDirectory(at: profiles.workProjects, withIntermediateDirectories: true)
        let empty = profiles.folder.url.appending(path: ".claude-empty", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let settings = AppSettings(defaults: store.defaults)
        settings.extraTranscriptFolders = [profiles.work, empty, URL(filePath: "/Volumes/Archiv/.claude", directoryHint: .isDirectory)]
        let view = ClaudeCodeSettingsView(
            settings: settings,
            monitor: UsageMonitor(settings: settings),
            installer: HookInstaller(paths: .init(home: profiles.folder.url.appending(path: "home"))),
            sessions: ClaudeSessionStore(directory: profiles.folder.url.appending(path: "Sessions")),
            statusLine: StatusLineInstaller(settings: settings, paths: .init(home: profiles.folder.url.appending(path: "home")))
        )

        try ViewSnapshotTests.write(view.frame(width: 520), name: "settings-claudecode-folders")
    }
}
