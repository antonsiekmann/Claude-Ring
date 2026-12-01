import Foundation
import Testing
@testable import ClaudeRing

struct AppFootprintTests {
    private let folder = TemporaryFolder("footprint")
    private let home: URL
    private let footprint: AppFootprint
    private let fileManager = FileManager.default

    init() throws {
        home = folder.url
        footprint = AppFootprint(home: home, bundleIdentifier: "eu.siekmann.ClaudeRing", executableName: "ClaudeRing")
    }

    private func create(_ relativePath: String, directory: Bool = false) throws -> URL {
        let url = home.appending(path: relativePath)
        if directory {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url.appending(path: "content"))
        } else {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }
        return url
    }

    private func exists(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path)
    }

    @Test func `Removes everything the app created`() throws {
        let ours = [
            try create("Library/Application Support/ClaudeRing/Sessions", directory: true),
            try create("Library/Application Support/ClaudeRing/Backups/settings-1.json"),
            try create("Library/Application Support/ClaudeRing/claude-ring-hook.sh"),
            try create("Library/Application Support/ClaudeRing/claude-ring-statusline.sh"),
            try create("Library/Application Support/ClaudeRing/statusline.txt"),
            try create("Library/Caches/eu.siekmann.ClaudeRing", directory: true),
            try create("Library/Caches/ClaudeRing", directory: true),
            try create("Library/HTTPStorages/eu.siekmann.ClaudeRing", directory: true),
            try create("Library/HTTPStorages/ClaudeRing", directory: true),
            try create("Library/HTTPStorages/eu.siekmann.ClaudeRing.binarycookies"),
            try create("Library/Saved Application State/eu.siekmann.ClaudeRing.savedState", directory: true),
            try create("Library/Preferences/eu.siekmann.ClaudeRing.plist"),
            try create(".claude/.settings.json.\(UUID().uuidString)"),
        ]

        let failures = footprint.removeItems(
            includingPreferencesFile: true, settingsDirectories: [home.appending(path: ".claude")]
        )

        #expect(failures.isEmpty)
        for url in ours {
            #expect(!exists(url), "\(url.path) is still there")
        }
    }

    @Test func `Leaves everything else alone`() throws {
        let foreign = [
            try create(".claude/settings.json"),
            try create(".claude/.settings.json.backup"),
            try create(".claude/.settings.json.not-a-uuid"),
            try create(".claude/.credentials.json"),
            try create("Library/Caches/com.example.Other", directory: true),
            try create("Library/Application Support/Claude", directory: true),
            try create("Library/Preferences/com.example.Other.plist"),
        ]

        footprint.removeItems(includingPreferencesFile: true, settingsDirectories: [home.appending(path: ".claude")])

        for url in foreign {
            #expect(exists(url), "\(url.path) was removed")
        }
    }

    @Test func `Removes work folders of interrupted updates and the folders around them`() throws {
        let dmg = try create("Library/Caches/eu.siekmann.ClaudeRing/Updates/\(UUID().uuidString)/ClaudeRing.dmg")

        let failures = footprint.removeUpdateWorkspaces()

        #expect(failures.isEmpty)
        #expect(!exists(footprint.updatesDirectory))
        #expect(!exists(home.appending(path: "Library/Caches/eu.siekmann.ClaudeRing")))
        #expect(!exists(dmg))
    }

    @Test func `Keeps other caches when removing update folders`() throws {
        _ = try create("Library/Caches/eu.siekmann.ClaudeRing/Updates/\(UUID().uuidString)/ClaudeRing.dmg")
        let other = try create("Library/Caches/eu.siekmann.ClaudeRing/other")

        footprint.removeUpdateWorkspaces()

        #expect(!exists(footprint.updatesDirectory))
        #expect(exists(other))
    }

    @Test func `Ejects a disk image left attached, without touching what it links to`() throws {
        let outside = try create("outside/keep-me")
        let image = home.appending(path: "test.dmg")
        try TestDiskImage.make(at: image, files: ["file": Data("x".utf8)],
                               links: ["link": outside.deletingLastPathComponent()])

        let workspace = footprint.updatesDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let mountPoint = workspace.appending(path: UpdateInstaller.mountFolderName, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        try UpdateInstaller.attach(image, at: mountPoint)
        // Only for a failing test: never leave the image attached.
        defer { TestDiskImage.eject(mountPoint) }
        #expect(exists(mountPoint.appending(path: "link/keep-me")))

        let failures = footprint.removeUpdateWorkspaces()

        #expect(failures.isEmpty)
        #expect(!exists(workspace))
        #expect(exists(outside))
    }

    @Test func `Keeps the preferences file until the app quits`() throws {
        let preferences = try create("Library/Preferences/eu.siekmann.ClaudeRing.plist")

        footprint.removeItems(includingPreferencesFile: false, settingsDirectories: [])

        #expect(exists(preferences))
    }

    @Test func `Copes with nothing to remove`() {
        #expect(footprint.removeItems(includingPreferencesFile: true, settingsDirectories: [home]).isEmpty)
    }
}

@MainActor
struct HookRemovalTests {
    private let folder = TemporaryFolder("removal")

    @Test func `Refuses to touch invalid settings`() throws {
        let home = folder.url
        let paths = HookInstaller.Paths(home: home)
        try FileManager.default.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: paths.claudeSettings)

        #expect(throws: HookInstallerError.self) {
            try HookInstaller(paths: paths).removeEntriesFromSettings()
        }
        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == "{ broken")
    }

    @Test func `Takes only our hooks out`() throws {
        let home = folder.url
        let paths = HookInstaller.Paths(home: home)
        try FileManager.default.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = "{\n  \"model\": \"opus\"\n}\n"
        try Data(original.utf8).write(to: paths.claudeSettings)
        let installer = HookInstaller(paths: paths)
        installer.install()

        try installer.removeEntriesFromSettings()

        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == original)
        #expect(installer.status == .notInstalled)
    }

    /// Claude Code has one status line; one the app didn't add stays.
    @Test func `Leaves a status line someone else set up`() throws {
        let home = folder.url
        let paths = HookInstaller.Paths(home: home)
        try FileManager.default.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = "{\n  \"statusLine\": {\n    \"type\": \"command\",\n    \"command\": \"~/.claude/statusline.sh\"\n  }\n}\n"
        try Data(original.utf8).write(to: paths.claudeSettings)
        let installer = HookInstaller(paths: paths)
        installer.install()

        try installer.removeEntriesFromSettings()

        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == original)
    }
}

@MainActor
struct AppUninstallerTests {
    private let store = TestDefaults()
    private let folder = TemporaryFolder("uninstall")

    @Test func `Removes hooks, files and preferences, then quits`() throws {
        let home = folder.url
        let paths = HookInstaller.Paths(home: home)
        let footprint = AppFootprint(home: home, bundleIdentifier: "test.uninstall.\(UUID())", executableName: "Nothing")
        try FileManager.default.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = "{\n  \"model\": \"opus\"\n}\n"
        try Data(original.utf8).write(to: paths.claudeSettings)
        let hookInstaller = HookInstaller(paths: paths)
        hookInstaller.install()
        let caches = home.appending(path: "Library/Caches/\(footprint.bundleIdentifier)")
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let preferences = footprint.preferencesFile
        try FileManager.default.createDirectory(at: preferences.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: preferences)

        var stopped = false
        var terminated = false
        let defaults = store.defaults
        let uninstaller = AppUninstaller(
            footprint: footprint,
            hookInstaller: hookInstaller,
            launchAtLogin: LaunchAtLogin(),
            notifier: UsageNotifier(settings: AppSettings(defaults: defaults), defaults: defaults),
            terminate: { terminated = true }
        )
        uninstaller.stopApp = { stopped = true }

        uninstaller.uninstall()
        #expect(uninstaller.lastError == nil)
        #expect(stopped)
        #expect(terminated)
        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == original)
        #expect(!FileManager.default.fileExists(atPath: paths.appSupport.path))
        #expect(!FileManager.default.fileExists(atPath: caches.path))
        #expect(FileManager.default.fileExists(atPath: preferences.path)) // removed only while quitting

        uninstaller.finishTermination()
        #expect(!FileManager.default.fileExists(atPath: preferences.path))
    }

    /// Switched on, the status line added its entry to Claude Code's
    /// settings, its script and its line; the removal takes them out
    /// together with the hooks and leaves everything else.
    @Test func `Removes the status line's entry, script and line`() throws {
        let home = folder.url
        let paths = HookInstaller.Paths(home: home)
        let footprint = AppFootprint(home: home, bundleIdentifier: "test.uninstall.\(UUID())", executableName: "Nothing")
        try FileManager.default.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = "{\n  \"model\": \"opus\"\n}\n"
        try Data(original.utf8).write(to: paths.claudeSettings)
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let hookInstaller = HookInstaller(paths: paths)
        hookInstaller.install()
        let statusLine = StatusLineInstaller(settings: settings, paths: paths)
        statusLine.setEnabled(true)
        statusLine.publish("Sitzung 42 % · Woche 61 %")
        #expect(statusLine.state == .installed)
        #expect(FileManager.default.fileExists(atPath: paths.statusLineScript.path))
        #expect(FileManager.default.fileExists(atPath: paths.statusLineFile.path))

        var terminated = false
        let uninstaller = AppUninstaller(
            footprint: footprint,
            hookInstaller: hookInstaller,
            launchAtLogin: LaunchAtLogin(),
            notifier: UsageNotifier(settings: settings, defaults: defaults),
            terminate: { terminated = true }
        )
        uninstaller.uninstall()

        #expect(uninstaller.lastError == nil)
        #expect(terminated)
        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == original)
        #expect(!FileManager.default.fileExists(atPath: paths.statusLineScript.path))
        #expect(!FileManager.default.fileExists(atPath: paths.statusLineFile.path))
        #expect(!FileManager.default.fileExists(atPath: paths.appSupport.path))
    }

    @Test func `Removes nothing when the hooks cannot be taken out`() throws {
        let home = folder.url
        let paths = HookInstaller.Paths(home: home)
        let footprint = AppFootprint(home: home, bundleIdentifier: "test.uninstall.\(UUID())", executableName: "Nothing")
        try FileManager.default.createDirectory(at: paths.sessions, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ broken".utf8).write(to: paths.claudeSettings)

        var terminated = false
        let defaults = store.defaults
        let uninstaller = AppUninstaller(
            footprint: footprint,
            hookInstaller: HookInstaller(paths: paths),
            launchAtLogin: LaunchAtLogin(),
            notifier: UsageNotifier(settings: AppSettings(defaults: defaults), defaults: defaults),
            terminate: { terminated = true }
        )

        uninstaller.uninstall()

        #expect(uninstaller.lastError != nil)
        #expect(!terminated)
        #expect(FileManager.default.fileExists(atPath: paths.sessions.path))
    }
}

struct PreferencesCleanupTests {
    private let folder = TemporaryFolder("prefs")

    private func plist(_ dictionary: [String: Any]) throws -> URL {
        let url = folder.url.appending(path: "prefs-\(UUID()).plist")
        try PropertyListSerialization.data(fromPropertyList: dictionary, format: .binary, options: 0).write(to: url)
        return url
    }

    /// On a busy machine (the CI runner has few cores, and tests that block a
    /// thread run alongside) this test can resume seconds late. So the cleanup
    /// gets the app's full 30 seconds instead of a short window the file could
    /// miss, and the wait is measured by the clock.
    @Test func `Removes an empty preferences file that appears later`() async throws {
        let url = folder.url.appending(path: "prefs-\(UUID()).plist")
        AppUninstaller.launchPreferencesCleanup(for: url)
        try await Task.sleep(for: .milliseconds(500))
        try PropertyListSerialization.data(fromPropertyList: [String: Any](), format: .binary, options: 0).write(to: url)

        let deadline = ContinuousClock.now + .seconds(30)
        while FileManager.default.fileExists(atPath: url.path), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func `Keeps a preferences file with content`() async throws {
        let url = try plist(["menuBarStyle": "ring"])
        AppUninstaller.launchPreferencesCleanup(for: url, seconds: 2)
        try await Task.sleep(for: .seconds(3))

        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}

struct UsageSnapshotCacheTests {
    private let store = TestDefaults()

    @Test func `Restores the last usage data`() throws {
        let defaults = store.defaults
        let cache = UsageSnapshotCache(defaults: defaults)
        let response = try UsageAPIClient.makeDecoder().decode(UsageResponse.self, from: Data(#"""
        { "limits": [ { "kind": "session", "percent": 13, "resets_at": "2026-10-08T18:00:00Z" } ],
          "seven_day_breakdown": { "rows": [ { "key": "claude_code", "display_name": "Claude Code", "percent": 40 } ] } }
        """#.utf8))
        let snapshot = UsageSnapshot(response: response, credentials: .init(
            accessToken: "secret-token", expiresAt: nil, subscriptionType: "max", rateLimitTier: nil
        ))
        let fetchedAt = Date(timeIntervalSince1970: 1_760_000_000)

        #expect(cache.load() == nil)
        cache.save(snapshot, fetchedAt: fetchedAt)

        #expect(cache.load() == .init(snapshot: snapshot, fetchedAt: fetchedAt))
        let stored = try #require(defaults.data(forKey: "lastUsage"))
        #expect(!String(decoding: stored, as: UTF8.self).contains("secret-token"))
    }
}
