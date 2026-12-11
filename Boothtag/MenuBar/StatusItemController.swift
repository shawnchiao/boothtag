import AppKit

/// The menu bar item: current Space's badge and name, plus a menu of all Spaces.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    var openSwitcher: (() -> Void)?
    var openSettings: ((String?) -> Void)?
    var openSetupGuide: (() -> Void)?

    init(model: AppModel) {
        self.model = model
        super.init()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.imagePosition = .imageLeading
        observeChanges { [weak self] in self?.updateButton() }
    }

    private func updateButton() {
        guard let button = statusItem.button else { return }
        guard let space = model.layout.activeSpace else {
            button.image = nil
            button.title = "Boothtag"
            return
        }
        let mark = MarkRenderer.image(icon: model.icon(space), colorIndex: model.colorIndex(space))
        button.image = mark
        var name = model.displayName(space)
        if name.count > 28 { name = String(name.prefix(27)) + "…" }
        button.title = mark == nil ? name : " " + name
        button.setAccessibilityLabel(String(localized: "Current Space: \(name)"))
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let layout = model.layout
        let multipleDisplays = layout.displays.count > 1
        for display in layout.displays {
            if multipleDisplays {
                menu.addItem(.sectionHeader(title: model.displayName(ofDisplay: display.displayID)))
            }
            for space in display.spaces {
                let item = NSMenuItem(title: model.displayName(space), action: #selector(jumpToSpace(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = space.key
                item.image = MarkRenderer.image(icon: model.icon(space), colorIndex: model.colorIndex(space))
                item.state = space.id == layout.activeSpaceID ? .on : .off
                menu.addItem(item)
            }
        }
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Quick Switcher"), #selector(showSwitcher)))
        menu.addItem(makeItem(String(localized: "Rename Current Space…"), #selector(renameCurrent)))
        menu.addItem(makeItem(String(localized: "Edit Spaces…"), #selector(editSpaces)))
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Setup Guide…"), #selector(showSetupGuide)))
        menu.addItem(makeItem(String(localized: "Settings…"), #selector(showSettings), key: ","))
        #if DEBUG
        menu.addItem(makeItem("Debug: Probe Mission Control (open it within 15 s)", #selector(probeMissionControl)))
        #endif
        menu.addItem(.separator())
        menu.addItem(makeItem(String(localized: "Quit Boothtag"), #selector(quit), key: "q"))
    }

    private func makeItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // MARK: Actions

    @objc private func jumpToSpace(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let space = model.layout.space(forKey: key) else { return }
        model.jump(to: space)
    }

    @objc private func showSwitcher() { openSwitcher?() }
    @objc private func editSpaces() { openSettings?(model.layout.activeSpace?.key) }
    @objc private func showSettings() { openSettings?(nil) }
    @objc private func showSetupGuide() { openSetupGuide?() }
    #if DEBUG
    @objc private func probeMissionControl() { MissionControlProbe.run() }
    #endif

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func renameCurrent() {
        guard let space = model.layout.activeSpace else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename Space")
        alert.informativeText = String(localized: "Leave empty to use “\(model.defaultName(space))”.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = model.store.info(for: space.key)?.name ?? ""
        field.placeholderString = model.defaultName(space)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.window.initialFirstResponder = field
        Foreground.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        model.store.update(space) { $0.name = name.isEmpty ? nil : name }
    }
}
