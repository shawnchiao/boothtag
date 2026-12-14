import AppKit
import SwiftUI

/// While Mission Control is open, covers every label in its Spaces bar with a capsule
/// showing the Space's icon and name. Spaces without a custom name keep the title macOS gives them.
@MainActor
final class MissionControlOverlay {
    static let centerOnHoverKey = "centerPreviewsOnHover"
    static let enabledKey = "showNamesInMissionControl"

    private let model: AppModel
    private let reader = MissionControlReader()
    private var timer: Timer?
    private var windows: [NSPanel] = []
    private var lastLabels: [MissionControlLabel] = []
    private var selection = ThumbnailSelection()
    private var swipeSelection = SwipeSelection()
    private var pendingExit: MissionControlExit?
    private var outlinePanel: NSPanel?
    private var isOpen = false
    /// Created the first time it is needed, and kept. Nil when macOS has no such functions.
    private lazy var overlaySpace = OverlaySpace()
    /// Window numbers of the panels already in `overlaySpace`.
    private var panelsInOverlaySpace: Set<Int> = []
    /// The label frames macOS last reported, and since when it has reported them.
    private var lastFrames: [CGRect] = []
    private var framesChangedAt = Date.distantPast
    private var recentering = false
    private var hoverCentering = HoverCentering()
    private var requestedCentering = false
    /// Runs only while Mission Control is open.
    private let shortcutWatcher = SpaceShortcutWatcher()
    /// When Mission Control's labels were last read in full.
    private var lastReadAt = Date.distantPast

    init(model: AppModel) {
        self.model = model
        UserDefaults.standard.register(defaults: [
            Self.enabledKey: true,
            Self.centerOnHoverKey: CommandLine.arguments.contains("--try-hover-centering"),
        ])
        shortcutWatcher.onInterrupt = { [weak self] in
            self?.pendingExit = nil
            self?.swipeSelection = SwipeSelection()
            self?.model.cancelNavigation()
        }
        shortcutWatcher.onConfirm = { [weak self] in self?.exitAtSelection() ?? false }
        shortcutWatcher.onSwipe = { [weak self] swipe in
            guard let self else { return }
            if self.pendingExit != nil {
                self.pendingExit?.observe(swipe)
                return
            }
            guard self.isOpen, !self.lastLabels.isEmpty, NSEvent.pressedMouseButtons == 0 else { return }
            var pointer: String?
            if case .began = swipe {
                self.model.cancelNavigation()
                if self.model.layout.displays.count > 1 { pointer = AppModel.displayIDUnderPointer() }
            }
            guard self.model.pendingSpaceID == nil else { return }
            let old = self.swipeSelection.target
            self.swipeSelection.receive(swipe, layout: self.model.layout,
                                        pointerDisplayID: pointer,
                                        now: ProcessInfo.processInfo.systemUptime)
            if old != self.swipeSelection.target { self.renderSelection() }
        }
        shortcutWatcher.onMove = { [weak self] step, hotkeys in
            guard let self, self.isOpen, self.pendingExit == nil, !self.lastLabels.isEmpty, NSEvent.pressedMouseButtons == 0 else { return false }
            self.swipeSelection = SwipeSelection()
            let handled = self.model.userPressedMoveSpace(by: step, hotkeys: hotkeys)
            self.renderSelection()
            return handled
        }
    }

    private func exitAtSelection() -> Bool {
        guard isOpen, !lastLabels.isEmpty, NSEvent.pressedMouseButtons == 0 else { return false }
        if pendingExit != nil { return true }
        let now = ProcessInfo.processInfo.systemUptime
        guard var exit = MissionControlExit(layout: model.layout, swipe: swipeSelection, now: now),
              reader.canPress(exit.target) else { return false }
        if !exit.waitingForLift {
            // On failure the original key event can still pass through to macOS.
            guard reader.press(exit.target) else { return false }
            exit.didPress(now: now)
        }
        pendingExit = exit
        model.cancelNavigation()
        return true
    }

    /// Render after returning from the event tap, without waiting for another AX traversal.
    private func renderSelection() {
        DispatchQueue.main.async { [weak self] in
            // An offset row can move as switching starts. Wait for fresh frames there.
            guard let self, self.isOpen, !self.lastLabels.isEmpty,
                  Self.rowsAreCentered(self.lastLabels) else { return }
            self.update(with: self.lastLabels)
            CATransaction.flush()
        }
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
        guard UserDefaults.standard.bool(forKey: Self.enabledKey), SpaceSwitcher.canPostEvents else {
            close()
            return
        }
        switch reader.missionControl() {
        case .closed:
            close()
        case .unknown:
            closeIfUnreadableTooLong()
        case .open(let mc):
            if !isOpen {
                isOpen = true
                lastReadAt = Date()
                // Where WindowManager draws Mission Control (macOS 27), the new Space is reported a second late.
                if reader.isHostedByWindowManager { shortcutWatcher.start() }
                // Follow the Spaces bar closely while it animates and while it expands on hover.
                schedule(interval: 1.0 / 30.0)
            }
            guard var labels = reader.labels(in: mc, layout: model.layout) else {
                closeIfUnreadableTooLong()
                return
            }
            if reader.isHostedByWindowManager, Self.samePositions(lastLabels, labels) {
                labels = lastLabels
            }
            lastReadAt = Date()
            if let exit = pendingExit {
                let now = ProcessInfo.processInfo.systemUptime
                if exit.shouldPress(now: now) {
                    // The original gesture must finish in Mission Control or
                    // its final phase can switch the desktop again outside it.
                    guard reader.press(exit.target) else {
                        pendingExit = nil
                        swipeSelection = SwipeSelection()
                        return
                    }
                    pendingExit?.didPress(now: now)
                }
                if pendingExit?.expired(now: now) == false { return }
                pendingExit = nil
                swipeSelection = SwipeSelection()
                model.refresh()
            }
            if reader.isHostedByWindowManager, !labels.isEmpty { model.advanceNavigation() }
            if swipeSelection.waitingForSystem { model.refresh() }
            if !swipeSelection.isActive, reader.isHostedByWindowManager, UserDefaults.standard.bool(forKey: Self.centerOnHoverKey),
               hoverCentering.observe(labels, model: model) {
                requestedCentering = true
            }
            lastLabels = labels
            update(with: labels)
        }
    }

    private func close() {
        guard isOpen else { return }
        isOpen = false
        shortcutWatcher.stop()
        reader.clearButtons()
        pendingExit = nil
        swipeSelection = SwipeSelection()
        model.cancelNavigation()
        hoverCentering = HoverCentering()
        requestedCentering = false
        hideAll()
        schedule(interval: 0.25)
    }

    /// A read that fails says nothing about Mission Control: the labels stay as they are.
    /// If reads keep failing, hide them instead of leaving them on screen for good.
    private func closeIfUnreadableTooLong() {
        lastLabels = []
        if isOpen, Date().timeIntervalSince(lastReadAt) > Self.unreadableLimit { close() }
    }

    static let unreadableLimit: TimeInterval = 0.5

    private func update(with labels: [MissionControlLabel]) {
        #if DEBUG
        FrameLog.record(labels)
        #endif
        if model.pendingSpaceID != nil { swipeSelection = SwipeSelection() }
        swipeSelection.reconcile(layout: model.layout, now: ProcessInfo.processInfo.systemUptime)
        let layout = swipeSelection.previewing(in: model.layout)
        let pending = swipeSelection.target?.id ?? model.pendingSpaceID
        // Every label is covered, customized or not: the native text is too dim to read on the bar.
        let entries = labels.compactMap { label in Self.space(for: label, in: layout).map { (label, $0) } }

        while windows.count < entries.count { windows.append(makePanel()) }
        let slots = Self.slots(entries.map { (display: $0.0.displayIndex, centerX: $0.0.visibleFrame.midX) })

        // Where WindowManager draws Mission Control, the frames it reports jump instead of following
        // the bar's animation, and pass through a layout that is not the final one. Show the labels
        // only where they will stay.
        var isSettled = true
        if reader.isHostedByWindowManager {
            let frames = entries.map { $0.0.visibleFrame }
            if frames != lastFrames {
                recentering = (requestedCentering || pending != nil)
                    && Self.rowMoved(from: lastFrames, to: frames)
                requestedCentering = false
                lastFrames = frames
                framesChangedAt = Date()
            }
            let steadyFor = Date().timeIntervalSince(framesChangedAt)
            isSettled = Self.isSettled(entries.map { $0.0 }, steadyFor: steadyFor,
                                       recentering: recentering)
        }

        NSAnimationContext.beginGrouping()
        defer { NSAnimationContext.endGrouping() }
        var changedPanels: [NSPanel] = []
        for (i, panel) in windows.enumerated() {
            guard i < entries.count else {
                fadeOut(panel)
                continue
            }
            let (label, space) = entries[i]
            let frame = label.visibleFrame
            let placement = Self.placement(for: frame)
            let isCurrent = layout.isVisible(space)
            let fit = Self.fit(
                placement: placement, isCurrent: isCurrent, nativeTitle: label.title, nativeFrame: frame,
                slot: slots[i].own, tightestSlot: slots[i].tightestOnDisplay
            )
            let view = MissionControlLabelView(
                name: model.customName(space) ?? (label.title.isEmpty ? model.defaultName(space) : label.title),
                icon: model.icon(space),
                colors: .init(colorIndex: model.colorIndex(space), isCurrent: isCurrent),
                placement: placement,
                isCurrent: isCurrent,
                minWidth: fit.minWidth,
                maxWidth: fit.maxWidth,
                isTight: fit.isTight
            )
            let hosting = panel.contentView as? NSHostingView<MissionControlLabelView>
            let changed = hosting?.rootView != view
            if changed {
                if let hosting { hosting.rootView = view }
                else { panel.contentView = NSHostingView(rootView: view) }
            }
            let size = changed ? (panel.contentView?.fittingSize ?? .zero) : panel.frame.size
            let destination = Self.cocoaFrame(centeredOn: frame, size: size)
            if panel.frame != destination { panel.setFrame(destination, display: false) }
            if isSettled {
                if changed && panel.isVisible { changedPanels.append(panel) }
                fadeIn(panel)
            } else if panel.isVisible {
                panel.orderOut(nil)
            }
        }
        // Commit both labels and the outline together, after computing all the new frames.
        changedPanels.forEach { $0.displayIfNeeded() }
        updateOutline(labels: labels, settled: isSettled, layout: layout, pending: pending)
    }

    private func updateOutline(labels: [MissionControlLabel], settled: Bool, layout: SpaceLayout, pending: UInt64?) {
        let active = layout.activeSpaceID
        let target = selection.update(pending: pending, active: active, now: ProcessInfo.processInfo.systemUptime)
        guard reader.isHostedByWindowManager, settled,
              let row = ThumbnailSelection.Row(labels: labels, layout: layout, target: active,
                                               masking: selection.previousTargets),
              let height = NSScreen.screens.first?.frame.height, let overlaySpace else {
            if outlinePanel?.isVisible == true { outlinePanel?.orderOut(nil) }
            return
        }
        let panel = outlinePanel ?? makePanel()
        if outlinePanel == nil {
            let outline = ThumbnailOutlineView()
            outline.wantsLayer = true
            panel.contentView = outline
            outlinePanel = panel
        }
        let bounds = row.bounds
        let frame = CGRect(x: bounds.minX, y: height - bounds.maxY, width: bounds.width, height: bounds.height)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        // Prepare the empty panel while the bar expands to keep window creation off the key path.
        (panel.contentView as? ThumbnailOutlineView)?.row = target == nil ? nil : row
        if !panel.isVisible {
            panel.orderFrontRegardless()
            if panelsInOverlaySpace.insert(panel.windowNumber).inserted { overlaySpace.add(panel) }
        }
        panel.displayIfNeeded()
    }

    /// On the first swipe WindowManager can round a centered row by half a
    /// point. Moving or hiding panels then can lose them for the entire slide.
    /// Compare against the last accepted positions so real motion accumulates.
    static func samePositions(_ previous: [MissionControlLabel], _ current: [MissionControlLabel]) -> Bool {
        guard previous.count == current.count else { return false }
        return zip(previous, current).allSatisfy { a, b in
            a.displayIndex == b.displayIndex && a.position == b.position && a.title == b.title
                && a.barFrame == b.barFrame && a.frame.size == b.frame.size
                && abs(a.frame.midX - b.frame.midX) <= 1 && abs(a.frame.midY - b.frame.midY) <= 1
        }
    }

    /// While the pointer rests over a thumbnail, WindowManager can leave the row off-center
    /// until the first shortcut. AX jumps straight to the end of the horizontal slide.
    static func rowMoved(from previous: [CGRect], to current: [CGRect]) -> Bool {
        guard previous.count == current.count else { return false }
        return zip(previous, current).contains { old, new in
            placement(for: old) == .underThumbnail && placement(for: new) == .underThumbnail
                && abs(old.midX - new.midX) > 12
        }
    }

    /// Whether the reported label frames are where the labels will stay.
    ///
    /// Measured on macOS 27.2: when the bar expands, the frames first jump to a row that starts
    /// about one thumbnail too far right, hold there for about 0.45 s, then jump to the final row.
    /// A final row is centered on its bar; that one is not. After 0.7 s without change, any row counts.
    static func isSettled(_ labels: [MissionControlLabel], steadyFor: TimeInterval,
                          recentering: Bool = false) -> Bool {
        if steadyFor >= 0.7 { return true }
        guard steadyFor >= (recentering ? 0.45 : 0.1) else { return false }
        return rowsAreCentered(labels)
    }

    private static func rowsAreCentered(_ labels: [MissionControlLabel]) -> Bool {
        Dictionary(grouping: labels, by: \.displayIndex).values.allSatisfy(ThumbnailSelection.Row.isCentered)
    }

    /// A frame taller than the collapsed bar (40 pt) is a thumbnail.
    static func placement(for frame: CGRect) -> MissionControlLabelView.Placement {
        frame.height > 40 ? .underThumbnail : .bar
    }

    /// For each label, the distance to its nearest neighbor on the same display, and the
    /// smallest such distance on that display. `.infinity` for a display's only label.
    static func slots(_ labels: [(display: Int, centerX: CGFloat)]) -> [(own: CGFloat, tightestOnDisplay: CGFloat)] {
        let own = labels.enumerated().map { i, label in
            labels.enumerated()
                .filter { $0.offset != i && $0.element.display == label.display }
                .map { abs($0.element.centerX - label.centerX) }
                .min() ?? .infinity
        }
        return labels.enumerated().map { i, label in
            let tightest = labels.indices.filter { labels[$0].display == label.display }.map { own[$0] }.min() ?? .infinity
            return (own[i], tightest)
        }
    }

    struct Fit: Equatable {
        let minWidth: CGFloat
        let maxWidth: CGFloat
        /// The bar's labels sit side by side with no room between them (macOS 27): every label
        /// is drawn as a chip that fills its slot, instead of a capsule.
        let isTight: Bool
    }

    /// Below this distance between labels, a capsule with a ring 4 pt outside it would touch its neighbors.
    /// macOS 26.2 spaces the collapsed labels 97–100 pt apart. macOS 27.2 spaces them 88–90 pt apart,
    /// and its pill for the current Space (85 × 24 pt, corner radius about 6) fills the slot but for 3 pt.
    static let tightSlot: CGFloat = 94

    /// How wide a capsule may be: wide enough to hide what macOS draws, and narrow enough to
    /// stay clear of the neighboring capsules. Longer names are truncated.
    static func fit(placement: MissionControlLabelView.Placement, isCurrent: Bool, nativeTitle: String, nativeFrame: CGRect, slot: CGFloat, tightestSlot: CGFloat) -> Fit {
        let base = minWidth(placement: placement, isCurrent: isCurrent, nativeTitle: nativeTitle, nativeFrame: nativeFrame)
        switch placement {
        case .underThumbnail:
            return Fit(minWidth: base, maxWidth: max(base, slot - 12), isTight: false)
        case .bar:
            if tightestSlot < tightSlot {
                // Every chip has the size that covers the native pill, current or not: nothing moves
                // when the current Space changes, and the native pill never shows beside a label.
                let width = max(40, slot - 2)
                return Fit(minWidth: width, maxWidth: width, isTight: true)
            }
            if isCurrent { return Fit(minWidth: base, maxWidth: max(base, slot), isTight: false) }
            let maxWidth = max(40, slot - 12)
            return Fit(minWidth: min(base, maxWidth), maxWidth: maxWidth, isTight: false)
        }
    }

    private func fadeIn(_ panel: NSPanel) {
        guard !panel.isVisible else { return }
        panel.alphaValue = Theme.Motion.reduceMotion ? 1 : 0
        panel.orderFrontRegardless()
        // Once is enough: the panel stays in the space when it is ordered out and back in.
        if reader.isHostedByWindowManager, panelsInOverlaySpace.insert(panel.windowNumber).inserted {
            overlaySpace?.add(panel)
        }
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
        let isThumbnail = placement(for: axFrame) == .underThumbnail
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
        outlinePanel?.orderOut(nil)
        selection = ThumbnailSelection()
        lastLabels = []
        lastFrames = []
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
    /// Longer names are truncated.
    var maxWidth: CGFloat = .infinity
    /// See `MissionControlOverlay.Fit.isTight`.
    var isTight = false

    var isChip: Bool { isTight && placement == .bar }
    var height: CGFloat { isChip ? Self.chipHeight : Self.height(placement, isCurrent: isCurrent) }

    /// Chips are 2 pt higher than the native pill they cover, and a little rounder than its corners.
    static let chipHeight: CGFloat = 26
    static let chipRadius: CGFloat = 7

    enum Ring: Equatable { case none, outside, border }

    /// Around the Space on screen. In a roomy bar it stands 2 pt clear of the capsule. On a chip,
    /// and under a thumbnail (where a ring standing clear would touch the thumbnail), it is drawn on the edge.
    static func ring(_ placement: Placement, isCurrent: Bool, isTight: Bool) -> Ring {
        guard isCurrent else { return .none }
        return hasRing(placement, isCurrent: isCurrent) && !isTight ? .outside : .border
    }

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

    /// A ring standing clear of the label: only in the collapsed bar.
    static func hasRing(_ placement: Placement, isCurrent: Bool) -> Bool {
        placement == .bar && isCurrent
    }

    /// Height of the whole view, ring included.
    static func outerHeight(_ placement: Placement, isCurrent: Bool) -> CGFloat {
        height(placement, isCurrent: isCurrent) + (hasRing(placement, isCurrent: isCurrent) ? 2 * (ringWidth + ringGap) : 0)
    }

    /// A capsule, or a rounded rectangle for a chip. Circular corners: see the ring below.
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: isChip ? Self.chipRadius : height / 2, style: .circular)
    }

    private var title: some View {
        Text(name)
            .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
            .foregroundStyle(colors.text.color)
            .lineLimit(1)
    }

    var body: some View {
        let ring = Self.ring(placement, isCurrent: isCurrent, isTight: isTight)
        HStack(spacing: 4) {
            if let icon {
                SpaceMark(icon: icon, colorIndex: nil, size: 11, tint: colors.text.color)
            }
            // Use a stable text width under thumbnails. Resizing a panel while changing
            // the selection can leave the previous label highlighted for an extra frame.
            if placement == .underThumbnail {
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .hidden()
                    .overlay { title }
            } else {
                title
            }
        }
        .padding(.horizontal, isChip ? 7 : 10)
        .frame(minWidth: minWidth, maxWidth: max(minWidth, maxWidth), minHeight: height)
        .background(shape.fill(colors.fill.color))
        .overlay {
            if ring == .border { shape.strokeBorder(Self.ringColor.color, lineWidth: Self.ringWidth) }
        }
        .padding(ring == .outside ? Self.ringWidth + Self.ringGap : 0)
        .overlay {
            if ring == .outside {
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
