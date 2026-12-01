import AppKit

/// The app appears in the Dock and the app switcher only while one of its
/// windows is open; otherwise it lives in the menu bar alone.
@MainActor
enum AppActivation {
    static func windowWillShow() {
        NSApp.setActivationPolicy(.regular)
    }

    /// Call from `windowWillClose`. Another open window, such as the settings
    /// next to the welcome window, keeps the app in the Dock.
    static func windowWillClose(_ closing: NSWindow?) {
        let othersOpen = NSApp.windows.contains { window in
            window !== closing && window.isVisible && window.styleMask.contains(.titled)
        }
        if !othersOpen {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    /// Posted as the popover opens at the icon. It takes the keyboard without
    /// activating the app, so `NSApplication.didBecomeActiveNotification`
    /// doesn't come for it.
    static let popoverWillShowNotification = Notification.Name("ClaudeRingPopoverWillShow")

    /// When people come back to the app, which reads again what they may have
    /// changed in System Settings meanwhile: it became active, or its popover
    /// opened.
    static let comebackNotifications = [NSApplication.didBecomeActiveNotification, popoverWillShowNotification]
}
