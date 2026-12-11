#if DEBUG
import AppKit
import SwiftUI

/// Renders every redesigned surface to PNG, in light and dark, for review.
/// Run: Boothtag.app/Contents/MacOS/Boothtag --snapshots <dir>
/// SwiftUI text renders in zh-Hant; set SNAPSHOT_LOCALE (for example `en`) to change it.
@MainActor
enum SnapshotRenderer {
    private static let locale = Locale(identifier: ProcessInfo.processInfo.environment["SNAPSHOT_LOCALE"] ?? "zh-Hant")

    static func renderAll(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let app = makeModel()
        // Snapshots share the real app's defaults: restore what we touch.
        let savedPin = UserDefaults.standard.object(forKey: SwitcherModel.pinPreviousKey)
        defer { UserDefaults.standard.set(savedPin, forKey: SwitcherModel.pinPreviousKey) }

        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            // Quick Switcher, idle and filtered.
            let switcher = SwitcherModel(app: app)
            UserDefaults.standard.set(true, forKey: SwitcherModel.pinPreviousKey)
            switcher.reset()
            render(backdrop(SwitcherView(model: switcher), wallpaper: true), "switcher-\(suffix)", appearance, dir)
            let filtered = SwitcherModel(app: app)
            filtered.reset()
            filtered.query = "co"
            render(backdrop(SwitcherView(model: filtered), wallpaper: true), "switcher-filtered-\(suffix)", appearance, dir)
            let empty = SwitcherModel(app: app)
            empty.listHeight = 120
            empty.query = "zzz"
            render(backdrop(SwitcherView(model: empty), wallpaper: true), "switcher-empty-\(suffix)", appearance, dir)

            // Settings › Spaces with a customized Space selected, and General.
            let nav = SettingsNavigation()
            nav.selectedSpaceKey = "u2"
            render(SettingsRootView(app: app, navigation: nav, openSetupGuide: {}).background(Color(nsColor: .windowBackgroundColor)), "settings-spaces-\(suffix)", appearance, dir)
            nav.tab = .general
            render(SettingsRootView(app: app, navigation: nav, openSetupGuide: {}).background(Color(nsColor: .windowBackgroundColor)), "settings-general-\(suffix)", appearance, dir)

            // Setup guide: partly done, and all done.
            let partial = SystemStatus(canPostEvents: true, autoRearrangeOff: false, desktopCount: 5, desktopsWithShortcut: 0, stepShortcutsOn: true)
            render(OnboardingContent(status: partial, triedJumpBack: false, done: {}).background(Color(nsColor: .windowBackgroundColor)), "setup-partial-\(suffix)", appearance, dir)
            let complete = SystemStatus(canPostEvents: true, autoRearrangeOff: true, desktopCount: 5, desktopsWithShortcut: 5, stepShortcutsOn: true)
            render(OnboardingContent(status: complete, triedJumpBack: true, done: {}).background(Color(nsColor: .windowBackgroundColor)), "setup-done-\(suffix)", appearance, dir)

            // Menu bar marks next to their names.
            render(menuBarStrip(app), "menubar-\(suffix)", appearance, dir)
        }

        // Mission Control labels exactly as the overlay builds them, for compositing onto
        // real screenshots. Native label here: "Desktop 3", 68 pt wide in the bar.
        let native = CGRect(x: 0, y: 0, width: 68, height: 24)
        let thumb = CGRect(x: 0, y: 0, width: 215, height: 90)
        let samples: [(String, String, SpaceIcon?, Int?)] = [
            ("plain", "test3", nil, nil), ("blue", "Code", .symbol("terminal"), 5),
            ("orange", "Client A", nil, 1), ("yellow", "Notes", .symbol("pencil"), 2),
        ]
        for (placementName, placement, frame) in [("bar", MissionControlLabelView.Placement.bar, native), ("thumb", .underThumbnail, thumb)] {
            for isCurrent in [false, true] {
                let width = MissionControlOverlay.minWidth(placement: placement, isCurrent: isCurrent, nativeTitle: "Desktop 3", nativeFrame: frame)
                for (tag, name, icon, colorIndex) in samples {
                    let view = MissionControlLabelView(name: name, icon: icon, colors: .init(colorIndex: colorIndex, isCurrent: isCurrent),
                                                       placement: placement, isCurrent: isCurrent, minWidth: width)
                    render(view, "mc-\(placementName)-\(isCurrent ? "current-" : "")\(tag)", .darkAqua, dir)
                }
            }
        }
        NSLog("Boothtag: snapshots written to \(dir.path)")
    }

    private static func makeModel() -> AppModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("boothtag-snapshot-\(UUID().uuidString).json")
        let store = SpaceStore(fileURL: url)
        let app = AppModel(store: store)
        let layout = SpaceLayout.parse([
            ["Display Identifier": "A", "Current Space": ["ManagedSpaceID": NSNumber(value: 2)], "Spaces": (1...4).map(raw)],
            ["Display Identifier": "B", "Current Space": ["ManagedSpaceID": NSNumber(value: 5)], "Spaces": [raw(5)]],
        ], activeSpaceID: 2)
        app.setLayoutForSnapshot(layout, previous: 3)
        let spaces = layout.allSpaces
        store.update(spaces[0]) { $0.name = "Mail"; $0.icon = .symbol("envelope") }
        store.update(spaces[1]) { $0.name = "Code"; $0.icon = .symbol("terminal"); $0.colorIndex = 5 }
        store.update(spaces[2]) { $0.name = "寫作"; $0.icon = .emoji("✍️") }
        store.update(spaces[3]) { $0.name = "Client A"; $0.colorIndex = 1 }
        return app
    }

    private static func raw(_ id: Int) -> [String: Any] {
        ["ManagedSpaceID": NSNumber(value: id), "uuid": "u\(id)", "type": NSNumber(value: 0)]
    }

    private static func backdrop<V: View>(_ view: V, wallpaper: Bool) -> some View {
        view.padding(40).background(
            LinearGradient(colors: [Color(red: 0.36, green: 0.45, blue: 0.62), Color(red: 0.62, green: 0.52, blue: 0.58)], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private static func menuBarStrip(_ app: AppModel) -> some View {
        HStack(spacing: 24) {
            ForEach(app.layout.allSpaces) { space in
                HStack(spacing: 4) {
                    if let image = MarkRenderer.image(icon: app.icon(space), colorIndex: app.colorIndex(space)) {
                        Image(nsImage: image).renderingMode(image.isTemplate ? .template : .original)
                    }
                    Text(app.displayName(space)).font(.system(size: 13))
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 30)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private static func render<V: View>(_ view: V, _ name: String, _ appearance: NSAppearance.Name, _ dir: URL) {
        let hosting = NSHostingView(rootView: view.environment(\.locale, locale))
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 10, height: 10), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        let size = hosting.fittingSize
        window.setContentSize(size)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
        window.close()
    }
}
#endif
