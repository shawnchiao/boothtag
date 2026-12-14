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

/// Reads Mission Control's Spaces bar from the accessibility tree of the process that draws it.
/// - macOS 26.2: Dock › AXGroup "mc" › "mc.display" › "mc.spaces" › "mc.spaces.list" › AXButton per Space.
/// - macOS 27.2: WindowManager › "mc.display" › … (same below), with no "mc" group in between.
@MainActor
final class MissionControlReader {
    private struct Host {
        let bundleID: String
        /// See `legacyFrame(center:size:bar:labelWidth:)`.
        let reportsButtonCenters: Bool
        var element: AXUIElement?
        var pid: pid_t = 0
        var lookedUpAt = Date.distantPast
    }

    private var hosts = [
        Host(bundleID: "com.apple.WindowManager", reportsButtonCenters: true),
        Host(bundleID: "com.apple.dock", reportsButtonCenters: false),
    ]
    /// Set by `missionControl()`: how to read the frames of the group it returned.
    private var reportsButtonCenters = false

    /// Mission Control is drawn by WindowManager (macOS 27), not by the Dock.
    /// There, label panels need a space of their own: see `OverlaySpace`.
    private(set) var isHostedByWindowManager = false
    /// Valid only for the most recent complete read of this overview.
    private var buttons: [SpaceEntry: AXUIElement] = [:]

    func clearButtons() { buttons.removeAll(keepingCapacity: true) }

    func canPress(_ target: SpaceEntry) -> Bool { buttons[target] != nil }

    /// Press the Space itself, independent of the pointer and the row animation.
    /// Reuse the element from the label read instead of walking AX inside the tap.
    func press(_ target: SpaceEntry) -> Bool {
        guard let button = buttons[target] else { return false }
        AXUIElementSetMessagingTimeout(button, 0.05)
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    /// The host's accessibility element, kept for as long as its process lives.
    ///
    /// Looking the process up on every read is not safe: measured on macOS 27.2, the lookup now
    /// and then comes back empty for a moment around a Space switch, for the Dock and WindowManager
    /// at once, although both are running. Mission Control then looked closed and the labels blinked.
    private func element(_ index: Int) -> AXUIElement? {
        let host = hosts[index]
        let isAlive = host.pid != 0 && kill(host.pid, 0) == 0
        if host.element != nil, isAlive, Date().timeIntervalSince(host.lookedUpAt) < 5 { return host.element }

        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: host.bundleID).first {
            hosts[index].lookedUpAt = Date()
            if app.processIdentifier != host.pid || host.element == nil {
                hosts[index].pid = app.processIdentifier
                let element = AXUIElementCreateApplication(app.processIdentifier)
                // Never let a busy system process stall the main thread.
                AXUIElementSetMessagingTimeout(element, 0.1)
                hosts[index].element = element
            }
        } else if !isAlive {
            hosts[index].element = nil
            hosts[index].pid = 0
        }
        return hosts[index].element
    }

    enum Presence {
        /// The element whose children are the "mc.display" groups.
        case open(AXUIElement)
        case closed
        /// The process that last showed Mission Control did not answer, so it may still be open.
        /// It is busy for a moment now and then, mostly around a Space switch.
        case unknown
    }

    /// The host that last showed Mission Control.
    private var currentHost: Int?
    /// Set by the AX helpers when a read fails for a reason other than "no such value".
    private(set) var failedRead: AXError?

    /// Cheap: one level deep per host.
    func missionControl() -> Presence {
        var currentHostFailed = false
        for index in hosts.indices {
            guard let app = element(index) else { continue }
            failedRead = nil
            let top = children(app)
            let group = top.first(where: { string($0, kAXIdentifierAttribute) == "mc" })
                ?? (top.contains(where: { string($0, kAXIdentifierAttribute) == "mc.display" }) ? app : nil)
            if let group {
                reportsButtonCenters = hosts[index].reportsButtonCenters
                isHostedByWindowManager = hosts[index].bundleID == "com.apple.WindowManager"
                currentHost = index
                return .open(group)
            }
            if failedRead != nil, index == currentHost { currentHostFailed = true }
        }
        return currentHostFailed ? .unknown : .closed
    }

    /// Nil when a read failed part-way: the labels read so far are not the whole bar.
    func labels(in mc: AXUIElement, layout: SpaceLayout) -> [MissionControlLabel]? {
        clearButtons()
        failedRead = nil
        defer { failedRead = nil }
        let result = readLabels(in: mc, layout: layout)
        guard failedRead == nil else { clearButtons(); return nil }
        return result
    }

    // AX and SkyLight enumerate displays in different orders after docking.
    // Both the bar and CGDisplayBounds use global top-left coordinates.
    static func displayIndex(for bar: CGRect, bounds: [CGRect?]) -> Int? {
        guard !bar.isEmpty else { return nil }
        let center = CGPoint(x: bar.midX, y: bar.midY)
        return bounds.firstIndex { $0?.contains(center) == true }
    }

    private func readLabels(in mc: AXUIElement, layout: SpaceLayout) -> [MissionControlLabel] {
        var result: [MissionControlLabel] = []
        let displays = children(mc).filter { string($0, kAXIdentifierAttribute) == "mc.display" }
        let bounds: [CGRect?] = layout.displays.count > 1 ? layout.displays.map { display in
            guard let uuid = CFUUIDCreateFromString(nil, display.displayID as CFString) else { return nil }
            let id = CGDisplayGetDisplayIDFromUUID(uuid)
            return id == kCGNullDirectDisplay ? nil : CGDisplayBounds(id)
        } : []
        for (index, display) in displays.enumerated() {
            guard let bar = children(display).first(where: { string($0, kAXIdentifierAttribute) == "mc.spaces" }),
                  let list = children(bar).first(where: { string($0, kAXIdentifierAttribute) == "mc.spaces.list" }) else { continue }
            let barFrame = frame(bar) ?? .zero
            let matched = Self.displayIndex(for: barFrame, bounds: bounds)
            let displayIndex = matched ?? index
            let items = children(list)
            let verified = matched != nil || (layout.displays.count == 1 && displays.count == 1)
            for (position, button) in items.enumerated() {
                guard var frame = frame(button) else { continue }
                if isHostedByWindowManager, verified, layout.displays[displayIndex].spaces.count == items.count {
                    buttons[layout.displays[displayIndex].spaces[position]] = button
                }
                let title = string(button, kAXTitleAttribute) ?? ""
                if reportsButtonCenters {
                    frame = Self.legacyFrame(
                        center: frame.origin, size: frame.size, bar: barFrame,
                        labelWidth: MissionControlOverlay.textWidth(title, fontSize: 13) + 8
                    )
                }
                result.append(MissionControlLabel(
                    displayIndex: displayIndex,
                    position: position,
                    title: title,
                    frame: frame,
                    barFrame: barFrame
                ))
            }
        }
        if bounds.isEmpty { return result }
        return result.sorted { ($0.displayIndex, $0.position) < ($1.displayIndex, $1.position) }
    }

    /// Space between a Space button's edges and its thumbnail, measured on macOS 27.2:
    /// a 245×129 button holds a 215×90 thumbnail, with the label in the 24 pt below it.
    static let buttonInsets = (side: CGFloat(15), top: CGFloat(15), bottom: CGFloat(24))

    /// The part of a collapsed Spaces bar that holds the labels, measured on macOS 27.2.
    static let collapsedBarHeight: CGFloat = 40

    /// Converts what macOS 27.2 reports for a Space button into the frame macOS 26.2 reported,
    /// which is what `MissionControlLabel.frame` means: the label while the bar is collapsed,
    /// the thumbnail while it is expanded.
    ///
    /// On macOS 27.2 the button's AXPosition is its center, not its top-left corner, and its
    /// AXSize covers thumbnail and label together, in both states. While the bar is collapsed
    /// only x is meaningful: it is the label's center. The label is drawn centered in the bottom
    /// 40 pt of the bar: the bar is 40 pt high, or 78 pt on a display with a camera housing,
    /// where it starts above the usable area.
    static func legacyFrame(center: CGPoint, size: CGSize, bar: CGRect, labelWidth: CGFloat) -> CGRect {
        let isCollapsed = bar.height < size.height
        if isCollapsed {
            return CGRect(x: center.x - labelWidth / 2, y: bar.maxY - collapsedBarHeight / 2 - 12, width: labelWidth, height: 24)
        }
        let i = buttonInsets
        return CGRect(
            x: center.x - size.width / 2 + i.side,
            y: center.y - size.height / 2 + i.top,
            width: size.width - 2 * i.side,
            height: size.height - i.top - i.bottom
        )
    }

    // MARK: AX helpers

    private func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        if error == .success { return value }
        if error != .noValue, error != .attributeUnsupported { failedRead = error }
        return nil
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
