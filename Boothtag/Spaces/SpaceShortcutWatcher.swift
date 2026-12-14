import AppKit
import Carbon.HIToolbox

/// Only active inside WindowManager's Mission Control. The handler consumes a
/// move when it can route it to a specific desktop. Other events pass through.
@MainActor
final class SpaceShortcutWatcher {
    /// −1 for left, +1 for right.
    var onMove: ((Int, SymbolicHotkeys?) -> Bool)?
    var onSwipe: ((SpaceSwipe) -> Void)?
    var onConfirm: (() -> Bool)?
    var onInterrupt: (() -> Void)?
    private var canRoute = false
    private var suppressed: Set<UInt16> = []

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var hotkeys = SymbolicHotkeys()

    /// Shift, Control, Option and Command: the modifiers that tell shortcuts apart.
    nonisolated static let modifierMask: UInt64 = 0x1E0000

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }
        hotkeys = SymbolicHotkeys.load()

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let watcher = Unmanaged<SpaceShortcutWatcher>.fromOpaque(userInfo).takeUnretainedValue()
            // The tap's source is on the main run loop.
            // Never consume or rewrite system gestures, even on a routing tap.
            if type.rawValue == SpaceSwipe.eventType {
                if let swipe = SpaceSwipe(event: event) {
                    MainActor.assumeIsolated { watcher.onSwipe?(swipe) }
                }
                return Unmanaged.passUnretained(event)
            }
            let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags.rawValue
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let senderPID = event.getIntegerValueField(.eventSourceUnixProcessID)
            let handled = MainActor.assumeIsolated { () -> Bool in
                watcher.handle(type: type, keyCode: keyCode, flags: flags, isRepeat: isRepeat, senderPID: senderPID)
            }
            return handled ? nil : Unmanaged.passUnretained(event)
        }
        let events: [CGEventType] = [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let mask = events.reduce(CGEventMask(1) << SpaceSwipe.eventType) { $0 | (1 << $1.rawValue) }
        func makeTap(_ options: CGEventTapOptions) -> CFMachPort? {
            CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: options,
                              eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        }
        // Confirmation also works when the user navigates exclusively by trackpad.
        let routingTap = makeTap(.defaultTap)
        canRoute = routingTap != nil
        guard let tap = routingTap ?? makeTap(.listenOnly) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
    }

    private func handle(type: CGEventType, keyCode: UInt16, flags: UInt64, isRepeat: Bool, senderPID: Int64) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            suppressed.removeAll()
            onInterrupt?()
            if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard senderPID != Int64(ProcessInfo.processInfo.processIdentifier) else { return false }
        if type == .keyDown, let step = step(keyCode: keyCode, flags: flags) {
            if isRepeat && !suppressed.contains(keyCode) { return false }
            let routed = onMove?(step, canRoute ? hotkeys : nil) == true
            if routed { suppressed.insert(keyCode) }
            else { suppressed.remove(keyCode) }
            return routed
        }
        if type == .keyDown, Self.isConfirmationKey(keyCode: keyCode, flags: flags), canRoute {
            if isRepeat { return suppressed.contains(keyCode) }
            if onConfirm?() == true {
                suppressed.insert(keyCode)
                return true
            }
        }
        if type == .keyUp { return suppressed.remove(keyCode) != nil }
        onInterrupt?()
        return false
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        suppressed.removeAll()
        self.tap = nil
        source = nil
    }

    private func step(keyCode: UInt16, flags: UInt64) -> Int? {
        Self.step(keyCode: keyCode, flags: flags, moveLeft: hotkeys.moveLeft, moveRight: hotkeys.moveRight)
    }

    nonisolated static func isConfirmationKey(keyCode: UInt16, flags: UInt64) -> Bool {
        // Control may still be held after moving left or right.
        guard flags & modifierMask & ~CGEventFlags.maskControl.rawValue == 0 else { return false }
        switch Int(keyCode) {
        case kVK_Escape, kVK_Return, kVK_ANSI_KeypadEnter: return true
        default: return false
        }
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
