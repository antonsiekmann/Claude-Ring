import SwiftUI

/// The cards of the statistics window, in the window's order: the id that
/// keeps a card hidden and lets the header's menu jump to it, and the title
/// the card shows. A new card gets its case here and hands it to its
/// `StatisticsCard`; the menu and hiding then cover it by themselves.
enum StatisticsCardID: String, CaseIterable, Identifiable, Sendable {
    // Stored in the settings: a renamed case keeps its raw value.
    case dailyCost = "daily-cost"
    case workingTime = "working-time"
    case subscription = "subscription"
    case months = "months"
    case weeks = "weeks"
    case yearOverview = "year-overview"
    case projects = "projects"
    case branches = "branches"
    case models = "models"
    case whatIf = "what-if"
    case sessions = "sessions"
    case expensiveAnswers = "expensive-answers"
    case promptCache = "prompt-cache"
    case activity = "activity"
    case limitHistory = "limit-history"
    case weeklyLimitPerWeek = "weekly-limit-per-week"
    case incidents = "incidents"

    var id: String { rawValue }

    /// The card's heading, also its name in the header's menu.
    var title: LocalizedStringResource {
        switch self {
        case .dailyCost: "Kosten pro Tag"
        case .workingTime: "Arbeitszeit"
        case .subscription: "Wert deines Abos"
        case .months: "Monate"
        case .weeks: "Wochen"
        case .yearOverview: "Jahresübersicht"
        case .projects: "Projekte"
        case .branches: "Branches"
        case .models: "Modelle"
        case .whatIf: "Was wäre, wenn …"
        case .sessions: "Sitzungen"
        case .expensiveAnswers: "Teuerste Antworten"
        case .promptCache: "Prompt-Cache"
        case .activity: "Wann Claude Code arbeitet"
        case .limitHistory: "Verlauf der Limits"
        case .weeklyLimitPerWeek: "Wochenlimit pro Woche"
        case .incidents: "Störungen bei Claude"
        }
    }
}

/// The cards the window draws, in its order. Each card adds itself, so a
/// card that is hidden or has nothing to show right now isn't listed.
struct ShownStatisticsCardsKey: PreferenceKey {
    static let defaultValue: [StatisticsCardID] = []

    static func reduce(value: inout [StatisticsCardID], nextValue: () -> [StatisticsCardID]) {
        value.append(contentsOf: nextValue())
    }
}

extension EnvironmentValues {
    /// The cards people hid from the statistics window; they draw nothing.
    @Entry var hiddenStatisticsCards: Set<StatisticsCardID> = []
}

/// Leaves a hidden card out, also its room in the window; a shown card gets
/// its id to scroll to and is listed for the header's menu.
struct StatisticsCardPresence: ViewModifier {
    let card: StatisticsCardID
    @Environment(\.hiddenStatisticsCards) private var hiddenCards

    func body(content: Content) -> some View {
        if !hiddenCards.contains(card) {
            content
                .id(card)
                .preference(key: ShownStatisticsCardsKey.self, value: [card])
        }
    }
}

/// Builds a card only while it is shown. The window draws all its cards
/// after every scan; a hidden card's numbers would be worked out just to be
/// dropped by `StatisticsCardPresence`. The closure runs here, so what it
/// computes is skipped for a hidden card, and a toggle redraws only this.
struct ShownStatisticsCard<Content: View>: View {
    let card: StatisticsCardID
    let content: () -> Content
    @Environment(\.hiddenStatisticsCards) private var hiddenCards

    init(_ card: StatisticsCardID, @ViewBuilder content: @escaping () -> Content) {
        self.card = card
        self.content = content
    }

    var body: some View {
        if !hiddenCards.contains(card) {
            content()
        }
    }
}

extension AppSettings {
    /// Whether the statistics window asks the status page for Claude's
    /// incidents: only for their card, while it is shown and the status
    /// checks are on.
    var asksForIncidents: Bool {
        checksAnthropicStatus && !hiddenStatisticsCards.contains(.incidents)
    }
}

/// The cards the window shows, as `ShownStatisticsCardsKey` reports them.
/// An object of its own, so that a change redraws only the header's menu:
/// the window works out all its numbers again whenever it draws.
@MainActor
@Observable
final class ShownStatisticsCards {
    var cards: [StatisticsCardID] = []
}

extension View {
    /// Leaves out the cards hidden in `settings` and keeps `shown` to those drawn.
    func statisticsCards(hiddenIn settings: AppSettings, shownIn shown: ShownStatisticsCards) -> some View {
        modifier(StatisticsCardsVisibility(settings: settings, shown: shown))
    }
}

/// Reads the hidden cards here rather than in the window's body, so hiding
/// one redraws the cards without working out all numbers again.
private struct StatisticsCardsVisibility: ViewModifier {
    let settings: AppSettings
    let shown: ShownStatisticsCards

    func body(content: Content) -> some View {
        content
            .environment(\.hiddenStatisticsCards, settings.hiddenStatisticsCards)
            .onPreferenceChange(ShownStatisticsCardsKey.self) { [shown] cards in
                // SwiftUI calls this on the main thread; older SDKs don't declare it so.
                MainActor.assumeIsolated { shown.cards = cards }
            }
    }
}

/// The header's menu of the cards: jumps to one of those the window shows,
/// and hides or shows each card, also across launches.
struct StatisticsCardsMenu: View {
    let shown: ShownStatisticsCards
    let settings: AppSettings
    /// Brings a card into view.
    var scrollTo: (StatisticsCardID) -> Void = { _ in }

    var body: some View {
        Menu {
            if !shown.cards.isEmpty {
                Section("Springen zu") {
                    ForEach(shown.cards) { card in
                        Button {
                            scrollTo(card)
                        } label: {
                            Text(card.title)
                        }
                    }
                }
            }
            // Every card, also those with nothing to show right now, so a
            // card can be hidden before it would appear.
            Section("Anzeigen") {
                ForEach(StatisticsCardID.allCases) { card in
                    Toggle(isOn: isShown(card)) {
                        Text(card.title)
                    }
                }
            }
            Divider()
            Button("Alle Karten zeigen") {
                settings.hiddenStatisticsCards = []
            }
            .disabled(settings.hiddenStatisticsCards.isEmpty)
        } label: {
            Label("Karten", systemImage: "list.bullet")
                .labelStyle(.iconOnly)
        }
        .fixedSize()
        .help("Zu einer Karte springen oder Karten aus- und einblenden")
    }

    /// On while `card` is shown; switching it off hides the card.
    private func isShown(_ card: StatisticsCardID) -> Binding<Bool> {
        Binding {
            !settings.hiddenStatisticsCards.contains(card)
        } set: { isShown in
            if isShown {
                settings.hiddenStatisticsCards.remove(card)
            } else {
                settings.hiddenStatisticsCards.insert(card)
            }
        }
    }
}
