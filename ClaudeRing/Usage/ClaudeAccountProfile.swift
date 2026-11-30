import Foundation

/// The plan details Claude Code keeps about the signed-in account in
/// `~/.claude.json` (`oauthAccount`). Claude Code fetches them from the
/// account whenever it starts, so they follow upgrades and new plans such as
/// Ultra. The plan fields in the keychain are written only at sign-in and
/// can be months old.
struct ClaudeAccountProfile: Equatable, Sendable {
    /// Anthropic's own name for the plan, such as "Ultra". Not every account has one.
    var planDisplayName: String?
    /// `claude_max`, `claude_pro`, `claude_team`, `claude_enterprise`, …
    var organizationType: String?
    /// For example `default_claude_max_20x`.
    var rateLimitTier: String?
    /// Which account and organization Claude Code is signed in to, to notice
    /// a switch. Kept in memory only.
    var accountID: String?
    var organizationID: String?

    /// The signed-in account, when Claude Code names it.
    var identity: String? {
        guard accountID != nil || organizationID != nil else { return nil }
        return "\(accountID ?? "-")/\(organizationID ?? "-")"
    }
}

extension ClaudeAccountProfile {
    /// Reads the profile from the contents of `~/.claude.json`. Nil when no
    /// account is signed in. A field of an unexpected type counts as missing
    /// instead of failing the whole read; a file that isn't JSON throws.
    static func decode(configData: Data) throws -> ClaudeAccountProfile? {
        try JSONDecoder().decode(ConfigFile.self, from: configData).oauthAccount?.profile
    }

    /// Decodes only `oauthAccount`; the rest of the file is ignored.
    private struct ConfigFile: Decodable {
        var oauthAccount: Account?

        private enum CodingKeys: String, CodingKey {
            case oauthAccount
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            oauthAccount = try? container.decodeIfPresent(Account.self, forKey: .oauthAccount)
        }
    }

    private struct Account: Decodable {
        var profile: ClaudeAccountProfile

        private enum CodingKeys: String, CodingKey {
            case planDisplayName, organizationType, organizationRateLimitTier, userRateLimitTier
            case accountUuid, organizationUuid
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            func text(_ key: CodingKeys) -> String? {
                (try? container.decodeIfPresent(String.self, forKey: key)) ?? nil
            }
            profile = ClaudeAccountProfile(
                planDisplayName: text(.planDisplayName),
                organizationType: text(.organizationType),
                rateLimitTier: text(.organizationRateLimitTier) ?? text(.userRateLimitTier),
                accountID: text(.accountUuid),
                organizationID: text(.organizationUuid)
            )
        }
    }
}

/// Reads what Claude Code knows about the plan of the signed-in account.
protocol AccountProfileReading: Sendable {
    /// Nil when Claude Code has stored no account. Throws when the file can't
    /// be read right now, so the caller keeps what it knew before.
    func profile() async throws -> ClaudeAccountProfile?
}

/// Reads `~/.claude.json`, where Claude Code keeps its global state together
/// with the profile of the signed-in account. Never writes to it.
struct ClaudeConfigProfileReader: AccountProfileReading {
    var fileURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude.json")

    func profile() async throws -> ClaudeAccountProfile? {
        let fileURL = fileURL
        // The file holds Claude Code's whole state and can be a few megabytes.
        return try await Task.detached(priority: .utility) {
            let data: Data
            do {
                data = try Data(contentsOf: fileURL)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                return nil
            }
            return try ClaudeAccountProfile.decode(configData: data)
        }.value
    }
}

/// The plan name shown as a tag in the popover and in the settings.
enum PlanName {
    /// Anthropic's own name for the plan wins ("Ultra"), as in Claude Code.
    /// Without one, the name comes from the plan type and the multiplier of
    /// the rate limit ("Max 20x"), from the profile Claude Code fetched from
    /// the account rather than from what the keychain stored at sign-in.
    static func make(profile: ClaudeAccountProfile?, subscriptionType: String?, rateLimitTier: String?) -> String? {
        if let name = profile?.planDisplayName, isValidDisplayName(name) {
            return name
        }
        if let type = profile?.organizationType.flatMap(subscriptionType(organizationType:)) {
            return format(type: type, tier: profile?.rateLimitTier)
        }
        return format(type: subscriptionType, tier: rateLimitTier)
    }

    /// `claude_max` becomes `max`, like Claude Code maps it. Plan types
    /// Claude Code doesn't know yet go the same way (`claude_ultra`).
    static func subscriptionType(organizationType: String) -> String? {
        let prefix = "claude_"
        let type = organizationType.hasPrefix(prefix) ? String(organizationType.dropFirst(prefix.count)) : organizationType
        return type.isEmpty ? nil : type
    }

    /// The rule Claude Code applies before it shows the name: up to 40
    /// letters, digits, spaces, dots, plus and minus signs, starting with a
    /// letter or digit. Anything else is not a plan name to show.
    static func isValidDisplayName(_ name: String) -> Bool {
        name.wholeMatch(of: /[\p{L}\p{N}](?:[\p{L}\p{N} .+\-]{0,38}[\p{L}\p{N}+])?/) != nil
    }

    /// `max` + `default_claude_max_5x` becomes "Max 5x".
    private static func format(type: String?, tier: String?) -> String? {
        guard let type, !type.isEmpty else { return nil }
        var name = type.prefix(1).uppercased() + type.dropFirst()
        if let multiplier = tier?.split(separator: "_").last,
           multiplier.count > 1,
           multiplier.hasSuffix("x"),
           multiplier.dropLast().allSatisfy(\.isNumber) {
            name += " \(multiplier)"
        }
        return name
    }
}
