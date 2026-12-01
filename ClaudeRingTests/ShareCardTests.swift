import AppKit
import CoreTransferable
import Testing
import UniformTypeIdentifiers
@testable import ClaudeRing

/// The statistics as a picture: its numbers come from the statistics the
/// window shows, it renders at twice its size and always light, and goes to
/// the share menu as a PNG named after the day, to the pasteboard as PNG
/// and TIFF.
@MainActor
struct ShareCardTests {
    private let folder = TemporaryFolder("share-card")
    private let german = Locale(identifier: "de_DE")

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// 1 Dec 2026, 15:00 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_796_133_600)

    private func record(minutesAgo: Double, cost: Double, project: String, model: String = "claude-opus-5-5",
                        session: String) -> TokenUsageRecord {
        TokenUsageRecord(date: now.addingTimeInterval(-minutesAgo * 60), model: model, counts: TokenCounts(output: 1_000),
                         cost: cost, sessionID: session, projectKey: "-Users-me-\(project)", cwd: "/Users/me/\(project)")
    }

    /// Today three answers two minutes apart in "app", yesterday two answers
    /// three minutes apart in "web", and ten days ago a single one in "app".
    private var records: [TokenUsageRecord] {
        let yesterday: Double = 24 * 60
        return [
            record(minutesAgo: 10 * yesterday, cost: 4, project: "app", session: "old"),
            record(minutesAgo: yesterday + 3, cost: 1, project: "web", model: "claude-sonnet-5-5", session: "web"),
            record(minutesAgo: yesterday, cost: 1, project: "web", model: "claude-sonnet-5-5", session: "web"),
            record(minutesAgo: 64, cost: 2, project: "app", session: "app"),
            record(minutesAgo: 62, cost: 2, project: "app", session: "app"),
            record(minutesAgo: 60, cost: 2, project: "app", session: "app"),
        ]
    }

    private func content(project: String? = nil) -> ShareCardContent {
        let shown: [TokenUsageRecord] = ProjectFilter.records(records, of: project.map { "-Users-me-\($0)" })
        let statistics = TokenStatistics(records: shown, now: now, calendar: calendar)
        let workingTime = WorkingTime(records: shown, statistics: statistics)
        return ShareCardContent(statistics: statistics, workingTime: workingTime, projectName: project)
    }

    @Test func `Takes the numbers from the statistics the window shows`() {
        let all = content()

        #expect(all.cost == 12)
        #expect(all.tokens == 6_000)
        #expect(all.dailyCosts.count == TokenStatistics.dayCount)
        #expect(all.dailyCosts.suffix(2) == [2, 6])
        #expect(all.dailyCosts[TokenStatistics.dayCount - 11] == 4)
        #expect(all.dailyCosts.reduce(0, +) == 12)
        // Four minutes today and three yesterday; a single answer counts nothing.
        #expect(all.workingTime == 7 * 60)
        #expect(all.topModel == ShareCardContent.Share(name: "Opus 5.5", share: 10.0 / 12))
        #expect(all.topProject == ShareCardContent.Share(name: "app", share: 10.0 / 12))
        #expect(all.firstDay == calendar.date(from: DateComponents(year: 2026, month: 11, day: 2)))
        #expect(all.lastDay == calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))

        let app = content(project: "app")

        #expect(app.projectName == "app")
        #expect(app.cost == 10)
        #expect(app.workingTime == 4 * 60)
        #expect(app.topModel == ShareCardContent.Share(name: "Opus 5.5", share: 1))
        // The chosen project's share would always be 100 %.
        #expect(app.topProject == nil)
    }

    @Test func `Renders a PNG at twice the card's size`() async throws {
        let data = try #require(await ShareCard.pngData(content(), locale: german, calendar: calendar))

        #expect(data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        let bitmap = try #require(NSBitmapImageRep(data: data))
        #expect(bitmap.pixelsWide == 2_400)
        #expect(bitmap.pixelsHigh == 1_260)
        // 144 dpi, so apps place it at its size in points.
        #expect(bitmap.size == ShareCard.size)
    }

    /// Drawn without a pause, so no other test sees the dark appearance.
    @Test func `Stays light in dark mode`() throws {
        let shown = content(project: "app")
        let light = try #require(ShareCard.image(shown, locale: german, calendar: calendar).flatMap(ShareCard.pngData(of:)))
        let appearance = NSApp.appearance
        NSApp.appearance = NSAppearance(named: .darkAqua)
        defer { NSApp.appearance = appearance }

        let dark = try #require(ShareCard.image(shown, locale: german, calendar: calendar).flatMap(ShareCard.pngData(of:)))

        let bitmap = try #require(NSBitmapImageRep(data: dark))
        let corner = try #require(bitmap.colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB))
        #expect(corner.brightnessComponent > 0.95)
        #expect(dark == light)
    }

    @Test func `Copies the picture as PNG and TIFF`() async throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("ClaudeRingTests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let image = try #require(await ShareCardImage.render(content(), locale: german, calendar: calendar))

        image.copy(to: pasteboard)

        #expect(pasteboard.data(forType: .png) == image.png)
        let tiff = try #require(pasteboard.data(forType: .tiff).flatMap(NSBitmapImageRep.init(data:)))
        #expect(tiff.pixelsWide == 2_400)
        #expect(tiff.pixelsHigh == 1_260)
    }

    @Test func `Names the file after the period and the day, and the project if one is chosen`() async throws {
        let image = try #require(await ShareCardImage.render(content(project: "app"), locale: german, calendar: calendar))
        let today: Date = calendar.startOfDay(for: now)

        #expect(image.fileName == "claude-code-app-30-tage-2026-12-01.png")
        #expect(ShareCardImage.fileName(for: today, calendar: calendar) == "claude-code-30-tage-2026-12-01.png")
        #expect(ShareCardImage.fileName(for: today, calendar: calendar, project: "claude-ring", dayCount: 7)
            == "claude-code-claude-ring-7-tage-2026-12-01.png")
    }

    /// As the share menu hands it over: an item provider with the PNG as
    /// data and as a file.
    @Test func `Shares the picture as PNG data and as a PNG file`() async throws {
        let image = ShareCardImage(png: Data([1, 2, 3]), fileName: "claude-code-2026-12-01.png")
        let provider = NSItemProvider()
        provider.register(image)

        #expect(provider.registeredTypeIdentifiers == [UTType.png.identifier])
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, error in
                continuation.resume(with: data.map(Result.success) ?? .failure(error ?? CocoaError(.fileReadUnknown)))
            }
        }
        #expect(data == Data([1, 2, 3]))
        let file: (name: String, data: Data) = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.png.identifier) { url, error in
                // The file is gone once this returns.
                let result = url.flatMap { url in (try? Data(contentsOf: url)).map { (url.lastPathComponent, $0) } }
                continuation.resume(with: result.map(Result.success) ?? .failure(error ?? CocoaError(.fileReadUnknown)))
            }
        }
        #expect(provider.suggestedName == "claude-code-2026-12-01.png")
        #expect(file.name == "claude-code-2026-12-01.png")
        #expect(file.data == Data([1, 2, 3]))
    }

    @Test func `Hands apps that take files the picture under its name`() throws {
        let image = ShareCardImage(png: Data([1, 2, 3]), fileName: "claude-code-2026-12-01.png")

        let first = try image.temporaryFile(in: folder.url)
        let second = try image.temporaryFile(in: folder.url)

        #expect(first.lastPathComponent == "claude-code-2026-12-01.png")
        #expect(try Data(contentsOf: first) == Data([1, 2, 3]))
        // A folder each, so two shares at the same time don't meet.
        #expect(first != second)
    }
}
