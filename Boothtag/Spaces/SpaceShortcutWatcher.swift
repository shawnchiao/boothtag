import AppKit

/// Only active inside WindowManager's Mission Control. The handler consumes a
/// move when it can route it to a specific desktop. Other events pass through.
@MainActor
final class SpaceShortcutWatcher {
    /// −1 for left, +1 for right.
    var onMove: ((Int, SymbolicHotkeys?) -> Bool)?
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
        guard hotkeys.moveLeft != nil || hotkeys.moveRight != nil else { return }

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let watcher = UInt(bitPattern: userInfo)
            let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags.rawValue
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let senderPID = event.getIntegerValueField(.eventSourceUnixProcessID)
            // The tap's source is on the main run loop.
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let pointer = UnsafeRawPointer(bitPattern: watcher) else { return false }
                let watcher = Unmanaged<SpaceShortcutWatcher>.fromOpaque(pointer).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    watcher.suppressed.removeAll()
                    watcher.onInterrupt?()
                    if let tap = watcher.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return false
                }
                guard senderPID != Int64(ProcessInfo.processInfo.processIdentifier) else { return false }
                if type == .keyDown, let step = watcher.step(keyCode: keyCode, flags: flags) {
                    if isRepeat && !watcher.suppressed.contains(keyCode) { return false }
                    let routed = watcher.onMove?(step, watcher.canRoute ? watcher.hotkeys : nil) == true
                    if routed { watcher.suppressed.insert(keyCode) }
                    else { watcher.suppressed.remove(keyCode) }
                    return routed
                }
                if type == .keyUp { return watcher.suppressed.remove(keyCode) != nil }
                watcher.onInterrupt?()
                return false
            }
            return handled ? nil : Unmanaged.passUnretained(event)
        }
        let events: [CGEventType] = [.keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let mask = events.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        func makeTap(_ options: CGEventTapOptions) -> CFMachPort? {
            CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: options,
                              eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        }
        let routingTap = makeTap(.defaultTap)
        canRoute = routingTap != nil
        guard let tap = routingTap ?? makeTap(.listenOnly) else { return }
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
        suppressed.removeAll()
        self.tap = nil
        source = nil
    }

    private func step(keyCode: UInt16, flags: UInt64) -> Int? {
        Self.step(keyCode: keyCode, flags: flags, moveLeft: hotkeys.moveLeft, moveRight: hotkeys.moveRight)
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
