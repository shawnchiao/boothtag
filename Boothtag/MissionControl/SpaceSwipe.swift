import CoreGraphics
import Foundation

/// A system Space swipe, distinct from two-finger scrolling and vertical gestures.
/// Only inspect the private DockControl fields on WindowManager's Mission Control.
/// Field reference: https://github.com/joshuarli/iss/blob/master/iss.c
enum SpaceSwipe: Equatable {
    case began(Double), changed(Double), ended(progress: Double, velocity: Double), cancelled

    static let eventType: UInt32 = 30

    init?(event: CGEvent) {
        guard event.type.rawValue == Self.eventType,
              let hidType = CGEventField(rawValue: 110), event.getIntegerValueField(hidType) == 23,
              let motion = CGEventField(rawValue: 123), event.getIntegerValueField(motion) == 1,
              let phase = CGEventField(rawValue: 132),
              let progress = CGEventField(rawValue: 124),
              let velocity = CGEventField(rawValue: 129) else { return nil }
        switch event.getIntegerValueField(phase) {
        case 1: self = .began(event.getDoubleValueField(progress))
        case 2: self = .changed(event.getDoubleValueField(progress))
        case 4: self = .ended(progress: event.getDoubleValueField(progress),
                              velocity: event.getDoubleValueField(velocity))
        case 8: self = .cancelled
        default: return nil
        }
    }
}

/// Transient presentation state only. macOS owns the gesture and AppModel
/// records a Space in history only when the system reports the change.
struct SwipeSelection {
    private var row: [SpaceEntry] = []
    private var originIndex: Int?
    private var preview: SpaceEntry?
    private var pending: SpaceEntry?
    private var expiresAt: TimeInterval = 0
    private var waitingForDeparture = false

    var target: SpaceEntry? { preview ?? pending }
    var isTracking: Bool { originIndex != nil }
    var isActive: Bool { originIndex != nil || pending != nil }
    var waitingForSystem: Bool { originIndex == nil && pending != nil }

    func previewing(in layout: SpaceLayout) -> SpaceLayout {
        target.map(layout.showing) ?? layout
    }

    mutating func receive(_ swipe: SpaceSwipe, layout: SpaceLayout, pointerDisplayID: String?, now: TimeInterval) {
        reconcile(layout: layout, now: now)
        switch swipe {
        case .began(let progress):
            // Start successive swipes at the last destination even while
            // macOS still reports the old Space. A real Began can already move.
            guard let active = layout.activeSpace, layout.isVisible(active),
                  let display = layout.display(withID: active.displayID),
                  layout.displays.count == 1 || pointerDisplayID?.lowercased() == active.displayID.lowercased()
            else { self = Self(); return }
            row = display.spaces
            originIndex = row.firstIndex(of: pending ?? active)
            preview = neighbor(progress)
        case .changed(let progress):
            // Use a smaller dead zone for returning to the origin. Small
            // fluctuations near the initial threshold shouldn't flash the label.
            preview = neighbor(progress, threshold: preview == nil ? 0.005 : 0.002)
        case .ended(let progress, let velocity):
            // WindowManager committed even a 0.015 swipe at zero velocity,
            // and followed displacement when lift-off velocity was reversed.
            // Only use velocity for discrete swipes with no displacement.
            let movement = progress == 0 && abs(velocity) >= 0.5 ? velocity : progress
            if let destination = neighbor(movement, threshold: 0.002) {
                // A reversal can point at the stale system value from before
                // the first swipe. Don't count that as a new confirmation.
                waitingForDeparture = pending != nil && layout.isVisible(destination)
                pending = destination
            }
            originIndex = nil
            preview = nil
        case .cancelled:
            originIndex = nil
            preview = nil
        }
        expiresAt = now + 1.5
    }

    private func neighbor(_ movement: Double, threshold: Double = 0.005) -> SpaceEntry? {
        guard let originIndex, movement.isFinite, abs(movement) >= threshold else { return nil }
        // On a physical trackpad on macOS 27.2.1 positive progress goes
        // to the next Space, negative to the previous one.
        let index = originIndex + (movement > 0 ? 1 : -1)
        return row.indices.contains(index) ? row[index] : nil
    }

    mutating func reconcile(layout: SpaceLayout, now: TimeInterval) {
        guard isActive else { return }
        guard now < expiresAt, let active = layout.activeSpace,
              layout.display(withID: active.displayID)?.spaces == row else {
            self = Self()
            return
        }
        if let pending {
            if !layout.isVisible(pending) { waitingForDeparture = false }
            if !waitingForDeparture, layout.isVisible(pending), active.id == pending.id {
                self.pending = nil
            }
        }
    }
}
