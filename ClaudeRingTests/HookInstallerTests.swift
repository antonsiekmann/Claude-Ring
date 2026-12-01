import Foundation
import Testing
@testable import ClaudeRing

/// Shaped like a real `~/.claude/settings.json`: unsorted keys, foreign hooks
/// with and without matchers, written like `JSON.stringify(value, null, 2)`.
private let realisticSettings = #"""
{
  "cleanupPeriodDays": 30,
  "permissions": {
    "allow": [
      "Bash(git status)",
      "WebFetch(domain:docs.example.com)"
    ],
    "defaultMode": "auto"
  },
  "hooks": {
    "Notification": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/me/.config/iterm2/cc-status"
          }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Edit|Write|MultiEdit",
        "hooks": [
          {
            "type": "command",
            "command": "/Users/me/.claude/hooks/lint-edited-file.sh"
          }
        ]
      },
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/me/.config/iterm2/cc-status"
          }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/Users/me/.config/iterm2/cc-status"
          }
        ]
      }
    ]
  },
  "statusLine": {
    "type": "command",
    "command": "printf \"%s\" \"ä\\n\""
  },
  "language": "Deutsch",
  "effortLevel": 1.50,
  "tui": {},
  "skipWorkflowUsageWarning": true,
  "extraKnownMarketplaces": []
}

"""#

struct OrderedJSONTests {
    @Test func `Round-trips a settings file byte for byte`() throws {
        let json = try OrderedJSON(parsing: Data(realisticSettings.utf8))
        #expect(json.serialized() + "\n" == realisticSettings.replacingOccurrences(of: "\\u00e4", with: "ä"))
    }

    @Test func `Keeps key order and number spelling`() throws {
        let json = try OrderedJSON(parsing: Data(#"{"b": 1.50, "a": 1e3, "c": [true, null]}"#.utf8))
        guard case .object(let members) = json else { Issue.record("not an object"); return }

        #expect(members.map(\.key) == ["b", "a", "c"])
        #expect(json["b"] == .number("1.50"))
        #expect(json["a"] == .number("1e3"))
    }

    @Test func `Decodes escapes and surrogate pairs`() throws {
        let json = try OrderedJSON(parsing: Data(#"{"s": "a\"b\\c\/d\nü😀"}"#.utf8))
        #expect(json["s"] == .string("a\"b\\c/d\nü😀"))
    }

    @Test func `Escapes like JSON.stringify`() {
        let json = OrderedJSON.object([("k", .string("\"\\\n\t\u{01}ü/"))])
        #expect(json.serialized() == "{\n  \"k\": \"\\\"\\\\\\n\\t\\u0001ü/\"\n}")
    }

    @Test(arguments: ["", "{", #"{"a" 1}"#, "[1,]", #"{"a": tru}"#, "{} x", #"{"s": "\ud800\u0041"}"#])
    func `Rejects invalid JSON`(text: String) {
        #expect(throws: OrderedJSON.ParseError.self) {
            try OrderedJSON(parsing: Data(text.utf8))
        }
    }

    /// Files in the layouts that people, editors and tools write, each with
    /// what it shows of its layout; each comes back byte for byte.
    @Test(arguments: [
        LayoutExample(name: "Claude Code", text: "{\n  \"a\": 1,\n  \"b\": []\n}\n", layout: .claudeCode),
        LayoutExample(name: "vier Leerzeichen ohne Zeilenende", text: "{\n    \"a\": [\n        1\n    ]\n}", layout: .init(indent: "    ", endsWithNewline: false)),
        LayoutExample(name: "Tabulatoren und CRLF", text: "{\r\n\t\"a\": {\r\n\t\t\"b\": true\r\n\t}\r\n}\r\n", layout: .init(indent: "\t", newline: "\r\n")),
        LayoutExample(name: "Doppelpunkt wie bei Xcode", text: "{\n  \"a\" : 1\n}\n", layout: .init(colon: " : ")),
        LayoutExample(name: "eine Zeile wie JSON.stringify", text: #"{"a":1,"b":[true,null],"c":{}}"#, layout: .init(indent: nil, colon: ":", comma: ",", endsWithNewline: false)),
        LayoutExample(name: "eine Zeile wie Python", text: #"{"a": 1, "b": [true, null]}"# + "\n", layout: .init(indent: nil, comma: ", ")),
        LayoutExample(name: "eine Zeile mit einem Eintrag", text: #"{"a": 1}"#, layout: .init(indent: nil, comma: ", ", endsWithNewline: false)),
        LayoutExample(name: "Doppelpunkt und Komma in Texten", text: #"{"q\": v, w":"x, y","z":1}"#, layout: .init(indent: nil, colon: ":", comma: ",", endsWithNewline: false)),
        LayoutExample(name: "leer ohne Zeilenende", text: "{}", layout: .init(endsWithNewline: false)),
    ])
    func `Writes a file in its own layout`(example: LayoutExample) throws {
        let layout = OrderedJSON.Layout(of: Data(example.text.utf8))
        let json = try OrderedJSON(parsing: Data(example.text.utf8))

        #expect(layout == example.layout)
        #expect(json.serialized(layout) + (layout.endsWithNewline ? layout.newline : "") == example.text)
    }

    /// Nothing to go by in these, so they get Claude Code's indentation.
    @Test(arguments: ["{}\n", "{\n}\n", "[]\n", "{\n\"a\": 1\n}\n"])
    func `Takes Claude Code's layout where a file shows none`(text: String) {
        #expect(OrderedJSON.Layout(of: Data(text.utf8)) == .claudeCode)
    }

    @Test func `Writes with tabs and CRLF, or on a single line`() throws {
        let json = try OrderedJSON(parsing: Data(#"{"a": 1, "b": [true, {}], "c": {"d": []}}"#.utf8))

        #expect(json.serialized(.init(indent: "\t", newline: "\r\n")) == "{\r\n\t\"a\": 1,\r\n\t\"b\": [\r\n\t\ttrue,\r\n\t\t{}\r\n\t],\r\n\t\"c\": {\r\n\t\t\"d\": []\r\n\t}\r\n}")
        #expect(json.serialized(.init(indent: nil, colon: ":", comma: ",")) == #"{"a":1,"b":[true,{}],"c":{"d":[]}}"#)
        // The space after a comma is for a single line; indented lines end with the comma.
        #expect(json.serialized(.init(comma: ", ")) == json.serialized())
    }
}

/// A file's text and the layout it shows.
struct LayoutExample: Sendable, CustomTestStringConvertible {
    var name: String
    var text: String
    var layout: OrderedJSON.Layout

    var testDescription: String { name }
}

struct HookSettingsMergerTests {
    private func original() throws -> OrderedJSON {
        try OrderedJSON(parsing: Data(realisticSettings.utf8))
    }

    @Test func `Adds a group for every registration after the existing ones`() throws {
        let installed = HookSettingsMerger.installing(into: try original())

        #expect(HookSettingsMerger.isInstalled(in: installed))
        let postToolUse = try #require(installed["hooks"]?["PostToolUse"]?.arrayValue)
        #expect(postToolUse.count == 3)
        #expect(postToolUse[0] == (try original())["hooks"]?["PostToolUse"]?.arrayValue?[0])
        let preToolUse = try #require(installed["hooks"]?["PreToolUse"]?.arrayValue)
        #expect(preToolUse.first?["matcher"] == .string("AskUserQuestion|ExitPlanMode"))
    }

    @Test func `Leaves every other setting in place and in order`() throws {
        let installed = HookSettingsMerger.installing(into: try original())
        guard case .object(let before) = try original(), case .object(let after) = installed else {
            Issue.record("not an object"); return
        }

        #expect(after.map(\.key) == before.map(\.key))
        for (key, value) in before where key != "hooks" {
            #expect(installed[key] == value)
        }
    }

    @Test func `Installing twice changes nothing`() throws {
        let once = HookSettingsMerger.installing(into: try original())
        #expect(HookSettingsMerger.installing(into: once) == once)
    }

    @Test func `Removing restores the original exactly`() throws {
        let installed = HookSettingsMerger.installing(into: try original())
        let removed = HookSettingsMerger.removing(from: installed)

        #expect(removed == (try original()))
        #expect(!HookSettingsMerger.containsOurs(in: removed))
    }

    @Test func `Removing without our entries changes nothing`() throws {
        #expect(HookSettingsMerger.removing(from: try original()) == (try original()))
    }

    @Test func `Creates the hooks object in empty settings`() {
        let installed = HookSettingsMerger.installing(into: .object([]))

        #expect(HookSettingsMerger.isInstalled(in: installed))
        #expect(HookSettingsMerger.removing(from: installed) == .object([]))
    }

    /// The second path is from Claude Status, the app's former name.
    @Test(arguments: ["/old/path/ClaudeRing/claude-ring-hook.sh", "/old/path/ClaudeStatusChecker/claude-status-hook.sh"])
    func `Recognizes outdated entries`(command: String) throws {
        let outdatedGroup = OrderedJSON.object([("hooks", .array([.object([
            ("type", .string("command")),
            ("command", .string(command)),
        ])]))])
        var settings = try original()
        settings.set("hooks", .object([("Stop", .array([outdatedGroup]))]))

        #expect(HookSettingsMerger.containsOurs(in: settings))
        #expect(!HookSettingsMerger.isInstalled(in: settings))
        #expect(!HookSettingsMerger.containsOurs(in: HookSettingsMerger.installing(into: settings).removingOurs()))
    }
}

private extension OrderedJSON {
    func removingOurs() -> OrderedJSON { HookSettingsMerger.removing(from: self) }
}

@MainActor
struct HookInstallerTests {
    private let folder = TemporaryFolder("hook-installer")
    private let home: URL
    private let paths: HookInstaller.Paths
    private let fileManager = FileManager.default

    init() throws {
        home = folder.url
        paths = HookInstaller.Paths(home: home)
        try fileManager.createDirectory(at: paths.claudeSettings.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private func writeSettings(_ text: String = realisticSettings) throws {
        try Data(text.utf8).write(to: paths.claudeSettings)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.claudeSettings.path)
    }

    private func permissions(_ url: URL) throws -> Int {
        (try fileManager.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    @Test func `Installs the script and registers the hooks`() throws {
        try writeSettings()
        let installer = HookInstaller(paths: paths)
        #expect(installer.status == .notInstalled)

        installer.install()

        #expect(installer.lastError == nil)
        #expect(installer.status == .installed)
        #expect(try permissions(paths.script) == 0o755)
        #expect(try permissions(paths.sessions) == 0o700)
        #expect(try permissions(paths.claudeSettings) == 0o600)
        let backup = try #require(installer.lastBackup)
        #expect(try Data(contentsOf: backup) == Data(realisticSettings.utf8))
        #expect(try permissions(backup) == 0o600)
    }

    @Test func `Uninstalling restores the file byte for byte`() throws {
        let original = realisticSettings.replacingOccurrences(of: "\\u00e4", with: "ä")
        try writeSettings(original)
        let installer = HookInstaller(paths: paths)

        installer.install()
        installer.uninstall()

        #expect(installer.status == .notInstalled)
        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == original)
        #expect(!fileManager.fileExists(atPath: paths.script.path))
    }

    /// Settings with tabs and Windows line breaks, as a dotfiles tool may
    /// write them: the hooks go in and out in that layout.
    @Test func `Keeps the indentation and the line breaks of the settings`() throws {
        let original = realisticSettings.replacingOccurrences(of: "\\u00e4", with: "ä").relaidOut(indent: "\t", newline: "\r\n")
        try writeSettings(original)
        let installer = HookInstaller(paths: paths)

        installer.install()
        let installed = try String(contentsOf: paths.claudeSettings, encoding: .utf8)
        installer.uninstall()

        #expect(installer.lastError == nil)
        let expected = HookSettingsMerger.installing(into: try OrderedJSON(parsing: Data(original.utf8))).serialized()
        #expect(installed == expected.relaidOut(indent: "\t", newline: "\r\n") + "\r\n")
        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == original)
    }

    @Test func `Leaves invalid settings untouched`() throws {
        try writeSettings("{ not json")
        let installer = HookInstaller(paths: paths)

        installer.install()

        #expect(installer.lastError != nil)
        #expect(try String(contentsOf: paths.claudeSettings, encoding: .utf8) == "{ not json")
    }

    @Test func `Creates the settings file when it does not exist yet`() throws {
        let installer = HookInstaller(paths: paths)

        installer.install()

        #expect(installer.status == .installed)
        #expect(try permissions(paths.claudeSettings) == 0o600)
        #expect(installer.lastBackup == nil)
        #expect(!fileManager.fileExists(atPath: paths.backup.path))
    }

    @Test func `Edits the target of a symlinked settings file`() throws {
        let target = home.appending(path: "dotfiles-settings.json")
        try Data(realisticSettings.utf8).write(to: target)
        try fileManager.createSymbolicLink(at: paths.claudeSettings, withDestinationURL: target)
        let installer = HookInstaller(paths: paths)

        installer.install()

        #expect(installer.status == .installed)
        #expect(try fileManager.destinationOfSymbolicLink(atPath: paths.claudeSettings.path) == target.path)
        #expect(HookSettingsMerger.isInstalled(in: try OrderedJSON(parsing: Data(contentsOf: target))))
    }

    /// Dotfiles that are not synced yet, or a renamed dotfiles folder.
    @Test(arguments: ["dotfiles-settings.json", "dotfiles/claude/settings.json"])
    func `Keeps a settings link whose destination is missing`(destination: String) throws {
        let target = home.appending(path: destination)
        try fileManager.createSymbolicLink(at: paths.claudeSettings, withDestinationURL: target)
        let installer = HookInstaller(paths: paths)

        installer.install()

        #expect(installer.lastError == HookInstallerError.danglingSettingsLink.localizedDescription)
        #expect(installer.status == .notInstalled)
        #expect(try fileManager.destinationOfSymbolicLink(atPath: paths.claudeSettings.path) == target.path)
        #expect(!fileManager.fileExists(atPath: target.path))

        // Without settings there is nothing to remove, so removing succeeds.
        installer.uninstall()
        #expect(installer.lastError == nil)
        #expect(try fileManager.destinationOfSymbolicLink(atPath: paths.claudeSettings.path) == target.path)
    }

    @Test func `Keeps exactly one backup however often it toggles`() throws {
        try writeSettings()
        let installer = HookInstaller(paths: paths)
        for _ in 0..<4 {
            installer.install()
            installer.uninstall()
        }
        installer.install()

        #expect(installer.lastError == nil)
        #expect(try fileManager.contentsOfDirectory(atPath: paths.backups.path) == ["settings-original.json"])
        #expect(try Data(contentsOf: paths.backup) == Data(realisticSettings.utf8))
        #expect(installer.lastBackup == paths.backup)
    }

    @Test func `Never replaces the one backup`() throws {
        try writeSettings()
        let installer = HookInstaller(paths: paths)
        installer.install()
        installer.uninstall()
        try writeSettings(realisticSettings.replacingOccurrences(of: #""cleanupPeriodDays": 30"#, with: #""cleanupPeriodDays": 60"#))

        installer.install()

        #expect(installer.status == .installed)
        #expect(try fileManager.contentsOfDirectory(atPath: paths.backups.path) == ["settings-original.json"])
        #expect(try Data(contentsOf: paths.backup) == Data(realisticSettings.utf8))
    }

    @Test func `Takes over the oldest backup of earlier versions`() throws {
        try writeSettings()
        try fileManager.createDirectory(at: paths.backups, withIntermediateDirectories: true)
        let legacy = [
            ("settings-20261110T100000-BBBBBB.json", "newest", Date(timeIntervalSince1970: 3_000)),
            ("settings-20261028T192849-E5A720.json", "oldest", Date(timeIntervalSince1970: 1_000)),
            ("settings-20261101T100000-AAAAAA.json", "middle", Date(timeIntervalSince1970: 2_000)),
        ]
        for (name, content, created) in legacy {
            let url = paths.backups.appending(path: name)
            try Data(content.utf8).write(to: url)
            try fileManager.setAttributes([.creationDate: created], ofItemAtPath: url.path)
        }
        let settingsBefore = try Data(contentsOf: paths.claudeSettings)
        let installer = HookInstaller(paths: paths)

        installer.consolidateBackups()

        #expect(try fileManager.contentsOfDirectory(atPath: paths.backups.path) == ["settings-original.json"])
        #expect(try String(contentsOf: paths.backup, encoding: .utf8) == "oldest")
        #expect(installer.lastBackup == paths.backup)
        #expect(try Data(contentsOf: paths.claudeSettings) == settingsBefore)
    }

    @Test func `Finds the backup again after a restart`() throws {
        try writeSettings()
        HookInstaller(paths: paths).install()

        #expect(HookInstaller(paths: paths).lastBackup == paths.backup)
    }

    @Test func `Rewrites an outdated script without touching the settings`() throws {
        try writeSettings()
        let installer = HookInstaller(paths: paths)
        installer.install()
        try Data("#!/bin/sh\n".utf8).write(to: paths.script)
        let settingsBefore = try Data(contentsOf: paths.claudeSettings)
        installer.refresh()
        #expect(installer.status == .needsUpdate)

        installer.repairScriptIfNeeded()

        #expect(installer.status == .installed)
        #expect(try Data(contentsOf: paths.claudeSettings) == settingsBefore)
    }
}

/// Runs the real hook script the way Claude Code does: through `sh -c` with
/// the hook payload on stdin.
struct HookScriptTests {
    private let folder = TemporaryFolder("hook-script")
    private struct Result {
        var status: Int32
        var output: Data
        var files: [URL]
    }

    private func runHook(stdin: String, createSessionsDirectory: Bool = true, environment: [String: String] = [:]) throws -> Result {
        let home = folder.url.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let paths = HookInstaller.Paths(home: home)
        try FileManager.default.createDirectory(at: paths.appSupport, withIntermediateDirectories: true)
        if createSessionsDirectory {
            try FileManager.default.createDirectory(at: paths.sessions, withIntermediateDirectories: true)
        }
        try Data(HookScript.contents.utf8).write(to: paths.script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.script.path)

        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", HookSettingsMerger.command]
        process.environment = environment.merging(["HOME": home.path, "PATH": "/usr/bin:/bin"]) { $1 }
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        try process.run()
        input.fileHandleForWriting.write(Data(stdin.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let files = (try? FileManager.default.contentsOfDirectory(at: paths.sessions, includingPropertiesForKeys: nil)) ?? []
        return Result(status: process.terminationStatus, output: data, files: files)
    }

    @Test func `Records a whitelisted record for the calling process`() throws {
        let result = try runHook(stdin: #"""
        {"hook_event_name": "PreToolUse", "session_id": "abc-123", "cwd": "/Users/me/project",
         "tool_name": "AskUserQuestion", "tool_input": {"questions": "secret"}, "prompt": "secret"}
        """#)

        #expect(result.status == 0)
        #expect(result.output.isEmpty)
        let file = try #require(result.files.first)
        #expect(file.lastPathComponent == "\(getpid())-abc-123.json")
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(!text.contains("secret"))
        let record = try JSONDecoder().decode(HookEventRecord.self, from: Data(text.utf8))
        #expect(record.event == "PreToolUse")
        #expect(record.tool == "AskUserQuestion")
        #expect(record.cwd == "/Users/me/project")
        #expect(record.project == nil)
        #expect(record.pid == getpid())
        #expect(record.kind == nil)
    }

    @Test func `Records the folder the session started in`() throws {
        let result = try runHook(
            stdin: #"{"hook_event_name": "PostToolUse", "session_id": "abc", "cwd": "/Users/me/shop-app/ios", "tool_name": "Bash"}"#,
            environment: ["CLAUDE_PROJECT_DIR": "/Users/me/shop-app"]
        )

        #expect(result.status == 0)
        #expect(result.output.isEmpty)
        let file = try #require(result.files.first)
        let record = try JSONDecoder().decode(HookEventRecord.self, from: Data(contentsOf: file))
        #expect(record.project == "/Users/me/shop-app")
        #expect(record.cwd == "/Users/me/shop-app/ios")
    }

    @Test func `Records the error code of a failed turn but not the output of a failed tool`() throws {
        let failedTool = try runHook(stdin: #"""
        {"hook_event_name": "PostToolUseFailure", "session_id": "a", "tool_name": "Bash", "error": "Exit code 1\nsecret"}
        """#)
        let failedTurn = try runHook(stdin: #"{"hook_event_name": "StopFailure", "session_id": "b", "error": "rate_limit"}"#)

        let toolFile = try #require(failedTool.files.first)
        #expect(try !String(contentsOf: toolFile, encoding: .utf8).contains("secret"))
        let turnFile = try #require(failedTurn.files.first)
        #expect(try JSONDecoder().decode(HookEventRecord.self, from: Data(contentsOf: turnFile)).error == "rate_limit")
    }

    @Test func `Records that Claude Code runs the session in the background`() throws {
        let result = try runHook(
            stdin: #"{"hook_event_name": "SessionStart", "session_id": "abc", "source": "resume"}"#,
            environment: ["CLAUDE_CODE_SESSION_KIND": "bg"]
        )

        let file = try #require(result.files.first)
        let record = try JSONDecoder().decode(HookEventRecord.self, from: Data(contentsOf: file))
        #expect(record.kind == "bg")
    }

    @Test func `Stays silent and successful on garbage input`() throws {
        let result = try runHook(stdin: "not json")

        #expect(result.status == 0)
        #expect(result.output.isEmpty)
        #expect(result.files.isEmpty)
    }

    @Test func `Does nothing while the app has not set up its folder`() throws {
        let result = try runHook(stdin: #"{"hook_event_name": "Stop", "session_id": "x"}"#, createSessionsDirectory: false)

        #expect(result.status == 0)
        #expect(result.output.isEmpty)
    }
}
