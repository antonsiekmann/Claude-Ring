import AppKit
import SwiftUI

/// The popover that opens when clicking the menu bar item. The popover itself
/// provides the Liquid Glass; the content uses plain fills so there is no
/// glass on glass.
struct UsagePopoverView: View {
    let monitor: UsageMonitor
    let settings: AppSettings
    let sessions: ClaudeSessionStore
    let updater: AppUpdater
    let openSettings: () -> Void
    /// Offers setting up the status dot right here while it isn't.
    var installer: HookInstaller?
    var tokenUsage: TokenUsageStore?
    var launchAtLogin: LaunchAtLogin?

    /// Cards inside derive their corner radius from this shape, so they stay
    /// concentric with the popover.
    static let containerRadius: CGFloat = 26
    static let padding: CGFloat = 14

    /// The token card shows once the first scan found something, and while it runs.
    private var showsTokenCard: Bool {
        guard settings.showsTokenUsage, let tokenUsage else { return false }
        return tokenUsage.lastScan == nil || !tokenUsage.records.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PopoverHeader(planName: monitor.planName)

            if let snapshot = monitor.snapshot {
                if let session = snapshot.session {
                    SessionHero(info: session, thresholds: settings.thresholds)
                }
                if let weekly = snapshot.weekly {
                    UsageCard(info: weekly, thresholds: settings.thresholds)
                }
                if settings.showsModelLimits {
                    ForEach(snapshot.scopedWeekly) { info in
                        UsageCard(info: info, thresholds: settings.thresholds)
                    }
                }
                if settings.showsBreakdown && !snapshot.breakdown.isEmpty {
                    BreakdownCard(rows: snapshot.breakdown)
                }
            } else if monitor.problem == nil {
                LoadingRow()
            }

            if showsTokenCard, let tokenUsage {
                TokenUsageCard(
                    windows: tokenUsage.lastScan == nil ? nil : tokenUsage.windows(for: monitor.snapshot)
                )
            }

            if let launchAtLogin, launchAtLogin.asksAfterUpdate {
                LoginItemTip(launchAtLogin: launchAtLogin)
            }

            if let installer, installer.status != .installed, !settings.dismissedStatusDotTip {
                StatusDotTip(installer: installer, dismiss: { settings.dismissedStatusDotTip = true })
            }

            if settings.showsClaudeSessions && !sessions.sessions.isEmpty {
                ClaudeSessionsCard(
                    sessions: sessions.sessions,
                    rowLimit: showsTokenCard ? ClaudeSessionsCard.rowsBesideTokens : ClaudeSessionsCard.maxRows
                )
            }

            if let problem = monitor.problem {
                if monitor.needsAttention {
                    ErrorBanner(
                        message: problem.message,
                        nextAttempt: monitor.nextAttempt,
                        hint: problem.isSignIn ? String(localized: "Claude Ring erkennt die Anmeldung von selbst.") : nil
                    )
                } else {
                    // Throttled or briefly offline: the data shown stays valid.
                    NoticeRow(problem: problem, nextAttempt: monitor.nextAttempt)
                }
            }

            if let release = updater.availableRelease, updater.showsBanner {
                UpdateBanner(release: release, updater: updater)
            }

            PopoverFooter(
                lastUpdated: monitor.lastUpdated,
                isRefreshing: monitor.isRefreshing,
                refresh: { monitor.refreshNow() },
                openSettings: openSettings
            )
        }
        .padding(Self.padding)
        .frame(width: 340)
        .containerShape(.rect(cornerRadius: Self.containerRadius))
    }
}

// MARK: - Header

private struct PopoverHeader: View {
    let planName: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Claude-Nutzung")
                .font(.headline)
            Spacer()
            if let planName {
                Text(planName)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.fill.tertiary, in: .capsule)
            }
        }
    }
}

private struct LoadingRow: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Lade Nutzungsdaten …")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

// MARK: - Session

/// The current 5-hour session: a large ring with the remaining share.
private struct SessionHero: View {
    let info: UsageWindowInfo
    let thresholds: UsageThresholds

    var body: some View {
        HStack(spacing: 16) {
            UsageRing(remainingPercent: info.remainingPercent, level: info.level(thresholds))
                .frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 4) {
                Text("Aktuelle Sitzung")
                    .font(.headline)
                Text("\(Int(info.usedPercent.rounded())) % genutzt")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if let resetsAt = info.resetsAt {
                    // Minute precision is enough and redraws once a minute only.
                    TimelineView(.everyMinute) { context in
                        Text(CompactDuration.until(resetsAt, from: context.date).map { "Reset in \($0)" } ?? "Reset gleich")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .font(.callout)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct UsageRing: View {
    let remainingPercent: Double
    let level: UsageLevel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = level.color
        ZStack {
            Circle()
                .stroke(.fill.tertiary, lineWidth: 10)
            Circle()
                .trim(from: 0, to: remainingPercent / 100)
                .stroke(
                    AngularGradient(colors: [color.opacity(0.75), color], center: .center,
                                    startAngle: .zero, endAngle: .degrees(360 * remainingPercent / 100)),
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(Int(remainingPercent.rounded())) %")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: remainingPercent))
                Text("übrig")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(5)
        .animation(reduceMotion ? nil : .smooth, value: remainingPercent)
    }
}

// MARK: - Cards

/// A rounded fill concentric with the popover.
private struct CardBackground: ViewModifier {
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                tint.map { AnyShapeStyle($0.opacity(0.14)) } ?? AnyShapeStyle(.fill.quaternary),
                in: ConcentricRectangle(corners: .concentric(minimum: .fixed(10)), isUniform: true)
            )
    }
}

private extension View {
    func card(tint: Color? = nil) -> some View {
        modifier(CardBackground(tint: tint))
    }
}

/// A weekly limit: title, remaining share, slim bar and reset time.
private struct UsageCard: View {
    let info: UsageWindowInfo
    let thresholds: UsageThresholds

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(info.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(Int(info.remainingPercent.rounded())) % übrig")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            UsageBar(fraction: info.remainingPercent / 100, color: info.level(thresholds).color)
            HStack {
                Text("\(Int(info.usedPercent.rounded())) % genutzt")
                Spacer()
                if let resetsAt = info.resetsAt {
                    Text("Reset \(resetsAt, format: .dateTime.weekday(.abbreviated).hour().minute())")
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct UsageBar: View {
    let fraction: Double
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Capsule()
                    .fill(color.gradient)
                    .frame(width: max(proxy.size.height, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 6)
        .animation(reduceMotion ? nil : .smooth, value: fraction)
    }
}

private struct BreakdownCard: View {
    let rows: [UsageBreakdown.Row]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Wochennutzung nach Bereich")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(rows) { row in
                HStack {
                    Text(row.displayName)
                    Spacer()
                    Text("\(Int(row.percent.rounded())) %")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
            }
        }
        .card()
    }
}

/// Claude Code's tokens per window and what they would cost on the API.
private struct TokenUsageCard: View {
    /// Nil while the transcripts are read for the first time.
    let windows: [TokenUsageWindow]?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Token-Verbrauch")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if let windows {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                    ForEach(windows) { window in
                        GridRow {
                            Text(window.title)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(Text(window.totals.counts.total, format: .number.notation(.compactName))) Tokens")
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                            Text(window.totals.cost, format: .currency(code: "USD"))
                                .gridColumnAlignment(.trailing)
                        }
                        .help(Self.details(window.totals))
                        .accessibilityElement(children: .combine)
                    }
                }
                .font(.callout)
                .monospacedDigit()
            } else {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Wird berechnet …")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Text("API-Listenpreise, nur Claude Code auf diesem Mac")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .card()
    }

    /// The tooltip: tokens by kind and the cost per model.
    private static func details(_ totals: TokenUsageTotals) -> String {
        let counts = totals.counts
        let tokens = { (value: Int) in value.formatted(.number.notation(.compactName)) }
        var lines = [String(localized: "Eingabe \(tokens(counts.input)) · Ausgabe \(tokens(counts.output)) · Cache schreiben \(tokens(counts.cacheWrite)) · Cache lesen \(tokens(counts.cacheRead))")]
        lines += totals.models.map { "\(APIPricing.displayName(for: $0.model)): \($0.cost.formatted(.currency(code: "USD")))" }
        if totals.includesEstimates {
            lines.append(String(localized: "Enthält geschätzte Preise für unbekannte Modelle."))
        }
        return lines.joined(separator: "\n")
    }
}

struct ClaudeSessionsCard: View {
    /// The popover grows with every row and doesn't scroll, so many open
    /// sessions would push its footer off a 13-inch screen. The store lists
    /// the sessions that need attention first, so idle ones are left out first.
    static let maxRows = 5
    /// Fewer rows while the token card is shown, which takes about as much room.
    static let rowsBesideTokens = 3

    let sessions: [ClaudeSession]
    var rowLimit = maxRows

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Claude Code")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(sessions.prefix(rowLimit)) { session in
                SessionRow(
                    projectName: session.projectName, workingFolderName: session.workingFolderName,
                    isBackground: session.isBackground, activity: session.activity, since: session.since
                )
            }
            if sessions.count > rowLimit {
                HStack(spacing: 8) {
                    // Lines the text up with the project names.
                    ActivityDot(activity: .idle)
                        .hidden()
                    Text("und \(sessions.count - rowLimit) weitere")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

/// The status gets a line of its own: next to the project name it would be
/// cut off, and the duration is what matters most.
private struct SessionRow: View {
    let projectName: String
    let workingFolderName: String?
    let isBackground: Bool
    let activity: ClaudeActivity
    let since: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ActivityDot(activity: activity)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(projectName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if isBackground {
                        // Tells a background session apart from a terminal in the same project.
                        Text("Hintergrund")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.fill.tertiary, in: Capsule())
                            .fixedSize()
                    }
                }
                HStack(spacing: 4) {
                    TimelineView(.everyMinute) { context in
                        Group {
                            if let duration = CompactDuration.until(context.date, from: since) {
                                Text("\(Text(activity.label)) seit \(duration)")
                            } else {
                                Text(activity.label)
                            }
                        }
                        .lineLimit(1)
                    }
                    .layoutPriority(1)
                    if let workingFolderName {
                        // Where the session works right now, such as a worktree.
                        Text(verbatim: "· \(workingFolderName)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .accessibilityLabel(Text(verbatim: workingFolderName))
                    }
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// The status dot, in the same shape and color as in the menu bar.
private struct ActivityDot: View {
    let activity: ClaudeActivity

    var body: some View {
        Image(systemName: activity.distinctSymbolName)
            .font(.system(size: 9))
            .foregroundStyle(activity.color)
            .accessibilityHidden(true)
    }
}

private struct ErrorBanner: View {
    let message: String
    let nextAttempt: Date?
    var hint: String?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                if let nextAttempt {
                    Text("Nächster Versuch um \(nextAttempt, format: .dateTime.hour().minute()).")
                        .foregroundStyle(.secondary)
                }
                if let hint {
                    Text(hint)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
        .card(tint: .orange)
    }
}

/// Shown while the status dot isn't set up, until it is or gets put away.
/// After an update from 1.2.5 or older: macOS dropped the login item for the
/// new copy, and those versions didn't remember it. Asked once.
private struct LoginItemTip: View {
    let launchAtLogin: LaunchAtLogin

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "power")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Bei der Anmeldung öffnen?")
                    .font(.subheadline.weight(.medium))
                Text("Nach dem Update kennt macOS diese Einstellung nicht mehr. Ab jetzt merkt sich Claude Ring sie selbst, auch über künftige Updates hinweg.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = launchAtLogin.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Button("Einschalten") { launchAtLogin.setEnabled(true) }
                        .controlSize(.small)
                    Button("Nein danke") { launchAtLogin.declineAfterUpdate() }
                        .buttonStyle(.link)
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

private struct StatusDotTip: View {
    let installer: HookInstaller
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ClaudeActivity.waiting.distinctSymbolName)
                .foregroundStyle(ClaudeActivity.waiting.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Sehen, wann Claude Code auf dich wartet")
                    .font(.subheadline.weight(.medium))
                Text("Ein Punkt in der Menüleiste zeigt, ob Claude Code arbeitet, auf eine Antwort wartet oder frei ist.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = installer.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Button(installer.status == .needsUpdate ? "Aktualisieren" : "Einrichten") { installer.install() }
                        .controlSize(.small)
                    Button("Nicht mehr zeigen", action: dismiss)
                        .buttonStyle(.link)
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}

/// A calm hint for problems nobody needs to act on; the footer shows the
/// time of the data in view.
private struct NoticeRow: View {
    let problem: UsageProblem
    let nextAttempt: Date?

    var body: some View {
        Label {
            Group {
                if let nextAttempt {
                    Text("\(problem.message) Nächster Versuch um \(nextAttempt, format: .dateTime.hour().minute()).")
                } else {
                    Text(problem.message)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbolName)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private var symbolName: String {
        switch problem {
        case .offline: "wifi.slash"
        case .serverError: "server.rack"
        case .signIn, .rateLimited, .other: "hourglass"
        }
    }
}

/// A newer version: install it right here, put it off or read what changed.
private struct UpdateBanner: View {
    let release: AppRelease
    let updater: AppUpdater

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Claude Ring \(release.version.description) ist verfügbar")
                        .fontWeight(.semibold)
                    if let error = updater.lastError {
                        Text(error)
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    if updater.isInstalling {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Wird installiert, die App startet gleich neu …")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Button(updater.canInstall ? "Installieren" : "Herunterladen …") { updater.install() }
                            .buttonStyle(.borderedProminent)
                            .help(updater.canInstall ? "Neue Version installieren und Claude Ring neu starten" : "Seite der neuen Version öffnen")
                        Button("Später") { updater.dismiss() }
                        Spacer(minLength: 0)
                        Link("Was ist neu?", destination: release.pageURL)
                            .font(.caption)
                    }
                }
                .controlSize(.small)
            }
        } icon: {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(.tint)
        }
        .card(tint: .accentColor)
    }
}

// MARK: - Footer

private struct PopoverFooter: View {
    let lastUpdated: Date?
    let isRefreshing: Bool
    let refresh: () -> Void
    let openSettings: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let usageURL = URL(string: "https://claude.ai/settings/usage")

    var body: some View {
        HStack(spacing: 2) {
            if let lastUpdated {
                Text("Stand \(lastUpdated, format: .dateTime.hour().minute())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Einstellungen", systemImage: "gearshape", action: openSettings)
                .help("Einstellungen")
            Button("Jetzt aktualisieren", systemImage: "arrow.clockwise", action: refresh)
                .symbolEffect(.rotate, isActive: isRefreshing && !reduceMotion)
                .disabled(isRefreshing)
                .help("Jetzt aktualisieren")
            if let url = Self.usageURL {
                Link(destination: url) {
                    Label("Nutzung auf claude.ai", systemImage: "arrow.up.right.square")
                }
                .help("Nutzung auf claude.ai öffnen")
            }
            Button("Claude Ring beenden", systemImage: "power") {
                NSApplication.shared.terminate(nil)
            }
            .help("Claude Ring beenden")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(FooterButtonStyle())
        .padding(.top, 2)
    }
}

/// Borderless icon button with a subtle hover and press highlight.
private struct FooterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FooterButtonBody(configuration: configuration)
    }

    private struct FooterButtonBody: View {
        let configuration: Configuration
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 14))
                .frame(width: 28, height: 28)
                .foregroundStyle(isEnabled ? .primary : .tertiary)
                .background(
                    configuration.isPressed ? AnyShapeStyle(.fill.secondary)
                        : isHovered ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear),
                    in: .circle
                )
                .contentShape(.circle)
                .onHover { isHovered = $0 }
        }
    }
}

/// Durations like "2 Std., 13 Min." without seconds.
enum CompactDuration {
    /// Nil when less than a minute is left.
    static func until(_ end: Date, from start: Date) -> String? {
        let seconds = end.timeIntervalSince(start)
        guard seconds >= 60 else { return nil }
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2)
        )
    }
}
