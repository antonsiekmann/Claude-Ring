import Foundation
import Testing

/// Every text in the string catalogs needs its English version; otherwise
/// English systems would show that one text in German.
struct LocalizationTests {
    private static let catalogs = ["Localizable.xcstrings", "ClaudeRing-InfoPlist.xcstrings", "AppShortcuts.xcstrings"]

    private static func catalog(_ name: String) throws -> [String: Any] {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "ClaudeRing/\(name)")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        return try #require(object as? [String: Any])
    }

    @Test(arguments: catalogs)
    func `Translates every text into English`(name: String) throws {
        let catalog = try Self.catalog(name)
        #expect(catalog["sourceLanguage"] as? String == "de")
        let strings = try #require(catalog["strings"] as? [String: Any])
        #expect(!strings.isEmpty)

        let untranslated = strings.compactMap { key, value -> String? in
            let entry = value as? [String: Any]
            if entry?["shouldTranslate"] as? Bool == false { return nil }
            let localization = (entry?["localizations"] as? [String: Any])?["en"] as? [String: Any]
            let english = localization?["stringUnit"] as? [String: Any]
            // The phrases of an App Shortcut come as a set per language.
            let phrases = localization?["stringSet"] as? [String: Any]
            let isTranslated = english?["state"] as? String == "translated" && !(english?["value"] as? String ?? "").isEmpty
                || phrases?["state"] as? String == "translated" && !(phrases?["values"] as? [String] ?? []).isEmpty
            return isTranslated ? nil : key
        }
        #expect(untranslated.isEmpty, "Without English text: \(untranslated.sorted())")
    }

    /// The bold app menu and the About panel show the localized bundle name,
    /// the menu items („Über Claude Ring“) the display name.
    @Test(arguments: ["de", "en"])
    func `Names the app menu like its items`(language: String) throws {
        let folder = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
        let strings = try #require(NSDictionary(contentsOf: folder.appending(path: "InfoPlist.strings")))
        #expect(strings["CFBundleName"] as? String == "Claude Ring")
    }

    /// `LabeledContent(_:value:)` shows its value as it is: a German text
    /// there never reaches the catalog and stays German on English systems.
    @Test func `Passes no fixed text as a value that is shown verbatim`() throws {
        let sources = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "ClaudeRing")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)

        var verbatim: [String] = []
        for file in files {
            for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            where line.contains("LabeledContent(") && line.contains("value: \"") {
                verbatim.append("\(file.lastPathComponent): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        #expect(verbatim.isEmpty, "Shown verbatim: \(verbatim)")
    }
}
