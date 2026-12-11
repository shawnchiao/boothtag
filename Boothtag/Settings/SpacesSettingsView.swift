import KeyboardShortcuts
import SwiftUI

struct SpacesSettingsView: View {
    let app: AppModel
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        HStack(spacing: 0) {
            List(selection: $navigation.selectedSpaceKey) {
                ForEach(app.layout.displays) { display in
                    Section(app.layout.displays.count > 1 ? app.displayName(ofDisplay: display.displayID) : String(localized: "Spaces")) {
                        ForEach(display.spaces) { space in
                            HStack(spacing: Theme.Spacing.s) {
                                SpaceMark(icon: app.icon(space), colorIndex: app.colorIndex(space), size: 13)
                                Text(app.displayName(space)).lineLimit(1)
                                Spacer(minLength: Theme.Spacing.xs)
                                if space.id == app.layout.activeSpaceID {
                                    Text("Current")
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tag(space.key)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(width: 220)

            if let key = navigation.selectedSpaceKey, let space = app.layout.space(forKey: key) {
                SpaceEditor(app: app, space: space)
                    .id(space.key)
            } else {
                Text("Select a Space")
                    .font(Theme.Font.small)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct SpaceEditor: View {
    let app: AppModel
    let space: SpaceEntry

    private enum IconKind: Hashable { case none, symbol, emoji }

    private var info: SpaceInfo? { app.store.info(for: space.key) }

    /// "Desktop 3 · Studio Display", so the default name and location stay visible.
    private var subtitle: String {
        var parts = [space.isFullscreen ? String(localized: "Full-screen app") : app.defaultName(space)]
        if app.layout.displays.count > 1 { parts.append(app.displayName(ofDisplay: space.displayID)) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Form {
            Section {
                // A live preview of how the Space reads everywhere else.
                HStack(spacing: Theme.Spacing.m) {
                    SpaceMark(icon: app.icon(space), colorIndex: app.colorIndex(space), size: 22)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(app.displayName(space))
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        Text(subtitle)
                            .font(Theme.Font.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Jump Here") { app.jump(to: space) }
                        .controlSize(.small)
                        .disabled(space.id == app.layout.activeSpaceID)
                }
                .padding(.vertical, Theme.Spacing.xxs)
            }

            Section {
                TextField("Name", text: nameBinding, prompt: Text(app.defaultName(space)))
                LabeledContent("Color") { colorPicker }
                Picker("Icon", selection: iconKindBinding) {
                    Text("None").tag(IconKind.none)
                    Text("Symbol").tag(IconKind.symbol)
                    Text("Emoji").tag(IconKind.emoji)
                }
                .pickerStyle(.segmented)
                switch info?.icon {
                case .symbol: symbolGrid
                case .emoji: TextField("Emoji", text: emojiBinding, prompt: Text(verbatim: "🚀"))
                case nil: EmptyView()
                }
            }

            Section {
                KeyboardShortcuts.Recorder(String(localized: "Shortcut"), name: .space(space.key))
            } footer: {
                Text("Press this shortcut in any app to jump to this Space.")
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var colorPicker: some View {
        HStack(spacing: Theme.Spacing.s) {
            ForEach([Int?.none] + SpacePalette.nsColors.indices.map { Optional($0) }, id: \.self) { index in
                let selected = info?.colorIndex == index
                Button {
                    withAnimation(Theme.Motion.standard) {
                        app.store.update(space) { $0.colorIndex = index }
                    }
                } label: {
                    ZStack {
                        if let index {
                            Circle().fill(SpacePalette.color(index))
                        } else {
                            // "No color": an empty ring with a slash.
                            Circle().strokeBorder(Theme.Color.lineStrong, lineWidth: 1.5)
                            Rectangle()
                                .fill(Theme.Color.lineStrong)
                                .frame(width: 1.5, height: 16)
                                .rotationEffect(.degrees(45))
                        }
                    }
                    .frame(width: 16, height: 16)
                    .padding(3)
                    .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(index == nil ? Text("No color") : Text("Color \(index! + 1)"))
                .accessibilityLabel(index == nil ? Text("No color") : Text("Color \(index! + 1)"))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var symbolGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: Theme.Spacing.xs), count: 14), spacing: Theme.Spacing.xs) {
            ForEach(SpaceSymbols.curated, id: \.self) { name in
                let selected = info?.icon == .symbol(name)
                Button {
                    app.store.update(space) { $0.icon = .symbol(name) }
                } label: {
                    Image(systemName: name)
                        .font(.system(size: 13))
                        .foregroundStyle(selected ? Color.accentColor : .secondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.s, style: .continuous)
                                .fill(selected ? Theme.Color.accentSoft : .clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { info?.name ?? "" },
            set: { new in app.store.update(space) { $0.name = new.isEmpty ? nil : new } }
        )
    }

    private var iconKindBinding: Binding<IconKind> {
        Binding(
            get: {
                switch info?.icon {
                case .symbol: .symbol
                case .emoji: .emoji
                case nil: .none
                }
            },
            set: { kind in
                app.store.update(space) {
                    switch kind {
                    case .none: $0.icon = nil
                    case .symbol: $0.icon = .symbol(SpaceSymbols.curated[0])
                    case .emoji: $0.icon = .emoji("🚀")
                    }
                }
            }
        )
    }

    private var emojiBinding: Binding<String> {
        Binding(
            get: {
                if case .emoji(let e) = info?.icon { return e }
                return ""
            },
            set: { new in
                // Keep only the last character typed, so replacing an emoji is one keystroke.
                guard let last = new.last else { return }
                app.store.update(space) { $0.icon = .emoji(String(last)) }
            }
        )
    }
}
