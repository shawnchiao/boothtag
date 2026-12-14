import AppKit

// Private SkyLight (CoreGraphics Services) functions. They work with SIP enabled.
// CoreGraphics re-exports these symbols, so no extra framework needs to be linked.
// The functions below only read state; `OverlaySpace` is the one place that changes any,
// and only for Boothtag's own windows.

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

/// A window-server space of Boothtag's own, shown on top of the user's Spaces.
///
/// On macOS 27.2, while Mission Control is open, the window server treats every ordinary
/// window as part of a Space, including windows that join all Spaces and are stationary: it
/// slides them along when Spaces change, parks them off screen for the length of the switch,
/// and animates every change to their frame. A window that is also in a space of its own is
/// left alone: it stays put during a switch, and a new frame applies at once.
///
/// The functions are looked up at run time, so a macOS release without them leaves `init`
/// returning nil instead of stopping the app at launch.
@MainActor
final class OverlaySpace {
    private typealias Create = @convention(c) (CGSConnectionID, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (CGSConnectionID, UInt64, Int32) -> Void
    private typealias Show = @convention(c) (CGSConnectionID, CFArray) -> Void
    private typealias AddWindows = @convention(c) (CGSConnectionID, CFArray, CFArray) -> Void

    private let id: UInt64
    private let addWindows: AddWindows

    init?() {
        guard let create = Self.function("SpaceCreate", as: Create.self),
              let setLevel = Self.function("SpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = Self.function("ShowSpaces", as: Show.self),
              let addWindows = Self.function("AddWindowsToSpaces", as: AddWindows.self) else { return nil }
        let connection = CGSMainConnectionID()
        // Flag 1: without it, Finder draws desktop icons in the space.
        let id = create(connection, 1, nil)
        guard id != 0 else { return nil }
        setLevel(connection, id, 100)
        show(connection, [id] as CFArray)
        self.id = id
        self.addWindows = addWindows
    }

    /// The window keeps its place in the user's Spaces as well; it needs both to show in Mission Control.
    func add(_ window: NSWindow) {
        guard window.windowNumber > 0 else { return }
        addWindows(CGSMainConnectionID(), [window.windowNumber] as CFArray, [id] as CFArray)
    }

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        let anyLoadedImage = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        for prefix in ["CGS", "SLS"] {
            if let symbol = dlsym(anyLoadedImage, prefix + name) { return unsafeBitCast(symbol, to: type) }
        }
        return nil
    }
}
