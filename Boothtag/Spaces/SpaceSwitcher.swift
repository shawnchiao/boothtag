import AppKit
import ApplicationServices

/// Changes Spaces by sending the Mission Control keyboard shortcuts.
@MainActor
final class SpaceSwitcher {
    enum Outcome: Equatable {
        case switched
        case alreadyThere
        case needsAccessibility
        /// No enabled shortcut can reach the target (e.g. it is on another display
        /// and "Switch to Desktop N" is off).
        case unreachable
    }

    private var steppingTask: Task<Void, Never>?

    static var canPostEvents: Bool { AXIsProcessTrusted() || CGPreflightPostEventAccess() }

    func switchTo(_ target: SpaceEntry, in layout: SpaceLayout) -> Outcome {
        guard target.id != layout.activeSpaceID else { return .alreadyThere }
        guard Self.canPostEvents else { return .needsAccessibility }

        let hotkeys = SymbolicHotkeys.load()

        // 1. Direct: "Switch to Desktop N" works from any display.
        if let n = target.desktopNumber, let combo = hotkeys.desktop(n) {
            steppingTask?.cancel()
            Self.post(combo)
            return .switched
        }

        // 2. Fallback: step with ⌃←/⌃→ on the display that has focus.
        guard let active = layout.activeSpace, active.displayID == target.displayID else {
            return layout.isVisible(target) ? .alreadyThere : .unreachable
        }
        let delta = target.indexOnDisplay - active.indexOnDisplay
        guard delta != 0, let combo = delta > 0 ? hotkeys.moveRight : hotkeys.moveLeft else {
            return .unreachable
        }
        steppingTask?.cancel()
        steppingTask = Task { @MainActor in
            for step in 0..<abs(delta) {
                if Task.isCancelled { return }
                if step > 0 { try? await Task.sleep(for: .milliseconds(40)) }
                Self.post(combo)
            }
        }
        return .switched
    }

    static func post(_ combo: KeyCombo) {
        let source = CGEventSource(stateID: .hidSystemState)
        let flags = CGEventFlags(rawValue: combo.flags)
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: keyDown) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }
}
