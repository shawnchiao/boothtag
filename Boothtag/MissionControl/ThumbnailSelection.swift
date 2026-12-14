import AppKit

/// WindowManager reports a switch before its thumbnail border finishes changing.
/// Keep the replacement in place through that last part of the animation.
struct ThumbnailSelection {
    private var target: UInt64?
    private var releaseAt: TimeInterval = 0

    mutating func update(pending: UInt64?, active: UInt64, now: TimeInterval) -> UInt64? {
        if let pending {
            target = pending
            releaseAt = .infinity
        } else if releaseAt.isInfinite {
            releaseAt = now + 0.15
        }
        if active != target || now >= releaseAt { target = nil }
        return target
    }

    /// One transparent, click-through panel covers just the outlines on the switching display.
    struct Row: Equatable {
        let frames: [CGRect]
        let selected: Int

        init?(labels: [MissionControlLabel], layout: SpaceLayout, target: UInt64) {
            guard let displayIndex = layout.displays.firstIndex(where: { $0.currentSpaceID == target }),
                  let selected = layout.displays[displayIndex].spaces.firstIndex(where: { $0.id == target }) else { return nil }
            let row = labels.filter { $0.displayIndex == displayIndex }
            guard row.count == layout.displays[displayIndex].spaces.count,
                  row.count > 1, let bar = row.first?.barFrame else { return nil }
            var right = bar.minX
            for (index, label) in row.enumerated() {
                let frame = label.visibleFrame
                guard label.position == index, frame.height > 40, frame.width > 0,
                      frame.minX - 5 >= right, bar.contains(frame.insetBy(dx: -5, dy: -5)) else { return nil }
                right = frame.maxX + 5
            }
            guard Self.isCentered(row) else { return nil }
            self.frames = row.map(\.visibleFrame)
            self.selected = selected
        }

        static func isCentered(_ row: [MissionControlLabel]) -> Bool {
            guard let bar = row.first?.barFrame else { return false }
            let center = row.map(\.visibleFrame.midX).reduce(0, +) / CGFloat(row.count)
            return abs(center - bar.midX) <= 12
        }

        var bounds: CGRect {
            frames.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -5, dy: -5).integral
        }
    }
}

final class ThumbnailOutlineView: NSView {
    override var isFlipped: Bool { true }
    var row: ThumbnailSelection.Row? {
        didSet { if oldValue != row { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        dirtyRect.fill(using: .clear)
        guard let row else { return }
        let origin = row.bounds.origin
        let blue = MissionControlLabelView.ringColor
        // On macOS 27.2 the 3 pt border sits 1 pt outside the preview. Mask every
        // possible intermediate border during rapid switches, leaving the images clear.
        let background = NSColor(srgbRed: 89 / 255, green: 89 / 255, blue: 89 / 255, alpha: 1)
        for (index, frame) in row.frames.enumerated() {
            let rect = frame.offsetBy(dx: -origin.x, dy: -origin.y)
            let mask = NSBezierPath(rect: rect.insetBy(dx: -5, dy: -5))
            mask.appendRect(rect.insetBy(dx: -0.5, dy: -0.5))
            mask.windingRule = .evenOdd
            background.setFill()
            mask.fill()
            if index == row.selected {
                let ring = NSBezierPath(roundedRect: rect.insetBy(dx: -2.5, dy: -2.5), xRadius: 2, yRadius: 2)
                ring.lineWidth = 3
                NSColor(srgbRed: blue.r, green: blue.g, blue: blue.b, alpha: 1).setStroke()
                ring.stroke()
            }
        }
    }
}
