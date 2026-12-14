import Foundation
import Testing
@testable import Boothtag

struct SymbolicHotkeysTests {
    private func entry(enabled: Bool, key: Int, flags: Int) -> [String: Any] {
        ["enabled": NSNumber(value: enabled), "value": ["type": "standard", "parameters": [NSNumber(value: 65535), NSNumber(value: key), NSNumber(value: flags)]]]
    }

    @Test func enabledDesktopShortcuts() {
        let hotkeys = SymbolicHotkeys.parse([
            "118": entry(enabled: true, key: 18, flags: 262144),
            "119": entry(enabled: false, key: 19, flags: 262144),
        ])
        #expect(hotkeys.desktop(1) == KeyCombo(keyCode: 18, flags: 262144))
        #expect(hotkeys.desktop(2) == nil)
        #expect(hotkeys.desktop(3) == nil) // missing means off
        #expect(hotkeys.desktop(17) == nil)
    }

    @Test func moveShortcutsDefaultWhenMissing() {
        let hotkeys = SymbolicHotkeys.parse([:])
        #expect(hotkeys.moveLeft == SymbolicHotkeys.defaultMoveLeft)
        #expect(hotkeys.moveRight == SymbolicHotkeys.defaultMoveRight)
    }

    @Test func moveShortcutsDisabled() {
        let hotkeys = SymbolicHotkeys.parse(["79": entry(enabled: false, key: 123, flags: 0x840000)])
        #expect(hotkeys.moveLeft == nil)
        #expect(hotkeys.moveRight == SymbolicHotkeys.defaultMoveRight)
    }

    @Test func unassignedKeyIgnored() {
        let hotkeys = SymbolicHotkeys.parse(["118": entry(enabled: true, key: 65535, flags: 0)])
        #expect(hotkeys.desktop(1) == nil)
    }
}

struct SpaceShortcutWatcherTests {
    @Test(arguments: [UInt16(53), 36, 76])
    func escapeReturnAndKeypadEnterConfirmTheSelection(_ keyCode: UInt16) {
        #expect(SpaceShortcutWatcher.isConfirmationKey(keyCode: keyCode, flags: 0))
        #expect(SpaceShortcutWatcher.isConfirmationKey(keyCode: keyCode, flags: 0x840000))
        #expect(SpaceShortcutWatcher.isConfirmationKey(keyCode: keyCode, flags: 0x200000))
        for flags: UInt64 in [0x20000, 0x80000, 0x100000, 0x180000] {
            #expect(!SpaceShortcutWatcher.isConfirmationKey(keyCode: keyCode, flags: flags))
        }
    }

    @Test func ordinaryKeysDoNotConfirmTheSelection() {
        #expect(!SpaceShortcutWatcher.isConfirmationKey(keyCode: 49, flags: 0))
    }

    private let left = SymbolicHotkeys.defaultMoveLeft
    private let right = SymbolicHotkeys.defaultMoveRight

    @Test func recognizesTheMoveShortcuts() {
        // A real key press carries extra flag bits (0x20000000, and device-dependent low bits).
        #expect(SpaceShortcutWatcher.step(keyCode: 123, flags: 0x20840101, moveLeft: left, moveRight: right) == -1)
        #expect(SpaceShortcutWatcher.step(keyCode: 124, flags: 0x20840101, moveLeft: left, moveRight: right) == 1)
    }

    @Test func ignoresOtherKeysAndOtherModifiers() {
        #expect(SpaceShortcutWatcher.step(keyCode: 124, flags: 0x800000, moveLeft: left, moveRight: right) == nil)
        // ⌃⇧→ is a different shortcut.
        #expect(SpaceShortcutWatcher.step(keyCode: 124, flags: 0x860000, moveLeft: left, moveRight: right) == nil)
        #expect(SpaceShortcutWatcher.step(keyCode: 126, flags: 0x840000, moveLeft: left, moveRight: right) == nil)
        // A shortcut the user turned off is not watched.
        #expect(SpaceShortcutWatcher.step(keyCode: 124, flags: 0x840000, moveLeft: left, moveRight: nil) == nil)
    }
}
