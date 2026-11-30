import Foundation
import Testing
@testable import ClaudeRing

struct ChangelogTests {
    private let folder = TemporaryFolder("release-notes")

    private static let sample = """
    # Änderungen

    Ein Abschnitt pro Version.

    ## 1.2.0

    ### Neu

    - Ein Fenster, das über
      zwei Zeilen geht.
    - Mit `code` und **fett**.

    ### Behoben

    - Ein Fehler.

    ## Unveröffentlicht

    - Kommt noch.

    ## 1.1.0

    - Ohne Gruppe.
    """

    @Test func `Reads versions, groups and bullets`() {
        let changelog = Changelog(markdown: Self.sample)

        #expect(changelog.releases.map(\.version.description) == ["1.2.0", "1.1.0"])
        #expect(changelog.releases[0].groups == [
            .init(title: "Neu", items: ["Ein Fenster, das über zwei Zeilen geht.", "Mit `code` und **fett**."]),
            .init(title: "Behoben", items: ["Ein Fehler."]),
        ])
        #expect(changelog.releases[1].groups == [.init(title: nil, items: ["Ohne Gruppe."])])
    }

    @Test func `Picks the versions since the last one`() {
        let changelog = Changelog(markdown: """
        ## 1.2.4
        - d
        ## 1.2.3
        - c
        ## 1.2.2
        - b
        ## 1.2.1
        - a
        """)

        let since = changelog.releases(after: AppVersion("1.2.1"), upTo: AppVersion("1.2.3")!)
        #expect(since.map(\.version.description) == ["1.2.3", "1.2.2"])
        // Unknown old version: only the new one.
        #expect(changelog.releases(after: nil, upTo: AppVersion("1.2.4")!).map(\.version.description) == ["1.2.4"])
    }

    @Test func `Ships the changelog inside the app`() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "CHANGELOG.md")
        let fromRepository = Changelog(markdown: try String(contentsOf: file, encoding: .utf8))

        #expect(!Changelog.bundled.releases.isEmpty)
        #expect(Changelog.bundled == fromRepository)
    }

    /// A heading the app skips, such as one with a date, would otherwise only
    /// show up as a missing window after the release.
    @Test func `Reads every version heading in the changelog`() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "CHANGELOG.md")
        let text = try String(contentsOf: file, encoding: .utf8)
        let headings = text.split(separator: "\n").compactMap { line -> String? in
            guard line.hasPrefix("## "), line.dropFirst(3).first?.isNumber == true else { return nil }
            return line.dropFirst(3).trimmingCharacters(in: .whitespaces)
        }

        #expect(!headings.isEmpty)
        #expect(Changelog(markdown: text).releases.map(\.version.description) == headings)
    }

    @Test func `Release script takes only the sections the app reads`() throws {
        let changelog = """
        ## 1.2.5 – 2026-12-01

        - Mit Datum.

        ## 1.2.4

        - Vier.
        """

        #expect(Changelog(markdown: changelog).releases.map(\.version.description) == ["1.2.4"])
        #expect(try releaseNotes(for: "1.2.4", in: changelog) == "- Vier.\n")
        #expect(try releaseNotes(for: "1.2.5", in: changelog) == nil)
    }

    /// Runs scripts/release-notes.sh on the given changelog; nil when it fails.
    private func releaseNotes(for version: String, in changelog: String) throws -> String? {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let script = folder.url.appending(path: "scripts/release-notes.sh")
        if !FileManager.default.fileExists(atPath: script.path) {
            try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: repository.appending(path: "scripts/release-notes.sh"), to: script)
        }
        try Data(changelog.utf8).write(to: folder.url.appending(path: "CHANGELOG.md"))

        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [script.path, version]
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}

@MainActor
struct WhatsNewPolicyTests {
    private let store = TestDefaults()

    private func settings(lastLaunched: String? = nil, welcomeDone: Bool = true) -> AppSettings {
        let settings = AppSettings(defaults: store.defaults)
        settings.lastLaunchedVersion = lastLaunched
        settings.completedWelcomeVersion = welcomeDone ? WelcomePolicy.currentVersion : nil
        return settings
    }

    @Test func `Shows the changes after an update`() {
        let settings = settings(lastLaunched: "1.2.3")

        let update = WhatsNewPolicy.update(settings: settings, current: AppVersion("1.2.5"))
        #expect(update == .init(from: AppVersion("1.2.3"), to: AppVersion("1.2.5")!))
        #expect(settings.lastLaunchedVersion == "1.2.5")
        // Only once.
        #expect(WhatsNewPolicy.update(settings: settings, current: AppVersion("1.2.5")) == nil)
    }

    @Test func `Stays quiet after a fresh install`() {
        let settings = settings(welcomeDone: false)

        #expect(WhatsNewPolicy.update(settings: settings, current: AppVersion("1.2.4")) == nil)
        #expect(settings.lastLaunchedVersion == "1.2.4")
    }

    @Test func `Shows the new version after an update from before the record existed`() {
        let settings = settings(lastLaunched: nil, welcomeDone: true)

        #expect(WhatsNewPolicy.update(settings: settings, current: AppVersion("1.2.4")) == .init(from: nil, to: AppVersion("1.2.4")!))
    }

    @Test func `Lists every version since 1.2.3 after an update from before the record existed`() {
        let changelog = Changelog(markdown: """
        ## 1.2.5
        - e
        ## 1.2.4
        - d
        ## 1.2.3
        - c
        """)
        func shown(from: String?, to: String) -> [String] {
            let update = WhatsNewPolicy.Update(from: from.flatMap(AppVersion.init), to: AppVersion(to)!)
            return WhatsNewPolicy.releases(for: update, in: changelog).map(\.version.description)
        }

        #expect(shown(from: nil, to: "1.2.5") == ["1.2.5", "1.2.4"])
        #expect(shown(from: nil, to: "1.2.4") == ["1.2.4"])
        #expect(shown(from: "1.2.4", to: "1.2.5") == ["1.2.5"])
    }

    @Test func `Keeps the highest version through a local build`() {
        let settings = settings(lastLaunched: "1.2.4")

        #expect(WhatsNewPolicy.update(settings: settings, current: AppVersion("1.0.0")) == nil)
        #expect(settings.lastLaunchedVersion == "1.2.4")
        #expect(WhatsNewPolicy.update(settings: settings, current: AppVersion("1.2.5")) == .init(from: AppVersion("1.2.4"), to: AppVersion("1.2.5")!))
    }
}
