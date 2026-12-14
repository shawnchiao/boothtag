import AppKit
import KeyboardShortcuts
import Observation

/// Live Space layout plus the user's settings, and the actions on them.
@MainActor
@Observable
final class AppModel {
    let store: SpaceStore
    /// A switch already under way is shown as finished until macOS confirms it.
    private(set) var layout = SpaceLayout()
    private(set) var history = SpaceHistory()
    /// Set when "jump back" fires, so the setup guide can confirm it works.
    private(set) var lastJumpBackAt: Date?

    @ObservationIgnored let switcher = SpaceSwitcher()
    @ObservationIgnored var onNeedsAccessibility: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var registeredHotkeyKeys = Set<String>()
    @ObservationIgnored private(set) var pendingSpaceID: UInt64?
    @ObservationIgnored private var switchTimeout: Task<Void, Never>?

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
        if let id = pendingSpaceID {
            if let target = new.space(withID: id), new.activeSpaceID != id || !new.isVisible(target) {
                // Ignore intermediate Spaces while macOS catches up with the latest shortcut.
                new = new.showing(target)
            } else {
                pendingSpaceID = nil
                switchTimeout?.cancel()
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
            anticipate(space)
        case .alreadyThere:
            break
        case .needsAccessibility:
            onNeedsAccessibility?()
        case .unreachable:
            NSSound.beep()
        }
    }

    /// The user pressed the system shortcut that moves one Space left (−1) or right (+1).
    /// Shows the Space it leads to right away, like `jump(to:)` does for Boothtag's own switches.
    func userPressedMoveSpace(by step: Int) {
        guard let target = layout.neighbor(step, onDisplayUnderPointer: Self.displayIDUnderPointer()) else { return }
        anticipate(target)
    }

    private func anticipate(_ target: SpaceEntry) {
        pendingSpaceID = target.id
        layout = layout.showing(target)
        history.record(target.id)
        switchTimeout?.cancel()
        switchTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.pendingSpaceID = nil
            self.refresh()
        }
    }

    /// The display identifier, as in the layout, of the screen the pointer is on.
    static func displayIDUnderPointer() -> String? {
        let location = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(location, $0.frame, false) }),
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String?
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
