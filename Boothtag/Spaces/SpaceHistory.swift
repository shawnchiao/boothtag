import Foundation

/// Remembers the Space you were on before the current one, for "jump back".
struct SpaceHistory: Hashable, Sendable {
    private(set) var current: UInt64?
    private(set) var previous: UInt64?

    mutating func record(_ id: UInt64) {
        guard id != current, id != 0 else { return }
        previous = current
        current = id
    }
}
