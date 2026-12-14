import CoreGraphics
import Foundation
import Testing
@testable import Boothtag

@MainActor
struct MissionControlOverlayTests {
    private let layout = SpaceLayout.parse([
        rawDisplay("A", current: 1, [rawSpace(1, uuid: "u1"), rawSpace(2, uuid: "fs", type: 4), rawSpace(3, uuid: "u3")]),
        rawDisplay("B", current: 4, [rawSpace(4, uuid: "u4")]),
    ], activeSpaceID: 1)

    private func label(_ display: Int, _ position: Int, _ frame: CGRect = .zero) -> MissionControlLabel {
        MissionControlLabel(displayIndex: display, position: position, title: "", frame: frame, barFrame: .zero)
    }

    @Test func matchesByDisplayAndPosition() {
        #expect(MissionControlOverlay.space(for: label(0, 1), in: layout)?.uuid == "fs")
        #expect(MissionControlOverlay.space(for: label(1, 0), in: layout)?.desktopNumber == 3)
        #expect(MissionControlOverlay.space(for: label(1, 1), in: layout) == nil)
        #expect(MissionControlOverlay.space(for: label(2, 0), in: layout) == nil)
    }

    @Test func barMapsToItsPhysicalDisplayAfterDocking() {
        // SkyLight listed main, portrait, built-in. WindowManager listed
        // built-in, main, portrait on the same three displays.
        let bounds = [CGRect(x: 0, y: 0, width: 3440, height: 1440),
                      CGRect(x: -1440, y: -542, width: 1440, height: 2560),
                      CGRect(x: -2952, y: 182, width: 1512, height: 982)]
        for height: CGFloat in [40, 146] {
            let bars = [2, 0, 1].map { CGRect(origin: bounds[$0].origin, size: CGSize(width: bounds[$0].width, height: height)) }
            #expect(bars.compactMap { MissionControlReader.displayIndex(for: $0, bounds: bounds) } == [2, 0, 1])
        }
        #expect(MissionControlReader.displayIndex(for: .zero, bounds: bounds) == nil)
    }

    @Test func collapsedLabelMovesBackIntoBar() {
        // Values measured on macOS 26.2 with the bar collapsed.
        let l = MissionControlLabel(displayIndex: 0, position: 0, title: "Desktop 1",
                                    frame: CGRect(x: 1538, y: -32, width: 65, height: 24),
                                    barFrame: CGRect(x: 0, y: 0, width: 3440, height: 40))
        #expect(l.visibleFrame == CGRect(x: 1538, y: 8, width: 65, height: 24))

        let second = MissionControlLabel(displayIndex: 1, position: 0, title: "Desktop 5",
                                         frame: CGRect(x: -754, y: -582, width: 68, height: 24),
                                         barFrame: CGRect(x: -1440, y: -550, width: 1440, height: 40))
        #expect(second.visibleFrame.origin.y == -542)
    }

    @Test func labelInsideBarIsUnchanged() {
        let l = MissionControlLabel(displayIndex: 0, position: 0, title: "",
                                    frame: CGRect(x: 10, y: 60, width: 200, height: 120),
                                    barFrame: CGRect(x: 0, y: 0, width: 3440, height: 200))
        #expect(l.visibleFrame == l.frame)
    }

    @Test func coversNativeLabelAndCurrentPill() {
        let native = CGRect(x: 1734, y: 8, width: 68, height: 24)
        #expect(MissionControlOverlay.minWidth(placement: .bar, isCurrent: false, nativeTitle: "Desktop 3", nativeFrame: native) >= 68 + 10)
        // The native pill measured 88 pt for a 68 pt label; the capsule reaches 3 pt past it per side.
        #expect(MissionControlOverlay.minWidth(placement: .bar, isCurrent: true, nativeTitle: "Desktop 3", nativeFrame: native) >= 94)
        #expect(MissionControlLabelView.height(.bar, isCurrent: true) > 24)
        let thumb = CGRect(x: 0, y: 28, width: 215, height: 90)
        let width = MissionControlOverlay.minWidth(placement: .underThumbnail, isCurrent: true, nativeTitle: "Desktop 3", nativeFrame: thumb)
        #expect(width >= MissionControlOverlay.textWidth("Desktop 3", fontSize: 12) + 12)
        #expect(width < 215)
    }

    @Test func thumbnailPillClearsRingAndBarEdge() {
        // Thumbnail bottom at AX y 118: the blue ring reaches y 122, the bar's edge is at y 145.
        let height = MissionControlLabelView.height(.underThumbnail, isCurrent: true)
        let frame = MissionControlOverlay.cocoaFrame(centeredOn: CGRect(x: 0, y: 28, width: 215, height: 90), size: CGSize(width: 60, height: height), primaryHeight: 1440)
        #expect(1440 - frame.maxY >= 122)
        #expect(1440 - frame.minY <= 144)
    }

    @Test func currentRingFitsInCollapsedBar() {
        // The collapsed bar is 40 pt high.
        #expect(MissionControlLabelView.outerHeight(.bar, isCurrent: true) <= 36)
        #expect(MissionControlLabelView.outerHeight(.bar, isCurrent: false) == MissionControlLabelView.height(.bar, isCurrent: false))
        // Under a thumbnail a ring standing clear of the label would not clear the thumbnail.
        #expect(!MissionControlLabelView.hasRing(.underThumbnail, isCurrent: true))
    }

    @Test func pillTextIsReadable() {
        for index in [Int?.none] + SpacePalette.nsColors.indices.map({ Optional($0) }) {
            for isCurrent in [false, true] {
                let colors = MissionControlLabelView.Colors(colorIndex: index, isCurrent: isCurrent)
                #expect(colors.fill.contrast(with: colors.text) >= 4.5, "color \(String(describing: index)), current \(isCurrent)")
            }
        }
    }

    @Test func collapsedLabelIsCentered() {
        // AX label at y 10…34 on a 1440-high primary screen.
        let frame = MissionControlOverlay.cocoaFrame(centeredOn: CGRect(x: 100, y: 10, width: 60, height: 24), size: CGSize(width: 100, height: 24), primaryHeight: 1440)
        #expect(frame == CGRect(x: 80, y: 1440 - 22 - 12, width: 100, height: 24))
    }

    @Test func thumbnailLabelGoesBelow() {
        let frame = MissionControlOverlay.cocoaFrame(centeredOn: CGRect(x: 0, y: 20, width: 200, height: 120), size: CGSize(width: 100, height: 24), primaryHeight: 1440)
        // Centered 15 pt below the thumbnail's bottom (AX y 140 → center 155).
        #expect(frame.midY == CGFloat(1285))
        #expect(frame.height == 24)
    }

    // macOS 27.2 reports a Space button's center and its whole size (thumbnail plus label).

    @Test func macOS27ExpandedButtonBecomesThumbnailFrame() {
        // Measured: button reported at (1350, 78) 245×129 in a 146 pt bar; its thumbnail is drawn at (1242, 28) 215×90.
        let frame = MissionControlReader.legacyFrame(
            center: CGPoint(x: 1350, y: 78), size: CGSize(width: 245, height: 129),
            bar: CGRect(x: 0, y: 0, width: 3440, height: 146), labelWidth: 69
        )
        #expect(frame == CGRect(x: 1242.5, y: 28.5, width: 215, height: 90))
    }

    @Test func macOS27CollapsedButtonBecomesLabelInBar() {
        // Measured: reported at (1586, -33) 245×129 in a 40 pt bar; the label is drawn centered on x 1586 in the bar.
        let bar = CGRect(x: 0, y: 0, width: 3440, height: 40)
        let frame = MissionControlReader.legacyFrame(
            center: CGPoint(x: 1586, y: -33), size: CGSize(width: 245, height: 129), bar: bar, labelWidth: 70
        )
        #expect(frame == CGRect(x: 1551, y: 8, width: 70, height: 24))
        let label = MissionControlLabel(displayIndex: 0, position: 0, title: "Desktop 1", frame: frame, barFrame: bar)
        #expect(label.visibleFrame == frame)
    }

    @Test func macOS27CollapsedLabelSitsAtTheBottomOfATallerBar() {
        // Measured on a display with a camera housing: the bar is 78 pt high and the native
        // label for the current Space is drawn at y 46…70, centered on the button's x.
        let bar = CGRect(x: 0, y: 0, width: 1800, height: 78)
        let frame = MissionControlReader.legacyFrame(
            center: CGPoint(x: 853, y: -33), size: CGSize(width: 168, height: 129), bar: bar, labelWidth: 70
        )
        #expect(frame == CGRect(x: 818, y: 46, width: 70, height: 24))
        let label = MissionControlLabel(displayIndex: 0, position: 0, title: "Desktop 2", frame: frame, barFrame: bar)
        #expect(label.visibleFrame == frame)
        #expect(MissionControlOverlay.placement(for: label.visibleFrame) == .bar)
    }

    @Test func macOS27SecondDisplayUsesItsOwnBar() {
        let bar = CGRect(x: -1440, y: -550, width: 1440, height: 40)
        let frame = MissionControlReader.legacyFrame(
            center: CGPoint(x: -720, y: -582), size: CGSize(width: 80, height: 129), bar: bar, labelWidth: 70
        )
        #expect(frame.midX == -720)
        #expect(frame.midY == bar.midY)
    }

    // macOS 27.2 spaces the collapsed labels 88–90 pt apart, 26.2 spaced them 97–100 pt apart.

    @Test func slotIsDistanceToNearestLabelOnSameDisplay() {
        let slots = MissionControlOverlay.slots([(0, 1586), (0, 1674), (0, 1763), (0, 1853), (1, -720)])
        #expect(slots.map(\.own) == [88, 88, 89, 90, .infinity])
        #expect(slots.map(\.tightestOnDisplay) == [88, 88, 88, 88, .infinity])
    }

    @Test func tightBarChipsFillTheirSlots() {
        let native = CGRect(x: 1551, y: 8, width: 70, height: 24)
        let current = MissionControlOverlay.fit(placement: .bar, isCurrent: true, nativeTitle: "Desktop 1", nativeFrame: native, slot: 88, tightestSlot: 88)
        let other = MissionControlOverlay.fit(placement: .bar, isCurrent: false, nativeTitle: "Desktop 2", nativeFrame: native, slot: 88, tightestSlot: 88)
        #expect(current.isTight && other.isTight)
        // Same size whether current or not, so nothing moves when the current Space changes.
        #expect(current == other)
        #expect(current.minWidth == current.maxWidth)
        // Covers the native pill (85 × 24 pt) and leaves a gap to the next chip.
        #expect(current.minWidth >= 85 && MissionControlLabelView.chipHeight > 24)
        #expect(current.maxWidth / 2 + other.maxWidth / 2 < 88)
        #expect(MissionControlLabelView.chipHeight <= 36)
        // The ring is drawn on the chip's edge and takes no room.
        #expect(MissionControlLabelView.ring(.bar, isCurrent: true, isTight: true) == .border)
        #expect(MissionControlLabelView.ring(.bar, isCurrent: false, isTight: true) == .none)
    }

    @Test func selectionFollowsLatestShortcutAndReleasesAfterConfirmation() {
        var selection = ThumbnailSelection()
        #expect(selection.update(pending: nil, active: 1, now: 0) == nil)
        #expect(selection.update(pending: 2, active: 2, now: 0.1) == 2)
        #expect(selection.update(pending: 3, active: 3, now: 0.2) == 3)
        #expect(selection.update(pending: nil, active: 3, now: 1.2) == 3)
        #expect(selection.update(pending: nil, active: 3, now: 1.3) == 3)
        #expect(selection.update(pending: nil, active: 3, now: 1.42) == 3)
        #expect(selection.update(pending: nil, active: 3, now: 1.55) == nil)
        #expect(selection.update(pending: 2, active: 2, now: 2) == 2)
        #expect(selection.update(pending: nil, active: 3, now: 4) == nil)
    }

    @Test func thumbnailSelectionUsesJustTheSwitchingDisplay() {
        let bar = CGRect(x: 0, y: 0, width: 1200, height: 146)
        let labels = row([353, 600, 847], bar: bar)
        let shown = layout.showing(layout.space(withID: 2)!)
        let selection = ThumbnailSelection.Row(labels: labels + [label(1, 0)], layout: shown, target: 2)
        #expect(selection?.selected == 1)
        #expect(selection?.frames == labels.map(\.frame))
        #expect(selection?.bounds == CGRect(x: 240, y: 23, width: 720, height: 100))
        #expect(shown.isVisible(shown.space(withID: 2)!))
        #expect(!shown.isVisible(shown.space(withID: 1)!))
        #expect(ThumbnailSelection.Row(labels: labels, layout: shown, target: 1) == nil)
        #expect(ThumbnailSelection.Row(labels: Array(labels.dropFirst()), layout: shown, target: 2) == nil)
        #expect(ThumbnailSelection.Row(labels: labels.reversed(), layout: shown, target: 2) == nil)
        #expect(ThumbnailSelection.Row(labels: row([353, 400, 847], bar: bar), layout: shown, target: 2) == nil)
    }

    @Test func outlineRequiresAStableExpandedRow() {
        let bar = CGRect(x: 0, y: 0, width: 1200, height: 146)
        let offset = row([453, 700, 947], bar: bar)
        let centered = row([353, 600, 847], bar: bar)
        let collapsed = centered.map {
            MissionControlLabel(displayIndex: 0, position: $0.position, title: "",
                                frame: CGRect(x: $0.frame.midX - 30, y: 8, width: 60, height: 24),
                                barFrame: CGRect(x: 0, y: 0, width: 1200, height: 40))
        }
        #expect(ThumbnailSelection.Row(labels: collapsed, layout: layout, target: 1) == nil)
        #expect(ThumbnailSelection.Row(labels: offset, layout: layout, target: 1) == nil)
        #expect(!MissionControlOverlay.rowMoved(from: collapsed.map(\.frame), to: centered.map(\.frame)))
        #expect(MissionControlOverlay.rowMoved(from: offset.map(\.frame), to: centered.map(\.frame)))
        #expect(!MissionControlOverlay.isSettled(centered, steadyFor: 0.2, recentering: true))
        #expect(MissionControlOverlay.isSettled(centered, steadyFor: 0.5, recentering: true))
    }

    @Test func smallRoundingChangesDoNotRestartTheRowAnimation() {
        let bar = CGRect(x: 0, y: 0, width: 1800, height: 174)
        let initial = row([559, 729.5, 900, 1070.5, 1241], bar: bar)
        let rounded = row([559.5, 730, 900.5, 1071, 1241.5], bar: bar)
        #expect(MissionControlOverlay.samePositions(initial, rounded))
        #expect(!MissionControlOverlay.samePositions(initial, row([561, 732, 902, 1073, 1243], bar: bar)))
        #expect(!MissionControlOverlay.samePositions(initial, Array(rounded.dropLast())))
        #expect(!MissionControlOverlay.samePositions(initial, rounded.reversed()))
    }

    @Test func onlyFormerSelectionsNeedTheirNativeOutlineCovered() throws {
        var selection = ThumbnailSelection()
        let labels = row([353, 600, 847], bar: CGRect(x: 0, y: 0, width: 1200, height: 146))
        func masks(_ id: UInt64) throws -> IndexSet {
            let shown = layout.showing(try #require(layout.space(withID: id)))
            let row = try #require(ThumbnailSelection.Row(labels: labels, layout: shown, target: id,
                                                          masking: selection.previousTargets))
            return row.masked
        }
        _ = selection.update(pending: nil, active: 1, now: 0)
        _ = selection.update(pending: 2, active: 2, now: 0.1)
        #expect(try masks(2) == [0])
        _ = selection.update(pending: 3, active: 3, now: 0.2)
        #expect(try masks(3) == [0, 1])
        _ = selection.update(pending: 2, active: 2, now: 0.3)
        #expect(try masks(2) == [0, 2])
        _ = selection.update(pending: nil, active: 2, now: 0.4)
        _ = selection.update(pending: nil, active: 2, now: 0.75)
        #expect(selection.previousTargets.isEmpty)
    }

    @Test func swipeHighlightsTheSameSpaceInTheBarAndThumbnailRow() throws {
        let expanded = row([353, 600, 847], bar: CGRect(x: 0, y: 0, width: 1200, height: 146))
        let compact = label(0, 1, CGRect(x: 570, y: 8, width: 60, height: 24))
        var swipe = SwipeSelection()
        var selection = ThumbnailSelection()
        swipe.receive(.began(0.015), layout: layout, pointerDisplayID: "A", now: 0)
        let shown = swipe.previewing(in: layout)
        let space = try #require(MissionControlOverlay.space(for: compact, in: shown))
        #expect(shown.isVisible(space))
        #expect(!layout.isVisible(space))
        let target = selection.update(pending: swipe.target?.id, active: shown.activeSpaceID, now: 0)
        #expect(target == space.id)
        #expect(ThumbnailSelection.Row(labels: expanded, layout: shown, target: shown.activeSpaceID)?.selected == 1)
        swipe.receive(.cancelled, layout: layout, pointerDisplayID: nil, now: 0.05)
        #expect(swipe.previewing(in: layout) == layout)
        #expect(selection.update(pending: swipe.target?.id, active: layout.activeSpaceID, now: 0.05) == nil)
    }

    @Test func newShortcutSupersedesAConfirmedBorder() {
        var selection = ThumbnailSelection()
        #expect(selection.update(pending: 2, active: 2, now: 0) == 2)
        #expect(selection.update(pending: nil, active: 2, now: 1) == 2)
        #expect(selection.update(pending: 1, active: 1, now: 1.05) == 1)
        #expect(selection.update(pending: 1, active: 1, now: 1.3) == 1)
        #expect(selection.update(pending: nil, active: 3, now: 1.4) == nil)
    }

    @Test func currentLabelUnderThumbnailHasRingOnItsEdge() {
        #expect(MissionControlLabelView.ring(.underThumbnail, isCurrent: true, isTight: false) == .border)
        #expect(MissionControlLabelView.ring(.underThumbnail, isCurrent: false, isTight: false) == .none)
        // It adds no height, so the label still clears the thumbnail.
        #expect(MissionControlLabelView.outerHeight(.underThumbnail, isCurrent: true) == MissionControlLabelView.height(.underThumbnail, isCurrent: true))
    }

    // macOS 27.2 reports a row one thumbnail too far right for about 0.45 s while the bar expands.

    private func row(_ centers: [CGFloat], bar: CGRect, display: Int = 0) -> [MissionControlLabel] {
        centers.enumerated().map { i, x in
            MissionControlLabel(displayIndex: display, position: i, title: "", frame: CGRect(x: x - 107.5, y: bar.minY + 28, width: 215, height: 90), barFrame: bar)
        }
    }

    @Test func hoverCentersOnlyOnceAfterRestingInAnOffsetRow() {
        var hover = HoverCentering()
        let bar = CGRect(x: 0, y: 0, width: 1200, height: 146)
        let offset = row([453, 700, 947], bar: bar)
        let point = CGPoint(x: 700, y: 10)
        func sample(_ time: Double, _ x: CGFloat = 700) -> CGPoint? {
            hover.destination(labels: offset, layout: layout, pointer: CGPoint(x: x, y: 10), busy: false, now: time)
        }
        #expect(sample(0, 650) == nil)
        #expect(sample(0.08) == nil)
        #expect(sample(0.15) == nil)
        #expect(sample(0.20) == CGPoint(x: 700, y: 150))
        #expect(sample(0.35) == nil)
        let compact = [label(0, 0, CGRect(x: 600, y: 8, width: 65, height: 24))]
        #expect(hover.destination(labels: compact, layout: layout, pointer: point, busy: false, now: 1) == nil)
        #expect(sample(2) == nil)
        #expect(sample(2.15) != nil)
    }

    @Test func hoverLeavesSettledOrBusyRowsAlone() {
        let bar = CGRect(x: 0, y: 0, width: 1200, height: 146)
        let offset = row([453, 700, 947], bar: bar)
        let centered = row([353, 600, 847], bar: bar)
        let point = CGPoint(x: 700, y: 10)
        for (labels, cursor, busy) in [
            (centered, point, false), (offset, point, true),
            (offset, CGPoint(x: 700, y: 200), false), (Array(offset.dropLast()), point, false)
        ] {
            var hover = HoverCentering()
            #expect(hover.destination(labels: labels, layout: layout, pointer: cursor, busy: busy, now: 0) == nil)
            #expect(hover.destination(labels: labels, layout: layout, pointer: cursor, busy: false, now: 0.2) == nil)
        }
        var expired = HoverCentering()
        #expect(expired.destination(labels: offset, layout: layout, pointer: point, busy: false, now: 0) == nil)
        #expect(expired.destination(labels: offset, layout: layout, pointer: point, busy: false, now: 0.6) == nil)
    }

    @Test func labelsWaitForTheFinalRow() {
        let bar = CGRect(x: 0, y: 0, width: 3440, height: 146)
        let passing = row([1584, 1831, 2078, 2325], bar: bar)
        let final = row([1350, 1597, 1844, 2091], bar: bar)
        #expect(!MissionControlOverlay.isSettled(passing, steadyFor: 0.4))
        #expect(!MissionControlOverlay.isSettled(final, steadyFor: 0.05))
        #expect(MissionControlOverlay.isSettled(final, steadyFor: 0.15))
        // Both displays must have arrived.
        let second = row([-719], bar: CGRect(x: -1440, y: -550, width: 1440, height: 146), display: 1)
        #expect(MissionControlOverlay.isSettled(final + second, steadyFor: 0.15))
        #expect(!MissionControlOverlay.isSettled(passing + second, steadyFor: 0.15))
        // A row that never centers still shows in the end.
        #expect(MissionControlOverlay.isSettled(passing, steadyFor: 0.8))
    }

    @Test func roomyBarKeepsRingOutsideCapsule() {
        let native = CGRect(x: 1538, y: 8, width: 65, height: 24)
        let current = MissionControlOverlay.fit(placement: .bar, isCurrent: true, nativeTitle: "Desktop 1", nativeFrame: native, slot: 97, tightestSlot: 97)
        let other = MissionControlOverlay.fit(placement: .bar, isCurrent: false, nativeTitle: "Desktop 2", nativeFrame: native, slot: 97, tightestSlot: 97)
        #expect(!current.isTight)
        #expect(MissionControlLabelView.ring(.bar, isCurrent: true, isTight: false) == .outside)
        let ring = MissionControlLabelView.ringWidth + MissionControlLabelView.ringGap
        #expect(current.maxWidth / 2 + ring + other.maxWidth / 2 <= 97)
    }

    @Test func onlyLabelOnDisplayIsNotLimited() {
        let fit = MissionControlOverlay.fit(placement: .bar, isCurrent: false, nativeTitle: "Desktop 5", nativeFrame: CGRect(x: 0, y: 8, width: 70, height: 24), slot: .infinity, tightestSlot: .infinity)
        #expect(fit.maxWidth == .infinity && !fit.isTight)
    }
}
