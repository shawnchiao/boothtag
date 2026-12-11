import Foundation

/// A keyboard shortcut as stored in com.apple.symbolichotkeys.
struct KeyCombo: Hashable, Sendable {
    let keyCode: UInt16
    /// CGEventFlags raw value (same bit layout the plist uses).
    let flags: UInt64
}

/// The Mission Control shortcuts Boothtag uses to change Spaces.
struct SymbolicHotkeys: Hashable, Sendable {
    static let moveLeftID = 79
    static let moveRightID = 81
    /// "Switch to Desktop 1" is 118, Desktop 2 is 119, … up to Desktop 16 (133).
    static let desktopBaseID = 118
    static let maxDesktopShortcut = 16

    /// Enabled shortcuts only, by hotkey ID.
    var combos: [Int: KeyCombo] = [:]

    func desktop(_ n: Int) -> KeyCombo? {
        guard (1...Self.maxDesktopShortcut).contains(n) else { return nil }
        return combos[Self.desktopBaseID + n - 1]
    }

    var moveLeft: KeyCombo? { combos[Self.moveLeftID] }
    var moveRight: KeyCombo? { combos[Self.moveRightID] }

    /// ⌃← / ⌃→ (with the function-key flag macOS sets for arrow keys).
    static let defaultMoveLeft = KeyCombo(keyCode: 123, flags: 0x840000)
    static let defaultMoveRight = KeyCombo(keyCode: 124, flags: 0x840000)

    /// Parses the `AppleSymbolicHotKeys` dictionary. Missing desktop entries count as
    /// disabled (macOS ships them off); missing move entries use the system defaults.
    static func parse(_ dict: [String: Any]?) -> SymbolicHotkeys {
        var result = SymbolicHotkeys()
        var seen = Set<Int>()
        for (key, value) in dict ?? [:] {
            guard let id = Int(key), let entry = value as? [String: Any] else { continue }
            seen.insert(id)
            guard (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let params = (entry["value"] as? [String: Any])?["parameters"] as? [NSNumber],
                  params.count >= 3 else { continue }
            let keyCode = params[1].intValue
            guard keyCode != 65535, keyCode >= 0 else { continue }
            result.combos[id] = KeyCombo(keyCode: UInt16(keyCode), flags: params[2].uint64Value)
        }
        if !seen.contains(moveLeftID) { result.combos[moveLeftID] = defaultMoveLeft }
        if !seen.contains(moveRightID) { result.combos[moveRightID] = defaultMoveRight }
        return result
    }

    /// Reads the current user's settings fresh from disk.
    static func load() -> SymbolicHotkeys {
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        let value = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain)
        return parse(value as? [String: Any])
    }
}
