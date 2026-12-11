import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleSwitcher = Self("toggleSwitcher", default: .init(.space, modifiers: [.control, .option]))
    static let jumpBack = Self("jumpBack", default: .init(.tab, modifiers: [.control, .option]))

    /// The per-Space shortcut for the Space with this key.
    static func space(_ key: String) -> Self { Self("space.\(key)") }
}
