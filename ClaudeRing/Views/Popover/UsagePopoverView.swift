import AppKit
import Combine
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
    /// Closes the popover after a click brought another app forward, or
    /// opened a link.
    var closePopover: () -> Void = {}
    /// Opens a link from the popover in the browser.
    var openLink: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// Offers setting up the status dot right here while it isn't.
    var installer: HookInstaller?
    var tokenUsage: TokenUsageStore?
    var launchAtLogin: LaunchAtLogin?
    var anthropicStatus: AnthropicStatusStore?
    /// How tall the popover may get; nil leaves it at its content.
    var layout: PopoverLayout?
    /// Opens the statistics window; nil leaves its button out.
    var openStatistics: (() -> Void)?

    /// Cards inside derive their corner radius from this shape, so they stay
    /// concentric with the popover.
    static let containerRadius: CGFloat = 26
    static let padding: CGFloat = 14

    /// The token card shows once the first scan found something, and while it runs.
    private var showsTokenCard: Bool {
        guard settings.showsTokenUsage, let tokenUsage else { return false }
        return tokenUsage.lastScan == nil || !tokenUsage.records.isEmpty
    }

    /// The weekly budget's bar counts like its notification, from the reset
    /// seen last while the limit reads without one.
    private var weeklyBudgetCost: Double? {
        guard settings.weeklyBudget != nil, let tokenUsage else { return nil }
        return TokenUsageCard.weeklyBudgetCost(
            tokenUsage, weeklyReset: monitor.snapshot?.weekly?.resetsAt,
            lastReset: UserDefaults.standard.object(forKey: WeeklyDigest.lastResetKey) as? Date
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PopoverHeader(planName: monitor.planName, settings: settings)

            // On a small screen the cards scroll; header and footer stay.
            ScrollView {
                cards
            }
            .scrollBounceBehavior(.basedOnSize)

            PopoverFooter(
                lastUpdated: monitor.lastUpdated,
                isRefreshing: monitor.isRefreshing,
                refresh: { monitor.refreshNow() },
                openSettings: openSettings,
                openStatistics: openStatistics
            )
        }
        .padding(Self.padding)
        .frame(width: 340)
        .frame(maxHeight: layout?.maxHeight)
        .containerShape(.rect(cornerRadius: Self.containerRadius))
        .opensLinks(with: openLink, thenCloses: closePopover)
    }

    private var cards: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let snapshot = monitor.snapshot {
                if let session = snapshot.session {
                    SessionHero(info: session, thresholds: settings.thresholds, history: monitor.history,
                                showsPaceMark: settings.showsPaceMarks)
                }
                if let weekly = snapshot.weekly {
                    UsageCard(info: weekly, thresholds: settings.thresholds, history: monitor.history,
                              showsPaceMark: settings.showsPaceMarks)
                }
                if settings.showsModelLimits {
                    ForEach(snapshot.scopedWeekly) { info in
                        UsageCard(info: info, thresholds: settings.thresholds, showsPaceMark: settings.showsPaceMarks)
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
                    windows: tokenUsage.lastScan == nil ? nil : tokenUsage.windows(for: monitor.snapshot),
                    lastHourCost: tokenUsage.lastScan == nil ? nil : tokenUsage.totals(since: .now.addingTimeInterval(-3_600)).cost,
                    dailyBudget: settings.dailyBudget,
                    weeklyBudget: settings.weeklyBudget,
                    weeklyBudgetCost: weeklyBudgetCost,
                    monthlyPrice: settings.monthlyPlanPrice ?? SubscriptionValue.suggestedMonthlyPrice(forPlan: monitor.planName)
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
                    rowLimit: showsTokenCard ? ClaudeSessionsCard.rowsBesideTokens : ClaudeSessionsCard.maxRows,
                    tokenUsage: settings.showsTokenUsage ? tokenUsage : nil,
                    projects: tokenUsage?.directories ?? [],
                    didShowSession: closePopover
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

            if let status = anthropicStatus?.status, status.showsNote(dismissed: settings.dismissedStatusNote) {
                ClaudeStatusCard(status: status, dismiss: { settings.dismissedStatusNote = status.dismissalKey })
            }

            if let release = updater.availableRelease, updater.showsBanner {
                UpdateBanner(release: release, updater: updater)
            }
        }
    }
}

/// How tall the popover may get: the screen below the menu bar. The status
/// item sets it before the popover opens, as that can be another screen.
@MainActor @Observable
final class PopoverLayout {
    var maxHeight: CGFloat?
}

// MARK: - Header

private struct PopoverHeader: View {
    let planName: String?
    /// For a line below the title while notifications are held back.
    let settings: AppSettings

    var body: some View {
        // Each minute, so the line goes when the pause or the quiet hours end.
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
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
                if let hold = settings.notificationHold(at: context.date) {
                    NotificationHoldLabel(hold: hold, now: context.date)
                }
            }
        }
    }
}

/// "Ruhezeit bis 7:00" or "Pausiert bis 8:00": why no notifications come.
private struct NotificationHoldLabel: View {
    let hold: NotificationHold
    let now: Date

    var body: some View {
        Group {
            switch hold {
            case .paused(let end):
                Label("Pausiert bis \(StatusItemController.pauseEndText(end, now: now))", systemImage: "bell.slash")
            case .quietHours(let end):
                Label(StatusItemController.quietHoursText(until: end), systemImage: "moon.zzz")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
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
    /// For the forecast line; without it there is none.
    var history: UsageHistory?
    var showsPaceMark = true

    var body: some View {
        HStack(spacing: 16) {
            UsageRing(remainingPercent: info.remainingPercent, level: info.level(thresholds),
                      evenPace: showsPaceMark ? info.timeLeftShare(at: .now) : nil)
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
                // Every request adds a sample, which updates the line.
                if let forecast = history?.forecast(for: info) {
                    UsageForecastLabel(forecast: forecast)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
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
    /// Where the ring would end at an even pace, as a share; nil draws no mark.
    var evenPace: Double?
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
            if let evenPace {
                // Across the ring at the top, then turned clockwise like the ring.
                GeometryReader { proxy in
                    Capsule()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 2, height: 16)
                        .position(x: proxy.size.width / 2, y: proxy.size.height / 2 - min(proxy.size.width, proxy.size.height) / 2)
                }
                .rotationEffect(.degrees(360 * evenPace))
                .help(PaceMark.help(evenPace))
                .accessibilityHidden(true)
            }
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
    /// For the forecast line and the daily allowance of the weekly limit;
    /// the history keeps no limits of single models.
    var history: UsageHistory?
    var showsPaceMark = true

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
            UsageBar(fraction: info.remainingPercent / 100, color: info.level(thresholds).color,
                     evenPace: showsPaceMark ? info.timeLeftShare(at: .now) : nil)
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
            if let forecast = history?.forecast(for: info) {
                UsageForecastLabel(forecast: forecast, showsWeekday: true)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let allowance = history?.dailyAllowance(for: info) {
                Text(allowance.text)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct UsageBar: View {
    let fraction: Double
    let color: Color
    /// Where the bar would end at an even pace; nil draws no mark.
    var evenPace: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Capsule()
                    .fill(color.gradient)
                    .frame(width: max(proxy.size.height, proxy.size.width * min(max(fraction, 0), 1)))
                if let evenPace {
                    Capsule()
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: 2, height: proxy.size.height + 6)
                        .offset(x: proxy.size.width * evenPace - 1)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(height: 6)
        .help(evenPace.map(PaceMark.help) ?? "")
        .animation(reduceMotion ? nil : .smooth, value: fraction)
    }
}

/// A window's cost against its budget, today's or the week's, in the colors
/// of the limits.
private struct BudgetRow: View {
    let title: LocalizedStringKey
    let spent: Double
    let budget: Double

    var body: some View {
        let share = spent / budget
        let level: UsageLevel = share >= 1 ? .critical : share >= 0.8 ? .warning : .normal
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Text(share, format: .percent.precision(.fractionLength(0)))) von \(Text(budget, format: .currency(code: "USD").precision(.fractionLength(0...2))))")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            UsageBar(fraction: min(share, 1), color: level.color)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The mark where the ring or a bar would end at an even pace.
private enum PaceMark {
    static func help(_ share: Double) -> String {
        String(localized: "Bei gleichmäßigem Verbrauch wären jetzt noch \(Int((share * 100).rounded())) % übrig.")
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
struct TokenUsageCard: View {
    /// Nil while the transcripts are read for the first time.
    let windows: [TokenUsageWindow]?
    /// The pace: what the last hour cost.
    var lastHourCost: Double?
    /// From Settings ▸ Kosten; shown against today when set.
    var dailyBudget: Double?
    /// Likewise, shown against `weeklyBudgetCost`.
    var weeklyBudget: Double?
    /// What the weekly budget counts so far, from `weeklyBudgetCost(_:weeklyReset:lastReset:now:)`;
    /// nil leaves its bar out.
    var weeklyBudgetCost: Double?
    /// The subscription's price, for the month's tooltip.
    var monthlyPrice: Double?
    @Environment(\.locale) private var locale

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
                        .help(Self.details(window, monthlyPrice: monthlyPrice))
                        .accessibilityElement(children: .combine)
                    }
                }
                .font(.callout)
                .monospacedDigit()
                if let dailyBudget, dailyBudget > 0, let today = windows.first(where: { $0.id == .today }) {
                    BudgetRow(title: "Tagesbudget", spent: today.totals.cost, budget: dailyBudget)
                }
                if let weeklyBudget, weeklyBudget > 0, let weeklyBudgetCost {
                    BudgetRow(title: "Wochenbudget", spent: weeklyBudgetCost, budget: weeklyBudget)
                }
            } else {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Wird berechnet …")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Group {
                if let lastHourCost, lastHourCost >= 0.01 {
                    Text("Letzte Stunde \(Text(lastHourCost, format: .currency(code: "USD"))) · API-Listenpreise, nur Claude Code auf diesem Mac")
                } else {
                    Text("API-Listenpreise, nur Claude Code auf diesem Mac")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            // The prices are built into the app and get older with it.
            .help(APIPricing.pricesAsOfNote(locale: locale))
        }
        .card()
    }

    /// What the weekly budget's bar counts: the cost since the start of the
    /// week its notification checks. After a reset that is the new week,
    /// also while the limit reads without a reset time until the week is
    /// used, when the week's row falls back to the last 7 days, mostly the
    /// week before. Nil while the notification waits.
    /// - Parameter lastReset: The weekly reset seen last, `WeeklyDigest.lastResetKey`.
    static func weeklyBudgetCost(_ tokenUsage: TokenUsageStore, weeklyReset: Date?, lastReset: Date?, now: Date = .now) -> Double? {
        guard let week = WeeklyBudgetAlert.checkedWeek(weeklyReset: weeklyReset, lastReset: lastReset, now: now) else { return nil }
        return tokenUsage.totals(since: week.start).cost
    }

    /// The tooltip: tokens by kind and the cost per model; for the month
    /// also how it compares with the subscription and, from its third day,
    /// what it comes to at the pace so far; for the week how it compares
    /// with a week earlier; for today the working time; for today and the
    /// week the most expensive projects. `now` and `calendar` should match
    /// those the month's window was worked out with.
    static func details(
        _ window: TokenUsageWindow, monthlyPrice: Double? = nil, now: Date = .now, calendar: Calendar = .current
    ) -> String {
        let totals = window.totals
        let counts = totals.counts
        let tokens = { (value: Int) in value.formatted(.number.notation(.compactName)) }
        var lines = [String(localized: "Eingabe \(tokens(counts.input)) · Ausgabe \(tokens(counts.output)) · Cache schreiben \(tokens(counts.cacheWrite)) · Cache lesen \(tokens(counts.cacheRead))")]
        lines += totals.models.map { "\(APIPricing.displayName(for: $0.model)): \($0.cost.formatted(.currency(code: "USD")))" }
        if totals.includesEstimates {
            lines.append(String(localized: "Enthält geschätzte Preise für unbekannte Modelle."))
        }
        if window.id == .month, let monthlyPrice, let multiple = SubscriptionValue.multiple(of: totals.cost, monthlyPrice: monthlyPrice) {
            let price = monthlyPrice.formatted(.currency(code: "USD").precision(.fractionLength(0...2)))
            if multiple >= 1 {
                let factor = multiple.formatted(.number.precision(.fractionLength(multiple < 3 ? 1 : 0)))
                lines.append(String(localized: "Das \(factor)-Fache deines Abos (\(price) im Monat)"))
            } else {
                lines.append(String(localized: "\(multiple.formatted(.percent.precision(.fractionLength(0)))) deines Abos (\(price) im Monat)"))
            }
        }
        if window.id == .month, let projected = MonthProjection.cost(soFar: totals.cost, now: now, calendar: calendar) {
            lines.append(projectionLine(projected, monthlyPrice: monthlyPrice))
        }
        if let comparison = comparisonLine(window) {
            lines.append(comparison)
        }
        // Below a minute it would read "0 Min.".
        if window.id == .today, let workingTime = window.workingTime, workingTime >= 60 {
            lines.append(String(localized: "Arbeitszeit heute: \(WorkingTime.text(workingTime))"))
        }
        if let heading = projectsHeading(window.id), !window.topProjects.isEmpty {
            lines.append(heading)
            lines += window.topProjects.map { "\($0.name): \($0.cost.formatted(.currency(code: "USD")))" }
        }
        return lines.joined(separator: "\n")
    }

    /// For the week: "Vorwoche bis zu diesem Zeitpunkt: 335,20 $ (+23 %)",
    /// the limit's week against the week before up to the same point; the
    /// last 7 days against the 7 days before them. Nil for the other rows
    /// and when the span a week earlier cost nothing.
    private static func comparisonLine(_ window: TokenUsageWindow) -> String? {
        guard let previousCost = window.previousWeekCost,
              let comparison = WeekComparison(cost: window.totals.cost, previousCost: previousCost)
        else { return nil }
        let amount = previousCost.formatted(.currency(code: "USD"))
        switch window.id {
        case .week:
            return String(localized: "Vorwoche bis zu diesem Zeitpunkt: \(amount) (\(comparison.text))")
        case .sevenDays:
            return String(localized: "Die 7 Tage davor: \(amount) (\(comparison.text))")
        case .session, .today, .month, .thirtyDays:
            return nil
        }
    }

    /// The heading above a row's most expensive projects; nil for the rows
    /// that don't list them.
    private static func projectsHeading(_ id: TokenUsageWindow.ID) -> String? {
        switch id {
        case .today: String(localized: "Teuerste Projekte heute:")
        case .week: String(localized: "Teuerste Projekte der Woche:")
        case .sevenDays: String(localized: "Teuerste Projekte der letzten 7 Tage:")
        case .session, .month, .thirtyDays: nil
        }
    }

    /// "Hochgerechnet auf den Monat: etwa 1.900 $", next to the subscription
    /// like the line about the month so far when its price is known.
    private static func projectionLine(_ projected: Double, monthlyPrice: Double?) -> String {
        let amount = MonthProjection.formatted(projected)
        guard let multiple = SubscriptionValue.multiple(of: projected, monthlyPrice: monthlyPrice) else {
            return String(localized: "Hochgerechnet auf den Monat: etwa \(amount)")
        }
        if multiple >= 1 {
            let factor = multiple.formatted(.number.precision(.fractionLength(multiple < 3 ? 1 : 0)))
            return String(localized: "Hochgerechnet auf den Monat: etwa \(amount), das \(factor)-Fache deines Abos")
        }
        let percent = multiple.formatted(.percent.precision(.fractionLength(0)))
        return String(localized: "Hochgerechnet auf den Monat: etwa \(amount), \(percent) deines Abos")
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
    /// Adds each session's cost, model and context; nil while the token
    /// usage is switched off.
    var tokenUsage: TokenUsageStore?
    /// Claude Code's projects folders, where each session's transcript is
    /// looked for, for its row's context menu; none leaves the menu out.
    var projects: [URL] = []
    /// Called after a click brought a session's terminal or editor forward,
    /// or Finder with its transcript.
    var didShowSession: () -> Void = {}

    @State private var usageCache = SessionUsageCache()
    @State private var transcriptCache = SessionTranscriptCache()
    /// The terminals of sessions in tmux, by session, as tmux named them.
    @State private var tmuxTerminals: [String: TmuxTerminal] = [:]
    /// Each opening of the popover asks tmux again, as terminals attach and
    /// detach in between.
    @State private var openings = 0

    var body: some View {
        let usage = tokenUsage.map { usageCache.usage(of: Set(sessions.compactMap(\.sessionID)), in: $0) } ?? [:]
        let shown = Array(sessions.prefix(rowLimit))
        let transcripts = lookUpTranscripts(of: shown, usage: usage)
        VStack(alignment: .leading, spacing: 8) {
            Text("Claude Code")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(shown) { session in
                let target = SessionRowTarget(host: HostApp.of(session), tmux: tmuxTerminals[session.id])
                SessionRow(
                    session: session,
                    usage: session.sessionID.flatMap { usage[$0] },
                    hostName: target?.name,
                    transcript: session.sessionID.flatMap { transcripts[$0] },
                    show: { show(session, at: target) },
                    didRevealTranscript: didShowSession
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
        .task(id: TmuxLookupKey(sessions: Set(shown.map(\.id)), openings: openings)) {
            let found = await lookUpTmuxTerminals(of: shown)
            // A newer lookup took over.
            guard !Task.isCancelled else { return }
            tmuxTerminals = found
        }
        .onReceive(NotificationCenter.default.publisher(for: AppActivation.popoverWillShowNotification)) { _ in
            openings += 1
        }
    }

    /// A session without an app of its own may run in tmux, which names the
    /// terminal that shows it.
    private func lookUpTmuxTerminals(of shown: [ClaudeSession]) async -> [String: TmuxTerminal] {
        var found: [String: TmuxTerminal] = [:]
        for session in shown where HostApp.of(session) == nil {
            guard let location = await SessionRowAction.locateInTmux(session),
                  let app = NSRunningApplication(processIdentifier: location.app.processIdentifier)
            else { continue }
            found[session.id] = TmuxTerminal(location: location, name: HostApp.displayName(of: app))
        }
        return found
    }

    /// The transcripts of the rows shown, by session id. The project key
    /// from the session's answers spares a search through all projects.
    private func lookUpTranscripts(of shown: [ClaudeSession], usage: [String: SessionUsage]) -> [String: URL] {
        guard !projects.isEmpty else { return [:] }
        let sessions: [(id: String, projectKey: String?)] = shown.compactMap { session in
            guard let id = session.sessionID else { return nil }
            return (id: id, projectKey: usage[id]?.projectKey)
        }
        return transcriptCache.transcripts(of: sessions, in: projects)
    }

    private func show(_ session: ClaudeSession, at target: SessionRowTarget?) {
        let shown = switch target {
        case .tmux(let terminal): SessionRowAction.showInTmux(terminal.location)
        // Looks the app up again: it may have quit since the row was drawn.
        case .app, nil: SessionRowAction.show(session)
        }
        guard shown else { return }
        didShowSession()
    }
}

/// A session's terminal as tmux named it, with the app's name for its row.
private struct TmuxTerminal: Equatable {
    let location: SessionLocation
    let name: String
}

/// Where a click on a session's row leads.
private enum SessionRowTarget {
    /// The app the session runs in.
    case app(NSRunningApplication)
    /// The terminal that shows a session in tmux.
    case tmux(TmuxTerminal)

    /// Nil leaves the row unclickable.
    init?(host: NSRunningApplication?, tmux: TmuxTerminal?) {
        if let host {
            self = .app(host)
        } else if let tmux {
            self = .tmux(tmux)
        } else {
            return nil
        }
    }

    @MainActor
    var name: String {
        switch self {
        case .app(let app): HostApp.displayName(of: app)
        case .tmux(let terminal): terminal.name
        }
    }
}

/// When the card asks tmux: for other sessions, and as the popover opens.
/// A set, as rows change places with every change of activity.
private struct TmuxLookupKey: Equatable {
    let sessions: Set<String>
    let openings: Int
}

extension ClaudeSessionsCard {
    /// "Arbeitet seit 3 Min.", or the activity alone in its first minute.
    static func status(of session: ClaudeSession, at date: Date) -> String {
        let activity = String(localized: session.activity.label)
        guard let duration = CompactDuration.until(date, from: session.since) else { return activity }
        return String(localized: "\(activity) seit \(duration)")
    }

    /// What VoiceOver reads for a row: everything it shows, with the cost
    /// explained and the tokens from the tooltip. The model too where the
    /// row has no room for it.
    static func accessibilityLabel(for session: ClaudeSession, usage: SessionUsage?, at date: Date) -> String {
        var parts = [session.projectName]
        if session.isBackground {
            parts.append(String(localized: "Hintergrund"))
        }
        parts.append(status(of: session, at: date))
        if let workingFolderName = session.workingFolderName {
            parts.append(workingFolderName)
        }
        if let usage {
            parts.append(atAPIPrices(usage.cost))
            parts.append(tokens(usage.counts.total))
            if let context = usage.context {
                parts.append(APIPricing.displayName(for: context.model))
                parts.append(String(localized: "Kontext \(context.percent) %"))
            }
        }
        return parts.joined(separator: ", ")
    }

    /// The tooltip: where a click leads, then the session's tokens and what
    /// fills its context. Nil when there is nothing to say.
    static func help(action: String?, usage: SessionUsage?) -> String? {
        var lines = action.map { [$0] } ?? []
        if let usage {
            lines.append("\(tokens(usage.counts.total)) · \(atAPIPrices(usage.cost))")
            if let context = usage.context {
                let compact = { (value: Int) in value.formatted(.number.notation(.compactName)) }
                let model = APIPricing.displayName(for: context.model)
                lines.append(String(localized: "Kontext: \(compact(context.tokens)) von \(compact(context.window)) Tokens (\(model))"))
            }
            if usage.includesEstimates {
                lines.append(String(localized: "Enthält geschätzte Preise für unbekannte Modelle."))
            }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func atAPIPrices(_ cost: Double) -> String {
        String(localized: "\(cost.formatted(.currency(code: "USD"))) zu API-Preisen")
    }

    private static func tokens(_ count: Int) -> String {
        String(localized: "\(count.formatted(.number.notation(.compactName))) Tokens")
    }
}

/// The status gets a line of its own: next to the project name it would be
/// cut off, and the duration is what matters most. Cost and context stand at
/// the ends of the lines, where they line up from row to row; the model
/// stands before the cost where the name leaves room for it.
private struct SessionRow: View {
    let session: ClaudeSession
    /// Nil without token data for the session; the row then shows the
    /// session alone.
    let usage: SessionUsage?
    /// The terminal or editor the session runs in, which a click brings
    /// forward; for a session in tmux, the terminal that shows it.
    let hostName: String?
    /// The session's transcript, which the context menu shows in Finder.
    var transcript: URL?
    let show: () -> Void
    var didRevealTranscript: () -> Void = {}

    var body: some View {
        Group {
            if let hostName {
                let action = String(localized: "In \(hostName) zeigen")
                Button(action: show) {
                    content
                }
                .buttonStyle(SessionRowButtonStyle())
                .help(ClaudeSessionsCard.help(action: action, usage: usage) ?? action)
                .accessibilityHint(Text(verbatim: action))
            } else if let help = ClaudeSessionsCard.help(action: nil, usage: usage) {
                content
                    .help(help)
            } else {
                content
            }
        }
        .contextMenu {
            RevealTranscriptButton(transcript: transcript, didReveal: didRevealTranscript)
        }
    }

    private var content: some View {
        TimelineView(.everyMinute) { timeline in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ActivityDot(activity: session.activity)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(session.projectName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if session.isBackground {
                            // Tells a background session apart from a terminal in the same project.
                            Text("Hintergrund")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(.fill.tertiary, in: Capsule())
                                .fixedSize()
                        }
                        if let usage {
                            Spacer(minLength: 4)
                                // Only in the room the name leaves, so it never
                                // cuts the name short or pushes the cost; the
                                // tooltip names the model in any case.
                                .overlay(alignment: .trailing) {
                                    if let context = usage.context {
                                        ViewThatFits(in: .horizontal) {
                                            Text(verbatim: "\(APIPricing.displayName(for: context.model)) ·")
                                                .lineLimit(1)
                                            Color.clear
                                        }
                                        .foregroundStyle(.secondary)
                                        // Into the stack's spacing, so the dot sits about
                                        // as close to the cost as to the model.
                                        .offset(x: 2)
                                    }
                                }
                            Text(usage.cost, format: .currency(code: "USD"))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .layoutPriority(1)
                        }
                    }
                    HStack(spacing: 4) {
                        Text(ClaudeSessionsCard.status(of: session, at: timeline.date))
                            .lineLimit(1)
                            .layoutPriority(2)
                        if let workingFolderName = session.workingFolderName {
                            // Where the session works right now, such as a worktree.
                            Text(verbatim: "· \(workingFolderName)")
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if let context = usage?.context {
                            Spacer(minLength: 4)
                            // Orange while Claude Code will compact the conversation
                            // soon. Next to a wait of hours only the number fits.
                            ViewThatFits(in: .horizontal) {
                                Text("Kontext \(context.percent) %")
                                Text("\(context.percent) %")
                            }
                            .foregroundStyle(context.isNearlyFull ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                            .lineLimit(1)
                            .layoutPriority(1)
                        }
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .font(.callout)
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: ClaudeSessionsCard.accessibilityLabel(for: session, usage: usage, at: timeline.date)))
        }
    }
}

/// A light fill under the pointer and a stronger one while pressed. It
/// reaches a little beyond the row, so the text keeps its place.
private struct SessionRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SessionRowButtonBody(configuration: configuration)
    }

    private struct SessionRowButtonBody: View {
        let configuration: Configuration
        @State private var isHovered = false
        @Environment(\.controlActiveState) private var controlActiveState

        var body: some View {
            configuration.label
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            configuration.isPressed ? AnyShapeStyle(.fill.secondary)
                                : isHovered ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear)
                        )
                        .padding(.horizontal, -6)
                        .padding(.vertical, -3)
                }
                .onHover { isHovered = $0 }
                // The click closes the popover with the pointer still on the
                // row; it must not come back highlighted next time.
                .onChange(of: configuration.isPressed) { _, isPressed in
                    if !isPressed { isHovered = false }
                }
                // The context menu's Finder item closes it without a press
                // that ends; Finder takes the focus then.
                .onChange(of: controlActiveState) { _, state in
                    if state != .key { isHovered = false }
                }
        }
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
        case .blocked: "network.badge.shield.half.filled"
        case .signIn, .rateLimited, .other: "hourglass"
        }
    }
}

/// A calm note while Anthropic's status page reports a disturbance: the
/// overall state and the newest incident, with the page a click away. Put
/// away, it returns for a new incident or a worse state.
private struct ClaudeStatusCard: View {
    let status: AnthropicStatus
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: status.indicator.symbolName)
                .foregroundStyle(status.indicator.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.headline)
                        .font(.subheadline.weight(.medium))
                    if let incident = status.incidents.first {
                        // Anthropic writes the names in English only.
                        Text(verbatim: incident.name)
                            .font(.caption)
                            .lineLimit(3)
                        if let details = details(of: incident) {
                            Text(details)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Link("Status öffnen", destination: AnthropicStatus.pageURL)
                    Button("Ausblenden", action: dismiss)
                        .buttonStyle(.link)
                        .help("Bis zu einer neuen Störung ausblenden")
                }
                .font(.caption)
                .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .card()
        .accessibilityElement(children: .contain)
    }

    /// The incident's phase and how many more there are.
    private func details(of incident: AnthropicStatus.Incident) -> String? {
        let more = status.incidents.count - 1
        let parts = [incident.phaseLabel, more > 0 ? String(localized: "und \(more) weitere") : nil]
        let text = parts.compactMap(\.self).joined(separator: " · ")
        return text.isEmpty ? nil : text
    }
}

/// A newer version: install it right here, put it off or read what changed.
private struct UpdateBanner: View {
    let release: AppRelease
    let updater: AppUpdater
    /// Opens the release page like a link, which closes the popover.
    @Environment(\.openURL) private var openURL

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
                        Button(updater.canInstall ? "Installieren" : "Herunterladen …") {
                            updater.install(openPage: { openURL($0) })
                        }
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
    var openStatistics: (() -> Void)?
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
            // The popover is key while open, so these shortcuts reach it
            // before the main menu; Esc closes it on its own.
            if let openStatistics {
                Button("Statistik", systemImage: "chart.bar.xaxis", action: openStatistics)
                    .help("Statistik der letzten 7 oder 30 Tage")
            }
            Button("Einstellungen", systemImage: "gearshape", action: openSettings)
                .keyboardShortcut(",", modifiers: .command)
                .help("Einstellungen (⌘,)")
            Button("Jetzt aktualisieren", systemImage: "arrow.clockwise", action: refresh)
                .symbolEffect(.rotate, isActive: isRefreshing && !reduceMotion)
                .disabled(isRefreshing)
                .keyboardShortcut("r", modifiers: .command)
                .help("Jetzt aktualisieren (⌘R)")
            if let url = Self.usageURL {
                Link(destination: url) {
                    Label("Nutzung auf claude.ai", systemImage: "arrow.up.right.square")
                }
                .help("Nutzung auf claude.ai öffnen")
            }
            Button("Claude Ring beenden", systemImage: "power") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
            .help("Claude Ring beenden (⌘Q)")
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

extension View {
    /// Every link below opens with `open`, then `close` closes the popover, as
    /// after a session row: with the browser in front already, neither an app
    /// switch nor a click elsewhere follows to close it.
    func opensLinks(with open: @escaping (URL) -> Void, thenCloses close: @escaping () -> Void) -> some View {
        environment(\.openURL, OpenURLAction { url in
            open(url)
            close()
            return .handled
        })
    }
}
