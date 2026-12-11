import AppKit
import SwiftUI

/// While Mission Control is open, covers every label in its Spaces bar with a capsule
/// showing the Space's icon and name. Spaces without a custom name keep the title macOS gives them.
@MainActor
final class MissionControlOverlay {
    static let enabledKey = "showNamesInMissionControl"

    private let model: AppModel
    private let reader = MissionControlReader()
    private var timer: Timer?
    private var windows: [NSPanel] = []
    private var isOpen = false

    init(model: AppModel) {
        self.model = model
        UserDefaults.standard.register(defaults: [Self.enabledKey: true])
    }

    func start() {
        schedule(interval: 0.25)
    }

    private func schedule(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard UserDefaults.standard.bool(forKey: Self.enabledKey), SpaceSwitcher.canPostEvents,
              let mc = reader.missionControlGroup() else {
            if isOpen {
                isOpen = false
                hideAll()
                schedule(interval: 0.25)
            }
            return
        }
        if !isOpen {
            isOpen = true
            // Follow the Spaces bar closely while it animates and while it expands on hover.
            schedule(interval: 1.0 / 30.0)
        }
        update(with: reader.labels(in: mc))
    }

    private func update(with labels: [MissionControlLabel]) {
        #if DEBUG
        FrameLog.record(labels)
        #endif
        let layout = model.layout
        // Every label is covered, customized or not: the native text is too dim to read on the bar.
        let entries = labels.compactMap { label in Self.space(for: label, in: layout).map { (label, $0) } }

        while windows.count < entries.count { windows.append(makePanel()) }
        for (i, panel) in windows.enumerated() {
            guard i < entries.count else {
                fadeOut(panel)
                continue
            }
            let (label, space) = entries[i]
            let frame = label.visibleFrame
            let placement: MissionControlLabelView.Placement = frame.height > 40 ? .underThumbnail : .bar
            let isCurrent = layout.isVisible(space)
            let view = MissionControlLabelView(
                name: model.customName(space) ?? (label.title.isEmpty ? model.defaultName(space) : label.title),
                icon: model.icon(space),
                colors: .init(colorIndex: model.colorIndex(space), isCurrent: isCurrent),
                placement: placement,
                isCurrent: isCurrent,
                minWidth: Self.minWidth(placement: placement, isCurrent: isCurrent, nativeTitle: label.title, nativeFrame: frame)
            )
            if let hosting = panel.contentView as? NSHostingView<MissionControlLabelView> {
                if hosting.rootView != view { hosting.rootView = view }
            } else {
                panel.contentView = NSHostingView(rootView: view)
            }
            let size = panel.contentView?.fittingSize ?? .zero
            panel.setFrame(Self.cocoaFrame(centeredOn: frame, size: size), display: true)
            fadeIn(panel)
        }
    }

    private func fadeIn(_ panel: NSPanel) {
        guard !panel.isVisible else { return }
        panel.alphaValue = Theme.Motion.reduceMotion ? 1 : 0
        panel.orderFrontRegardless()
        guard !Theme.Motion.reduceMotion else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Theme.Motion.duration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 1, 0.5, 1)
            panel.animator().alphaValue = 1
        }
    }

    private func fadeOut(_ panel: NSPanel) {
        guard panel.isVisible else { return }
        guard !Theme.Motion.reduceMotion else {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.1
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                if panel.alphaValue == 0 { panel.orderOut(nil) }
            }
        }
    }

    /// Matches a Mission Control label to a Space: by display and position, which also
    /// covers full-screen Spaces whose labels are app names.
    static func space(for label: MissionControlLabel, in layout: SpaceLayout) -> SpaceEntry? {
        guard layout.displays.indices.contains(label.displayIndex) else { return nil }
        let spaces = layout.displays[label.displayIndex].spaces
        return spaces.indices.contains(label.position) ? spaces[label.position] : nil
    }

    /// Converts an accessibility rect (top-left origin of the primary screen, y down)
    /// to a Cocoa rect of `size`: centered on a collapsed label, or just below the
    /// thumbnail when the Spaces bar is expanded.
    static func cocoaFrame(centeredOn axFrame: CGRect, size: CGSize, primaryHeight: CGFloat? = nil) -> CGRect {
        let primaryHeight = primaryHeight ?? NSScreen.screens.first?.frame.height ?? 0
        let isThumbnail = axFrame.height > 40
        let centerX = axFrame.midX
        // Measured on macOS 26.2: the native label's text is centered 14 pt below the thumbnail,
        // the blue ring around the current thumbnail reaches 4 pt below it, and the bar ends
        // 27 pt below it. Centering 15 pt below keeps a 20 pt pill clear of both.
        let axCenterY = isThumbnail ? axFrame.maxY + 15 : axFrame.midY
        let centerY = primaryHeight - axCenterY
        return CGRect(x: (centerX - size.width / 2).rounded(), y: (centerY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    /// Wide enough for the capsule to hide everything macOS draws for this label.
    static func minWidth(placement: MissionControlLabelView.Placement, isCurrent: Bool, nativeTitle: String, nativeFrame: CGRect) -> CGFloat {
        switch placement {
        case .underThumbnail:
            // Native text plus room for the capsule's round ends.
            return textWidth(nativeTitle, fontSize: 12) + 14
        case .bar:
            let native = max(nativeFrame.width, textWidth(nativeTitle, fontSize: 13) + 8)
            // The native "current" pill extends 10 pt past the label on each side; a 26 pt
            // capsule must reach 3 pt further to cover its corners.
            return native + (isCurrent ? 26 : 10)
        }
    }

    static func textWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: fontSize)]).width)
    }

    private func hideAll() {
        windows.forEach(fadeOut)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true // clicks reach Mission Control's own label
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        return panel
    }
}

/// A Space's name in Mission Control, as an opaque capsule that hides the native label:
/// tinted with the Space's color, or neutral gray without one; the Space on screen is
/// solid (its color, or white). Being opaque, it does not depend on the bar's color.
/// In the collapsed bar the Space on screen also gets a blue ring, the mark macOS puts
/// around its thumbnail once the bar expands.
struct MissionControlLabelView: View, Equatable {
    enum Placement: Equatable { case bar, underThumbnail }

    struct Colors: Equatable {
        let fill: RGB
        let text: RGB

        static let darkText = RGB(r: 0.11, g: 0.11, b: 0.12)
        private static let ground = RGB(r: 0.227, g: 0.227, b: 0.227)

        init(colorIndex: Int?, isCurrent: Bool) {
            let base = colorIndex.map(SpacePalette.darkRGB)
            switch (base, isCurrent) {
            case (nil, false):
                fill = RGB(r: 0.29, g: 0.29, b: 0.30); text = RGB(r: 0.95, g: 0.95, b: 0.96)
            case (nil, true):
                fill = RGB(r: 0.95, g: 0.95, b: 0.96); text = Self.darkText
            case (let c?, false):
                fill = Self.ground.mixed(with: c, 0.30); text = c.mixed(with: .white, 0.78)
            case (let c?, true):
                fill = c
                // Whichever reads better on the color: yellow and green need dark text.
                text = c.contrast(with: .white) >= c.contrast(with: Self.darkText) ? .white : Self.darkText
            }
        }
    }

    let name: String
    let icon: SpaceIcon?
    let colors: Colors
    let placement: Placement
    let isCurrent: Bool
    let minWidth: CGFloat

    var height: CGFloat { Self.height(placement, isCurrent: isCurrent) }

    /// 26 pt for the current Space in the bar, to cover the native 24 pt pill.
    static func height(_ placement: Placement, isCurrent: Bool) -> CGFloat {
        switch placement {
        case .underThumbnail: 20
        case .bar: isCurrent ? 26 : 22
        }
    }

    /// Measured on macOS 26.2: the ring around the current Space's thumbnail is #3B99FC.
    static let ringColor = RGB(r: 0.231, g: 0.6, b: 0.988)
    static let ringWidth: CGFloat = 2
    static let ringGap: CGFloat = 2

    /// Only in the collapsed bar: under a thumbnail, macOS already rings the thumbnail.
    static func hasRing(_ placement: Placement, isCurrent: Bool) -> Bool {
        placement == .bar && isCurrent
    }

    /// Height of the whole view, ring included.
    static func outerHeight(_ placement: Placement, isCurrent: Bool) -> CGFloat {
        height(placement, isCurrent: isCurrent) + (hasRing(placement, isCurrent: isCurrent) ? 2 * (ringWidth + ringGap) : 0)
    }

    var body: some View {
        let hasRing = Self.hasRing(placement, isCurrent: isCurrent)
        HStack(spacing: 4) {
            if let icon {
                SpaceMark(icon: icon, colorIndex: nil, size: 11, tint: colors.text.color)
            }
            Text(name)
                .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
                .foregroundStyle(colors.text.color)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(minWidth: minWidth, minHeight: height)
        .background(Capsule().fill(colors.fill.color))
        .padding(hasRing ? Self.ringWidth + Self.ringGap : 0)
        .overlay {
            if hasRing {
                // Circular, not the default continuous corners: stroked, those gain square
                // tabs at both ends when AppKit renders the layer (seen in the snapshots).
                Capsule(style: .circular).strokeBorder(Self.ringColor.color, lineWidth: Self.ringWidth)
            }
        }
        .fixedSize()
    }
}

#if DEBUG
/// Records each distinct set of label frames, to debug placement.
@MainActor
enum FrameLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Boothtag/mission-control-frames.txt")
    private static var last = ""
    private static var count = 0

    static func record(_ labels: [MissionControlLabel]) {
        let line = labels.map { l in
            "d\(l.displayIndex)#\(l.position) \(l.title): ax=\(rect(l.frame)) bar=\(rect(l.barFrame)) shown=\(rect(l.visibleFrame))"
        }.joined(separator: " | ")
        guard line != last, count < 200 else { return }
        last = line
        count += 1
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entry = "\(Date().timeIntervalSince1970) \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(entry.utf8))
            try? handle.close()
        } else {
            try? entry.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private static func rect(_ r: CGRect) -> String {
        "(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))"
    }
}
#endif
