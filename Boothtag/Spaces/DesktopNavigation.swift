import Foundation

/// A direct Space change can take several key presses to finish. Keep only the
/// latest destination, but wait for the outstanding change before sending it.
struct DesktopNavigation {
    // 120 ms still let an intermediate desktop through when alternating at 145 ms.
    private static let quietInterval: TimeInterval = 0.18
    private let displayID: String
    private let spaces: [SpaceEntry]
    private let shortcuts: [UInt64: KeyCombo]
    private var origin: UInt64
    private var issued: UInt64?
    private var issuedAt: TimeInterval = 0
    private var lastInput: TimeInterval = 0
    private(set) var target: UInt64

    init?(layout: SpaceLayout, hotkeys: SymbolicHotkeys) {
        guard let active = layout.activeSpace,
              let display = layout.display(withID: active.displayID),
              display.currentSpaceID == active.id, display.spaces.count > 1 else { return nil }
        var keys: [UInt64: KeyCombo] = [:]
        for space in display.spaces {
            guard let number = space.desktopNumber, let combo = hotkeys.desktop(number),
                  SpaceShortcutWatcher.step(keyCode: combo.keyCode, flags: combo.flags,
                                            moveLeft: hotkeys.moveLeft, moveRight: hotkeys.moveRight) == nil,
                  !keys.values.contains(combo) else { return nil }
            keys[space.id] = combo
        }
        displayID = display.displayID
        spaces = display.spaces
        shortcuts = keys
        origin = active.id
        target = active.id
    }

    mutating func select(_ space: SpaceEntry, now: TimeInterval) {
        guard shortcuts[space.id] != nil else { return }
        target = space.id
        lastInput = now
    }

    enum Action: Equatable {
        case send(KeyCombo), wait, done, cancel
    }

    mutating func advance(system: SpaceLayout, now: TimeInterval, modifierHeld: Bool) -> Action {
        guard let display = system.display(withID: displayID), display.spaces == spaces,
              let actual = display.currentSpaceID else { return .cancel }
        if let issued {
            // The two system reads can straddle a change of Space.
            if actual != system.activeSpaceID {
                let endpoints = [origin, issued]
                return endpoints.contains(actual) && endpoints.contains(system.activeSpaceID)
                    && now - issuedAt < 0.65 ? .wait : .cancel
            }
            // A reversal can make the desired destination equal the *old* system
            // value. That's not an acknowledgement of the key we already sent.
            guard actual == issued else {
                return actual == origin && now - issuedAt < 0.65 ? .wait : .cancel
            }
            self.issued = nil
            origin = actual
        }
        guard actual == system.activeSpaceID, actual == origin, let combo = shortcuts[target] else { return .cancel }
        if actual == target { return .done }
        // Keep the label responsive on every press, but skip intermediate
        // window animations during quick reversals. Releasing Control commits now.
        if modifierHeld && now - lastInput < Self.quietInterval { return .wait }
        issued = target
        issuedAt = now
        return .send(combo)
    }
}
