import Foundation

// Private SkyLight (CoreGraphics Services) functions. They only read state and
// work with SIP enabled. CoreGraphics re-exports these symbols, so no extra
// framework needs to be linked.

typealias CGSConnectionID = Int32

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGSCopyManagedDisplaySpaces")
private func CGSCopyManagedDisplaySpaces(_ cid: CGSConnectionID) -> CFArray?

@_silgen_name("CGSGetActiveSpace")
private func CGSGetActiveSpace(_ cid: CGSConnectionID) -> UInt64

enum SkyLight {
    /// Raw description of every display and its Spaces, in Mission Control order.
    static func managedDisplaySpaces() -> [[String: Any]] {
        (CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) as? [[String: Any]]) ?? []
    }

    /// The ManagedSpaceID of the Space that has keyboard focus.
    static func activeSpaceID() -> UInt64 {
        CGSGetActiveSpace(CGSMainConnectionID())
    }
}
