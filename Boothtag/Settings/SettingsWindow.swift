import AppKit
import SwiftUI

@MainActor
@Observable
final class SettingsNavigation {
    enum Tab: Hashable { case spaces, general }
    var tab: Tab = .spaces
    var selectedSpaceKey: String?
}

@MainActor
final class SettingsWindowController {
    private let app: AppModel
    private let navigation = SettingsNavigation()
    private var window: NSWindow?
    var openSetupGuide: (() -> Void)?

    init(app: AppModel) { self.app = app }

    func show(spaceKey: String? = nil) {
        if let spaceKey {
            navigation.tab = .spaces
            navigation.selectedSpaceKey = spaceKey
        } else if navigation.selectedSpaceKey == nil {
            navigation.selectedSpaceKey = app.layout.activeSpace?.key
        }
        let window = window ?? makeWindow()
        self.window = window
        Foreground.show(window)
    }

    #if DEBUG
    /// Whether the settings window really ended up in front, for diagnosing activation.
    var debugReport: String {
        guard let window else { return "no settings window" }
        let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        let normal = onScreen.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }
        let rank = normal.firstIndex { ($0[kCGWindowNumber as String] as? Int) == window.windowNumber }
        let front = normal.first.flatMap { $0[kCGWindowOwnerName as String] as? String } ?? "?"
        return "visible=\(window.isVisible) key=\(window.isKeyWindow) appActive=\(NSApp.isActive) zRank=\(rank.map(String.init) ?? "not on screen") of \(normal.count) frontWindowOwner=\(front) frontApp=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")"
    }

    func debugClose() { window?.close() }
    var debugIsOnActiveSpace: Bool { window?.isOnActiveSpace ?? false }
    #endif

    private func makeWindow() -> NSWindow {
        let root = SettingsRootView(app: app, navigation: navigation, openSetupGuide: { [weak self] in self?.openSetupGuide?() })
        let window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.title = String(localized: "Boothtag Settings")
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 720, height: 500))
        window.center()
        return window
    }
}

struct SettingsRootView: View {
    let app: AppModel
    @Bindable var navigation: SettingsNavigation
    let openSetupGuide: () -> Void

    var body: some View {
        TabView(selection: $navigation.tab) {
            SpacesSettingsView(app: app, navigation: navigation)
                .tabItem { Label("Spaces", systemImage: "square.grid.2x2") }
                .tag(SettingsNavigation.Tab.spaces)
            GeneralSettingsView(app: app, openSetupGuide: openSetupGuide)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsNavigation.Tab.general)
        }
        .frame(width: 720, height: 500)
    }
}
