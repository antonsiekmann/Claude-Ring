import Foundation
import Testing
@testable import ClaudeRing

private let german = Locale(identifier: "de_DE")

/// 2026-11-30, 00:53:20 UTC: twenty seconds into a minute.
private let now = Date(timeIntervalSince1970: 1_796_000_000)

/// A session with `sessionUsed` percent used that resets after
/// `sessionResetsIn` seconds (none for nil), and the week as given.
private func usage(sessionUsed: Double, sessionResetsIn: TimeInterval?, weeklyUsed: Double) -> UsageSnapshot {
    let sessionResetsAt: Date? = sessionResetsIn.map { now.addingTimeInterval($0) }
    let weeklyResetsAt: Date = now.addingTimeInterval(300_000)
    let session = UsageWindowInfo(id: "session", usedPercent: sessionUsed, resetsAt: sessionResetsAt)
    let weekly = UsageWindowInfo(id: "weekly", usedPercent: weeklyUsed, resetsAt: weeklyResetsAt)
    return UsageSnapshot(session: session, weekly: weekly, scopedWeekly: [], breakdown: [], planName: nil)
}

/// Shaped like a real `~/.claude/settings.json` without a status line,
/// written like `JSON.stringify(value, null, 2)`.
private let settingsWithoutStatusLine = #"""
{
  "model": "opus",
  "permissions": {
    "allow": [
      "Bash(git status)"
    ],
    "defaultMode": "auto"
  },
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/me/.claude/hooks/notify.sh"
          }
        ]
      }
    ]
  },
  "effortLevel": 1.50,
  "language": "Deutsch"
}

"""#

/// The same settings once Claude Ring added its status line: at the end,
/// everything else as it was.
private let settingsWithOurStatusLine = #"""
{
  "model": "opus",
  "permissions": {
    "allow": [
      "Bash(git status)"
    ],
    "defaultMode": "auto"
  },
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/me/.claude/hooks/notify.sh"
          }
        ]
      }
    ]
  },
  "effortLevel": 1.50,
  "language": "Deutsch",
  "statusLine": {
    "type": "command",
    "command": "S=\"$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh\"; [ -x \"$S\" ] && \"$S\"; exit 0",
    "refreshInterval": 60
  }
}

"""#

/// A status line someone set up themselves.
private let settingsWithOwnStatusLine = #"""
{
  "model": "opus",
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline.sh",
    "padding": 2
  }
}

"""#

struct StatusLineTextTests {
    @Test func `Shows the session and the week as left, the session's reset and today's cost`() {
        let line = StatusLineText.make(
            snapshot: usage(sessionUsed: 42, sessionResetsIn: 83 * 60, weeklyUsed: 61),
            showsUsed: false, hasError: false, costToday: 12.4, now: now, locale: german
        )

        #expect(line.text == "Sitzung 58\u{00A0}% (Reset in 1:23) · Woche 39\u{00A0}% · heute 12,40\u{00A0}$")
        #expect(line.countsDown)
        #expect(line.text.count <= StatusLineText.maximumLength)
    }

    @Test func `Shows the used shares when the menu bar does`() {
        let line = StatusLineText.make(
            snapshot: usage(sessionUsed: 42, sessionResetsIn: 83 * 60, weeklyUsed: 61),
            showsUsed: true, hasError: false, costToday: 12.4, now: now, locale: german
        )

        #expect(line.text == "Sitzung 42\u{00A0}% (Reset in 1:23) · Woche 61\u{00A0}% · heute 12,40\u{00A0}$")
    }

    @Test func `Leaves the session's reset out when the line has no room for it`() {
        let narrow = StatusLineText.make(
            snapshot: usage(sessionUsed: 42, sessionResetsIn: 83 * 60, weeklyUsed: 61),
            showsUsed: false, hasError: false, costToday: 12.4, now: now, locale: german, maximumLength: 50
        )
        // A large cost and the mark for old data make it too long at the standard width.
        let long = StatusLineText.make(
            snapshot: usage(sessionUsed: 42, sessionResetsIn: 83 * 60, weeklyUsed: 61),
            showsUsed: false, hasError: true, costToday: 1_264.1, now: now, locale: german
        )

        #expect(narrow.text == "Sitzung 58\u{00A0}% · Woche 39\u{00A0}% · heute 12,40\u{00A0}$")
        #expect(!narrow.countsDown)
        #expect(long.text == "Sitzung 58\u{00A0}% · Woche 39\u{00A0}% ! · heute 1.264,10\u{00A0}$")
        #expect(!long.countsDown)
    }

    @Test func `Names no reset while no session runs`() {
        let idle = StatusLineText.make(
            snapshot: usage(sessionUsed: 0, sessionResetsIn: nil, weeklyUsed: 61),
            showsUsed: false, hasError: false, costToday: nil, now: now, locale: german
        )
        let ended = StatusLineText.make(
            snapshot: usage(sessionUsed: 90, sessionResetsIn: -5, weeklyUsed: 61),
            showsUsed: false, hasError: false, costToday: nil, now: now, locale: german
        )

        #expect(idle.text == "Sitzung 100\u{00A0}% · Woche 39\u{00A0}%")
        #expect(!idle.countsDown)
        #expect(ended.text == "Sitzung 10\u{00A0}% · Woche 39\u{00A0}%")
        #expect(!ended.countsDown)
    }

    @Test func `Shows today's cost only while it is read`() {
        let line = StatusLineText.make(
            snapshot: usage(sessionUsed: 42, sessionResetsIn: 83 * 60, weeklyUsed: 61),
            showsUsed: false, hasError: false, costToday: nil, now: now, locale: german
        )

        #expect(line.text == "Sitzung 58\u{00A0}% (Reset in 1:23) · Woche 39\u{00A0}%")
    }

    @Test func `Marks limits that may be out of date like the menu bar`() {
        let line = StatusLineText.make(
            snapshot: usage(sessionUsed: 42, sessionResetsIn: 83 * 60, weeklyUsed: 61),
            showsUsed: false, hasError: true, costToday: nil, now: now, locale: german
        )

        #expect(line.text == "Sitzung 58\u{00A0}% (Reset in 1:23) · Woche 39\u{00A0}% !")
    }

    @Test func `Shows the cost alone before the first usage data, and nothing without either`() {
        let costOnly = StatusLineText.make(
            snapshot: nil, showsUsed: false, hasError: true, costToday: 3.5, now: now, locale: german
        )
        let nothing = StatusLineText.make(
            snapshot: nil, showsUsed: false, hasError: false, costToday: nil, now: now, locale: german
        )

        #expect(costOnly.text == "heute 3,50\u{00A0}$")
        #expect(nothing.text.isEmpty)
        #expect(!nothing.countsDown)
    }

    @Test func `Writes again at the next minute while counting down, otherwise after five minutes`() {
        let counting = StatusLineText(text: "Sitzung 58 % (Reset in 1:23)", countsDown: true)
        let still = StatusLineText(text: "Sitzung 100 %", countsDown: false)

        #expect(counting.nextRefresh(after: now) == Date(timeIntervalSince1970: 1_796_000_040))
        #expect(still.nextRefresh(after: now) == now.addingTimeInterval(300))
    }
}

struct StatusLineSettingsMergerTests {
    private func parse(_ text: String) throws -> OrderedJSON {
        try OrderedJSON(parsing: Data(text.utf8))
    }

    @Test func `Adds its status line after every other setting`() throws {
        let original = try parse(settingsWithoutStatusLine)
        let installed = StatusLineSettingsMerger.installing(into: original)

        #expect(StatusLineSettingsMerger.state(in: original) == .none)
        #expect(StatusLineSettingsMerger.state(in: installed) == .ours)
        #expect(installed.serialized() + "\n" == settingsWithOurStatusLine)
    }

    @Test func `Installing twice changes nothing`() throws {
        let once = StatusLineSettingsMerger.installing(into: try parse(settingsWithoutStatusLine))

        #expect(StatusLineSettingsMerger.installing(into: once) == once)
    }

    @Test func `Removing restores the settings exactly`() throws {
        let installed = try parse(settingsWithOurStatusLine)
        let removed = StatusLineSettingsMerger.removing(from: installed)

        #expect(removed.serialized() + "\n" == settingsWithoutStatusLine)
        #expect(StatusLineSettingsMerger.removing(from: removed) == removed)
    }

    @Test func `Leaves a status line someone else set up alone`() throws {
        let own = try parse(settingsWithOwnStatusLine)

        #expect(StatusLineSettingsMerger.state(in: own) == .foreign)
        #expect(StatusLineSettingsMerger.installing(into: own) == own)
        #expect(StatusLineSettingsMerger.removing(from: own) == own)
    }

    @Test func `Takes a status line of null for none and keeps its place`() throws {
        let settings = try parse(#"{"statusLine": null, "model": "opus"}"#)
        let installed = StatusLineSettingsMerger.installing(into: settings)
        guard case .object(let members) = installed else {
            Issue.record("not an object")
            return
        }

        #expect(StatusLineSettingsMerger.state(in: settings) == .none)
        #expect(members.map(\.key) == ["statusLine", "model"])
        #expect(installed["statusLine"] == StatusLineSettingsMerger.entry)
    }

    /// People who show another tool's line put the call of Claude Ring's
    /// script, or the lines the app offers, right into their command; the
    /// path alone doesn't make a status line Claude Ring's.
    @Test(arguments: [
        #"npx -y ccusage statusline; "$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh""#,
        "npx -y ccusage statusline\n" + StatusLineScript.snippet,
        "~/.claude/statusline.sh; " + StatusLineSettingsMerger.command,
        "/old/ClaudeRing/claude-ring-statusline.sh",
    ])
    func `Leaves a status line of someone's own that runs its script alone`(command: String) {
        let own = OrderedJSON.object([
            ("model", .string("opus")),
            ("statusLine", .object([("type", .string("command")), ("command", .string(command))])),
        ])

        #expect(StatusLineSettingsMerger.state(in: own) == .foreign)
        #expect(StatusLineSettingsMerger.installing(into: own) == own)
        #expect(StatusLineSettingsMerger.removing(from: own) == own)
    }

    /// Only an exact command of an earlier version counts as ours, so a
    /// later version can replace it. The first version has none.
    @Test func `Brings an earlier command of its own up to date and keeps what people changed`() {
        let earlier = #"S="$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh"; "$S""#
        let outdated = OrderedJSON.object([
            ("statusLine", .object([("type", .string("command")), ("command", .string(earlier)), ("padding", .number("1"))])),
        ])
        let updated = StatusLineSettingsMerger.installing(into: outdated, earlierCommands: [earlier])

        #expect(StatusLineSettingsMerger.state(in: outdated) == .foreign)
        #expect(StatusLineSettingsMerger.state(in: outdated, earlierCommands: [earlier]) == .ours)
        #expect(updated["statusLine"]?["command"] == .string(StatusLineSettingsMerger.command))
        #expect(updated["statusLine"]?["padding"] == .number("1"))
        #expect(StatusLineSettingsMerger.removing(from: outdated, earlierCommands: [earlier]) == .object([]))
    }

    @Test func `Creates the settings in an empty file and removes them again`() {
        let installed = StatusLineSettingsMerger.installing(into: .object([]))

        #expect(installed == .object([("statusLine", StatusLineSettingsMerger.entry)]))
        #expect(StatusLineSettingsMerger.removing(from: installed) == .object([]))
    }
}

/// A layout of the settings file other than Claude Code's two spaces per
/// level and LF line breaks.
struct SettingsLayout: Sendable, CustomTestStringConvertible {
    var name: String
    var indent: String
    var newline = "\n"
    var endsWithNewline = true

    var testDescription: String { name }

    /// `text`, written like Claude Code writes its settings, in this layout.
    func apply(to text: String) -> String {
        text.relaidOut(indent: indent, newline: newline, endsWithNewline: endsWithNewline)
    }
}

/// A settings file on a single line, without and with Claude Ring's status line.
struct OneLineSettings: Sendable, CustomTestStringConvertible {
    var name: String
    var off: String
    var on: String

    var testDescription: String { name }
}

/// Every test works in a temporary home folder, never in the real
/// `~/.claude/settings.json` or the app's real folder.
@MainActor
struct StatusLineInstallerTests {
    private let folder = TemporaryFolder("status-line")
    private let store = TestDefaults()
    private let paths: HookInstaller.Paths
    private let fileManager = FileManager.default

    init() throws {
        paths = HookInstaller.Paths(home: folder.url)
        try fileManager.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private func makeInstaller() -> StatusLineInstaller {
        StatusLineInstaller(settings: AppSettings(defaults: store.defaults), paths: paths)
    }

    private func writeSettings(_ text: String) throws {
        try Data(text.utf8).write(to: paths.claudeSettings)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.claudeSettings.path)
    }

    private func settingsText() throws -> String {
        try String(contentsOf: paths.claudeSettings, encoding: .utf8)
    }

    private func permissions(_ url: URL) throws -> Int {
        (try fileManager.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    private func modificationDate(of url: URL) throws -> Date {
        try #require(try fileManager.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    }

    @Test func `Creates Claude Code's settings with its status line where there are none`() throws {
        let installer = makeInstaller()
        #expect(installer.state == .notSetUp)

        installer.setEnabled(true)

        #expect(installer.lastError == nil)
        #expect(installer.state == .installed)
        #expect(installer.isOn)
        let settings = try OrderedJSON(parsing: Data(contentsOf: paths.claudeSettings))
        #expect(settings == .object([("statusLine", StatusLineSettingsMerger.entry)]))
        #expect(try permissions(paths.claudeSettings) == 0o600)
        #expect(try permissions(paths.statusLineScript) == 0o755)
        // Nothing to back up.
        #expect(!fileManager.fileExists(atPath: paths.backups.path))
    }

    @Test func `Adds its status line after the other settings and backs the file up once`() throws {
        try writeSettings(settingsWithoutStatusLine)
        let installer = makeInstaller()

        installer.setEnabled(true)

        #expect(installer.lastError == nil)
        #expect(installer.state == .installed)
        #expect(try settingsText() == settingsWithOurStatusLine)
        #expect(try fileManager.contentsOfDirectory(atPath: paths.backups.path) == ["settings-original.json"])
        #expect(try String(contentsOf: paths.backup, encoding: .utf8) == settingsWithoutStatusLine)
    }

    @Test func `Changes nothing when its status line is there already`() throws {
        try writeSettings(settingsWithOurStatusLine)
        let installer = makeInstaller()
        #expect(installer.state == .installed)

        installer.setEnabled(true)
        installer.install()

        #expect(installer.lastError == nil)
        #expect(try settingsText() == settingsWithOurStatusLine)
        #expect(!fileManager.fileExists(atPath: paths.backups.path))
    }

    @Test func `Leaves a status line someone else set up untouched`() throws {
        try writeSettings(settingsWithOwnStatusLine)
        let installer = makeInstaller()

        installer.setEnabled(true)

        #expect(installer.lastError == nil)
        #expect(installer.state == .foreign)
        #expect(try settingsText() == settingsWithOwnStatusLine)
        #expect(!fileManager.fileExists(atPath: paths.backups.path))
        // For the lines people add to their own script.
        #expect(fileManager.isExecutableFile(atPath: paths.statusLineScript.path))

        installer.setEnabled(false)

        #expect(installer.lastError == nil)
        #expect(try settingsText() == settingsWithOwnStatusLine)
    }

    /// Someone shows another tool's line and runs Claude Ring's script in
    /// the same command. Switching on or off doesn't change it, and neither
    /// does the complete removal, which takes the hooks out around it.
    @Test func `Leaves a status line of someone's own that runs its script untouched`() throws {
        let own = #"""
        {
          "model": "opus",
          "statusLine": {
            "type": "command",
            "command": "npx -y ccusage statusline; \"$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh\""
          }
        }

        """#
        try writeSettings(own)
        let installer = makeInstaller()
        #expect(installer.state == .foreign)

        installer.setEnabled(true)

        #expect(installer.lastError == nil)
        #expect(installer.state == .foreign)
        #expect(try settingsText() == own)
        #expect(fileManager.isExecutableFile(atPath: paths.statusLineScript.path))

        installer.setEnabled(false)

        #expect(installer.lastError == nil)
        #expect(installer.state == .foreign)
        #expect(try settingsText() == own)

        let hooks = HookInstaller(paths: paths)
        hooks.install()
        try hooks.removeEntriesFromSettings()

        #expect(try settingsText() == own)
    }

    /// A settings file written by hand or by a dotfiles tool, in a layout
    /// other than Claude Code's own, comes back byte for byte.
    @Test(arguments: [
        SettingsLayout(name: "vier Leerzeichen", indent: "    "),
        SettingsLayout(name: "Tabulatoren", indent: "\t"),
        SettingsLayout(name: "CRLF", indent: "  ", newline: "\r\n"),
        SettingsLayout(name: "Tabulatoren und CRLF ohne Zeilenende am Schluss", indent: "\t", newline: "\r\n", endsWithNewline: false),
    ])
    func `Keeps the indentation and the line breaks of the settings`(layout: SettingsLayout) throws {
        let original = layout.apply(to: settingsWithoutStatusLine)
        try writeSettings(original)
        let installer = makeInstaller()

        installer.setEnabled(true)

        #expect(installer.lastError == nil)
        #expect(try settingsText() == layout.apply(to: settingsWithOurStatusLine))

        installer.setEnabled(false)

        #expect(try settingsText() == original)
    }

    /// As `JSON.stringify(value)` or `jq -c` write it, and as Python's
    /// `json.dumps(value)` does.
    @Test(arguments: [
        OneLineSettings(
            name: "ohne Leerzeichen",
            off: #"{"model":"opus","permissions":{"allow":["Bash(git status)"]}}"#,
            on: #"{"model":"opus","permissions":{"allow":["Bash(git status)"]},"statusLine":{"type":"command","command":"S=\"$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh\"; [ -x \"$S\" ] && \"$S\"; exit 0","refreshInterval":60}}"#
        ),
        OneLineSettings(
            name: "mit Leerzeichen und Zeilenende",
            off: #"{"model": "opus", "permissions": {"allow": ["Bash(git status)"]}}"# + "\n",
            on: #"{"model": "opus", "permissions": {"allow": ["Bash(git status)"]}, "statusLine": {"type": "command", "command": "S=\"$HOME/Library/Application Support/ClaudeRing/claude-ring-statusline.sh\"; [ -x \"$S\" ] && \"$S\"; exit 0", "refreshInterval": 60}}"# + "\n"
        ),
    ])
    func `Keeps settings on a single line`(settings: OneLineSettings) throws {
        try writeSettings(settings.off)
        let installer = makeInstaller()

        installer.setEnabled(true)

        #expect(installer.lastError == nil)
        #expect(try settingsText() == settings.on)

        installer.setEnabled(false)

        #expect(try settingsText() == settings.off)
    }

    @Test func `Leaves settings that aren't valid JSON untouched and says so`() throws {
        try writeSettings("{ not json")
        let installer = makeInstaller()
        #expect(installer.state == .unreadable)

        installer.setEnabled(true)

        #expect(installer.lastError == HookInstallerError.invalidSettings.localizedDescription)
        #expect(installer.state == .unreadable)
        #expect(try settingsText() == "{ not json")

        installer.setEnabled(false)

        #expect(installer.lastError == HookInstallerError.invalidSettings.localizedDescription)
        #expect(try settingsText() == "{ not json")
    }

    @Test func `Takes out only its own status line and keeps the rest as it was`() throws {
        try writeSettings(settingsWithoutStatusLine)
        let hooks = HookInstaller(paths: paths)
        hooks.install()
        let installer = makeInstaller()
        installer.setEnabled(true)

        installer.setEnabled(false)

        #expect(installer.lastError == nil)
        #expect(installer.state == .notSetUp)
        #expect(!installer.isOn)
        #expect(!fileManager.fileExists(atPath: paths.statusLineScript.path))
        let settings = try OrderedJSON(parsing: Data(contentsOf: paths.claudeSettings))
        #expect(HookSettingsMerger.isInstalled(in: settings))
        #expect(settings["statusLine"] == nil)

        hooks.uninstall()
        #expect(try settingsText() == settingsWithoutStatusLine)
    }

    @Test func `Restores the file byte for byte when switched off again`() throws {
        try writeSettings(settingsWithoutStatusLine)
        let installer = makeInstaller()

        installer.setEnabled(true)
        installer.setEnabled(false)

        #expect(try settingsText() == settingsWithoutStatusLine)
    }

    @Test func `Keeps exactly the one backup of the hooks however often it toggles`() throws {
        try writeSettings(settingsWithoutStatusLine)
        let hooks = HookInstaller(paths: paths)
        let installer = makeInstaller()
        for _ in 0..<3 {
            installer.setEnabled(true)
            hooks.install()
            installer.setEnabled(false)
            hooks.uninstall()
        }
        installer.setEnabled(true)

        #expect(installer.lastError == nil)
        #expect(hooks.lastError == nil)
        #expect(try fileManager.contentsOfDirectory(atPath: paths.backups.path) == ["settings-original.json"])
        #expect(try String(contentsOf: paths.backup, encoding: .utf8) == settingsWithoutStatusLine)
    }

    @Test func `Adds its status line again on request after it was taken out by hand`() throws {
        let installer = makeInstaller()
        installer.setEnabled(true)
        try writeSettings("{\n  \"model\": \"opus\"\n}\n")
        installer.refresh()
        #expect(installer.state == .notSetUp)

        installer.install()

        #expect(installer.state == .installed)
        let settings = try OrderedJSON(parsing: Data(contentsOf: paths.claudeSettings))
        #expect(settings["model"] == .string("opus"))
    }

    @Test func `Writes the line only while switched on`() throws {
        let installer = makeInstaller()
        installer.publish("Sitzung 42 %")
        #expect(!fileManager.fileExists(atPath: paths.statusLineFile.path))
        #expect(installer.line == nil)

        installer.setEnabled(true)
        installer.publish("Sitzung 42 % · Woche 61 %")

        #expect(try String(contentsOf: paths.statusLineFile, encoding: .utf8) == "Sitzung 42 % · Woche 61 %\n")
        #expect(try permissions(paths.statusLineFile) == 0o600)
        #expect(installer.line == "Sitzung 42 % · Woche 61 %")
        // Written through a temporary file that is renamed into place.
        let names = try fileManager.contentsOfDirectory(atPath: paths.appSupport.path).sorted()
        #expect(names == ["claude-ring-statusline.sh", "statusline.txt"])

        installer.setEnabled(false)
        installer.publish("Sitzung 43 %")

        #expect(!fileManager.fileExists(atPath: paths.statusLineFile.path))
        #expect(installer.line == nil)
    }

    @Test func `Writes a changed line at once and the same line again after a minute`() throws {
        let installer = makeInstaller()
        installer.setEnabled(true)
        let start: Date = .now
        let old: Date = start.addingTimeInterval(-3_600)

        installer.publish("Sitzung 42 %", now: start)
        try fileManager.setAttributes([.modificationDate: old], ofItemAtPath: paths.statusLineFile.path)
        installer.publish("Sitzung 42 %", now: start.addingTimeInterval(30))
        let unchanged = try modificationDate(of: paths.statusLineFile)
        installer.publish("Sitzung 42 %", now: start.addingTimeInterval(61))
        let rewritten = try modificationDate(of: paths.statusLineFile)
        installer.publish("Sitzung 43 %", now: start.addingTimeInterval(62))

        #expect(abs(unchanged.timeIntervalSince(old)) < 1)
        #expect(rewritten.timeIntervalSince(old) > 1_800)
        #expect(try String(contentsOf: paths.statusLineFile, encoding: .utf8) == "Sitzung 43 %\n")
    }

    /// The last write then lies ahead, and the script takes a file changed
    /// more than a minute in the future for a stale one, so the status line
    /// would stay empty until the line changes.
    @Test func `Writes the same line again at once after the clock was set back`() throws {
        let installer = makeInstaller()
        installer.setEnabled(true)
        let start: Date = .now
        let old: Date = start.addingTimeInterval(-7_200)
        installer.publish("Sitzung 42 %", now: start)
        try fileManager.setAttributes([.modificationDate: old], ofItemAtPath: paths.statusLineFile.path)

        installer.publish("Sitzung 42 %", now: start.addingTimeInterval(-3_600))
        let rewritten = try modificationDate(of: paths.statusLineFile)
        // From there on, a minute counts from the time set.
        try fileManager.setAttributes([.modificationDate: old], ofItemAtPath: paths.statusLineFile.path)
        installer.publish("Sitzung 42 %", now: start.addingTimeInterval(-3_570))
        let unchanged = try modificationDate(of: paths.statusLineFile)

        #expect(rewritten.timeIntervalSince(old) > 3_600)
        #expect(abs(unchanged.timeIntervalSince(old)) < 1)
    }

    @Test func `Rewrites an outdated script while switched on, without touching the settings`() throws {
        try writeSettings(settingsWithoutStatusLine)
        let installer = makeInstaller()
        installer.setEnabled(true)
        try Data("#!/bin/sh\n".utf8).write(to: paths.statusLineScript)
        let settingsBefore = try settingsText()

        installer.repairScriptIfNeeded()

        #expect(try String(contentsOf: paths.statusLineScript, encoding: .utf8) == StatusLineScript.contents)
        #expect(fileManager.isExecutableFile(atPath: paths.statusLineScript.path))
        #expect(try settingsText() == settingsBefore)
    }

    @Test func `Installs no script while switched off`() {
        let installer = makeInstaller()

        installer.repairScriptIfNeeded()

        #expect(!fileManager.fileExists(atPath: paths.statusLineScript.path))
    }
}

/// Runs the real status line script the way Claude Code does: the command
/// from the settings through `/bin/sh -c`, with a temporary home folder and
/// stdin left open, as Claude Code passes the session's data there.
struct StatusLineScriptTests {
    private let folder = TemporaryFolder("status-line-script")

    private struct Result {
        var finished: Bool
        var status: Int32
        var output: String
    }

    /// A home folder with the script installed, and the line's file if given.
    private func makeHome(line: String?, changed: Date = .now, installsScript: Bool = true) throws -> HookInstaller.Paths {
        let home = folder.url.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let paths = HookInstaller.Paths(home: home)
        try FileManager.default.createDirectory(at: paths.appSupport, withIntermediateDirectories: true)
        if installsScript {
            try Data(StatusLineScript.contents.utf8).write(to: paths.statusLineScript)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.statusLineScript.path)
        }
        if let line {
            try Data(line.utf8).write(to: paths.statusLineFile)
            try FileManager.default.setAttributes([.modificationDate: changed], ofItemAtPath: paths.statusLineFile.path)
        }
        return paths
    }

    private func run(_ command: String = StatusLineSettingsMerger.command, home: URL) throws -> Result {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin"]
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        try process.run()
        // Never written to or closed while it runs: the script must not wait
        // for it. Counted in tries, not seconds: in a full, parallel run the
        // Mac can stall longer than any deadline.
        for _ in 0..<3_000 where process.isRunning {
            Thread.sleep(forTimeInterval: 0.01)
        }
        let finished = !process.isRunning
        if !finished {
            process.terminate()
        }
        process.waitUntilExit()
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        return Result(finished: finished, status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    @Test func `Prints the line of a fresh file`() throws {
        let paths = try makeHome(line: "Sitzung 42\u{00A0}% · Woche 61\u{00A0}% · heute 12,40\u{00A0}$\n")

        let result = try run(home: home(of: paths))

        #expect(result.finished)
        #expect(result.status == 0)
        #expect(result.output == "Sitzung 42\u{00A0}% · Woche 61\u{00A0}% · heute 12,40\u{00A0}$\n")
    }

    @Test func `Prints only the first line`() throws {
        let paths = try makeHome(line: "erste Zeile\nzweite Zeile\n")

        let result = try run(home: home(of: paths))

        #expect(result.output == "erste Zeile\n")
    }

    @Test func `Still prints a file changed nine minutes ago`() throws {
        let paths = try makeHome(line: "Sitzung 42 %\n", changed: .now.addingTimeInterval(-9 * 60))

        let result = try run(home: home(of: paths))

        #expect(result.output == "Sitzung 42 %\n")
    }

    @Test func `Prints nothing from a file older than ten minutes`() throws {
        let paths = try makeHome(line: "Sitzung 42 %\n", changed: .now.addingTimeInterval(-11 * 60))

        let result = try run(home: home(of: paths))

        #expect(result.finished)
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }

    @Test func `Prints nothing without the file`() throws {
        let paths = try makeHome(line: nil)

        let result = try run(home: home(of: paths))

        #expect(result.finished)
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }

    @Test func `Prints nothing for an empty file`() throws {
        let paths = try makeHome(line: "")

        let result = try run(home: home(of: paths))

        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }

    @Test func `Does not wait for a pipe in place of the file`() throws {
        let paths = try makeHome(line: nil)
        #expect(mkfifo(paths.statusLineFile.path, 0o600) == 0)

        let result = try run(home: home(of: paths))

        #expect(result.finished)
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }

    @Test func `Prints nothing and succeeds once the app removed its script`() throws {
        let paths = try makeHome(line: "Sitzung 42 %\n", installsScript: false)

        let result = try run(home: home(of: paths))

        #expect(result.finished)
        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }

    /// The lines people add to their own status line script: Claude Ring's
    /// line comes below the script's own, whether that ends with a line
    /// break, as after `echo`, or not, as after `printf '%s'`. Once the app
    /// has removed its script, they add nothing.
    @Test(arguments: ["echo 'Opus · ~/project'", "printf '%s' 'Opus · ~/project'"])
    func `The snippet adds the line below a script's own`(ownLine: String) throws {
        let installed = try makeHome(line: "Sitzung 42 %\n")
        let removed = try makeHome(line: "Sitzung 42 %\n", installsScript: false)
        let script = ownLine + "\n" + StatusLineScript.snippet

        let withLine = try run(script, home: home(of: installed))
        let withoutLine = try run(script, home: home(of: removed))
        let alone = try run(ownLine, home: home(of: removed))

        #expect(withLine.status == 0)
        #expect(Self.shownByClaudeCode(withLine.output) == "Opus · ~/project\nSitzung 42 %")
        #expect(withoutLine.status == 0)
        #expect(Self.shownByClaudeCode(withoutLine.output) == "Opus · ~/project")
        #expect(withoutLine.output == alone.output)
    }

    private func home(of paths: HookInstaller.Paths) -> URL {
        paths.claudeSettings.deletingLastPathComponent().deletingLastPathComponent()
    }

    /// What Claude Code shows of a status line command's output: every line
    /// trimmed and the empty ones left out, as Claude Code 2.1 does.
    private static func shownByClaudeCode(_ output: String) -> String {
        output.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
