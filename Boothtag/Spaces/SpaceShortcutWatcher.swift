import AppKit

/// Notices the system's "Move left a space" / "Move right a space" shortcuts the moment they are pressed.
///
/// macOS 27 reports the new Space only when its switch animation ends, about a second after
/// the key press, so anything that marks the current Space is late by that much.
///
/// This is a listen-only event tap on key presses: it cannot change or block them. It runs
/// only between `start()` and `stop()`, compares each key press with the two shortcuts, and
/// keeps nothing. The Accessibility permission Boothtag already has covers it.
@MainActor
final class SpaceShortcutWatcher {
    /// −1 for left, +1 for right.
    var onMove: ((Int) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var moveLeft: KeyCombo?
    private var moveRight: KeyCombo?

    /// Shift, Control, Option and Command: the modifiers that tell shortcuts apart.
    nonisolated static let modifierMask: UInt64 = 0x1E0000

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }
        let hotkeys = SymbolicHotkeys.load()
        moveLeft = hotkeys.moveLeft
        moveRight = hotkeys.moveRight
        guard moveLeft != nil || moveRight != nil else { return }

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let watcher = UInt(bitPattern: userInfo)
            let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags.rawValue
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let senderPID = event.getIntegerValueField(.eventSourceUnixProcessID)
            // The tap's source is on the main run loop.
            MainActor.assumeIsolated {
                guard let pointer = UnsafeRawPointer(bitPattern: watcher) else { return }
                let watcher = Unmanaged<SpaceShortcutWatcher>.fromOpaque(pointer).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = watcher.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else if type == .keyDown, !isRepeat, senderPID != Int64(ProcessInfo.processInfo.processIdentifier) {
                    // Boothtag's own jumps post these shortcuts too, and already show their target.
                    if let step = watcher.step(keyCode: keyCode, flags: flags) { watcher.onMove?(step) }
                }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }

    private func step(keyCode: UInt16, flags: UInt64) -> Int? {
        Self.step(keyCode: keyCode, flags: flags, moveLeft: moveLeft, moveRight: moveRight)
    }

    nonisolated static func step(keyCode: UInt16, flags: UInt64, moveLeft: KeyCombo?, moveRight: KeyCombo?) -> Int? {
        func matches(_ combo: KeyCombo?) -> Bool {
            guard let combo else { return false }
            return combo.keyCode == keyCode && combo.flags & modifierMask == flags & modifierMask
        }
        if matches(moveLeft) { return -1 }
        if matches(moveRight) { return 1 }
        return nil
    }
}
