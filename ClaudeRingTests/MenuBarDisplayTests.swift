import AppKit
import Foundation
import Observation
import Synchronization
import Testing
@testable import ClaudeRing

private let german = Locale(identifier: "de_DE")

private func snapshot(sessionUsed: Double?, weeklyUsed: Double?) throws -> UsageSnapshot {
    var limits: [String] = []
    if let sessionUsed { limits.append(#"{ "kind": "session", "percent": \#(sessionUsed) }"#) }
    if let weeklyUsed { limits.append(#"{ "kind": "weekly_all", "percent": \#(weeklyUsed) }"#) }
    let json = #"{ "limits": [\#(limits.joined(separator: ","))] }"#
    let response = try UsageAPIClient.makeDecoder().decode(UsageResponse.self, from: Data(json.utf8))
    let credentials = ClaudeCredentials.OAuth(accessToken: "t", expiresAt: nil, subscriptionType: nil, rateLimitTier: nil)
    return UsageSnapshot(response: response, credentials: credentials)
}

private func preferences(
    style: MenuBarStyle = .ring,
    limit: MenuBarLimit = .session,
    value: MenuBarValue = .remaining,
    colorsRing: Bool = true,
    showsStatusDot: Bool = true
) -> MenuBarDisplay.Preferences {
    .init(style: style, limit: limit, value: value, colorsRing: colorsRing, showsStatusDot: showsStatusDot)
}

/// 2026-11-30, 00:53:20 UTC.
private let now = Date(timeIntervalSince1970: 1_796_000_000)

private func snapshot(sessionUsed: Double, sessionResetsIn: TimeInterval?, weeklyUsed: Double = 64) -> UsageSnapshot {
    UsageSnapshot(
        session: UsageWindowInfo(id: "session", usedPercent: sessionUsed, resetsAt: sessionResetsIn.map { now.addingTimeInterval($0) }),
        weekly: UsageWindowInfo(id: "weekly", usedPercent: weeklyUsed, resetsAt: now.addingTimeInterval(300_000)),
        scopedWeekly: [], breakdown: [], planName: nil
    )
}

struct MenuBarDisplayTests {
    @Test func `Shows the remaining session share next to the ring`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(), activity: .working, locale: german
        )

        #expect(display.text == "87\u{00A0}%")
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
        #expect(display.activity == .working)
        #expect(!display.isTemplate)
    }

    @Test func `Shows the used share but keeps the level of the remaining share`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 96, weeklyUsed: 10), hasError: false,
            preferences: preferences(value: .used), activity: nil, locale: german
        )

        #expect(display.text == "96\u{00A0}%")
        #expect(display.graphic == .ring(.init(fraction: 0.96, level: .critical)))
    }

    @Test func `Can follow the weekly limit instead`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 85), hasError: false,
            preferences: preferences(limit: .weekly), activity: nil, locale: german
        )

        #expect(display.text == "15\u{00A0}%")
        #expect(display.graphic == .ring(.init(fraction: 0.15, level: .warning)))
    }

    @Test func `Shows both windows as bars`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(style: .bars), activity: nil, locale: german
        )

        #expect(display.graphic == .bars(
            top: .init(fraction: 0.87, level: .normal),
            bottom: .init(fraction: 0.36, level: .normal)
        ))
    }

    @Test func `Shows only numbers without any color`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(style: .numbers), activity: nil, locale: german
        )

        #expect(display.text == "87 · 36")
        #expect(display.graphic == .none)
        #expect(!display.colorsGauge)
        #expect(display.isTemplate)
    }

    @Test func `Marks loading, missing and stale data`() throws {
        let loading = MenuBarDisplay.make(snapshot: nil, hasError: false, preferences: preferences(), activity: nil)
        let failed = MenuBarDisplay.make(snapshot: nil, hasError: true, preferences: preferences(), activity: nil)
        let stale = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: nil), hasError: true,
            preferences: preferences(), activity: nil, locale: german
        )

        #expect(loading.text == "…")
        #expect(loading.graphic == .ring(.init(fraction: 0, level: nil)))
        #expect(failed.text == "–")
        #expect(stale.text == "87\u{00A0}% !")
    }

    @Test func `Uses a template image only when nothing is colored`() throws {
        let data = try snapshot(sessionUsed: 13, weeklyUsed: nil)
        let monochrome = MenuBarDisplay.make(snapshot: data, hasError: false, preferences: preferences(colorsRing: false), activity: nil)
        let withDot = MenuBarDisplay.make(snapshot: data, hasError: false, preferences: preferences(colorsRing: false), activity: .idle)
        let dotHidden = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(colorsRing: false, showsStatusDot: false), activity: .idle
        )

        #expect(monochrome.isTemplate)
        #expect(!withDot.isTemplate)
        #expect(dotHidden.activity == nil)
        #expect(dotHidden.isTemplate)
    }

    @Test func `Describes everything for VoiceOver`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(), activity: .waiting
        )

        #expect(display.accessibilityLabel.contains("Sitzung 87 Prozent übrig"))
        #expect(display.accessibilityLabel.contains("Woche 36 Prozent übrig"))
        #expect(display.accessibilityLabel.contains("wartet auf deine Antwort"))
    }

    @Test func `Shows today's cost next to the ring, which keeps showing what is left`() throws {
        let display = MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(value: .costToday), activity: nil, costToday: 12.4, locale: german
        )

        #expect(display.text == "12\u{00A0}$")
        #expect(display.graphic == .ring(.init(fraction: 0.87, level: .normal)))
        #expect(display.accessibilityLabel.contains("Sitzung 87 Prozent übrig"))
        #expect(display.accessibilityLabel.contains("API-Kosten heute 12\u{00A0}$"))
    }

    @Test(arguments: [
        (0.0, "0"), (0.004, "0"), (0.42, "0,42"), (3.494, "3,49"), (9.996, "10"), (264.5, "264"), (1_234.56, "1.235"),
    ])
    func `Shows whole dollars from ten on and cents below`(cost: Double, amount: String) {
        #expect(MenuBarDisplay.compactCost(cost, locale: german) == "\(amount)\u{00A0}$")
    }

    @Test func `Waits for the transcripts and still marks stale usage data`() throws {
        let data = try snapshot(sessionUsed: 13, weeklyUsed: 64)
        let reading = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(value: .costToday), activity: nil, costToday: nil, locale: german
        )
        let failing = MenuBarDisplay.make(
            snapshot: nil, hasError: true, preferences: preferences(value: .costToday), activity: nil, costToday: 3.5, locale: german
        )

        #expect(reading.text == "…")
        #expect(failing.text == "3,50\u{00A0}$ !")
        #expect(failing.graphic == .ring(.init(fraction: 0, level: nil)))
    }

    @Test func `Counts down to the session reset to the minute`() {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 40, sessionResetsIn: 83 * 60 + 42), hasError: false,
            preferences: preferences(value: .sessionReset), activity: nil, now: now, locale: german
        )

        // Rounded like the popover's "Reset in 1 Std., 24 Min.".
        #expect(display.text == "1:24")
        #expect(display.graphic == .ring(.init(fraction: 0.6, level: .normal)))
        #expect(display.accessibilityLabel.contains("Reset der Sitzung in 1 Stunde und 24 Minuten"))
    }

    @Test func `Follows the session's reset also when the ring shows the week`() {
        let display = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 40, sessionResetsIn: 42 * 60, weeklyUsed: 85), hasError: true,
            preferences: preferences(limit: .weekly, value: .sessionReset), activity: nil, now: now, locale: german
        )

        #expect(display.text == "0:42 !")
        #expect(display.graphic == .ring(.init(fraction: 0.15, level: .warning)))
    }

    @Test func `Shows what is left while no session runs`() {
        let idle = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 0, sessionResetsIn: nil), hasError: false,
            preferences: preferences(value: .sessionReset), activity: nil, now: now, locale: german
        )
        let ended = MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 90, sessionResetsIn: -5), hasError: false,
            preferences: preferences(value: .sessionReset), activity: nil, now: now, locale: german
        )

        #expect(idle.text == "100\u{00A0}%")
        #expect(ended.text == "10\u{00A0}%")
        #expect(!idle.accessibilityLabel.contains("Reset"))
    }

    @Test func `Shows only the cost or the countdown in the numbers style`() {
        let data = snapshot(sessionUsed: 13, sessionResetsIn: 3_600)
        let cost = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(style: .numbers, value: .costToday),
            activity: .idle, costToday: 48.2, now: now, locale: german
        )
        let countdown = MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(style: .numbers, value: .sessionReset),
            activity: nil, now: now, locale: german
        )

        #expect(cost.text == "48\u{00A0}$")
        #expect(cost.graphic == .none)
        #expect(countdown.text == "1:00")
    }

    @Test func `Wakes up each minute for the countdown and at midnight for the cost`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let running = snapshot(sessionUsed: 40, sessionResetsIn: 3_600)

        // 00:53:20 UTC: the next minute starts at 00:54, the next day 23 h later.
        #expect(MenuBarDisplay.nextChange(value: .sessionReset, snapshot: running, after: now, calendar: calendar)
            == now.addingTimeInterval(40))
        #expect(MenuBarDisplay.nextChange(value: .costToday, snapshot: running, after: now, calendar: calendar)
            == now.addingTimeInterval(86_400 - 53 * 60 - 20))
        #expect(MenuBarDisplay.nextChange(value: .remaining, snapshot: running, after: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.nextChange(value: .used, snapshot: running, after: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.nextChange(
            value: .sessionReset, snapshot: snapshot(sessionUsed: 0, sessionResetsIn: nil), after: now, calendar: calendar
        ) == nil)
    }
}

@MainActor
struct MenuBarAppStateTests {
    private let store = TestDefaults()

    private func record(hoursAgo: Double, cost: Double) -> TokenUsageRecord {
        TokenUsageRecord(date: now.addingTimeInterval(-hoursAgo * 3_600), model: "claude-opus-5-5", counts: TokenCounts(output: 1_000), cost: cost)
    }

    @Test func `Adds up today's cost from midnight once the transcripts are read`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        #expect(MenuBarDisplay.costToday(in: tokens, now: now, calendar: calendar) == nil)
        #expect(MenuBarDisplay.costToday(in: nil, now: now, calendar: calendar) == nil)

        // The day began 53 minutes ago.
        tokens.showPreview(records: [record(hoursAgo: 0.5, cost: 2.5), record(hoursAgo: 0.8, cost: 1), record(hoursAgo: 2, cost: 40)])

        #expect(MenuBarDisplay.costToday(in: tokens, now: now, calendar: calendar) == 3.5)
    }

    @Test func `Takes everything from the settings and reads the cost only when shown`() {
        let settings = AppSettings(defaults: store.defaults)
        let monitor = UsageMonitor(settings: settings)
        monitor.showPreview(snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 3_600))
        let tokens = TokenUsageStore(directory: URL(filePath: "/nonexistent"))
        tokens.showPreview(records: [record(hoursAgo: 0, cost: 7)])

        let percent = MenuBarDisplay.make(monitor: monitor, settings: settings, activity: nil, tokenUsage: tokens, now: now)
        settings.menuBarValue = .costToday
        settings.menuBarStyle = .bars
        let cost = MenuBarDisplay.make(monitor: monitor, settings: settings, activity: nil, tokenUsage: tokens, now: now)

        #expect(percent.text.hasPrefix("87"))
        #expect(cost.text.contains("7,00"))
        #expect(cost.graphic == .bars(top: .init(fraction: 0.87, level: .normal), bottom: .init(fraction: 0.36, level: .normal)))
    }

    @Test func `Reads the transcripts for the popover or for today's cost`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(settings.readsTokenUsage)
        settings.showsTokenUsage = false
        #expect(!settings.readsTokenUsage)
        settings.menuBarValue = .costToday
        #expect(settings.readsTokenUsage)
    }
}

@MainActor
struct MenuBarClockTests {
    @Test func `Shows the current minute, like a timeline that ticks each minute`() {
        let clock = MenuBarClock(currentDate: { now.addingTimeInterval(20.7) })
        // 00:53:40.7 belongs to the minute that began at 00:53:00.
        #expect(clock.now == now.addingTimeInterval(-20))
    }

    @Test func `Tells the menu bar when it wakes up`() async {
        let clock = MenuBarClock()
        let woke = Mutex(false)
        withObservationTracking { _ = clock.now } onChange: { woke.withLock { $0 = true } }
        clock.wake(at: .distantPast)
        // During a full, parallel test run the wake-up can take a while.
        for _ in 0..<500 where !woke.withLock({ $0 }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(woke.withLock { $0 })
    }

    @Test func `Keeps only the latest wake-up`() async {
        let clock = MenuBarClock()
        await confirmation(expectedCount: 0) { woke in
            withObservationTracking { _ = clock.now } onChange: { woke() }
            clock.wake(at: .distantPast)
            clock.wake(at: nil)
            try? await Task.sleep(for: .milliseconds(300))
        }
    }
}

struct UsageLevelTests {
    @Test(arguments: [
        (0.0, UsageLevel.normal), (79.4, .normal), (79.5, .warning), (94, .warning), (95, .critical), (100, .critical),
    ])
    func `Switches at the same thresholds as the notifications`(used: Double, expected: UsageLevel) {
        #expect(UsageLevel(usedPercent: used, thresholds: .standard) == expected)
    }

    @Test func `Follows thresholds set in the settings`() {
        let early = UsageThresholds(warning: 60, critical: 85)
        #expect(UsageLevel(usedPercent: 65, thresholds: early) == .warning)
        #expect(UsageLevel(usedPercent: 65, thresholds: .standard) == .normal)
    }
}

struct ClaudeActivityTests {
    @Test func `Prefers waiting over working over idle`() {
        #expect(ClaudeActivity.aggregate([.idle, .working, .waiting]) == .waiting)
        #expect(ClaudeActivity.aggregate([.idle, .working]) == .working)
        #expect(ClaudeActivity.aggregate([.idle]) == .idle)
        #expect(ClaudeActivity.aggregate([]) == nil)
    }
}

@MainActor
struct MenuBarIconRendererTests {
    private func display(_ style: MenuBarStyle, activity: ClaudeActivity?) throws -> MenuBarDisplay {
        MenuBarDisplay.make(
            snapshot: try snapshot(sessionUsed: 13, weeklyUsed: 64), hasError: false,
            preferences: preferences(style: style), activity: activity, locale: german
        )
    }

    @Test func `Fits the menu bar height`() throws {
        let image = MenuBarIconRenderer.image(for: try display(.ring, activity: .working))
        #expect(image.size.height == 18)
    }

    @Test func `Puts the dot inside the ring without taking space`() throws {
        let ring = MenuBarIconRenderer.image(for: try display(.ring, activity: nil))
        let ringWithDot = MenuBarIconRenderer.image(for: try display(.ring, activity: .idle))

        #expect(ringWithDot.size.width == ring.size.width)
    }

    /// Renders the image at 4x and returns the color at a point in image coordinates.
    private func color(of image: NSImage, at point: NSPoint) throws -> NSColor {
        let scale: CGFloat = 4
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * scale), pixelsHigh: Int(image.size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            image.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        }
        NSGraphicsContext.restoreGraphicsState()
        let x = Int(point.x * scale), y = rep.pixelsHigh - 1 - Int(point.y * scale)
        return try #require(rep.colorAt(x: x, y: y))
    }

    @Test(arguments: [MenuBarStyle.ring, .bars, .numbers])
    func `Draws the dot exactly where the pulse layer goes`(style: MenuBarStyle) throws {
        let display = try display(style, activity: .working)
        let rect = try #require(MenuBarIconRenderer.dotRect(for: display))
        let center = NSPoint(x: rect.midX, y: rect.midY)

        let drawn = try color(of: MenuBarIconRenderer.image(for: display), at: center)
        let left = try color(
            of: MenuBarIconRenderer.image(for: display, drawsDot: false), at: center
        )

        // Working is coral, neither the red of a nearly used-up limit (far less
        // green) nor the warning orange (no blue).
        #expect(drawn.redComponent > drawn.greenComponent + 0.2 && drawn.greenComponent > 0.38
            && drawn.blueComponent > 0.25 && drawn.alphaComponent > 0.9)
        #expect(left.alphaComponent < 0.1)
    }

    @Test func `Has no dot position without a session`() throws {
        #expect(MenuBarIconRenderer.dotRect(for: try display(.ring, activity: nil)) == nil)
    }

    @Test func `Stays narrow with a cost or a countdown`() throws {
        let data = try snapshot(sessionUsed: 13, weeklyUsed: 64)
        let percent = MenuBarIconRenderer.image(for: try display(.ring, activity: .working))
        let countdown = MenuBarIconRenderer.image(for: MenuBarDisplay.make(
            snapshot: snapshot(sessionUsed: 13, sessionResetsIn: 4 * 3_600), hasError: false,
            preferences: preferences(value: .sessionReset), activity: .working, now: now, locale: german
        ))
        let cost = MenuBarIconRenderer.image(for: MenuBarDisplay.make(
            snapshot: data, hasError: false, preferences: preferences(value: .costToday), activity: .working,
            costToday: 1_234.56, locale: german
        ))

        #expect(countdown.size.width <= percent.size.width)
        #expect(cost.size.width < 70)
    }

    @Test func `Puts the dot next to bars and numbers`() throws {
        for style in [MenuBarStyle.bars, .numbers] {
            let plain = MenuBarIconRenderer.image(for: try display(style, activity: nil))
            let withDot = MenuBarIconRenderer.image(for: try display(style, activity: .working))
            #expect(withDot.size.width > plain.size.width)
        }
    }
}

/// Renders the menu bar item in several states to PNG files for a visual
/// check. Runs only when `SNAPSHOT_DIR` is set, e.g. via
/// `TEST_RUNNER_SNAPSHOT_DIR=/tmp/shots xcodebuild test …`.
@MainActor
struct MenuBarSnapshotTests {
    nonisolated static let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]

    @Test(.enabled(if: directory != nil))
    func `Render menu bar states`() throws {
        let directory = try #require(Self.directory)
        let cases: [(String, MenuBarStyle, Double, Double, ClaudeActivity?, Bool)] = [
            ("ring-normal-working", .ring, 13, 64, .working, true),
            ("ring-warning-waiting", .ring, 85, 64, .waiting, true),
            ("ring-critical-idle", .ring, 95, 64, .idle, true),
            ("ring-mono-nodot", .ring, 13, 64, nil, false),
            ("ring-normal-waiting", .ring, 13, 64, .waiting, true),
            ("bars-working", .bars, 40, 85, .working, true),
            ("numbers-idle", .numbers, 13, 64, .idle, true),
        ]
        var rows: [NSImage] = []
        for (name, style, sessionUsed, weeklyUsed, activity, colors) in cases {
            let display = MenuBarDisplay.make(
                snapshot: try snapshot(sessionUsed: sessionUsed, weeklyUsed: weeklyUsed), hasError: false,
                preferences: preferences(style: style, colorsRing: colors), activity: activity, locale: german
            )
            let image = MenuBarIconRenderer.image(for: display)
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                rows.append(Self.render(image, appearance: appearance))
            }
            _ = name
        }
        try Self.writeSheet(rows, columns: 2, to: URL(filePath: directory).appending(path: "menubar.png"))
    }

    @Test(.enabled(if: directory != nil))
    func `Render cost and countdown in the menu bar`() throws {
        let directory = try #require(Self.directory)
        let running = snapshot(sessionUsed: 40, sessionResetsIn: 83 * 60 + 42, weeklyUsed: 85)
        let cases: [(MenuBarStyle, MenuBarValue, Double?, Bool, ClaudeActivity?)] = [
            (.ring, .costToday, 12.4, false, .working),
            (.ring, .costToday, 3.49, false, nil),
            (.ring, .costToday, nil, false, .idle),
            (.ring, .costToday, 264.5, true, .waiting),
            (.ring, .sessionReset, nil, false, .working),
            (.ring, .sessionReset, nil, true, nil),
            (.bars, .costToday, 1_234.56, false, .idle),
            (.numbers, .sessionReset, nil, false, .working),
        ]
        var rows: [NSImage] = []
        for (style, value, cost, hasError, activity) in cases {
            let display = MenuBarDisplay.make(
                snapshot: running, hasError: hasError, preferences: preferences(style: style, value: value),
                activity: activity, costToday: cost, now: now, locale: german
            )
            let image = MenuBarIconRenderer.image(for: display)
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                rows.append(Self.render(image, appearance: appearance))
            }
        }
        try Self.writeSheet(rows, columns: 2, to: URL(filePath: directory).appending(path: "menubar-values.png"))
    }

    /// Draws the image at 4x on a menu-bar-like background.
    static func render(_ image: NSImage, appearance: NSAppearance.Name) -> NSImage {
        let scale: CGFloat = 4
        let size = NSSize(width: 120, height: 24)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            (appearance == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(origin: .zero, size: size).fill()
            let origin = NSPoint(x: 8, y: (size.height - image.size.height) / 2)
            if image.isTemplate {
                // The menu bar tints template images with the label color.
                let tinted = NSImage(size: image.size, flipped: false) { rect in
                    image.draw(in: rect)
                    NSColor.labelColor.set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            } else {
                image.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: size)
        result.addRepresentation(rep)
        return result
    }

    static func writeSheet(_ images: [NSImage], columns: Int, to url: URL) throws {
        let tile = images.first?.size ?? .zero
        let rows = (images.count + columns - 1) / columns
        let scale: CGFloat = 4
        let sheet = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(tile.width * scale) * columns, pixelsHigh: Int(tile.height * scale) * rows,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        sheet.size = NSSize(width: tile.width * CGFloat(columns), height: tile.height * CGFloat(rows))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
        for (index, image) in images.enumerated() {
            let x = CGFloat(index % columns) * tile.width
            let y = sheet.size.height - CGFloat(index / columns + 1) * tile.height
            image.draw(in: NSRect(x: x, y: y, width: tile.width, height: tile.height))
        }
        NSGraphicsContext.restoreGraphicsState()
        try sheet.representation(using: .png, properties: [:])!.write(to: url)
    }
}
