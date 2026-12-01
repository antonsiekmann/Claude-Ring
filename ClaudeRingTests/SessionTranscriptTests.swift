import Foundation
import Testing
@testable import ClaudeRing

/// Claude Code's projects folder in miniature: a folder per project with a
/// transcript per session, and the subagents' transcripts in a folder named
/// after the session.
struct SessionTranscriptTests {
    private let folder = TemporaryFolder("transcripts")

    private var projects: URL { folder.url.appending(path: "projects", directoryHint: .isDirectory) }

    private func write(_ path: String, in base: URL? = nil) throws {
        let url = (base ?? projects).appending(path: path, directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: url)
    }

    /// Paths compared with their links resolved: the temporary folder sits
    /// behind the link /var.
    private func resolved(_ url: URL?) -> String? {
        url?.resolvingSymlinksInPath().path
    }

    private func resolved(_ path: String, in base: URL? = nil) -> String? {
        resolved((base ?? projects).appending(path: path, directoryHint: .notDirectory))
    }

    @Test func `Finds the transcript in the folder of its project`() throws {
        try write("-Users-me-app/9f1c.jsonl")
        try write("-Users-me-app/7b2e.jsonl")
        try write("-Users-me-web/5d3a.jsonl")

        let url = SessionTranscript.url(ofSession: "9f1c", projectKey: "-Users-me-app", in: [projects])

        #expect(resolved(url) == resolved("-Users-me-app/9f1c.jsonl"))
    }

    @Test func `Searches every project for a session without its project`() throws {
        try write("-Users-me-app/7b2e.jsonl")
        try write("-Users-me-web/5d3a.jsonl")

        #expect(resolved(SessionTranscript.url(ofSession: "5d3a", projectKey: nil, in: [projects])) == resolved("-Users-me-web/5d3a.jsonl"))
        #expect(resolved(SessionTranscript.url(ofSession: "7b2e", projectKey: nil, in: [projects])) == resolved("-Users-me-app/7b2e.jsonl"))
    }

    /// Only the main conversation's transcript counts: the session's
    /// subagents alone, after Claude Code deleted the transcript, don't.
    @Test func `Finds nothing without the session's own transcript`() throws {
        try write("-Users-me-app/9f1c/subagents/agent-1.jsonl")
        try write("-Users-me-web/5d3a.jsonl")

        #expect(SessionTranscript.url(ofSession: "9f1c", projectKey: "-Users-me-app", in: [projects]) == nil)
        #expect(SessionTranscript.url(ofSession: "9f1c", projectKey: nil, in: [projects]) == nil)
        // Known to be another project's session: its folder alone counts.
        #expect(SessionTranscript.url(ofSession: "5d3a", projectKey: "-Users-me-app", in: [projects]) == nil)
        #expect(SessionTranscript.url(ofSession: "5d3a", projectKey: nil, in: [folder.url.appending(path: "missing")]) == nil)
    }

    @Test(arguments: ["", "..", ".hidden", "../secret", "-Users-me-app/9f1c"])
    func `Never leaves the projects folder for an odd session id`(sessionID: String) throws {
        try write("secret.jsonl", in: folder.url)
        try write(".hidden.jsonl")
        try write("-Users-me-app/9f1c.jsonl")

        #expect(SessionTranscript.url(ofSession: sessionID, projectKey: nil, in: [projects]) == nil)
        #expect(SessionTranscript.url(ofSession: sessionID, projectKey: "-Users-me-app", in: [projects]) == nil)
    }

    /// A project key that isn't a folder name counts as unknown.
    @Test func `Searches every project for an odd project key`() throws {
        try write("-Users-me-app/9f1c.jsonl")

        let url = SessionTranscript.url(ofSession: "9f1c", projectKey: "..", in: [projects])

        #expect(resolved(url) == resolved("-Users-me-app/9f1c.jsonl"))
    }

    /// Like a projects folder moved to another disk and linked back. Finder
    /// then shows the transcript where it really is.
    @Test func `Follows a linked projects folder`() throws {
        let moved = folder.url.appending(path: "other-disk/projects", directoryHint: .isDirectory)
        try write("-Users-me-app/9f1c.jsonl", in: moved)
        let link = folder.url.appending(path: "linked-projects")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: moved)

        for projectKey in ["-Users-me-app", nil] {
            let url = try #require(SessionTranscript.url(ofSession: "9f1c", projectKey: projectKey, in: [link]))
            #expect(resolved(url) == resolved("-Users-me-app/9f1c.jsonl", in: moved))
            #expect(!url.path.contains("linked-projects"))
        }
    }
}

@MainActor
struct SessionTranscriptCacheTests {
    private let folder = TemporaryFolder("transcript-cache")

    private var transcript: URL { folder.url.appending(path: "-Users-me-app/9f1c.jsonl") }
    private let sessions: [(id: String, projectKey: String?)] = [(id: "9f1c", projectKey: "-Users-me-app")]

    private func writeTranscript() throws {
        try FileManager.default.createDirectory(at: transcript.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: transcript)
    }

    /// Claude Code writes the transcript with the first prompt, after the
    /// session reported in.
    @Test func `Looks again for a transcript not written yet`() throws {
        let cache = SessionTranscriptCache()

        #expect(cache.transcripts(of: sessions, in: [folder.url]).isEmpty)
        try writeTranscript()
        #expect(cache.transcripts(of: sessions, in: [folder.url])["9f1c"]?.lastPathComponent == "9f1c.jsonl")
    }

    @Test func `Keeps a transcript found while its session is shown`() throws {
        try writeTranscript()
        let cache = SessionTranscriptCache()
        let found = try #require(cache.transcripts(of: sessions, in: [folder.url])["9f1c"])

        // Gone without being looked for again ...
        try FileManager.default.removeItem(at: transcript)
        #expect(cache.transcripts(of: sessions, in: [folder.url])["9f1c"] == found)
        // ... until the session left the popover once.
        #expect(cache.transcripts(of: [], in: [folder.url]).isEmpty)
        #expect(cache.transcripts(of: sessions, in: [folder.url]).isEmpty)
    }
}
