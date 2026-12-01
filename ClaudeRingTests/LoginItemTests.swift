import Foundation
import ServiceManagement
import Testing
@testable import ClaudeRing

/// The login item across updates: every release has a new signature, and
/// macOS doesn't count the old registration for the new copy.
@MainActor
struct LoginItemUpdateTests {
    private let store = TestDefaults()

    /// A login item service that is on once registered.
    private final class FakeService {
        var status: SMAppService.Status
        var registrations = 0
        init(_ status: SMAppService.Status) { self.status = status }
    }

    private func make(
        _ service: FakeService, build: String = "1.3.0 (31)", previousVersion: AppVersion? = nil,
        center: NotificationCenter = NotificationCenter()
    ) -> LaunchAtLogin {
        LaunchAtLogin(
            readStatus: { service.status },
            register: { service.registrations += 1; service.status = .enabled },
            unregister: { service.status = .notRegistered },
            isAvailable: true,
            defaults: store.defaults,
            build: build,
            previousVersion: previousVersion,
            notificationCenter: center
        )
    }

    private func remember(wanted: Bool?, build: String?) {
        store.defaults.set(wanted, forKey: "launchAtLoginWanted")
        store.defaults.set(build, forKey: "launchAtLoginBuild")
    }

    @Test func `Registers the new copy again after an update`() {
        remember(wanted: true, build: "1.2.5 (30)")
        let service = FakeService(.notRegistered)

        let launchAtLogin = make(service)

        #expect(launchAtLogin.isEnabled)
        #expect(service.registrations == 1)
        #expect(store.defaults.string(forKey: "launchAtLoginBuild") == "1.3.0 (31)")
    }

    @Test func `Leaves the item off when it was switched off`() {
        remember(wanted: false, build: "1.2.5 (30)")
        let service = FakeService(.notRegistered)

        let launchAtLogin = make(service)

        #expect(!launchAtLogin.isEnabled)
        #expect(service.registrations == 0)
    }

    @Test func `Takes an item switched off in System Settings as switched off`() {
        remember(wanted: true, build: "1.3.0 (31)")
        let service = FakeService(.notRegistered)

        let launchAtLogin = make(service)

        #expect(!launchAtLogin.isEnabled)
        #expect(service.registrations == 0)
        #expect(store.defaults.object(forKey: "launchAtLoginWanted") as? Bool == false)

        // And after the next update it stays off.
        let updated = make(service, build: "1.2.7 (32)")
        #expect(!updated.isEnabled)
        #expect(service.registrations == 0)
    }

    /// Switched off in System Settings, and back only to the popover, which
    /// doesn't activate the app, before installing an update from it.
    @Test func `Keeps an item switched off in System Settings off after an update from the popover`() {
        remember(wanted: true, build: "1.3.0 (31)")
        let service = FakeService(.enabled)
        let center = NotificationCenter()
        let launchAtLogin = make(service, center: center)
        #expect(launchAtLogin.isEnabled)

        service.status = .notRegistered
        center.post(name: AppActivation.popoverWillShowNotification, object: nil)
        let updated = make(service, build: "1.3.1 (32)")

        #expect(!updated.isEnabled)
        #expect(service.registrations == 0)
    }

    @Test func `Stops asking once the item is switched on in System Settings and the popover opens`() {
        let service = FakeService(.notRegistered)
        let center = NotificationCenter()
        let launchAtLogin = make(service, previousVersion: AppVersion("1.2.5"), center: center)
        #expect(launchAtLogin.asksAfterUpdate)

        service.status = .enabled
        center.post(name: AppActivation.popoverWillShowNotification, object: nil)

        #expect(!launchAtLogin.asksAfterUpdate)
    }

    @Test func `Remembers the switch flipped in the app`() {
        let service = FakeService(.notRegistered)
        remember(wanted: false, build: "1.3.0 (31)")
        let launchAtLogin = make(service)

        launchAtLogin.setEnabled(true)
        #expect(store.defaults.object(forKey: "launchAtLoginWanted") as? Bool == true)

        let updated = make(FakeService(.notRegistered), build: "1.2.7 (32)")
        #expect(updated.isEnabled)

        updated.setEnabled(false)
        #expect(store.defaults.object(forKey: "launchAtLoginWanted") as? Bool == false)
    }

    @Test func `Asks once after an update from a version that didn't remember`() {
        let service = FakeService(.notRegistered)
        let launchAtLogin = make(service, previousVersion: AppVersion("1.2.5"))
        #expect(launchAtLogin.asksAfterUpdate)
        #expect(service.registrations == 0)

        // Still asks at the next launch, until answered.
        #expect(make(service).asksAfterUpdate)

        launchAtLogin.setEnabled(true)
        #expect(!launchAtLogin.asksAfterUpdate)
        #expect(!make(service).asksAfterUpdate)
    }

    @Test func `Stops asking after Nein danke`() {
        let launchAtLogin = make(FakeService(.notRegistered), previousVersion: AppVersion("1.2.5"))

        launchAtLogin.declineAfterUpdate()

        #expect(!launchAtLogin.asksAfterUpdate)
        #expect(!make(FakeService(.notRegistered), build: "1.2.7 (32)").asksAfterUpdate)
        #expect(store.defaults.object(forKey: "launchAtLoginWanted") as? Bool == false)
    }

    @Test func `Doesn't ask a fresh install or a copy that is still on`() {
        #expect(!make(FakeService(.notRegistered)).asksAfterUpdate)
        #expect(!make(FakeService(.enabled), previousVersion: AppVersion("1.2.5")).asksAfterUpdate)
        #expect(!make(FakeService(.notRegistered), previousVersion: AppVersion("1.3.0")).asksAfterUpdate)
    }

    @Test func `Keeps nothing for a copy outside Applications`() {
        let service = FakeService(.notRegistered)
        let launchAtLogin = LaunchAtLogin(
            readStatus: { service.status }, register: { service.status = .enabled }, unregister: {},
            isAvailable: false, defaults: store.defaults, build: "1.0.0 (1)", previousVersion: AppVersion("1.2.5"),
            notificationCenter: NotificationCenter()
        )

        launchAtLogin.setEnabled(true)

        #expect(store.defaults.object(forKey: "launchAtLoginWanted") == nil)
        #expect(!launchAtLogin.asksAfterUpdate)
    }
}
