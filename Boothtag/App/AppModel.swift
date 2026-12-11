import AppKit
import KeyboardShortcuts
import Observation

/// Live Space layout plus the user's settings, and the actions on them.
@MainActor
@Observable
final class AppModel {
    let store: SpaceStore
    private(set) var layout = SpaceLayout()
    private(set) var history = SpaceHistory()
    /// Set when "jump back" fires, so the setup guide can confirm it works.
    private(set) var lastJumpBackAt: Date?

    @ObservationIgnored let switcher = SpaceSwitcher()
    @ObservationIgnored var onNeedsAccessibility: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var registeredHotkeyKeys = Set<String>()
    /// A switch Boothtag started and has already shown, until macOS confirms it.
    @ObservationIgnored private var pendingSwitch: (to: UInt64, until: Date)?

    init(store: SpaceStore) {
        self.store = store
    }

    func start() {
        refresh()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observers.append(workspaceCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        })
        // macOS sends no notification when Spaces are added, removed or reordered.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        var new = SpaceLayout.parse(SkyLight.managedDisplaySpaces(), activeSpaceID: SkyLight.activeSpaceID())
        if let pending = pendingSwitch {
            if new.activeSpaceID == pending.to || Date() > pending.until {
                pendingSwitch = nil
            } else if let target = new.space(withID: pending.to) {
                // macOS is still animating (or stepping through Spaces in between);
                // keep showing where we are going.
                new = new.showing(target)
            }
        }
        guard new != layout else { return }
        layout = new
        history.record(new.activeSpaceID)
        store.reconcile(with: new.allSpaces)
        registerSpaceHotkeys()
    }

    #if DEBUG
    /// For rendering snapshots with a fixed layout.
    func setLayoutForSnapshot(_ layout: SpaceLayout, previous: UInt64? = nil) {
        self.layout = layout
        if let previous { history.record(previous) }
        history.record(layout.activeSpaceID)
    }
    #endif

    // MARK: Presentation

    func displayName(_ space: SpaceEntry) -> String {
        customName(space) ?? defaultName(space)
    }

    /// The name the user gave this Space, if any.
    func customName(_ space: SpaceEntry) -> String? {
        guard let name = store.info(for: space.key)?.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
        return name
    }

    func defaultName(_ space: SpaceEntry) -> String {
        if space.isFullscreen {
            if let pid = space.ownerPID, let app = NSRunningApplication(processIdentifier: pid)?.localizedName {
                return app
            }
            return String(localized: "Full Screen")
        }
        return String(localized: "Desktop \(space.desktopNumber ?? space.indexOnDisplay)")
    }

    func colorIndex(_ space: SpaceEntry) -> Int? { store.info(for: space.key)?.colorIndex }
    func icon(_ space: SpaceEntry) -> SpaceIcon? { store.info(for: space.key)?.icon }

    func badgeLabel(_ space: SpaceEntry) -> String {
        space.desktopNumber.map(String.init) ?? "·"
    }

    func displayName(ofDisplay displayID: String) -> String {
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
                  let string = CFUUIDCreateString(nil, uuid) as String? else { continue }
            if string.caseInsensitiveCompare(displayID) == .orderedSame { return screen.localizedName }
        }
        return displayID == "Main" ? String(localized: "All Displays") : String(localized: "Display")
    }

    var previousSpace: SpaceEntry? {
        history.previous.flatMap { layout.space(withID: $0) }
    }

    // MARK: Actions

    func jump(to space: SpaceEntry) {
        switch switcher.switchTo(space, in: layout) {
        case .switched:
            pendingSwitch = (space.id, Date().addingTimeInterval(2))
            layout = layout.showing(space)
            history.record(space.id)
        case .alreadyThere:
            break
        case .needsAccessibility:
            onNeedsAccessibility?()
        case .unreachable:
            NSSound.beep()
        }
    }

    func jumpBack() {
        lastJumpBackAt = Date()
        guard let previous = previousSpace else {
            NSSound.beep()
            return
        }
        jump(to: previous)
    }

    private func registerSpaceHotkeys() {
        for space in layout.allSpaces where !registeredHotkeyKeys.contains(space.key) {
            registeredHotkeyKeys.insert(space.key)
            let key = space.key
            KeyboardShortcuts.onKeyUp(for: .space(key)) { [weak self] in
                guard let self, let target = self.layout.space(forKey: key) else { return }
                self.jump(to: target)
            }
        }
    }
}
