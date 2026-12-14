import Foundation
import Testing
@testable import Boothtag

func rawSpace(_ id: UInt64, uuid: String, type: Int = 0) -> [String: Any] {
    ["ManagedSpaceID": NSNumber(value: id), "id64": NSNumber(value: id), "uuid": uuid, "type": NSNumber(value: type)]
}

func rawDisplay(_ id: String, current: UInt64, _ spaces: [[String: Any]]) -> [String: Any] {
    ["Display Identifier": id, "Current Space": ["ManagedSpaceID": NSNumber(value: current)], "Spaces": spaces]
}

struct SpaceLayoutTests {
    @Test func desktopNumbersCountAcrossDisplaysAndSkipFullScreen() {
        let layout = SpaceLayout.parse([
            rawDisplay("A", current: 1, [rawSpace(1, uuid: ""), rawSpace(2, uuid: "u2"), rawSpace(3, uuid: "fs", type: 4)]),
            rawDisplay("B", current: 5, [rawSpace(4, uuid: "u4"), rawSpace(5, uuid: "u5")]),
        ], activeSpaceID: 5)

        #expect(layout.allSpaces.map(\.desktopNumber) == [1, 2, nil, 3, 4])
        #expect(layout.allSpaces.map(\.indexOnDisplay) == [1, 2, 3, 1, 2])
        #expect(layout.activeSpace?.uuid == "u5")
        #expect(layout.space(withID: 1)?.key == "A#1")
        #expect(layout.isVisible(layout.space(withID: 1)!))
        #expect(!layout.isVisible(layout.space(withID: 2)!))
    }

    @Test func neighborIsTheNextSpaceOnTheFocusedDisplay() {
        let one = SpaceLayout.parse([
            rawDisplay("A", current: 2, [rawSpace(1, uuid: "u1"), rawSpace(2, uuid: "u2"), rawSpace(3, uuid: "fs", type: 4)]),
        ], activeSpaceID: 2)
        #expect(one.neighbor(-1, onDisplayUnderPointer: nil)?.id == 1)
        // Full-screen Spaces are part of the row.
        #expect(one.neighbor(1, onDisplayUnderPointer: nil)?.id == 3)
        // Nothing past the ends of the row.
        #expect(one.showing(one.space(withID: 1)!).neighbor(-1, onDisplayUnderPointer: nil) == nil)
        #expect(one.showing(one.space(withID: 3)!).neighbor(1, onDisplayUnderPointer: nil) == nil)
    }

    @Test func neighborIsNotGuessedWhenThePointerIsOnAnotherDisplay() {
        let two = SpaceLayout.parse([
            rawDisplay("A", current: 1, [rawSpace(1, uuid: "u1"), rawSpace(2, uuid: "u2")]),
            rawDisplay("B", current: 3, [rawSpace(3, uuid: "u3"), rawSpace(4, uuid: "u4")]),
        ], activeSpaceID: 1)
        #expect(two.neighbor(1, onDisplayUnderPointer: "a")?.id == 2)
        #expect(two.neighbor(1, onDisplayUnderPointer: "B") == nil)
        #expect(two.neighbor(1, onDisplayUnderPointer: nil) == nil)
    }

    @Test func showingMovesActiveAndDisplayCurrent() {
        let layout = SpaceLayout.parse([
            rawDisplay("A", current: 1, [rawSpace(1, uuid: "u1"), rawSpace(2, uuid: "u2")]),
            rawDisplay("B", current: 3, [rawSpace(3, uuid: "u3")]),
        ], activeSpaceID: 1)
        let shown = layout.showing(layout.space(withID: 2)!)
        #expect(shown.activeSpaceID == 2)
        #expect(shown.display(withID: "A")?.currentSpaceID == 2)
        #expect(shown.display(withID: "B")?.currentSpaceID == 3)
    }

    @Test func historyTracksPrevious() {
        var history = SpaceHistory()
        history.record(1)
        history.record(1)
        history.record(2)
        #expect(history.previous == 1)
        history.record(0)
        #expect(history.current == 2)
    }
}

struct DesktopNavigationTests {
    private let layout = SpaceLayout.parse([
        rawDisplay("A", current: 1, [rawSpace(1, uuid: "one"), rawSpace(2, uuid: "two"), rawSpace(3, uuid: "three")])
    ], activeSpaceID: 1)

    private var hotkeys: SymbolicHotkeys {
        var keys = SymbolicHotkeys.parse([:])
        for i in 0..<3 {
            keys.combos[SymbolicHotkeys.desktopBaseID + i] = KeyCombo(keyCode: UInt16(18 + i), flags: 0x40000)
        }
        return keys
    }

    @Test func fastReversalDoesNotMoveTheWindows() throws {
        var nav = try #require(DesktopNavigation(layout: layout, hotkeys: hotkeys))
        nav.select(layout.allSpaces[1], now: 0)
        #expect(nav.advance(system: layout, now: 0.05, modifierHeld: true) == .wait)
        nav.select(layout.allSpaces[0], now: 0.085)
        #expect(nav.advance(system: layout, now: 0.1, modifierHeld: true) == .done)
    }

    @Test func releasingControlCommitsOnlyTheFinalTarget() throws {
        var nav = try #require(DesktopNavigation(layout: layout, hotkeys: hotkeys))
        nav.select(layout.allSpaces[1], now: 0)
        nav.select(layout.allSpaces[2], now: 0.07)
        #expect(nav.advance(system: layout, now: 0.1, modifierHeld: false) == .send(hotkeys.desktop(3)!))
        #expect(nav.advance(system: layout, now: 0.25, modifierHeld: false) == .wait)
        let arrived = layout.showing(layout.allSpaces[2])
        #expect(nav.advance(system: arrived, now: 0.4, modifierHeld: false) == .done)
    }

    @Test func staleOriginCannotConfirmAReversalInFlight() throws {
        var nav = try #require(DesktopNavigation(layout: layout, hotkeys: hotkeys))
        nav.select(layout.allSpaces[1], now: 0)
        #expect(nav.advance(system: layout, now: 0.15, modifierHeld: true) == .wait)
        #expect(nav.advance(system: layout, now: 0.19, modifierHeld: true) == .send(hotkeys.desktop(2)!))
        nav.select(layout.allSpaces[2], now: 0.20)
        nav.select(layout.allSpaces[1], now: 0.22)
        nav.select(layout.allSpaces[0], now: 0.28)
        #expect(nav.advance(system: layout, now: 0.35, modifierHeld: false) == .wait)
        let intermediate = layout.showing(layout.allSpaces[1])
        var partial = layout
        partial.activeSpaceID = intermediate.activeSpaceID
        #expect(nav.advance(system: partial, now: 0.4, modifierHeld: false) == .wait)
        #expect(nav.advance(system: intermediate, now: 0.45, modifierHeld: false) == .send(hotkeys.desktop(1)!))
        #expect(nav.advance(system: layout, now: 0.75, modifierHeld: false) == .done)
    }

    @Test func cancelsOnUnexpectedChangeOrTimeout() throws {
        var nav = try #require(DesktopNavigation(layout: layout, hotkeys: hotkeys))
        nav.select(layout.allSpaces[1], now: 0)
        #expect(nav.advance(system: layout, now: 0.2, modifierHeld: true) == .send(hotkeys.desktop(2)!))
        var changed = layout
        changed.displays[0] = DisplayGroup(displayID: "A", spaces: layout.allSpaces.reversed(), currentSpaceID: 1)
        #expect(nav.advance(system: changed, now: 0.3, modifierHeld: false) == .cancel)
        #expect(nav.advance(system: layout.showing(layout.allSpaces[2]), now: 0.35, modifierHeld: false) == .cancel)
        #expect(nav.advance(system: layout, now: 0.9, modifierHeld: false) == .cancel)
    }

    @Test func unaddressableOrAmbiguousRowsKeepNativeShortcuts() {
        var keys = hotkeys
        keys.combos[118] = nil
        #expect(DesktopNavigation(layout: layout, hotkeys: keys) == nil)
        keys.combos[118] = keys.moveLeft
        #expect(DesktopNavigation(layout: layout, hotkeys: keys) == nil)
        keys.combos[118] = keys.desktop(2)
        #expect(DesktopNavigation(layout: layout, hotkeys: keys) == nil)
        let fullscreen = SpaceLayout.parse([
            rawDisplay("A", current: 1, [rawSpace(1, uuid: "one"), rawSpace(2, uuid: "fs", type: 4)])
        ], activeSpaceID: 1)
        #expect(DesktopNavigation(layout: fullscreen, hotkeys: hotkeys) == nil)
    }
}
