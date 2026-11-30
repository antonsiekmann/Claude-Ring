import AppKit
import ServiceManagement
import SwiftUI
import Testing
import UserNotifications
@testable import ClaudeRing

/// Renders SwiftUI screens offscreen to PNG files for a visual check. Runs
/// only when `SNAPSHOT_DIR` is set (`TEST_RUNNER_SNAPSHOT_DIR=… xcodebuild test`).
@MainActor
struct ViewSnapshotTests {
    nonisolated static let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]
    private let store = TestDefaults()

    @Test(.enabled(if: directory != nil))
    func `Render settings tabs`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let monitor = UsageMonitor(settings: settings)
        let sessions = ClaudeSessionStore()
        let notifier = UsageNotifier(settings: settings, defaults: defaults)
        let tabs: [(String, AnyView)] = [
            ("settings-general", AnyView(GeneralSettingsView(
                settings: settings,
                launchAtLogin: LaunchAtLogin(),
                uninstaller: AppUninstaller(
                    footprint: AppFootprint(home: FileManager.default.temporaryDirectory, bundleIdentifier: "test", executableName: "test"),
                    hookInstaller: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"))),
                    launchAtLogin: LaunchAtLogin(),
                    notifier: notifier
                ),
                updater: AppUpdater(settings: settings, defaults: defaults)
            ))),
            ("settings-menubar", AnyView(MenuBarSettingsView(
                settings: settings, monitor: monitor, sessions: sessions,
                installer: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")))
            ))),
            ("settings-popover", AnyView(PopoverSettingsView(settings: settings))),
            ("settings-notifications", AnyView(NotificationSettingsView(settings: settings, notifier: notifier))),
            ("settings-claudecode", AnyView(ClaudeCodeSettingsView(
                monitor: monitor,
                installer: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"))),
                sessions: sessions
            ))),
        ]
        for (name, view) in tabs {
            try Self.write(view.frame(width: 520), name: name)
        }

        // Switched on, but the permission prompt of macOS was never answered.
        settings.notificationsEnabled = true
        let undecided = UsageNotifier(settings: settings, defaults: defaults, authorizationStatus: { .notDetermined })
        try Self.write(NotificationSettingsView(settings: settings, notifier: undecided).frame(width: 520),
                       name: "settings-notifications-undecided")
    }

    @Test(.enabled(if: directory != nil))
    func `Render popover states`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let response = try UsageAPIClient.makeDecoder().decode(UsageResponse.self, from: Data(#"""
        { "limits": [
            { "kind": "session", "percent": 13, "resets_at": "\#(Date.now.addingTimeInterval(8040).formatted(.iso8601))" },
            { "kind": "weekly_all", "percent": 64, "resets_at": "\#(Date.now.addingTimeInterval(300_000).formatted(.iso8601))" },
            { "kind": "weekly_scoped", "percent": 91, "resets_at": "\#(Date.now.addingTimeInterval(300_000).formatted(.iso8601))",
              "scope": { "model": { "id": "fable", "display_name": "Fable" } } } ],
          "seven_day_breakdown": { "rows": [
            { "key": "claude_code", "display_name": "Claude Code", "percent": 52 },
            { "key": "chat", "display_name": "Chats", "percent": 12 } ] } }
        """#.utf8))
        let snapshot = UsageSnapshot(
            response: response,
            credentials: .init(accessToken: "t", expiresAt: nil, subscriptionType: "max", rateLimitTier: "default_claude_max_5x"),
            profile: .init(planDisplayName: "Ultra", organizationType: "claude_max", rateLimitTier: "default_claude_max_20x")
        )

        let sessionsDirectory = FileManager.default.temporaryDirectory.appending(path: "popover-\(UUID())")
        try FileManager.default.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sessionsDirectory) }
        for (pid, event, project, kind) in [
            (11, "UserPromptSubmit", "claude-ring", "null"), (12, "Elicitation", "Ticketverkauf", "null"),
            (13, "Stop", "claude-ring", #""bg""#),
        ] {
            let json = #"{"pid":\#(pid),"event":"\#(event)","session":"s","cwd":"/Users/me/\#(project)","kind":\#(kind)}"#
            let url = sessionsDirectory.appending(path: "\(pid)-s.json")
            try Data(json.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-190)], ofItemAtPath: url.path)
        }
        let sessions = ClaudeSessionStore(directory: sessionsDirectory, processProbe: AlwaysAlive())
        sessions.reloadNow()

        let updater = AppUpdater(settings: settings, defaults: defaults)
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: snapshot)
        let tokens = TokenUsageStore(directory: sessionsDirectory.appending(path: "none"))
        tokens.showPreview(records: [
            .init(date: .now.addingTimeInterval(-1_800), model: "claude-opus-5-5",
                  counts: .init(input: 9_000, output: 2_400_000, cacheWrite5m: 6_100_000, cacheWrite1h: 2_000_000, cacheRead: 318_000_000), cost: 168.52),
            .init(date: .now.addingTimeInterval(-7_200), model: "claude-fable-5-2",
                  counts: .init(input: 3_000, output: 900_000, cacheWrite5m: 4_000_000, cacheWrite1h: 0, cacheRead: 95_000_000), cost: 95.04),
            .init(date: .now.addingTimeInterval(-3 * 86_400), model: "claude-sonnet-5",
                  counts: .init(input: 1_200, output: 700_000, cacheWrite5m: 2_500_000, cacheWrite1h: 0, cacheRead: 61_000_000), cost: 25.47),
            .init(date: .now.addingTimeInterval(-12 * 86_400), model: "claude-opus-5-5",
                  counts: .init(input: 5_000, output: 3_100_000, cacheWrite5m: 9_000_000, cacheWrite1h: 1_000_000, cacheRead: 410_000_000), cost: 199.80),
        ])
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, tokenUsage: tokens), name: "popover-full")
        let askingLogin = LaunchAtLogin(
            readStatus: { .notRegistered }, register: {}, unregister: {}, isAvailable: true,
            defaults: TestDefaults().defaults, build: "1.2.6 (31)", previousVersion: AppVersion("1.2.5"),
            notificationCenter: NotificationCenter()
        )
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, launchAtLogin: askingLogin), name: "popover-login-tip")
        let scanning = TokenUsageStore(directory: sessionsDirectory.appending(path: "none"))
        settings.showsModelLimits = false
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, tokenUsage: scanning), name: "popover-tokens-loading")
        settings.showsModelLimits = true

        let loading = UsageMonitor(settings: settings)
        try Self.write(UsagePopoverView(monitor: loading, settings: settings, sessions: ClaudeSessionStore(directory: sessionsDirectory.appending(path: "none")), updater: updater, openSettings: {}), name: "popover-loading")

        let failing = UsageMonitor(settings: settings)
        failing.showPreview(snapshot: snapshot, problem: .signIn(UsageAPIError.unauthorized.localizedDescription))
        settings.showsBreakdown = false
        settings.showsModelLimits = false
        try Self.write(UsagePopoverView(monitor: failing, settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: "popover-error")

        let tipInstaller = HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())")))
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updater, openSettings: {}, installer: tipInstaller), name: "popover-tip")

        let throttled = UsageMonitor(settings: settings)
        throttled.showPreview(snapshot: snapshot, problem: .rateLimited, nextAttempt: .now.addingTimeInterval(900))
        try Self.write(UsagePopoverView(monitor: throttled, settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: "popover-throttled")

        let updating = AppUpdater(settings: settings, defaults: defaults, currentVersion: AppVersion("1.0.0"))
        updating.showPreview(release: Self.previewRelease)
        try Self.write(UsagePopoverView(monitor: monitor, settings: settings, sessions: sessions, updater: updating, openSettings: {}), name: "popover-update")
    }

    /// Long names and waits, a working folder and more sessions than rows.
    @Test(.enabled(if: directory != nil))
    func `Render many Claude Code sessions`() throws {
        let settings = AppSettings(defaults: store.defaults)
        let folder = TemporaryFolder("popover-sessions")
        var records: [(event: String, cwd: String, project: String?, kind: String?, age: TimeInterval)] = [
            ("Elicitation", "/Users/me/claude-ring", nil, "bg", 7_980),
            ("Elicitation", "/Users/me/logiclogistic/.worktrees/verb-be3", "/Users/me/logiclogistic", nil, 190),
            ("UserPromptSubmit", "/Users/me/my-long-project-name-backend", nil, nil, 3_900),
            ("UserPromptSubmit", "/Users/me/shop-app/ios", "/Users/me/shop-app", nil, 600),
        ]
        for index in 1...5 {
            records.append(("Stop", "/Users/me/app-\(index)", nil, nil, 1_200))
        }
        for (index, record) in records.enumerated() {
            let pid = 30 + index
            let project = record.project.map { #""\#($0)""# } ?? "null"
            let kind = record.kind.map { #""\#($0)""# } ?? "null"
            let json = #"{"pid":\#(pid),"event":"\#(record.event)","session":"s","cwd":"\#(record.cwd)","project":\#(project),"kind":\#(kind)}"#
            let url = folder.url.appending(path: "\(pid)-s.json")
            try Data(json.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(-record.age)], ofItemAtPath: url.path)
        }
        let sessions = ClaudeSessionStore(directory: folder.url, processProbe: AlwaysAlive())
        sessions.reloadNow()

        let updater = AppUpdater(settings: settings, defaults: store.defaults)
        try Self.write(UsagePopoverView(monitor: UsageMonitor(settings: settings), settings: settings, sessions: sessions, updater: updater, openSettings: {}), name: "popover-sessions")
    }

    @Test(.enabled(if: directory != nil))
    func `Render update states in the general settings`() throws {
        let defaults = store.defaults
        let settings = AppSettings(defaults: defaults)
        let notifier = UsageNotifier(settings: settings, defaults: defaults)
        let uninstaller = AppUninstaller(
            footprint: AppFootprint(home: FileManager.default.temporaryDirectory, bundleIdentifier: "test", executableName: "test"),
            hookInstaller: HookInstaller(paths: .init(home: FileManager.default.temporaryDirectory.appending(path: "home-\(UUID())"))),
            launchAtLogin: LaunchAtLogin(),
            notifier: notifier
        )

        let current = AppUpdater(settings: settings, defaults: defaults, currentVersion: AppVersion("1.0.0"))
        current.showPreview(release: nil, lastChecked: .now.addingTimeInterval(-7200))
        try Self.write(GeneralSettingsView(settings: settings, launchAtLogin: LaunchAtLogin(), uninstaller: uninstaller, updater: current)
            .frame(width: 520), name: "settings-general-current")

        let available = AppUpdater(settings: settings, defaults: defaults, currentVersion: AppVersion("1.0.0"))
        available.showPreview(release: Self.previewRelease)
        try Self.write(GeneralSettingsView(settings: settings, launchAtLogin: LaunchAtLogin(), uninstaller: uninstaller, updater: available)
            .frame(width: 520), name: "settings-general-update")
    }

    @Test(.enabled(if: directory != nil))
    func `Render welcome window states`() throws {
        let folder = TemporaryFolder("welcome-snapshots")
        let installer = HookInstaller(paths: .init(home: folder.url))

        let start = WelcomeModel(installer: installer, launchAtLogin: LaunchAtLogin(), needsMove: true)
        start.showPreview(login: .signedOut)
        try Self.write(WelcomeView(model: start, finish: {}, later: {}), name: "welcome-start")

        let missing = WelcomeModel(installer: installer, launchAtLogin: LaunchAtLogin(), needsMove: false)
        missing.showPreview(login: .claudeCodeMissing, iconIsHidden: true)
        missing.setsUpStatusDot = false
        missing.opensAtLogin = false
        try Self.write(WelcomeView(model: missing, finish: {}, later: {}), name: "welcome-missing-hidden")

        let settingsFile = folder.url.appending(path: ".claude/settings.json")
        try FileManager.default.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: settingsFile)
        installer.install()
        let done = WelcomeModel(installer: installer, launchAtLogin: LaunchAtLogin(), needsMove: false)
        done.showPreview(login: .signedIn)
        try Self.write(WelcomeView(model: done, finish: {}, later: {}), name: "welcome-done")
    }

    @Test(.enabled(if: directory != nil))
    func `Render the window after an update`() throws {
        let changelog = Changelog.bundled
        for (name, from, to) in [
            ("whats-new", "1.2.3", "1.2.4"),
            ("whats-new-skipped", "1.1.0", "1.2.4"),
        ] {
            let releases = changelog.releases(after: AppVersion(from), upTo: AppVersion(to)!)
            try Self.write(WhatsNewView(
                version: AppVersion(to)!, previous: AppVersion(from), releases: releases,
                notesHeight: WhatsNewView.notesHeight(for: releases), close: {}
            ), name: name)
        }
    }

    private static let previewRelease = AppRelease(
        version: AppVersion("1.1.0")!,
        pageURL: URL(string: "https://github.com/antonsiekmann/Claude-Ring/releases/tag/v1.1.0")!,
        download: .init(url: URL(string: "https://github.com/antonsiekmann/Claude-Ring/releases/download/v1.1.0/ClaudeRing.dmg")!,
                        sha256: String(repeating: "0", count: 64), size: 3_000_000)
    )

    private struct AlwaysAlive: ProcessProbing {
        func isAlive(pid: Int32, recordedAt date: Date) -> Bool { true }
    }

    /// Hosts the view in an offscreen window and writes light and dark
    /// renderings side by side.
    static func write(_ view: some View, name: String) throws {
        let directory = try #require(Self.directory)
        var images: [NSBitmapImageRep] = []
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            // Stands in for the popover's glass, which offscreen rendering lacks.
            let background = appearance == .darkAqua ? Color(white: 0.17) : Color(white: 0.97)
            let host = NSHostingController(rootView: view.background(background))
            host.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: host)
            window.appearance = NSAppearance(named: appearance)
            window.styleMask = [.titled]
            window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
            window.orderFrontRegardless()
            host.view.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))

            let bounds = host.view.bounds
            let rep = try #require(host.view.bitmapImageRepForCachingDisplay(in: bounds))
            host.view.cacheDisplay(in: bounds, to: rep)
            images.append(rep)
            window.orderOut(nil)
        }

        let width = images.map(\.pixelsWide).reduce(0, +)
        let height = images.map(\.pixelsHigh).max() ?? 0
        let sheet = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
        var x = 0
        for image in images {
            image.draw(in: NSRect(x: x, y: height - image.pixelsHigh, width: image.pixelsWide, height: image.pixelsHigh))
            x += image.pixelsWide
        }
        NSGraphicsContext.restoreGraphicsState()
        try sheet.representation(using: .png, properties: [:])!
            .write(to: URL(filePath: directory).appending(path: "\(name).png"))
    }
}
