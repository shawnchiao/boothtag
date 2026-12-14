import Foundation

/// One Space as macOS reports it.
struct SpaceEntry: Identifiable, Hashable, Sendable {
    /// ManagedSpaceID. Changes across reboots; use `key` for anything persisted.
    let id: UInt64
    let uuid: String
    let displayID: String
    /// 1-based position among all Spaces on its display, full-screen ones included.
    let indexOnDisplay: Int
    /// Mission Control's "Desktop N" number, counted across displays. Nil for full-screen Spaces.
    let desktopNumber: Int?
    let isFullscreen: Bool
    let ownerPID: Int32?

    /// Stable identity for stored names. The first desktop sometimes has an empty
    /// uuid, so fall back to its position.
    var key: String { uuid.isEmpty ? Self.positionalKey(displayID: displayID, index: indexOnDisplay) : uuid }

    static func positionalKey(displayID: String, index: Int) -> String { "\(displayID)#\(index)" }
}

struct DisplayGroup: Identifiable, Hashable, Sendable {
    let displayID: String
    let spaces: [SpaceEntry]
    let currentSpaceID: UInt64?
    var id: String { displayID }
}

struct SpaceLayout: Hashable, Sendable {
    var displays: [DisplayGroup] = []
    var activeSpaceID: UInt64 = 0

    var allSpaces: [SpaceEntry] { displays.flatMap(\.spaces) }
    var activeSpace: SpaceEntry? { space(withID: activeSpaceID) }

    func space(withID id: UInt64) -> SpaceEntry? { allSpaces.first { $0.id == id } }
    func space(forKey key: String) -> SpaceEntry? { allSpaces.first { $0.key == key } }
    func space(desktopNumber n: Int) -> SpaceEntry? { allSpaces.first { $0.desktopNumber == n } }
    func display(withID id: String) -> DisplayGroup? { displays.first { $0.displayID == id } }

    /// Visible on its display (each display shows one Space at a time).
    func isVisible(_ space: SpaceEntry) -> Bool {
        display(withID: space.displayID)?.currentSpaceID == space.id
    }

    /// The Space one step left (−1) or right (+1) of the one shown on the display that has
    /// keyboard focus: where the system's "move a space" shortcut leads. Nil at the end of the
    /// row, and nil when the pointer is on another display, because which display the shortcut
    /// then moves has not been verified.
    func neighbor(_ step: Int, onDisplayUnderPointer pointerDisplayID: String?) -> SpaceEntry? {
        guard let active = space(withID: activeSpaceID), let display = display(withID: active.displayID) else { return nil }
        if displays.count > 1 {
            guard let pointerDisplayID, pointerDisplayID.caseInsensitiveCompare(display.displayID) == .orderedSame else { return nil }
        }
        guard let index = display.spaces.firstIndex(where: { $0.id == display.currentSpaceID }),
              display.spaces.indices.contains(index + step) else { return nil }
        return display.spaces[index + step]
    }

    /// The layout as it will be once `space` is shown and focused. Used to update the
    /// UI right away instead of waiting for macOS to finish the switch animation.
    func showing(_ space: SpaceEntry) -> SpaceLayout {
        var copy = self
        copy.activeSpaceID = space.id
        copy.displays = displays.map { display in
            display.displayID == space.displayID
                ? DisplayGroup(displayID: display.displayID, spaces: display.spaces, currentSpaceID: space.id)
                : display
        }
        return copy
    }

    /// Builds a layout from `CGSCopyManagedDisplaySpaces` output.
    static func parse(_ raw: [[String: Any]], activeSpaceID: UInt64) -> SpaceLayout {
        var displays: [DisplayGroup] = []
        var desktopCounter = 0
        for displayDict in raw {
            let displayID = displayDict["Display Identifier"] as? String ?? "Main"
            let current = (displayDict["Current Space"] as? [String: Any]).flatMap { uint64($0["ManagedSpaceID"]) }
            let rawSpaces = displayDict["Spaces"] as? [[String: Any]] ?? []
            var spaces: [SpaceEntry] = []
            for (offset, s) in rawSpaces.enumerated() {
                guard let id = uint64(s["ManagedSpaceID"]) ?? uint64(s["id64"]) else { continue }
                let type = (s["type"] as? NSNumber)?.intValue ?? 0
                let isFullscreen = type == 4
                var desktopNumber: Int?
                if !isFullscreen {
                    desktopCounter += 1
                    desktopNumber = desktopCounter
                }
                spaces.append(SpaceEntry(
                    id: id,
                    uuid: s["uuid"] as? String ?? "",
                    displayID: displayID,
                    indexOnDisplay: offset + 1,
                    desktopNumber: desktopNumber,
                    isFullscreen: isFullscreen,
                    ownerPID: (s["pid"] as? NSNumber)?.int32Value
                ))
            }
            displays.append(DisplayGroup(displayID: displayID, spaces: spaces, currentSpaceID: current))
        }
        return SpaceLayout(displays: displays, activeSpaceID: activeSpaceID)
    }

    private static func uint64(_ value: Any?) -> UInt64? { (value as? NSNumber)?.uint64Value }
}
