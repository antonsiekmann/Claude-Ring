import Carbon.HIToolbox
import Foundation
import Observation
import OSLog

/// The combinations offered for the global shortcut: a small, fixed choice
/// that macOS and common apps leave free. ⌃⌥ with a letter belongs to window
/// managers like Rectangle, ⌃⌥Space to the input sources, ⌥⌘U to "View
/// Source" in browsers.
enum HotKeyCombination: String, CaseIterable, Identifiable, Sendable {
    case controlOptionCommandC
    case controlOptionCommandU
    case controlOptionCommandSpace

    var id: String { rawValue }

    /// Like menus show it, e.g. "⌃⌥⌘C".
    var title: String {
        switch self {
        case .controlOptionCommandC: "⌃⌥⌘C"
        case .controlOptionCommandU: "⌃⌥⌘U"
        case .controlOptionCommandSpace: String(localized: "⌃⌥⌘ Leertaste")
        }
    }

    /// The key's position (kVK_…); C and U sit in the same place on German
    /// and US keyboards.
    var keyCode: UInt32 {
        switch self {
        case .controlOptionCommandC: UInt32(kVK_ANSI_C)
        case .controlOptionCommandU: UInt32(kVK_ANSI_U)
        case .controlOptionCommandSpace: UInt32(kVK_Space)
        }
    }

    var carbonModifiers: UInt32 {
        UInt32(controlKey | optionKey | cmdKey)
    }
}

/// Opens and closes the popover from any app. Registered with Carbon's
/// `RegisterEventHotKey`, which needs no accessibility permission: macOS
/// hands the app this one combination and no other keystrokes.
@MainActor
@Observable
final class GlobalHotKey {
    enum Status: Equatable, Sendable {
        case off
        case active(HotKeyCombination)
        /// Another app registered the combination first.
        case taken(HotKeyCombination)
        /// Registered, but macOS uses the combination itself and gets it first.
        case reservedBySystem(HotKeyCombination)
        case failed(HotKeyCombination)
    }

    private(set) var status: Status = .off
    /// Runs whenever the combination is pressed.
    @ObservationIgnored var onPress: @MainActor () -> Void = {}

    @ObservationIgnored private let registrar: any HotKeyRegistrar
    @ObservationIgnored private let isReservedBySystem: @MainActor (HotKeyCombination) -> Bool
    @ObservationIgnored private var registration: (combination: HotKeyCombination, token: UInt32)?
    @ObservationIgnored private let logger = Logger(subsystem: "eu.siekmann.ClaudeRing", category: "hotkey")

    init(
        registrar: any HotKeyRegistrar = CarbonHotKeyRegistrar.shared,
        isReservedBySystem: @escaping @MainActor (HotKeyCombination) -> Bool = { SystemHotKeys.isReserved($0) }
    ) {
        self.registrar = registrar
        self.isReservedBySystem = isReservedBySystem
    }

    /// Registers the combination, or none for nil, and lets go of the one
    /// registered before.
    func update(_ combination: HotKeyCombination?) {
        if let registration {
            guard registration.combination != combination else { return }
            registrar.unregister(registration.token)
            self.registration = nil
        }
        guard let combination else {
            status = .off
            return
        }
        switch registrar.register(combination, onPress: { [weak self] in self?.onPress() }) {
        case .success(let token):
            registration = (combination, token)
            status = isReservedBySystem(combination) ? .reservedBySystem(combination) : .active(combination)
        case .failure(let error):
            status = error == .taken ? .taken(combination) : .failed(combination)
            logger.error("Could not register \(combination.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    /// Tries a failed combination again, for when the other app has quit.
    func retry() {
        switch status {
        case .taken(let combination), .failed(let combination): update(combination)
        case .off, .active, .reservedBySystem: break
        }
    }
}

enum HotKeyRegistrationError: Error, Equatable {
    /// Another app has registered the combination.
    case taken
    case failed(OSStatus)
}

/// Registers global key combinations: Carbon in the app, a stand-in in tests.
@MainActor
protocol HotKeyRegistrar: AnyObject {
    /// Returns a token for `unregister`.
    func register(_ combination: HotKeyCombination, onPress: @escaping @MainActor () -> Void) -> Result<UInt32, HotKeyRegistrationError>
    func unregister(_ token: UInt32)
}

/// The Carbon side. The app's event target and the one handler on it exist
/// once per process, hence a single instance.
@MainActor
final class CarbonHotKeyRegistrar: HotKeyRegistrar {
    static let shared = CarbonHotKeyRegistrar()

    /// "CLRG", tells the app's hot keys apart from any others.
    private nonisolated static let signature: OSType = 0x434C_5247

    private var hotKeys: [UInt32: (ref: EventHotKeyRef, onPress: @MainActor () -> Void)] = [:]
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?

    private init() {}

    func register(_ combination: HotKeyCombination, onPress: @escaping @MainActor () -> Void) -> Result<UInt32, HotKeyRegistrationError> {
        if handler == nil {
            let status = installHandler()
            guard status == noErr else { return .failure(.failed(status)) }
        }
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        // Exclusive, so that it fails while another app has the combination
        // instead of both reacting to it.
        let status = RegisterEventHotKey(
            combination.keyCode, combination.carbonModifiers, EventHotKeyID(signature: Self.signature, id: id),
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref
        )
        guard status == noErr, let ref else {
            return .failure(status == OSStatus(eventHotKeyExistsErr) ? .taken : .failed(status))
        }
        hotKeys[id] = (ref, onPress)
        return .success(id)
    }

    func unregister(_ token: UInt32) {
        guard let hotKey = hotKeys.removeValue(forKey: token) else { return }
        UnregisterEventHotKey(hotKey.ref)
    }

    private func installHandler() -> OSStatus {
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
            )
            guard status == noErr, hotKeyID.signature == CarbonHotKeyRegistrar.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let id = hotKeyID.id
            // Carbon calls the handlers of the application target on the main thread.
            MainActor.assumeIsolated { CarbonHotKeyRegistrar.shared.pressed(id) }
            return noErr
        }, 1, &pressed, nil, &handler)
    }

    private func pressed(_ id: UInt32) {
        hotKeys[id]?.onPress()
    }
}

/// The shortcuts macOS itself uses (System Settings ▸ Keyboard ▸ Keyboard
/// Shortcuts). They reach the system before any app.
enum SystemHotKeys {
    static func isReserved(_ combination: HotKeyCombination) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let entries = list?.takeRetainedValue() as? [[String: Any]]
        else { return false }
        return isReserved(combination, in: entries)
    }

    /// Fn makes another shortcut; caps lock and the like don't count.
    private static let relevantModifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey) | UInt32(1 << kEventKeyModifierFnBit)

    static func isReserved(_ combination: HotKeyCombination, in entries: [[String: Any]]) -> Bool {
        entries.contains { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = entry[kHISymbolicHotKeyCode as String] as? Int,
                  let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int
            else { return false }
            return UInt32(truncatingIfNeeded: code) == combination.keyCode
                && UInt32(truncatingIfNeeded: modifiers) & relevantModifiers == combination.carbonModifiers
        }
    }
}
