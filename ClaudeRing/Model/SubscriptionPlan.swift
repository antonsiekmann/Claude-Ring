import Foundation

/// The plans whose list price and weekly limit the app knows: Pro, Max 5x
/// and Max 20x. Their weekly limits relate roughly as 1 : 5 : 20, which is
/// what the raw value holds.
enum SubscriptionPlan: Int, CaseIterable, Sendable {
    case pro = 1
    case max5x = 5
    case max20x = 20

    /// The plan by its name as Claude Code or the account show it ("Max 20x",
    /// "max 20×", "Claude Pro"); nil for every other plan, such as "Ultra"
    /// or "Team".
    init?(planName: String?) {
        guard let planName else { return nil }
        var plan = planName.lowercased().replacing("×", with: "x").filter { $0.isLetter || $0.isNumber }
        if plan.hasPrefix("claude") {
            plan.removeFirst("claude".count)
        }
        switch plan {
        case "pro": self = .pro
        case "max5x": self = .max5x
        case "max20x": self = .max20x
        default: return nil
        }
    }

    /// As the popover's tag shows it; a name, the same in every language.
    var name: String {
        switch self {
        case .pro: "Pro"
        case .max5x: "Max 5x"
        case .max20x: "Max 20x"
        }
    }

    /// The monthly list price in US dollars.
    var monthlyPrice: Double {
        switch self {
        case .pro: 20
        case .max5x: 100
        case .max20x: 200
        }
    }

    /// The weekly limit as a rough multiple of Pro's.
    var weeklyLimit: Int { rawValue }

    /// The plan with the next smaller weekly limit; nil for Pro.
    var smaller: SubscriptionPlan? {
        Self.allCases.last { $0.weeklyLimit < weeklyLimit }
    }

    /// The plan with the next larger weekly limit; nil for Max 20x.
    var larger: SubscriptionPlan? {
        Self.allCases.first { $0.weeklyLimit > weeklyLimit }
    }
}
