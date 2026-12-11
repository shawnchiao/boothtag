import AppKit
import SwiftUI

/// Design tokens. Every view takes its spacing, radii, type and motion from here.
/// Colors are system semantic colors, so light and dark mode need no overrides.
enum Theme {
    /// 4-point spacing scale.
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let s: CGFloat = 6
        static let m: CGFloat = 8
        static let l: CGFloat = 16
    }

    /// Type scale: 11 / 13 / 15 / 18 / 22.
    enum Font {
        static let caption = SwiftUI.Font.system(size: 11)
        static let small = SwiftUI.Font.system(size: 13)
        static let body = SwiftUI.Font.system(size: 15)
        static let input = SwiftUI.Font.system(size: 18)
        static let title = SwiftUI.Font.system(size: 22, weight: .semibold)
    }

    enum Color {
        static let accentSoft = SwiftUI.Color.accentColor.opacity(0.14)
        static let line = SwiftUI.Color.primary.opacity(0.08)
        static let lineStrong = SwiftUI.Color.primary.opacity(0.16)
        static let quietFill = SwiftUI.Color.primary.opacity(0.05)
        /// Mark for a Space with no color or icon.
        static let unsetMark = SwiftUI.Color.secondary.opacity(0.45)
    }

    enum Motion {
        static let duration: Double = 0.15
        /// The one easing curve: fast out, gentle settle.
        static let ease = Animation.timingCurve(0.25, 1, 0.5, 1, duration: duration)
        static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        static var standard: Animation? { reduceMotion ? nil : ease }
    }
}

/// A Space's mark: its icon (tinted with its color), or a color dot, or a faint dot.
struct SpaceMark: View {
    let icon: SpaceIcon?
    let colorIndex: Int?
    var size: CGFloat = 16
    /// Overrides the symbol's color, for marks drawn on a colored surface.
    var tint: SwiftUI.Color?

    var body: some View {
        Group {
            switch icon {
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: size * 0.9, weight: .medium))
                    .foregroundStyle(tint ?? (colorIndex == nil ? SwiftUI.Color.secondary : SpacePalette.color(colorIndex)))
            case .emoji(let emoji):
                Text(emoji).font(.system(size: size * 0.95))
            case nil:
                Circle()
                    .fill(colorIndex == nil ? Theme.Color.unsetMark : SpacePalette.color(colorIndex))
                    .frame(width: size * 0.5, height: size * 0.5)
            }
        }
        .frame(width: size * 1.25, height: size * 1.25)
        .accessibilityHidden(true)
    }
}

/// AppKit images of a Space's mark, for the menu bar and menus.
enum MarkRenderer {
    /// Nil when the Space has neither icon nor color: the menu bar then shows only the name.
    static func image(icon: SpaceIcon?, colorIndex: Int?, size: CGFloat = 16) -> NSImage? {
        switch icon {
        case .symbol(let name):
            let config = NSImage.SymbolConfiguration(pointSize: size * 0.8, weight: .medium)
            guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return nil }
            guard colorIndex != nil else {
                base.isTemplate = true // follows the menu bar's own text color
                return base
            }
            return base.withSymbolConfiguration(.init(paletteColors: [SpacePalette.nsColor(colorIndex)])) ?? base
        case .emoji(let emoji):
            return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size * 0.82)]
                let s = (emoji as NSString).size(withAttributes: attributes)
                (emoji as NSString).draw(at: NSPoint(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2), withAttributes: attributes)
                return true
            }
        case nil:
            guard colorIndex != nil else { return nil }
            let dot: CGFloat = 8
            return NSImage(size: NSSize(width: dot + 2, height: size), flipped: false) { rect in
                SpacePalette.nsColor(colorIndex).setFill()
                NSBezierPath(ovalIn: NSRect(x: 1, y: rect.midY - dot / 2, width: dot, height: dot)).fill()
                return true
            }
        }
    }
}

/// A blurred backdrop behind the window, for floating panels.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var appearance: NSAppearance.Name?

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.appearance = appearance.flatMap(NSAppearance.init(named:))
    }
}

/// A key shown as a small keycap, for keyboard hints.
struct Keycap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 17)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.Color.lineStrong, lineWidth: 1))
    }
}

@MainActor
func observeChanges(_ apply: @escaping @MainActor @Sendable () -> Void) {
    withObservationTracking {
        apply()
    } onChange: {
        Task { @MainActor in observeChanges(apply) }
    }
}
