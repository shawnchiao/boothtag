import AppKit
import SwiftUI

/// A floating panel that takes keyboard input without activating Boothtag,
/// so the app you were in stays frontmost.
final class SwitcherPanel: NSPanel {
    var onResignKey: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

@MainActor
final class SwitcherController {
    private let app: AppModel
    // Built once and reused: the search field then already exists, and holds keyboard
    // focus, the moment the panel opens. (SwiftUI creates a new field a frame late.)
    private let model: SwitcherModel
    private var panel: SwitcherPanel?
    private var hosting: NSHostingView<SwitcherView>?
    var openEditor: ((String) -> Void)?

    init(app: AppModel) {
        self.app = app
        model = SwitcherModel(app: app)
        model.onJump = { [weak self] space in
            self?.close()
            self?.app.jump(to: space)
        }
        model.onEdit = { [weak self] space in
            // Open Settings while the panel still has keyboard focus, then close the panel:
            // focus passes straight to Settings instead of back to the previous app.
            self?.openEditor?(space.key)
            self?.close()
        }
        model.onClose = { [weak self] in self?.close() }
    }

    var isOpen: Bool { panel?.isVisible == true }

    func toggle() { isOpen ? close() : show() }

    /// Builds the panel ahead of the first use, so the first open is as fast as the rest.
    func prepare() {
        guard panel == nil else { return }
        model.reset()
        let panel = SwitcherPanel()
        let hosting = NSHostingView(rootView: SwitcherView(model: model))
        panel.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        self.panel = panel
        self.hosting = hosting
    }

    func show() {
        app.refresh()
        prepare()
        guard let panel, let hosting else { return }
        model.reset()
        // Re-evaluate now, so the size below is for the current list of Spaces.
        hosting.rootView = SwitcherView(model: model)
        let field = Self.firstTextField(in: hosting)
        field?.stringValue = ""

        let size = hosting.fittingSize
        let screen = Foreground.currentScreen()
        if let frame = screen?.visibleFrame {
            let origin = NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - frame.height * 0.22 - size.height)
            panel.setFrame(NSRect(origin: origin, size: size), display: false)
        }
        panel.onResignKey = { [weak self] in self?.close() }
        panel.alphaValue = Theme.Motion.reduceMotion ? 1 : 0
        panel.makeKeyAndOrderFront(nil)
        if let field { panel.makeFirstResponder(field) }
        if !Theme.Motion.reduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 1, 0.5, 1)
                panel.animator().alphaValue = 1
            }
        }
        panel.invalidateShadow()
    }

    #if DEBUG
    /// Where keyboard focus is right now, for diagnosing focus problems.
    var focusReport: String {
        guard let panel else { return "no panel" }
        let responder = panel.firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
        let field = panel.contentView.flatMap(Self.firstTextField)
        return "visible=\(panel.isVisible) key=\(panel.isKeyWindow) appActive=\(NSApp.isActive) firstResponder=\(responder) fieldFound=\(field != nil) fieldIsEditing=\(field?.currentEditor() != nil) frontApp=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?") query=\"\(model.query)\" rows=\(model.rows.count) selection=\(model.selection)"
    }

    func debugEdit() { model.edit() }

    /// Sends a key press through the app's normal event routing, as if typed.
    func debugType(_ characters: String, keyCode: UInt16) {
        guard let panel else { return }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: panel.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode) {
                NSApp.sendEvent(event)
            }
        }
    }
    #endif

    func close() {
        guard let panel, panel.isVisible else { return }
        panel.onResignKey = nil
        panel.orderOut(nil)
    }

    private static func firstTextField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        for sub in view.subviews {
            if let found = firstTextField(in: sub) { return found }
        }
        return nil
    }
}
