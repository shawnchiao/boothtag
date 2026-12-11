import AppKit

/// The macOS settings Boothtag depends on.
struct SystemStatus: Equatable {
    var canPostEvents: Bool
    var autoRearrangeOff: Bool
    var desktopCount: Int
    var desktopsWithShortcut: Int
    var stepShortcutsOn: Bool

    var allDesktopShortcutsOn: Bool { desktopsWithShortcut >= min(desktopCount, SymbolicHotkeys.maxDesktopShortcut) }

    @MainActor
    static func current(layout: SpaceLayout) -> SystemStatus {
        let hotkeys = SymbolicHotkeys.load()
        let desktops = layout.allSpaces.compactMap(\.desktopNumber)
        return SystemStatus(
            canPostEvents: SpaceSwitcher.canPostEvents,
            autoRearrangeOff: !dockAutoRearrange(),
            desktopCount: desktops.count,
            desktopsWithShortcut: desktops.filter { hotkeys.desktop($0) != nil }.count,
            stepShortcutsOn: hotkeys.moveLeft != nil && hotkeys.moveRight != nil
        )
    }

    /// "Automatically rearrange Spaces based on most recent use" (on by default).
    private static func dockAutoRearrange() -> Bool {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue("mru-spaces" as CFString, domain) as? Bool) ?? true
    }
}

enum SystemSettingsLink {
    static let accessibility = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    static let desktopAndDock = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension")!
    static let keyboardShortcuts = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!

    static func open(_ url: URL) { NSWorkspace.shared.open(url) }
}

/// Brings one of Boothtag's windows in front of other apps.
///
/// Boothtag is a menu bar app that is normally not the active app. macOS declines a
/// plain `NSApp.activate()` from an inactive app unless the user just clicked something
/// of ours, so a window opened from a keyboard shortcut would appear behind the
/// frontmost app. Activating over other apps and ordering front regardless avoids that.
@MainActor
enum Foreground {
    /// The app the user was in before Boothtag came forward.
    private static var previousApp: NSRunningApplication?

    static func show(_ window: NSWindow) {
        // A window otherwise stays on the Space where it was first shown, and macOS
        // switches to that Space when the app comes forward. Bring the window to the
        // user instead: to the current Space, on the screen they are using.
        window.collectionBehavior.insert(.moveToActiveSpace)
        if let screen = currentScreen(), window.screen != screen {
            let area = screen.visibleFrame
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
        }
        activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// The screen under the pointer.
    static func currentScreen() -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    static func activate() {
        if let front = NSWorkspace.shared.frontmostApplication, front != .current {
            previousApp = front
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Call after one of Boothtag's windows closes. When none is left, hands keyboard
    /// focus back to the app the user came from; a menu bar app with no window would
    /// otherwise stay active and swallow the keyboard.
    static func windowDidClose() {
        let hasWindow = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
        guard !hasWindow, NSApp.isActive, let previousApp, !previousApp.isTerminated else { return }
        previousApp.activate()
        self.previousApp = nil
    }
}
