import AppKit
import SwiftUI

struct SwitcherView: View {
    @Bindable var model: SwitcherModel
    private var listHeight: CGFloat { model.listHeight }
    static let width: CGFloat = 520
    static let rowHeight: CGFloat = 36
    static let rowSpacing: CGFloat = Theme.Spacing.xxs
    static let sectionHeight: CGFloat = 28

    static func listHeight(for rows: [SwitcherRow]) -> CGFloat {
        let sections = rows.filter { $0.sectionTitle != nil }.count
        let content = CGFloat(rows.count) * (rowHeight + rowSpacing) + CGFloat(sections) * sectionHeight + Theme.Spacing.s * 2
        return min(400, content)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.tertiary)
                SwitcherSearchField(model: model, placeholder: String(localized: "Jump to Space…"))
            }
            .padding(.horizontal, Theme.Spacing.l + Theme.Spacing.xs)
            .frame(height: 54)

            Rectangle().fill(Theme.Color.line).frame(height: 1)

            let rows = model.rows
            if rows.isEmpty {
                Text("No matching Space")
                    .font(Theme.Font.small)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: listHeight)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: Self.rowSpacing) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if let title = row.sectionTitle {
                                    Text(title)
                                        .font(Theme.Font.caption.weight(.medium))
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, Theme.Spacing.m)
                                        .frame(height: Self.sectionHeight, alignment: .bottomLeading)
                                }
                                SwitcherRowView(row: row, isSelected: index == model.selection)
                                    .id(row.id)
                                    .onTapGesture {
                                        model.selection = index
                                        model.submit()
                                    }
                            }
                        }
                        .padding(Theme.Spacing.s)
                    }
                    .scrollIndicators(.never)
                    .frame(height: listHeight, alignment: .top)
                    .onChange(of: model.selection) { _, new in
                        if rows.indices.contains(new) { proxy.scrollTo(rows[new].id) }
                    }
                }
            }

            Rectangle().fill(Theme.Color.line).frame(height: 1)
            HStack(spacing: Theme.Spacing.l) {
                hint("↩", String(localized: "Jump"))
                hint("⌘↩", String(localized: "Edit"))
                Spacer()
                hint("esc", String(localized: "Close"))
            }
            .padding(.horizontal, Theme.Spacing.l + Theme.Spacing.xs)
            .frame(height: 34)
        }
        .frame(width: Self.width)
        .background(VisualEffectBackground(material: .popover))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.l, style: .continuous).strokeBorder(Theme.Color.lineStrong, lineWidth: 0.5))
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: Theme.Spacing.xs + 2) {
            Keycap(key: key)
            Text(label).font(Theme.Font.caption).foregroundStyle(.secondary)
        }
    }
}

private struct SwitcherRowView: View {
    let row: SwitcherRow
    let isSelected: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.s + 2) {
            SpaceMark(icon: row.icon, colorIndex: row.colorIndex, size: 16)
            Text(row.name)
                .font(Theme.Font.body)
                .lineLimit(1)
            if row.isPinnedPrevious {
                Text("Previous")
                    .font(Theme.Font.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: Theme.Spacing.s)
            if row.isActive {
                Text("Current")
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
            }
            if let digit = row.digit, !row.isPinnedPrevious {
                Keycap(key: String(digit))
                    .monospacedDigit()
                    .opacity(isSelected ? 1 : 0.7)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
        .frame(height: SwitcherView.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous)
                .fill(isSelected ? Theme.Color.accentSoft : .clear)
        )
        .contentShape(Rectangle())
        .animation(Theme.Motion.standard, value: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Takes keyboard focus as soon as it is in a window. SwiftUI creates the field some
/// time after the panel is shown, so the panel cannot reliably find it to focus it.
final class FocusingTextField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        window.makeFirstResponder(self)
        // Again on the next turn, in case the panel became key after this.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, self.currentEditor() == nil else { return }
            window.makeFirstResponder(self)
        }
    }
}

/// An NSTextField so arrow keys, Return, ⌘Return and Esc can be intercepted
/// before the field editor consumes them.
struct SwitcherSearchField: NSViewRepresentable {
    let model: SwitcherModel
    let placeholder: String

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 18)
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.cell?.lineBreakMode = .byTruncatingTail
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != model.query { field.stringValue = model.query }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        let model: SwitcherModel
        init(model: SwitcherModel) { self.model = model }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            let text = field.stringValue
            if model.handleDigit(text) {
                field.stringValue = ""
                return
            }
            model.query = text
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if let event = NSApp.currentEvent, event.type == .keyDown,
               event.keyCode == 36 || event.keyCode == 76,
               event.modifierFlags.contains(.command) {
                model.edit()
                return true
            }
            switch selector {
            case #selector(NSResponder.moveUp(_:)): model.moveSelection(-1)
            case #selector(NSResponder.moveDown(_:)): model.moveSelection(1)
            case #selector(NSResponder.insertNewline(_:)): model.submit()
            case #selector(NSResponder.cancelOperation(_:)): model.onClose?()
            default: return false
            }
            return true
        }
    }
}
