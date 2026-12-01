import AppKit
import SwiftUI

/// The statistics window: Claude Code's tokens of the last 7 or 30 days by
/// day, project and model, what the prompt cache saved and what all of it is
/// worth next to the subscription. One scrolling column of cards.
struct StatisticsView: View {
    let tokenUsage: TokenUsageStore
    let settings: AppSettings
    let monitor: UsageMonitor
    var ledger: CostLedger?
    /// Claude's incidents, which the window asks for while it shows.
    var incidents: IncidentHistoryStore?
    /// A project to show, from a click on its budget's notification.
    var projectRequest: StatisticsProjectRequest?
    var exportCSV: (ProjectFilter.Option?) -> Void = { _ in }
    var exportReport: (ProjectFilter.Option?) -> Void = { _ in }
    var exportHistoryCSV: () -> Void = {}
    var exportMonthsCSV: () -> Void = {}
    var exportWorkingTimeCSV: (ProjectFilter.Option?) -> Void = { _ in }

    static let minimumSize = CGSize(width: 560, height: 420)
    /// Where choosing a project in its card scrolls back to.
    private static let top = "top"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                StatisticsContent(tokenUsage: tokenUsage, settings: settings, monitor: monitor, ledger: ledger, exportCSV: exportCSV,
                                  exportReport: exportReport, exportHistoryCSV: exportHistoryCSV, exportMonthsCSV: exportMonthsCSV,
                                  exportWorkingTimeCSV: exportWorkingTimeCSV, projectRequest: projectRequest,
                                  scrollToTop: { proxy.scrollTo(Self.top, anchor: .top) },
                                  scrollTo: { proxy.scrollTo($0, anchor: .top) }, incidents: incidents)
                    .padding(20)
                    // Lines of numbers get hard to follow across a wide screen.
                    .frame(maxWidth: 880)
                    .frame(maxWidth: .infinity)
                    .id(Self.top)
            }
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
    }
}

/// The cards one below the other, without scrolling: the window puts them
/// in a scroll view, the snapshot tests render them in full.
struct StatisticsContent: View {
    let tokenUsage: TokenUsageStore
    let settings: AppSettings
    let monitor: UsageMonitor
    /// The months and weeks, from the daily totals kept beyond the 30 days.
    var ledger: CostLedger?
    /// Saves the daily rows of all projects, or of the one shown.
    var exportCSV: (ProjectFilter.Option?) -> Void = { _ in }
    /// Saves the period as a PDF report, of all projects or of the one shown.
    var exportReport: (ProjectFilter.Option?) -> Void = { _ in }
    var exportHistoryCSV: () -> Void = {}
    var exportMonthsCSV: () -> Void = {}
    /// Saves the working time per day and project with its cost, of all
    /// projects or of the one shown.
    var exportWorkingTimeCSV: (ProjectFilter.Option?) -> Void = { _ in }
    /// A day whose details show as if the pointer rested on it, for snapshot tests.
    var selectedDay: Date?
    /// How the daily bars start out split; snapshot tests show both.
    var grouping: DailyCostSection.Grouping = .model
    /// The key of the project shown until people choose, for snapshot tests;
    /// nil for all projects.
    var initialProject: String?
    /// A project asked for from outside the window, such as by a click on
    /// its budget's notification: chosen as if from the menu. It keeps the
    /// project chosen too, as the window lets this content go while closed.
    var projectRequest: StatisticsProjectRequest?
    /// Brings the header back into view, which names the chosen project.
    var scrollToTop: () -> Void = {}
    /// Brings a card into view, chosen in the header's menu.
    var scrollTo: (StatisticsCardID) -> Void = { _ in }
    /// Claude's incidents from the status page; nil leaves their card out.
    var incidents: IncidentHistoryStore?
    @Environment(\.calendar) private var calendar
    /// The choice where no window hands in its request, as in snapshot tests.
    @State private var ownProjectRequest = StatisticsProjectRequest()
    /// The cards drawn, for the header's menu.
    @State private var shownCards = ShownStatisticsCards()

    /// More rows would make the cards long without telling much more.
    private static let rowLimit = 6

    private var request: StatisticsProjectRequest {
        projectRequest ?? ownProjectRequest
    }

    var body: some View {
        // Computed again after every scan and for another period; hovering
        // the chart and a usage reading don't come back here.
        let period = settings.statisticsPeriod
        let request = request
        let all = TokenStatistics(records: tokenUsage.records, calendar: calendar, dayCount: period.dayCount)
        let projects = ProjectFilter.options(in: all)
        // Nil stands for all projects, also once the chosen one has no
        // answers left in the period.
        let project = ProjectFilter.option(request.hasChosen ? request.chosenProject : initialProject, in: projects)
        let records = ProjectFilter.records(tokenUsage.records, of: project?.id)
        let statistics = project == nil ? all : TokenStatistics(records: records, calendar: calendar, dayCount: period.dayCount)
        let workingTime = WorkingTime(records: records, statistics: statistics)
        VStack(alignment: .leading, spacing: 16) {
            StatisticsHeader(
                lastScan: tokenUsage.lastScan, period: Bindable(settings).statisticsPeriod, canExport: !statistics.isEmpty,
                export: { exportCSV(project) },
                exportReport: { exportReport(project) }, exportWorkingTime: { exportWorkingTimeCSV(project) },
                statistics: statistics, monitor: monitor,
                shareCard: statistics.isEmpty
                    ? nil : ShareCardContent(statistics: statistics, workingTime: workingTime, projectName: project?.title),
                projects: projects, project: project, choose: choose,
                // Where a budget notification's click leads: the projects
                // card, which shows the others' budgets, is hidden then.
                projectBudget: project.flatMap { chosen in
                    ProjectBudget.usageTexts(settings.projectBudgets.filter { $0.project == chosen.id }, records: records,
                                             now: .now, calendar: calendar)[chosen.id]
                },
                cardsMenu: StatisticsCardsMenu(shown: shownCards, settings: settings, scrollTo: scrollTo)
            )

            if tokenUsage.lastScan == nil {
                StatisticsCard(.dailyCost, isPlaceholder: true) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Wird berechnet …")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                }
            } else if statistics.isEmpty {
                ContentUnavailableView {
                    Label("Noch keine Daten", systemImage: "chart.bar.xaxis")
                } description: {
                    Text("Claude Code hat auf diesem Mac in den letzten \(period.dayCount) Tagen nichts protokolliert. Sobald du es benutzt, erscheinen hier Kosten, Projekte und Modelle.")
                }
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                let chart = DailyCostChart(statistics: statistics)
                // Split by kind, the bars price every answer again.
                ShownStatisticsCard(.dailyCost) {
                    DailyCostSection(statistics: statistics, records: records, chart: chart, initialSelection: selectedDay,
                                     grouping: grouping)
                }

                if !workingTime.isEmpty {
                    ShownStatisticsCard(.workingTime) {
                        // A chosen project would be the only row of its projects.
                        WorkingTimeSection(workingTime: workingTime,
                                           projects: ProjectWorkingTime(workingTime: workingTime, statistics: statistics),
                                           showsProjects: project == nil, initialSelection: selectedDay)
                    }
                }

                // The plan pays for all projects together, by the month: 30
                // days also while the window shows 7.
                if project == nil {
                    let thirtyDaysCost = period == .thirtyDays
                        ? statistics.cost : tokenUsage.cost(in: TokenStatistics.span(calendar: calendar))
                    SubscriptionSection(settings: settings, monitor: monitor, apiValue: thirtyDaysCost, windowPeriod: period)
                }

                // The daily totals behind these cards don't know the projects.
                if project == nil, let ledger, !ledger.days.isEmpty {
                    ShownStatisticsCard(.months) {
                        MonthsSection(months: ledger.months(calendar: calendar), coveredSince: ledger.coveredSinceDate(calendar: calendar),
                                      comparisons: ledger.monthComparisons(calendar: calendar) { tokenUsage.cost(in: $0) },
                                      export: exportMonthsCSV)
                    }
                    ShownStatisticsCard(.weeks) {
                        WeeksSection(weeks: ledger.weeks(calendar: calendar),
                                     comparisons: ledger.weekComparisons(calendar: calendar) { tokenUsage.cost(in: $0) })
                    }
                    ShownStatisticsCard(.yearOverview) {
                        YearOverviewSection(days: ledger.days, coveredSince: ledger.coveredSinceDate(calendar: calendar))
                    }
                }

                // A chosen project would be its only row.
                if project == nil {
                    ShownStatisticsCard(.projects) {
                        UsageShareSection(
                            card: .projects,
                            entries: UsageShare.top(statistics.projects, limit: Self.rowLimit) { String(localized: "\($0) weitere Projekte") },
                            choice: .init(ids: Set(projects.map(\.id)), help: String(localized: "Ein Klick zeigt nur dieses Projekt.")) {
                                choose($0.id)
                                scrollToTop()
                            },
                            // How much of its monthly budget a project has used.
                            extraHelp: ProjectBudget.usageTexts(settings.projectBudgets, records: records, now: .now,
                                                                calendar: calendar)
                        )
                    }
                }

                ShownStatisticsCard(.branches) {
                    // With all projects, a branch is named with its project.
                    let branches = BranchCosts(records: records, statistics: statistics, namesProjects: project == nil)
                    if !branches.isEmpty {
                        BranchesSection(branches: branches, limit: Self.rowLimit)
                    }
                }

                UsageShareSection(
                    card: .models,
                    entries: UsageShare.top(statistics.models, limit: Self.rowLimit) { String(localized: "\($0) weitere Modelle") },
                    color: { StatisticsPalette.color(of: $0.id, in: chart) },
                    showsColors: true
                )

                if statistics.counts.total > 0 {
                    ShownStatisticsCard(.whatIf) {
                        WhatIfSection(comparison: ModelComparison(records: records, statistics: statistics))
                    }
                }

                if statistics.sessionCount > 0 {
                    SessionsSection(statistics: statistics, records: records, projects: tokenUsage.directories)
                }

                ShownStatisticsCard(.expensiveAnswers) {
                    let answers = ExpensiveAnswers(records: records, statistics: statistics)
                    if !answers.top.isEmpty {
                        ExpensiveAnswersSection(answers: answers, projects: tokenUsage.directories, dayCount: period.dayCount)
                    }
                }

                if statistics.cache.promptTokens > 0 {
                    CacheSection(cache: statistics.cache)
                }

                ActivityHeatmapSection(hourly: statistics.hourly, dayCount: period.dayCount)
            }

            LimitHistoryCards(monitor: monitor, settings: settings, export: exportHistoryCSV)

            // The status page's, not the transcripts': they stay with a project
            // chosen and without token data, but go with the status checks.
            if let incidents, settings.checksAnthropicStatus {
                IncidentsSection(store: incidents)
            }
        }
        .statisticsCards(hiddenIn: settings, shownIn: shownCards)
        .onChange(of: project?.id) { _, id in
            // A project that dropped out of the period, also by a switch to
            // 7 days, doesn't come back by itself with its next answer.
            if id == nil { choose(nil) }
        }
        .onChange(of: request.count, initial: true) {
            // Only a new request: the window may appear again after following one.
            if request.followNewRequest(in: projects, hasScanned: tokenUsage.lastScan != nil) {
                scrollToTop()
            }
        }
        .onChange(of: tokenUsage.lastScan, initial: true) { _, lastScan in
            // A project asked for before the first scan that has no answers
            // after it: back to all projects, for good. On appearing also one
            // that lost its answers while the window was closed, without
            // this content. The choice as it is now: a request followed
            // just before may have changed it.
            if lastScan != nil, let chosen = request.chosenProject, ProjectFilter.option(chosen, in: projects) == nil {
                choose(nil)
            }
        }
    }

    private func choose(_ project: String?) {
        request.choose(project)
    }
}

/// The limits' history and the weeks against the weekly limit. They come
/// from the usage requests, not from the transcripts, so they show without
/// token data too. Read here rather than by the window, so a usage reading
/// redraws only these cards, not the numbers from the transcripts.
private struct LimitHistoryCards: View {
    let monitor: UsageMonitor
    let settings: AppSettings
    let export: () -> Void

    var body: some View {
        if let history = monitor.history {
            StatisticsCard(.limitHistory) {
                UsageHistoryChart(history: history, snapshot: monitor.snapshot)
                if let hits = UsageHistory.sessionLimitHits(in: history.samples) {
                    Group {
                        switch hits {
                        case 0: Text("Das Sitzungslimit war in den letzten 7 Tagen nie aufgebraucht.")
                        case 1: Text("Das Sitzungslimit war in den letzten 7 Tagen einmal aufgebraucht.")
                        default: Text("Das Sitzungslimit war in den letzten 7 Tagen \(hits)-mal aufgebraucht.")
                        }
                    }
                    .font(.callout)
                }
                Button("Verlauf als CSV exportieren …", action: export)
                    .disabled(history.samples.isEmpty)
                    .help("Jeden Abruf mit Sitzung, Woche und ihren Resets als Tabelle sichern")
            }
            // The limits are the account's, so the weeks stay with a project chosen.
            if let weeklyPeaks = monitor.weeklyPeaks {
                ShownStatisticsCard(.weeklyLimitPerWeek) {
                    WeeklyLimitPerWeekSection(perWeek: WeeklyLimitPerWeek(recorded: weeklyPeaks.weeks, samples: history.samples,
                                                                         planSince: weeklyPeaks.currentPlanSince),
                                              thresholds: settings.thresholds, planName: monitor.planName)
                }
            }
        }
    }
}

private struct StatisticsHeader: View {
    let lastScan: Date?
    /// The days the cards from the transcripts show, the last 7 or 30.
    let period: Binding<StatisticsPeriod>
    let canExport: Bool
    let export: () -> Void
    var exportReport: () -> Void = {}
    var exportWorkingTime: () -> Void = {}
    /// For sharing, as text.
    let statistics: TokenStatistics
    /// The plan the text names: read here rather than by the window, so a
    /// usage reading redraws only the header.
    let monitor: UsageMonitor
    /// For sharing as a picture; nil without numbers.
    var shareCard: ShareCardContent?
    /// The projects the window can show on their own, the one it shows, if
    /// any, and how to choose another.
    var projects: [ProjectFilter.Option] = []
    var project: ProjectFilter.Option?
    var choose: (String?) -> Void = { _ in }
    /// The chosen project's budget this month, if it has one.
    var projectBudget: String?
    /// Jumps to a card and hides cards; beside the project picker, as both
    /// choose what the window shows.
    let cardsMenu: StatisticsCardsMenu
    @State private var copied = false
    @State private var cardImage: ShareCardImage?
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    var body: some View {
        // Side by side when there is room, else the buttons below the title,
        // then the exports in a row of their own, and where even they don't
        // fit, all exports in one menu. The period sits beside the project
        // menu; where that row is full, below it at the end of the buttons,
        // and at the narrowest as a menu, like the exports.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                title
                Spacer(minLength: 0)
                StatisticsPeriodPicker(period: period)
                projectPicker
                cardsMenu
                buttons
                exports(inMenu: false)
            }
            VStack(alignment: .leading, spacing: 10) {
                titleRow
                HStack(spacing: 8) {
                    buttons
                    exports(inMenu: false)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                titleRow
                HStack(spacing: 8) {
                    buttons
                }
                HStack(spacing: 8) {
                    exports(inMenu: false)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                titleRowWithoutPeriod
                HStack(spacing: 8) {
                    buttons
                    Spacer(minLength: 0)
                    StatisticsPeriodPicker(period: period)
                }
                HStack(spacing: 8) {
                    exports(inMenu: false)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                titleRowWithoutPeriod
                HStack(spacing: 8) {
                    buttons
                    exports(inMenu: true)
                    Spacer(minLength: 0)
                    StatisticsPeriodPicker(period: period, inMenu: true)
                }
            }
        }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
        .task(id: shareCard) {
            // Rendered ahead, as the share menu must hold the picture before
            // anyone chooses it; again only when the numbers change.
            guard let shareCard else {
                cardImage = nil
                return
            }
            let image = await ShareCardImage.render(shareCard, locale: locale, calendar: calendar)
            // Numbers that changed meanwhile are being rendered already.
            guard !Task.isCancelled else { return }
            cardImage = image
        }
    }

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            title
            Spacer(minLength: 0)
            StatisticsPeriodPicker(period: period)
            projectPicker
            cardsMenu
        }
    }

    /// The title row where the period doesn't fit beside the project menu.
    private var titleRowWithoutPeriod: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            title
            Spacer(minLength: 0)
            projectPicker
            cardsMenu
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Claude Code auf diesem Mac")
                .font(.title3.weight(.semibold))
            Group {
                // A line of its own: beside the picker, one line for both
                // would wrap at the window's minimum width.
                if let project {
                    Text("Projekt „\(project.title)“")
                }
                if let projectBudget {
                    Text(projectBudget)
                }
                let dayCount = period.wrappedValue.dayCount
                if let lastScan {
                    Text("Letzte \(dayCount) Tage zu API-Listenpreisen, Stand \(lastScan, format: .dateTime.hour().minute())")
                } else {
                    Text("Letzte \(dayCount) Tage zu API-Listenpreisen")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    /// The most important numbers as text; the title tells namesakes apart
    /// by their folder.
    private var summary: String {
        statistics.summary(planName: monitor.planName, projectName: project?.title)
    }

    /// All projects first, then each of the period's projects by cost.
    @ViewBuilder private var projectPicker: some View {
        if !projects.isEmpty {
            Picker("Projekt", selection: Binding(get: { project?.id }, set: { choose($0) })) {
                Text("Alle Projekte")
                    .tag(String?.none)
                Divider()
                ForEach(projects) { option in
                    Text(option.title)
                        .tag(Optional(option.id))
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            // The menu is as wide as its longest item; a long folder name
            // would push the title aside.
            .frame(maxWidth: 200)
            .fixedSize()
            .help("Die Statistik auf ein Projekt beschränken")
        }
    }

    @ViewBuilder private var buttons: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(summary, forType: .string)
            copied = true
        } label: {
            if copied {
                Text("Kopiert")
            } else {
                Text("Zusammenfassung kopieren")
            }
        }
        .disabled(!canExport)
        .help("Die wichtigsten Zahlen als Text in die Zwischenablage")
        StatisticsShareMenu(summary: summary, image: cardImage, dayCount: period.wrappedValue.dayCount)
            .disabled(!canExport)
            .help("Die wichtigsten Zahlen als Text oder Bild teilen, etwa per Nachrichten oder AirDrop")
    }

    private func exports(inMenu: Bool) -> StatisticsExportButtons {
        StatisticsExportButtons(isEnabled: canExport, isProject: project != nil, exportCSV: export, exportReport: exportReport,
                                exportWorkingTime: exportWorkingTime, inMenu: inMenu, dayCount: period.wrappedValue.dayCount)
    }
}

/// The header's switch between the last 7 and 30 days, for every card from
/// the transcripts; shown also without numbers, as the other period may have
/// some. Segmented, or a menu where the header is short of room, as at the
/// window's minimum width.
private struct StatisticsPeriodPicker: View {
    let period: Binding<StatisticsPeriod>
    var inMenu = false

    var body: some View {
        let picker = Picker("Zeitraum", selection: period) {
            ForEach(StatisticsPeriod.allCases) { option in
                Text(option.label)
                    .tag(option)
            }
        }
        .labelsHidden()
        .fixedSize()
        .help("Die Statistik der letzten 7 oder 30 Tage zeigen")
        if inMenu {
            picker
                .pickerStyle(.menu)
        } else {
            picker
                .pickerStyle(.segmented)
        }
    }
}

// MARK: - Building blocks

/// A titled card like those in the popover: a calm fill and no border. It
/// draws nothing while hidden; otherwise the header's menu lists it and
/// scrolls to it.
struct StatisticsCard<Content: View>: View {
    let card: StatisticsCardID
    /// Drawn whatever is hidden and left out of the header's menu, like the
    /// first scan's spinner, which stands in for the whole window.
    var isPlaceholder = false
    @ViewBuilder var content: Content

    init(_ card: StatisticsCardID, isPlaceholder: Bool = false, @ViewBuilder content: () -> Content) {
        self.card = card
        self.isPlaceholder = isPlaceholder
        self.content = content()
    }

    var body: some View {
        let frame = VStack(alignment: .leading, spacing: 12) {
            Text(card.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 12))
        if isPlaceholder {
            frame
        } else {
            frame.modifier(StatisticsCardPresence(card: card))
        }
    }
}

/// A number with a short label below it. The one hero number of the window
/// is larger; all of them use the rounded digits of the popover's ring.
struct StatFigure: View {
    let value: Text
    let label: LocalizedStringKey
    var isHero = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            value
                .font(.system(size: isHero ? 30 : 20, weight: .semibold, design: .rounded))
                .lineLimit(1)
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A slim bar for a part of a whole, like the limits in the popover.
struct ShareBar: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Capsule()
                    .fill(color)
                    .frame(width: max(fraction > 0 ? height : 0, proxy.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The colors of the statistics: four hues that stay apart in light and
/// dark mode and for color-blind people (checked with the OKLab distance of
/// simulated color vision), and gray for the rest. Red, orange, yellow and
/// green are left out: the limits and the status dot speak in those.
enum StatisticsPalette {
    private static let hues: [Color] = [
        adaptive(light: 0x257DE0, dark: 0x338CED), // blue
        adaptive(light: 0x00B894, dark: 0x00A888), // aqua
        adaptive(light: 0x6A4CE2, dark: 0x9887EF), // violet
        adaptive(light: 0xEE7FAC, dark: 0xE24D8B), // magenta
    ]

    static let remainder = adaptive(light: 0x9B9B9B, dark: 0x7D7D7D)

    /// The color of the first series, also for charts of a single series.
    static var accent: Color { hues[0] }

    static func series(_ index: Int) -> Color {
        hues.indices.contains(index) ? hues[index] : remainder
    }

    /// A model's color in the daily chart; gray for the models it sums up.
    static func color(of model: String, in chart: DailyCostChart) -> Color {
        guard let index = chart.seriesIndex(of: model), !chart.series[index].isRemainder else { return remainder }
        return series(index)
    }

    /// The range for the chart's foreground style scale, in series order.
    static func colors(for chart: DailyCostChart) -> [Color] {
        chart.series.indices.map { chart.series[$0].isRemainder ? remainder : series($0) }
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
                green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}
