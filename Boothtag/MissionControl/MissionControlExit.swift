import Foundation

/// Confirming commits the highlighted Space, even if WindowManager still reports
/// the origin. A live swipe can outlast the key press, but cannot retarget it.
struct MissionControlExit {
    let target: SpaceEntry
    private enum Phase { case tracking, ready, pressed }
    private var phase: Phase
    private var deadline: TimeInterval

    init?(layout: SpaceLayout, swipe: SwipeSelection, now: TimeInterval) {
        guard let target = swipe.target ?? layout.activeSpace,
              layout.space(withID: target.id) == target else { return nil }
        self.target = target
        phase = swipe.isTracking ? .tracking : .ready
        deadline = now + 1.5
    }

    var waitingForLift: Bool { phase == .tracking }

    mutating func observe(_ swipe: SpaceSwipe) {
        guard waitingForLift else { return }
        switch swipe {
        case .ended, .cancelled: phase = .ready
        case .began, .changed: break
        }
    }

    func shouldPress(now: TimeInterval) -> Bool {
        phase == .ready || (waitingForLift && now >= deadline)
    }

    mutating func didPress(now: TimeInterval) {
        phase = .pressed
        deadline = now + 0.5
    }

    func expired(now: TimeInterval) -> Bool { phase == .pressed && now >= deadline }
}
