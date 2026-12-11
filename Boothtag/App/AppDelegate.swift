import AppKit
import KeyboardShortcuts

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var statusItem: StatusItemController?
    private var switcher: SwitcherController?
    private var settings: SettingsWindowController?
    private var onboarding: OnboardingWindowController?
    private var missionControl: MissionControlOverlay?

    private var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isRunningTests else { return }
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--snapshots"), CommandLine.arguments.count > index + 1 {
            SnapshotRenderer.renderAll(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            NSApp.terminate(nil)
            return
        }
        #endif
        installMainMenu()

        let model = AppModel(store: SpaceStore())
        let switcher = SwitcherController(app: model)
        let settings = SettingsWindowController(app: model)
        let onboarding = OnboardingWindowController(app: model)
        let statusItem = StatusItemController(model: model)

        switcher.openEditor = { settings.show(spaceKey: $0) }
        settings.openSetupGuide = { onboarding.show() }
        statusItem.openSwitcher = { switcher.show() }
        statusItem.openSettings = { settings.show(spaceKey: $0) }
        statusItem.openSetupGuide = { onboarding.show() }
        model.onNeedsAccessibility = { onboarding.show() }

        KeyboardShortcuts.onKeyDown(for: .toggleSwitcher) { switcher.toggle() }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            // After the close has finished, so the closing window no longer counts as visible.
            DispatchQueue.main.async { MainActor.assumeIsolated { Foreground.windowDidClose() } }
        }
        #if DEBUG
        // Lets a script check that opening Settings from another Space does not change Space:
        // opens Settings here, moves one Space over, opens Settings again, then goes back.
        DistributedNotificationCenter.default().addObserver(forName: .init("io.github.shawnchiao.Boothtag.debug.editAcrossSpaces"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Boothtag/edit-across-spaces.txt")
                @MainActor func name(_ id: UInt64) -> String { model.layout.space(withID: id).map { model.displayName($0) } ?? "space \(id)" }
                func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated(work) }
                }
                model.refresh()
                guard let start = model.layout.activeSpace,
                      let other = model.layout.display(withID: start.displayID)?.spaces.first(where: { $0.id != start.id && !$0.isFullscreen }) else {
                    try? "need two desktops on the focused display\n".write(to: url, atomically: true, encoding: .utf8)
                    return
                }
                var log = "start on: \(name(start.id))\n"
                settings.show(spaceKey: start.key)
                after(0.6) {
                    model.jump(to: other)
                    after(1.5) {
                        let before = SkyLight.activeSpaceID()
                        log += "moved to: \(name(before)); now opening Settings (as edit does)\n"
                        settings.show(spaceKey: other.key)
                        after(1.5) {
                            let now = SkyLight.activeSpaceID()
                            log += "after opening: on \(name(now)), Settings on this Space: \(settings.debugIsOnActiveSpace)\n"
                            log += now == before ? "RESULT: stayed on the same Space\n" : "RESULT: SWITCHED Space\n"
                            settings.debugClose()
                            after(0.5) {
                                model.refresh()
                                if SkyLight.activeSpaceID() != start.id, let home = model.layout.space(withID: start.id) { model.jump(to: home) }
                                after(1.2) {
                                    log += "back on: \(name(SkyLight.activeSpaceID()))\n"
                                    try? log.write(to: url, atomically: true, encoding: .utf8)
                                }
                            }
                        }
                    }
                }
            }
        }
        // Lets a script run "edit" from the switcher and record whether Settings came to the front.
        DistributedNotificationCenter.default().addObserver(forName: .init("io.github.shawnchiao.Boothtag.debug.switcherEdit"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Boothtag/switcher-edit.txt")
                switcher.show()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    var log = "before edit: appActive=\(NSApp.isActive)\n"
                    switcher.debugEdit()
                    log += "t=0     \(settings.debugReport)\n"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        log += "t=0.6s  \(settings.debugReport)\n"
                        settings.debugClose()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            log += "after closing Settings: appActive=\(NSApp.isActive) frontApp=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")\n"
                            try? log.write(to: url, atomically: true, encoding: .utf8)
                        }
                    }
                }
            }
        }
        // Lets a script open the switcher and record where keyboard focus went.
        DistributedNotificationCenter.default().addObserver(forName: .init("io.github.shawnchiao.Boothtag.debug.switcherFocus"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Boothtag/switcher-focus.txt")
                var log = "before  appActive=\(NSApp.isActive)\n"
                switcher.show()
                log += "t=0      \(switcher.focusReport)\n"
                // Type "co" and press Down immediately, with no delay after opening.
                switcher.debugType("c", keyCode: 8)
                switcher.debugType("o", keyCode: 31)
                log += "typed co \(switcher.focusReport)\n"
                switcher.debugType("\u{7F}", keyCode: 51)
                switcher.debugType("\u{7F}", keyCode: 51)
                switcher.debugType("\u{F701}", keyCode: 125)
                log += "bksp+down \(switcher.focusReport)\n"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    switcher.debugType("\u{1B}", keyCode: 53)
                    log += "after esc \(switcher.focusReport)\n"
                    switcher.close()
                    try? log.write(to: url, atomically: true, encoding: .utf8)
                }
            }
        }
        #endif
        KeyboardShortcuts.onKeyUp(for: .jumpBack) { model.jumpBack() }

        self.model = model
        self.switcher = switcher
        self.settings = settings
        self.onboarding = onboarding
        self.statusItem = statusItem
        model.start()
        switcher.prepare()
        let missionControl = MissionControlOverlay(model: model)
        missionControl.start()
        self.missionControl = missionControl

        if !UserDefaults.standard.bool(forKey: OnboardingWindowController.completedKey) || !SpaceSwitcher.canPostEvents {
            onboarding.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings?.show()
        return false
    }

    /// Menu-bar-only apps have no visible main menu, but text fields still need
    /// its key equivalents (⌘C, ⌘V, ⌘A, ⌘Z, ⌘W).
    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "Quit Boothtag"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = window
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
