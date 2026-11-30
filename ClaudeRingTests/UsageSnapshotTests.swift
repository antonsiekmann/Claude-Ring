import Foundation
import Testing
@testable import ClaudeRing

struct UsageSnapshotTests {
    private let credentials = ClaudeCredentials.OAuth(
        accessToken: "token",
        expiresAt: nil,
        subscriptionType: "max",
        rateLimitTier: "default_claude_max_5x"
    )

    private func decode(_ json: String) throws -> UsageResponse {
        try UsageAPIClient.makeDecoder().decode(UsageResponse.self, from: Data(json.utf8))
    }

    @Test func `Prefers the detailed limits array over the legacy windows`() throws {
        let response = try decode("""
        {
          "five_hour": { "utilization": 10, "resets_at": "2026-10-08T18:00:00Z" },
          "seven_day": { "utilization": 20, "resets_at": "2026-10-12T09:00:00Z" },
          "limits": [
            { "kind": "session", "percent": 42.4, "resets_at": "2026-10-08T18:00:00.123Z" },
            { "kind": "weekly_all", "percent": 64, "resets_at": "2026-10-12T09:00:00Z" },
            { "kind": "weekly_scoped", "percent": 91, "resets_at": "2026-10-12T09:00:00Z",
              "scope": { "model": { "id": "fable", "display_name": "Fable" } } }
          ]
        }
        """)
        let snapshot = UsageSnapshot(response: response, credentials: credentials)

        let session = try #require(snapshot.session)
        #expect(session.usedPercent == 42.4)
        #expect(session.resetsAt != nil)
        #expect(snapshot.weekly?.usedPercent == 64)
        #expect(snapshot.scopedWeekly.map(\.title) == ["Woche (Fable)"])
        #expect(snapshot.primary?.id == "session")
    }

    @Test func `Falls back to the legacy windows without a limits array`() throws {
        let response = try decode("""
        { "five_hour": { "utilization": 12.5, "resets_at": "2026-10-08T18:00:00Z" },
          "seven_day": { "utilization": 30 } }
        """)
        let snapshot = UsageSnapshot(response: response, credentials: credentials)

        #expect(snapshot.session?.usedPercent == 12.5)
        #expect(snapshot.weekly?.usedPercent == 30)
        #expect(snapshot.weekly?.resetsAt == nil)
        #expect(snapshot.scopedWeekly.isEmpty)
    }

    @Test func `Clamps percentages and derives the remaining share`() throws {
        let response = try decode("""
        { "limits": [ { "kind": "session", "percent": 130 }, { "kind": "weekly_all", "percent": -5 } ] }
        """)
        let snapshot = UsageSnapshot(response: response, credentials: credentials)

        #expect(snapshot.session?.usedPercent == 100)
        #expect(snapshot.session?.remainingPercent == 0)
        #expect(snapshot.weekly?.usedPercent == 0)
        #expect(snapshot.weekly?.remainingPercent == 100)
    }

    @Test func `Drops breakdown rows without usage`() throws {
        let response = try decode("""
        { "seven_day_breakdown": { "rows": [
            { "key": "claude_code", "display_name": "Claude Code", "percent": 40 },
            { "key": "chat", "display_name": "Chats", "percent": 0 }
        ] } }
        """)
        let snapshot = UsageSnapshot(response: response, credentials: credentials)

        #expect(snapshot.breakdown.map(\.key) == ["claude_code"])
    }

    @Test func `Skips entries it can't read instead of losing all data`() throws {
        let response = try decode("""
        {
          "limits": [
            { "kind": "session", "percent": 21, "resets_at": "2026-10-08T18:00:00Z" },
            { "group": "something_new", "percent": 5 },
            { "kind": "weekly_all", "percent": 64, "resets_at": "2026-10-12T09:00:00Z" }
          ],
          "seven_day_breakdown": {
            "as_of": 1760000000,
            "rows": [
              { "key": "claude_code", "display_name": "Claude Code", "percent": 40 },
              { "key": "other", "display_name": null, "percent": 2 },
              "unexpected"
            ]
          }
        }
        """)
        let snapshot = UsageSnapshot(response: response, credentials: credentials)

        #expect(snapshot.session?.usedPercent == 21)
        #expect(snapshot.weekly?.usedPercent == 64)
        #expect(snapshot.breakdown.map(\.key) == ["claude_code"])
    }

    @Test func `Falls back to the legacy windows when the limits have an unknown shape`() throws {
        let response = try decode("""
        { "five_hour": { "utilization": 12.5 }, "seven_day": { "utilization": 30 },
          "limits": { "session": 1 }, "seven_day_breakdown": [] }
        """)
        let snapshot = UsageSnapshot(response: response, credentials: credentials)

        #expect(snapshot.session?.usedPercent == 12.5)
        #expect(snapshot.weekly?.usedPercent == 30)
        #expect(snapshot.breakdown.isEmpty)
    }

    @Test(arguments: [
        ("max", "default_claude_max_5x", "Max 5x"),
        ("pro", nil, "Pro"),
        ("max", "default_claude_max", "Max"),
        ("max", "default_x", "Max"),
    ] as [(String, String?, String)])
    func `Formats the plan name`(subscriptionType: String, tier: String?, expected: String) throws {
        let credentials = ClaudeCredentials.OAuth(
            accessToken: "token", expiresAt: nil, subscriptionType: subscriptionType, rateLimitTier: tier
        )
        let snapshot = UsageSnapshot(response: try decode("{}"), credentials: credentials)

        #expect(snapshot.planName == expected)
    }

    @Test func `Shows Anthropic's own plan name, as Claude Code does`() throws {
        // The keychain still holds the plan from sign-in, before the upgrade.
        let profile = ClaudeAccountProfile(
            planDisplayName: "Ultra", organizationType: "claude_max", rateLimitTier: "default_claude_max_20x"
        )
        let snapshot = UsageSnapshot(response: try decode("{}"), credentials: credentials, profile: profile)

        #expect(snapshot.planName == "Ultra")
    }

    @Test(arguments: [
        (nil, "claude_max", "default_claude_max_20x", "Max 20x"),
        (nil, "claude_ultra", nil, "Ultra"),
        (nil, "claude_pro", nil, "Pro"),
        ("", "claude_team", nil, "Team"),
        ("<b>Ultra</b>", "claude_max", "default_claude_max_20x", "Max 20x"),
        (String(repeating: "U", count: 41), "claude_max", nil, "Max"),
        ("Max 20x", "claude_max", "default_claude_max_20x", "Max 20x"),
        ("Pro+", "claude_pro", nil, "Pro+"),
        (nil, nil, nil, "Max 5x"),
        (nil, "", "default_claude_max_20x", "Max 5x"),
    ] as [(String?, String?, String?, String)])
    func `Prefers the account profile over the plan stored at sign-in`(
        displayName: String?, organizationType: String?, tier: String?, expected: String
    ) throws {
        let profile = ClaudeAccountProfile(planDisplayName: displayName, organizationType: organizationType, rateLimitTier: tier)
        let snapshot = UsageSnapshot(response: try decode("{}"), credentials: credentials, profile: profile)

        #expect(snapshot.planName == expected)
    }
}

struct ClaudeAccountProfileTests {
    private let folder = TemporaryFolder()

    @Test func `Reads the plan from Claude Code's state file`() throws {
        let json = """
        { "numStartups": 12, "projects": { "/Users/me/app": { "allowedTools": [] } },
          "oauthAccount": { "accountUuid": "u", "emailAddress": "someone@example.com",
            "organizationType": "claude_max", "organizationRateLimitTier": "default_claude_max_20x",
            "userRateLimitTier": null, "seatTier": null, "planDisplayName": "Ultra" } }
        """

        let profile = try ClaudeAccountProfile.decode(configData: Data(json.utf8))

        #expect(profile == ClaudeAccountProfile(
            planDisplayName: "Ultra", organizationType: "claude_max", rateLimitTier: "default_claude_max_20x", accountID: "u"
        ))
        #expect(profile?.identity == "u/-")
    }

    @Test func `Has no profile without a signed-in account`() throws {
        #expect(try ClaudeAccountProfile.decode(configData: Data(#"{ "numStartups": 1 }"#.utf8)) == nil)
        #expect(try ClaudeAccountProfile.decode(configData: Data(#"{ "oauthAccount": null }"#.utf8)) == nil)
        #expect(try ClaudeAccountProfile.decode(configData: Data(#"{ "oauthAccount": "x" }"#.utf8)) == nil)
    }

    @Test func `Skips fields of an unexpected type`() throws {
        let json = #"{ "oauthAccount": { "planDisplayName": 5, "organizationType": "claude_pro", "userRateLimitTier": "default_claude_pro" } }"#

        let profile = try ClaudeAccountProfile.decode(configData: Data(json.utf8))

        #expect(profile == ClaudeAccountProfile(planDisplayName: nil, organizationType: "claude_pro", rateLimitTier: "default_claude_pro"))
    }

    @Test func `Fails on a file that isn't JSON`() {
        #expect(throws: (any Error).self) { try ClaudeAccountProfile.decode(configData: Data("{ \"oauthAccount\": ".utf8)) }
        #expect(throws: (any Error).self) { try ClaudeAccountProfile.decode(configData: Data("[]".utf8)) }
    }

    @Test func `Reads the file and finds nothing when it is missing`() async throws {
        let file = folder.url.appending(path: ".claude.json")
        let reader = ClaudeConfigProfileReader(fileURL: file)

        #expect(try await reader.profile() == nil)

        try Data(#"{ "oauthAccount": { "organizationType": "claude_max", "planDisplayName": "Ultra" } }"#.utf8).write(to: file)
        #expect(try await reader.profile()?.planDisplayName == "Ultra")

        try Data("not json".utf8).write(to: file)
        await #expect(throws: (any Error).self) { try await reader.profile() }
    }
}
