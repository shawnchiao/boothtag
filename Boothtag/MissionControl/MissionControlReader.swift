import AppKit
import ApplicationServices

/// One desktop label in Mission Control's Spaces bar.
struct MissionControlLabel: Equatable, Sendable {
    /// Index of the display group in Mission Control (same order as SpaceLayout.displays).
    let displayIndex: Int
    /// 0-based position in that display's Spaces bar.
    let position: Int
    let title: String
    /// Accessibility coordinates: origin at the top-left of the primary screen, y down.
    let frame: CGRect
    /// The display's Spaces bar, same coordinates.
    let barFrame: CGRect

    /// Where the label is actually drawn. While the bar is collapsed, macOS reports
    /// labels one bar-height above the bar (measured on macOS 26.2: y −32 for a bar at
    /// y 0…40), although they are drawn centered in it. Move such labels back into the bar.
    var visibleFrame: CGRect {
        guard !barFrame.isEmpty, frame.height <= barFrame.height, frame.maxY <= barFrame.minY else { return frame }
        var f = frame
        f.origin.y = barFrame.midY - frame.height / 2
        return f
    }
}

/// Reads Mission Control's Spaces bar from the Dock's accessibility tree.
/// Verified on macOS 26.2: Dock › AXGroup "mc" › "mc.display" › "mc.spaces" › "mc.spaces.list" › AXButton per Space.
@MainActor
final class MissionControlReader {
    private var dock: AXUIElement?
    private var dockPID: pid_t = 0

    private func dockElement() -> AXUIElement? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        if app.processIdentifier != dockPID || dock == nil {
            dockPID = app.processIdentifier
            let element = AXUIElementCreateApplication(dockPID)
            // Never let a busy Dock stall the main thread.
            AXUIElementSetMessagingTimeout(element, 0.1)
            dock = element
        }
        return dock
    }

    /// The Mission Control group, or nil when Mission Control is closed. Cheap: one level deep.
    func missionControlGroup() -> AXUIElement? {
        guard let dock = dockElement() else { return nil }
        return children(dock).first { string($0, kAXIdentifierAttribute) == "mc" }
    }

    func labels(in mc: AXUIElement) -> [MissionControlLabel] {
        var result: [MissionControlLabel] = []
        let displays = children(mc).filter { string($0, kAXIdentifierAttribute) == "mc.display" }
        for (displayIndex, display) in displays.enumerated() {
            guard let bar = children(display).first(where: { string($0, kAXIdentifierAttribute) == "mc.spaces" }),
                  let list = children(bar).first(where: { string($0, kAXIdentifierAttribute) == "mc.spaces.list" }) else { continue }
            let barFrame = frame(bar) ?? .zero
            for (position, button) in children(list).enumerated() {
                guard let frame = frame(button) else { continue }
                result.append(MissionControlLabel(
                    displayIndex: displayIndex,
                    position: position,
                    title: string(button, kAXTitleAttribute) ?? "",
                    frame: frame,
                    barFrame: barFrame
                ))
            }
        }
        return result
    }

    // MARK: AX helpers

    private func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        (value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    private func frame(_ element: AXUIElement) -> CGRect? {
        guard let p = value(element, kAXPositionAttribute), let s = value(element, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &point)
        AXValueGetValue(s as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }
}
