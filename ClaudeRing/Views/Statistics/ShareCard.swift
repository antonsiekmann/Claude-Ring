import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// What the picture to share shows, taken from the statistics the window
/// shows: with a project chosen, only that project's answers. Like the text
/// summary it names no folders and no sessions.
struct ShareCardContent: Equatable, Sendable {
    /// A model or a project with its part of the cost, from 0 to 1.
    struct Share: Equatable, Sendable {
        var name: String
        var share: Double
    }

    /// The chosen project's name; nil for all projects.
    var projectName: String?
    /// Midnight of the first day and of the last one, which is today.
    var firstDay: Date
    var lastDay: Date
    /// US dollars at API list prices for every day, oldest first.
    var dailyCosts: [Double]
    /// US dollars at API list prices.
    var cost: Double
    var tokens: Int
    /// Seconds of work, measured like the working time card.
    var workingTime: TimeInterval
    var topModel: Share?
    /// Nil with a project chosen: its share would always be 100 %.
    var topProject: Share?

    /// The period's days, 7 or 30, which the card's title names.
    var dayCount: Int { dailyCosts.count }
}

extension ShareCardContent {
    /// The numbers of `statistics`, which are those of the project named
    /// `projectName` if one is chosen.
    init(statistics: TokenStatistics, workingTime: WorkingTime, projectName: String?) {
        var costs: [Date: Double] = [:]
        for row in statistics.daily {
            costs[row.day, default: 0] += row.cost
        }
        let topProject = projectName == nil ? statistics.projects.first : nil
        self.init(
            projectName: projectName,
            firstDay: statistics.days.first ?? statistics.end,
            lastDay: statistics.days.last ?? statistics.end,
            dailyCosts: statistics.days.map { costs[$0] ?? 0 },
            cost: statistics.cost,
            tokens: statistics.counts.total,
            workingTime: workingTime.total,
            topModel: statistics.models.first.map { Share(name: $0.name, share: $0.share) },
            topProject: topProject.map { Share(name: $0.name, share: $0.share) }
        )
    }
}

/// The statistics as a picture to share: the period's cost at API list
/// prices large, tokens, working time, the most expensive model and
/// project with their shares, each day's cost as a small bar, and the app's
/// name with its ring. Always light and always the same size, the shape of
/// link previews, so shared pictures look alike whatever the Mac's settings.
struct ShareCard: View {
    nonisolated static let size = CGSize(width: 1200, height: 630)
    /// Pixels per point of the rendered picture, sharp on Retina screens.
    nonisolated static let scale: CGFloat = 2

    let content: ShareCardContent
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Claude Code · letzte \(content.dayCount) Tage")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(ShareCardStyle.ink)
                    subtitle
                }
                // Up to the wordmark, without a spacer's extra gap before
                // a long project name gives way.
                .frame(maxWidth: .infinity, alignment: .leading)
                ShareCardWordmark()
                    .fixedSize()
            }

            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 56) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(costText)
                        .font(.system(size: 124, weight: .bold, design: .rounded))
                        .foregroundStyle(ShareCardStyle.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("zu API-Listenpreisen")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(ShareCardStyle.secondaryInk)
                }
                // The amount keeps its size; the bars take the rest.
                .layoutPriority(1)
                ShareCardBars(costs: content.dailyCosts, height: 170)
                    .frame(minWidth: 360)
                    .padding(.bottom, 10)
            }
            Spacer(minLength: 0)

            Rectangle()
                .fill(ShareCardStyle.line)
                .frame(height: 2)
                .padding(.bottom, 26)
            HStack(alignment: .top, spacing: 56) {
                ShareCardFigure(value: tokensText, label: "Tokens")
                // Single answers measure no time, and under half a minute reads
                // "0 Min."; either would look like a fault.
                if content.workingTime >= DailyDigest.minimumWorkingTime {
                    ShareCardFigure(value: WorkingTime.text(content.workingTime, locale: locale), label: "Arbeitszeit")
                }
                if let model = content.topModel {
                    ShareCardFigure(value: model.name, share: percent(model.share), label: "Teuerstes Modell")
                }
                if let project = content.topProject {
                    // A long folder name gives way first.
                    ShareCardFigure(value: project.name, share: percent(project.share), label: "Teuerstes Projekt")
                        .layoutPriority(-1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(64)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(ShareCardStyle.background)
        .environment(\.colorScheme, .light)
    }

    /// The period's days, and the project's name if one is chosen.
    private var subtitle: some View {
        HStack(spacing: 0) {
            if let projectName = content.projectName {
                Text("Projekt „\(projectName)“")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: " · ")
            }
            Text(period)
                .fixedSize()
        }
        .font(.system(size: 24))
        .foregroundStyle(ShareCardStyle.secondaryInk)
    }

    /// "2. Nov. – 1. Dez. 2026", in the calendar's time zone like the days.
    private var period: String {
        var style = Date.IntervalFormatStyle().day().month(.abbreviated).year()
        style.locale = locale
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        let first = min(content.firstDay, content.lastDay)
        let last = max(content.firstDay, content.lastDay)
        return (first..<last).formatted(style)
    }

    /// Whole dollars like the text summary; cents below ten dollars, where
    /// whole dollars are too coarse.
    private var costText: String {
        let digits = (content.cost * 100).rounded() < 1_000 ? 2 : 0
        return content.cost.formatted(.currency(code: "USD").precision(.fractionLength(digits)).locale(locale))
    }

    private var tokensText: String {
        content.tokens.formatted(.number.notation(.compactName).locale(locale))
    }

    private func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
}

// MARK: - Rendering and sharing

extension ShareCard {
    /// The card as PNG data; nil if rendering failed. Drawing takes a few
    /// milliseconds on the main actor, encoding some 50 ms, so that runs
    /// off it.
    @MainActor
    static func pngData(_ content: ShareCardContent, locale: Locale = .current, calendar: Calendar = .current) async -> Data? {
        guard let image = image(content, locale: locale, calendar: calendar) else { return nil }
        return await Task.detached(priority: .userInitiated) { pngData(of: image) }.value
    }

    /// The card drawn at `scale` pixels per point; nil if drawing failed.
    /// The locale and calendar are those of the window, as an image renderer
    /// doesn't inherit them.
    @MainActor
    static func image(_ content: ShareCardContent, locale: Locale = .current, calendar: Calendar = .current) -> CGImage? {
        let card = ShareCard(content: content)
            .environment(\.locale, locale)
            .environment(\.calendar, calendar)
        let renderer = ImageRenderer(content: card)
        renderer.proposedSize = ProposedViewSize(size)
        renderer.scale = scale
        renderer.isOpaque = true
        return renderer.cgImage
    }

    /// 144 dpi: apps that place the picture show it at its size in points.
    nonisolated static func pngData(of image: CGImage) -> Data? {
        let bitmap = NSBitmapImageRep(cgImage: image)
        bitmap.size = size
        return bitmap.representation(using: .png, properties: [:])
    }
}

/// The card as a PNG picture, for the share menu and the pasteboard.
struct ShareCardImage: Transferable, Equatable {
    let png: Data
    /// Like `claude-code-2026-12-01.png`.
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
            .suggestedFileName { $0.fileName }
        // Mail, Messages, Notes and AirDrop offer themselves for files only.
        FileRepresentation(exportedContentType: .png) { image in
            SentTransferredFile(try image.temporaryFile())
        }
    }
}

extension ShareCardImage {
    /// Renders the card; nil if that failed.
    @MainActor
    static func render(_ content: ShareCardContent, locale: Locale = .current, calendar: Calendar = .current) async -> ShareCardImage? {
        guard let png = await ShareCard.pngData(content, locale: locale, calendar: calendar) else { return nil }
        let name = fileName(for: content.lastDay, calendar: calendar, project: content.projectName, dayCount: content.dayCount)
        return ShareCardImage(png: png, fileName: name)
    }

    /// `claude-code-30-tage-2026-12-01.png`, for one project
    /// `claude-code-claude-ring-30-tage-2026-12-01.png`, like the PDF report.
    static func fileName(for day: Date, calendar: Calendar, project: String? = nil, dayCount: Int = TokenStatistics.dayCount) -> String {
        let date = day.formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
        let stem = project.flatMap(ProjectFilter.fileNamePart).map { "claude-code-\($0)" } ?? "claude-code"
        return "\(stem)-\(StatisticsPeriod.fileNamePart(dayCount: dayCount))-\(date).png"
    }

    /// Puts the picture on the pasteboard as PNG, and as TIFF for the apps
    /// that read only that.
    @MainActor
    func copy(to pasteboard: NSPasteboard = .general) {
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation(using: .lzw, factor: 0) {
            item.setData(tiff, forType: .tiff)
        }
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    /// Writes the picture under its file name into a folder of its own, so
    /// shares at the same time don't meet.
    func temporaryFile(in folder: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let directory = folder.appending(path: "ClaudeRing-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: fileName)
        try png.write(to: file, options: .atomic)
        return file
    }
}

/// The share button of the statistics' header: the summary as text, the
/// card as a picture, or the picture to the pasteboard.
struct StatisticsShareMenu: View {
    let summary: String
    /// Nil until the picture is rendered.
    let image: ShareCardImage?
    /// The period's days, for the picture's title in the share sheet.
    var dayCount = TokenStatistics.dayCount

    var body: some View {
        Menu {
            ShareLink(item: summary) {
                Label("Zusammenfassung teilen", systemImage: "text.alignleft")
            }
            if let image {
                ShareLink(item: image, preview: SharePreview(Text("Claude Code · letzte \(dayCount) Tage"), image: image)) {
                    Label("Als Bild teilen", systemImage: "photo")
                }
            } else {
                Button("Als Bild teilen", systemImage: "photo") {}
                    .disabled(true)
            }
            Divider()
            Button("Bild kopieren", systemImage: "doc.on.doc") {
                image?.copy()
            }
            .disabled(image == nil)
        } label: {
            Label("Teilen", systemImage: "square.and.arrow.up")
                .labelStyle(.iconOnly)
        }
        .fixedSize()
    }
}

// MARK: - Building blocks

/// The card's own colors: it is always light, whatever the appearance of
/// the system.
private enum ShareCardStyle {
    static let background = srgb(0xF7F8FA)
    static let ink = srgb(0x1B1E33)
    static let secondaryInk = srgb(0x5F6579)
    static let line = srgb(0xE1E3E9)
    /// Days without cost, and the ring's track.
    static let track = srgb(0xDCDFE6)
    static let bar = srgb(0x14B3A3)
    /// The app icon's colors: the arc's gradient and the status dot.
    static let ringStart = srgb(0x7CF29A)
    static let ringEnd = srgb(0x1FC7B6)
    static let dot = srgb(0xFF9F0A)

    private static func srgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// A figure of the card: a value, maybe with a share beside it, above its label.
private struct ShareCardFigure: View {
    let value: String
    var share: String?
    let label: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(value)
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .foregroundStyle(ShareCardStyle.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let share {
                    Text(share)
                        .font(.system(size: 26, weight: .medium, design: .rounded))
                        .foregroundStyle(ShareCardStyle.secondaryInk)
                        .fixedSize()
                }
            }
            Text(label)
                .font(.system(size: 21))
                .foregroundStyle(ShareCardStyle.secondaryInk)
                .lineLimit(1)
        }
    }
}

/// Each day's cost as a bar, without axes: the shape of the period.
private struct ShareCardBars: View {
    let costs: [Double]
    let height: CGFloat

    var body: some View {
        let highest = costs.max() ?? 0
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(costs.indices, id: \.self) { index in
                ShareCardBar(fraction: highest > 0 ? costs[index] / highest : 0, height: height)
            }
        }
        .frame(height: height, alignment: .bottom)
    }
}

/// One day's bar. A day without cost keeps a stub, so the days stay countable.
private struct ShareCardBar: View {
    let fraction: Double
    let height: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(fraction > 0 ? ShareCardStyle.bar : ShareCardStyle.track)
            .frame(maxWidth: .infinity)
            .frame(height: fraction > 0 ? max(8, height * min(fraction, 1)) : 4)
    }
}

/// The app's name beside its ring.
private struct ShareCardWordmark: View {
    var body: some View {
        HStack(spacing: 12) {
            ShareCardRing()
                .frame(width: 40, height: 40)
            Text(verbatim: "Claude Ring")
                .font(.system(size: 27, weight: .semibold, design: .rounded))
                .foregroundStyle(ShareCardStyle.ink)
        }
    }
}

/// The ring of the app icon (AppIcon.icon), in its units: on a canvas of
/// 1024, a ring of radius 300 and width 104 whose arc fills 70 % clockwise
/// from 12 o'clock with a diagonal green gradient, and the status dot of
/// radius 118 at 742, 742. Its outer edge spans 704 of them.
private struct ShareCardRing: View {
    var body: some View {
        GeometryReader { proxy in
            let unit = min(proxy.size.width, proxy.size.height) / 704
            let gradient = LinearGradient(colors: [ShareCardStyle.ringStart, ShareCardStyle.ringEnd],
                                          startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                Circle()
                    .inset(by: 52 * unit)
                    .stroke(ShareCardStyle.track, lineWidth: 104 * unit)
                // Turned with its gradient, as in the icon.
                Circle()
                    .inset(by: 52 * unit)
                    .trim(from: 0, to: 0.7)
                    .stroke(gradient, style: StrokeStyle(lineWidth: 104 * unit, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                // A rim of the card's color sets the dot off the arc.
                Circle()
                    .fill(ShareCardStyle.background)
                    .frame(width: 284 * unit, height: 284 * unit)
                    .offset(x: 230 * unit, y: 230 * unit)
                Circle()
                    .fill(ShareCardStyle.dot)
                    .frame(width: 236 * unit, height: 236 * unit)
                    .offset(x: 230 * unit, y: 230 * unit)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}
