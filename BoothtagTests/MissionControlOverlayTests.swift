import CoreGraphics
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
        // Under a thumbnail macOS rings the thumbnail itself, and a ring there would not clear it.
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
}
