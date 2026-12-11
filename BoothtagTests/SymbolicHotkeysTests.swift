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
