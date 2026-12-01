import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The statistics window: Claude Code's tokens of the last 7 or 30 days by
/// day, project and model. Unlike the other windows it can be resized, as the
/// chart and the lists gain from the room, and it remembers its frame.
@MainActor
final class StatisticsWindowController: NSWindowController, NSWindowDelegate {
    private let tokenUsage: TokenUsageStore
    /// The period the window shows, which the exports cover too.
    private let settings: AppSettings
    /// For exporting the limits' history.
    private let monitor: UsageMonitor
    /// For exporting the months.
    private let ledger: CostLedger?
    /// Claude's incidents for the last card, asked for only while the window shows.
    private let incidents: IncidentHistoryStore
    /// The project the window shows, and one a notification's click asks
    /// for: kept here, as the window's content goes while it is closed.
    private let projectRequest: StatisticsProjectRequest
    /// Without a root view while the window is closed, see `windowWillClose`.
    private let host: NSHostingController<StatisticsView?>
    private static let frameName = "Statistics"
    /// Coming to the front reads the transcripts again when the last scan is older.
    private static let staleAfter: TimeInterval = 60

    init(tokenUsage: TokenUsageStore, settings: AppSettings, monitor: UsageMonitor, ledger: CostLedger? = nil,
         projectRequest: StatisticsProjectRequest = StatisticsProjectRequest()) {
        self.tokenUsage = tokenUsage
        self.settings = settings
        self.monitor = monitor
        self.ledger = ledger
        self.projectRequest = projectRequest
        // With the status checks switched off or the card hidden, the window asks nothing either.
        incidents = IncidentHistoryStore(isEnabled: { settings.asksForIncidents })
        // The content comes with the window, in `showWindow`.
        let host = NSHostingController<StatisticsView?>(rootView: nil)
        // People size the window, not the content.
        host.sizingOptions = []
        self.host = host
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = String(localized: "Statistik")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = StatisticsView.minimumSize
        window.setContentSize(NSSize(width: 720, height: 780))
        // The frame goes to the app's defaults, which tests must leave alone.
        if !AppEnvironment.isRunningTests {
            if !window.setFrameUsingName(Self.frameName) {
                window.center()
            }
            window.setFrameAutosaveName(Self.frameName)
        }
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show() {
        AppActivation.windowWillShow()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        // Activation is only a request; from the popover, which holds the
        // keyboard without the app being active, it may come late or not at all.
        window?.orderFrontRegardless()
        NSApp.activate()
        refreshIfStale()
    }

    /// Shows only `project`'s answers, as if it was chosen in the window's
    /// menu; all projects for nil, and while it has none in the period.
    func showProject(_ project: String?) {
        projectRequest.show(project)
    }

    /// Brings back the content that `windowWillClose` let go.
    override func showWindow(_ sender: Any?) {
        if host.rootView == nil {
            host.rootView = makeContent()
        }
        super.showWindow(sender)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshIfStale()
    }

    func windowWillClose(_ notification: Notification) {
        AppActivation.windowWillClose(window)
        // The controller lives as long as the app: with its content, the
        // closed window would work out all its numbers again after every
        // scan and usage reading. The project it shows stays in
        // `projectRequest`.
        host.rootView = nil
    }

    private func makeContent() -> StatisticsView {
        StatisticsView(
            tokenUsage: tokenUsage, settings: settings, monitor: monitor, ledger: ledger, incidents: incidents,
            projectRequest: projectRequest,
            exportCSV: { [weak self] project in self?.exportCSV(project: project) },
            exportReport: { [weak self] project in self?.exportReport(project: project) },
            exportHistoryCSV: { [weak self] in self?.exportHistoryCSV() },
            exportMonthsCSV: { [weak self] in self?.exportMonthsCSV() },
            exportWorkingTimeCSV: { [weak self] project in self?.exportWorkingTimeCSV(project: project) }
        )
    }

    /// Reads what is new in the transcripts unless that just happened. This
    /// also covers a popover without the token card, where nothing reads
    /// them in the background. Claude's incidents follow at most once an hour.
    private func refreshIfStale() {
        incidents.refreshIfStale()
        if let lastScan = tokenUsage.lastScan, Date.now.timeIntervalSince(lastScan) < Self.staleAfter { return }
        let tokenUsage = tokenUsage
        Task { await tokenUsage.scan() }
    }

    /// Saves the daily rows of the window's period as CSV, where people
    /// choose: those of the project the window shows, if it shows one.
    private func exportCSV(project: ProjectFilter.Option?) {
        let calendar = Calendar.current
        let dayCount = settings.statisticsPeriod.dayCount
        let records = ProjectFilter.records(tokenUsage.records, of: project?.id)
        let csv = TokenUsageCSV.make(TokenStatistics(records: records, calendar: calendar, dayCount: dayCount).daily, calendar: calendar)
        save(csv, name: TokenUsageCSV.fileName(for: .now, calendar: calendar, project: project?.title, dayCount: dayCount))
    }

    /// Saves the window's period as a PDF report, where people choose: like
    /// the CSV export only the project the window shows, if it shows one.
    /// The numbers are those of the click; the pages are drawn once people
    /// chose where they go.
    private func exportReport(project: ProjectFilter.Option?) {
        let calendar = Calendar.current
        let now = Date.now
        let dayCount = settings.statisticsPeriod.dayCount
        let records = ProjectFilter.records(tokenUsage.records, of: project?.id)
        let statistics = TokenStatistics(records: records, now: now, calendar: calendar, dayCount: dayCount)
        let report = StatisticsReport(records: records, statistics: statistics, projectName: project?.title,
                                      planName: monitor.planName, created: now)
        let name = StatisticsReport.fileName(for: now, calendar: calendar, project: project?.title, dayCount: dayCount)
        save(name: name, type: .pdf) {
            try StatisticsReportPDF.data(report, calendar: calendar)
        }
    }

    /// Saves the working time of the window's period per day and project
    /// with its cost as CSV, to bill a client: like the other exports only
    /// the project the window shows, if it shows one.
    private func exportWorkingTimeCSV(project: ProjectFilter.Option?) {
        let calendar = Calendar.current
        let dayCount = settings.statisticsPeriod.dayCount
        let records = ProjectFilter.records(tokenUsage.records, of: project?.id)
        let statistics = TokenStatistics(records: records, calendar: calendar, dayCount: dayCount)
        let lines = WorkingTimeCSV.lines(workingTime: WorkingTime(records: records, statistics: statistics), statistics: statistics)
        save(WorkingTimeCSV.make(lines, calendar: calendar),
             name: WorkingTimeCSV.fileName(for: .now, calendar: calendar, project: project?.title, dayCount: dayCount))
    }

    /// Saves every reading of the limits' history as CSV.
    private func exportHistoryCSV() {
        guard let history = monitor.history else { return }
        save(UsageHistoryCSV.make(history.samples), name: UsageHistoryCSV.fileName(for: .now, calendar: .current))
    }

    /// Saves every month the daily totals know as CSV, also those beyond the
    /// twelve the card shows.
    private func exportMonthsCSV() {
        guard let ledger else { return }
        let calendar = Calendar.current
        let now = Date.now
        let csv = MonthsCSV.make(ledger.months(now: now, calendar: calendar), now: now, calendar: calendar)
        save(csv, name: MonthsCSV.fileName(for: now, calendar: calendar))
    }

    private func save(_ csv: String, name: String) {
        save(name: name, type: .commaSeparatedText) { Data(csv.utf8) }
    }

    /// Asks where to save a file of `type`, then writes what `contents` makes there.
    private func save(name: String, type: UTType, contents: @escaping @MainActor () throws -> Data) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = name
        Task {
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            do {
                try contents().write(to: url, options: .atomic)
            } catch {
                _ = await NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }
}

/// A project the statistics window is asked to show from outside, such as
/// after a click on its budget's notification, and the project it shows.
/// Every request counts, also for the project chosen before: people may
/// have chosen another one since. Kept by the window's controller: the
/// window's content goes while it is closed and comes back with this.
@MainActor
@Observable
final class StatisticsProjectRequest {
    /// The key of the project's transcripts folder; nil for all projects.
    private(set) var project: String?
    /// How many requests there were, so the window can tell a new one from
    /// one it already followed.
    private(set) var count = 0
    /// How many of them the window followed.
    private(set) var followedRequests = 0
    /// The project chosen in the window or by a request, nil for all of them.
    private(set) var chosenProject: String?
    /// Until anything is chosen, the window shows the project it starts with.
    private(set) var hasChosen = false

    /// Asks for `project`, or for all projects with nil.
    func show(_ project: String?) {
        self.project = project
        count += 1
    }

    /// Chooses as the window's menu does.
    func choose(_ project: String?) {
        chosenProject = project
        hasChosen = true
    }

    /// Chooses the project of the newest request, once; false when the
    /// window followed every request already. See
    /// `ProjectFilter.requestedChoice` for a project without answers.
    func followNewRequest(in projects: [ProjectFilter.Option], hasScanned: Bool) -> Bool {
        guard count > followedRequests else { return false }
        followedRequests = count
        choose(ProjectFilter.requestedChoice(project, in: projects, hasScanned: hasScanned))
        return true
    }
}
