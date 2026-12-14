import AppKit

/// On macOS 27 the expanded row can stay aligned to the hovered desktop until
/// the pointer exits the bar. Request that exit once, early in the expansion.
struct HoverCentering {
    private var expandedAt: TimeInterval?
    private var restingAt: TimeInterval = 0
    private var previousPoint: CGPoint?
    private var finished = false

    mutating func destination(labels: [MissionControlLabel], layout: SpaceLayout, pointer: CGPoint,
                              busy: Bool, now: TimeInterval) -> CGPoint? {
        guard !labels.isEmpty else { return nil }
        guard labels.contains(where: { $0.visibleFrame.height > 40 }) else {
            self = Self()
            return nil
        }
        guard !finished else { return nil }
        if expandedAt == nil { expandedAt = now }
        guard !busy, let expandedAt, now - expandedAt < 0.5,
              let active = layout.activeSpace,
              let index = layout.displays.firstIndex(where: { $0.displayID == active.displayID }) else {
            finished = true
            return nil
        }

        let row = labels.filter { $0.displayIndex == index }
        guard let bar = row.first?.barFrame, bar.contains(pointer),
              row.count > 1, row.count == layout.displays[index].spaces.count,
              row.allSatisfy({ $0.barFrame == bar && $0.visibleFrame.height > 40 }),
              !ThumbnailSelection.Row.isCentered(row) else {
            finished = true
            return nil
        }
        if pointer != previousPoint {
            previousPoint = pointer
            restingAt = now
            return nil
        }
        guard now - restingAt >= 0.1 else { return nil }
        finished = true
        return CGPoint(x: pointer.x, y: bar.maxY + 4)
    }

    @MainActor
    mutating func observe(_ labels: [MissionControlLabel], model: AppModel) -> Bool {
        guard let pointer = CGEvent(source: nil)?.location,
              let outside = destination(labels: labels, layout: model.layout, pointer: pointer,
                                        busy: model.pendingSpaceID != nil || Self.interacting,
                                        now: ProcessInfo.processInfo.systemUptime),
              NSScreen.screens.contains(where: {
                  guard let id = $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
                  let bounds = CGDisplayBounds(id.uint32Value)
                  return bounds.contains(pointer) && bounds.contains(outside)
              }),
              let source = CGEventSource(stateID: .privateState) else { return false }

        // Prepare both events first. Never suppress physical input or restore the
        // pointer on a timer, which could undo a movement made by the user.
        source.localEventsSuppressionInterval = 0
        guard let leave = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                  mouseCursorPosition: outside, mouseButton: .left),
              let back = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                 mouseCursorPosition: pointer, mouseButton: .left),
              !Self.interacting, CGEvent(source: nil)?.location == pointer else { return false }
        // Control can already be held in preparation for a Space shortcut.
        let flags = CGEventSource.flagsState(.combinedSessionState).union(.maskNonCoalesced)
        leave.flags = flags
        back.flags = flags
        leave.post(tap: .cgSessionEventTap)
        back.post(tap: .cgSessionEventTap)
        return true
    }

    @MainActor private static var interacting: Bool {
        NSEvent.pressedMouseButtons != 0 ||
            !NSEvent.modifierFlags.intersection([.option, .command, .shift]).isEmpty
    }
}
