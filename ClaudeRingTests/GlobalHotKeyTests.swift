import Carbon.HIToolbox
import Foundation
import Testing
@testable import ClaudeRing

/// Stands in for Carbon: combinations can be taken by "another app", and
/// pressing one runs what was registered for it.
@MainActor
final class StubHotKeyRegistrar: HotKeyRegistrar {
    var taken: Set<HotKeyCombination> = []
    var failing: Set<HotKeyCombination> = []
    private(set) var registered: [UInt32: (combination: HotKeyCombination, onPress: @MainActor () -> Void)] = [:]
    private var nextToken: UInt32 = 1

    var registeredCombinations: [HotKeyCombination] {
        registered.values.map(\.combination)
    }

    func register(_ combination: HotKeyCombination, onPress: @escaping @MainActor () -> Void) -> Result<UInt32, HotKeyRegistrationError> {
        if taken.contains(combination) { return .failure(.taken) }
        if failing.contains(combination) { return .failure(.failed(OSStatus(paramErr))) }
        let token = nextToken
        nextToken += 1
        registered[token] = (combination, onPress)
        return .success(token)
    }

    func unregister(_ token: UInt32) {
        registered[token] = nil
    }

    func press(_ combination: HotKeyCombination) {
        for entry in registered.values where entry.combination == combination {
            entry.onPress()
        }
    }
}

@MainActor
struct GlobalHotKeyTests {
    private let registrar = StubHotKeyRegistrar()

    private func hotKey(reservedBySystem: Set<HotKeyCombination> = []) -> GlobalHotKey {
        GlobalHotKey(registrar: registrar, isReservedBySystem: { reservedBySystem.contains($0) })
    }

    @Test func `Registers the chosen combination and toggles on every press`() {
        let hotKey = hotKey()
        var presses = 0
        hotKey.onPress = { presses += 1 }

        hotKey.update(.controlOptionCommandC)
        registrar.press(.controlOptionCommandC)
        registrar.press(.controlOptionCommandC)

        #expect(hotKey.status == .active(.controlOptionCommandC))
        #expect(registrar.registeredCombinations == [.controlOptionCommandC])
        #expect(presses == 2)
    }

    @Test func `Lets go of the old combination for a new one, and of every one when off`() {
        let hotKey = hotKey()
        hotKey.update(.controlOptionCommandC)
        hotKey.update(.controlOptionCommandSpace)

        #expect(registrar.registeredCombinations == [.controlOptionCommandSpace])
        #expect(hotKey.status == .active(.controlOptionCommandSpace))

        hotKey.update(nil)

        #expect(registrar.registered.isEmpty)
        #expect(hotKey.status == .off)
    }

    @Test func `Keeps a registration that didn't change`() {
        let hotKey = hotKey()
        hotKey.update(.controlOptionCommandU)
        let token = registrar.registered.keys.first

        hotKey.update(.controlOptionCommandU)

        #expect(registrar.registered.keys.first == token)
        #expect(registrar.registered.count == 1)
    }

    @Test func `Reports a combination another app has and tries it again later`() {
        registrar.taken = [.controlOptionCommandC]
        let hotKey = hotKey()

        hotKey.update(.controlOptionCommandC)
        #expect(hotKey.status == .taken(.controlOptionCommandC))
        #expect(registrar.registered.isEmpty)

        // The other app has quit meanwhile.
        registrar.taken = []
        hotKey.retry()
        #expect(hotKey.status == .active(.controlOptionCommandC))
    }

    @Test func `Reports other failures apart from a taken combination`() {
        registrar.failing = [.controlOptionCommandU]
        let hotKey = hotKey()

        hotKey.update(.controlOptionCommandU)

        #expect(hotKey.status == .failed(.controlOptionCommandU))
    }

    @Test func `Notes a combination that macOS uses itself`() {
        let hotKey = hotKey(reservedBySystem: [.controlOptionCommandSpace])

        hotKey.update(.controlOptionCommandSpace)

        // Registered anyway, so it works once the system shortcut is off.
        #expect(hotKey.status == .reservedBySystem(.controlOptionCommandSpace))
        #expect(registrar.registeredCombinations == [.controlOptionCommandSpace])
    }

    @Test func `Leaves a working registration alone when asked to try again`() {
        let hotKey = hotKey()
        hotKey.update(.controlOptionCommandC)
        let token = registrar.registered.keys.first

        hotKey.retry()

        #expect(registrar.registered.keys.first == token)
    }

    /// The real Carbon calls, with a combination registered for a moment.
    @Test func `Registers with Carbon and refuses the same combination twice`() {
        let registrar = CarbonHotKeyRegistrar.shared
        switch registrar.register(.controlOptionCommandU, onPress: {}) {
        case .success(let token):
            defer { registrar.unregister(token) }
            #expect(registrar.register(.controlOptionCommandU, onPress: {}) == .failure(.taken))
        case .failure(let error):
            // Only another app holding the combination may get in the way.
            #expect(error == .taken)
        }
    }

    @Test func `Uses the key positions of C, U and Space with Control, Option and Command`() {
        #expect(HotKeyCombination.controlOptionCommandC.keyCode == UInt32(kVK_ANSI_C))
        #expect(HotKeyCombination.controlOptionCommandU.keyCode == UInt32(kVK_ANSI_U))
        #expect(HotKeyCombination.controlOptionCommandSpace.keyCode == UInt32(kVK_Space))
        #expect(HotKeyCombination.allCases.allSatisfy { $0.carbonModifiers == 0x1900 })
        #expect(HotKeyCombination.controlOptionCommandC.title == "⌃⌥⌘C")
        #expect(HotKeyCombination.controlOptionCommandSpace.title == "⌃⌥⌘ Leertaste")
    }
}

struct SystemHotKeysTests {
    private func entry(code: Int, modifiers: Int, enabled: Bool = true) -> [String: Any] {
        [
            kHISymbolicHotKeyCode as String: code,
            kHISymbolicHotKeyModifiers as String: modifiers,
            kHISymbolicHotKeyEnabled as String: enabled,
        ]
    }

    @Test func `Finds a combination among the enabled system shortcuts`() {
        // ⌃⌥Space selects the next input source by default.
        let entries = [entry(code: kVK_Space, modifiers: controlKey | optionKey), entry(code: kVK_ANSI_C, modifiers: 0x1900)]

        #expect(SystemHotKeys.isReserved(.controlOptionCommandC, in: entries))
        #expect(!SystemHotKeys.isReserved(.controlOptionCommandSpace, in: entries))
        #expect(!SystemHotKeys.isReserved(.controlOptionCommandU, in: entries))
    }

    @Test func `Ignores switched-off shortcuts and those with Fn or Shift`() {
        let entries = [
            entry(code: kVK_ANSI_C, modifiers: 0x1900, enabled: false),
            entry(code: kVK_ANSI_U, modifiers: 0x1900 | (1 << kEventKeyModifierFnBit)),
            entry(code: kVK_Space, modifiers: 0x1900 | shiftKey),
        ]

        #expect(!HotKeyCombination.allCases.contains { SystemHotKeys.isReserved($0, in: entries) })
    }

    @Test func `Ignores Caps Lock in a system shortcut`() {
        #expect(SystemHotKeys.isReserved(.controlOptionCommandU, in: [entry(code: kVK_ANSI_U, modifiers: 0x1900 | alphaLock)]))
    }
}

@MainActor
struct HotKeySettingsTests {
    private let store = TestDefaults()

    @Test func `Starts switched off with ⌃⌥⌘C and remembers the choice`() {
        let settings = AppSettings(defaults: store.defaults)
        #expect(!settings.opensWithHotKey)
        #expect(settings.hotKey == .controlOptionCommandC)

        settings.opensWithHotKey = true
        settings.hotKey = .controlOptionCommandSpace
        let reopened = AppSettings(defaults: store.defaults)

        #expect(reopened.opensWithHotKey)
        #expect(reopened.hotKey == .controlOptionCommandSpace)
    }

    @Test func `Falls back to ⌃⌥⌘C for a combination it doesn't know`() {
        store.defaults.set("hyperKey", forKey: "hotKey")
        #expect(AppSettings(defaults: store.defaults).hotKey == .controlOptionCommandC)
    }
}
