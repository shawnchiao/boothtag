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
