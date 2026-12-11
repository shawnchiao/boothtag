import AppKit
import SwiftUI

enum SpaceIcon: Codable, Hashable, Sendable {
    case symbol(String)
    case emoji(String)
}

/// What the user set for one Space.
struct SpaceInfo: Codable, Hashable, Sendable {
    var name: String?
    var colorIndex: Int?
    var icon: SpaceIcon?
    /// Where the Space was last seen, used to recover positional keys.
    var lastDisplayID: String
    var lastIndex: Int
}

enum SpacePalette {
    static let nsColors: [NSColor] = [
        .systemRed, .systemOrange, .systemYellow, .systemGreen,
        .systemTeal, .systemBlue, .systemPurple, .systemPink,
    ]
    static let neutral = NSColor.systemGray

    static func nsColor(_ index: Int?) -> NSColor {
        guard let index, nsColors.indices.contains(index) else { return neutral }
        return nsColors[index]
    }

    static func color(_ index: Int?) -> Color { Color(nsColor: nsColor(index)) }

    /// The color's sRGB components in the dark appearance, for surfaces that are
    /// always dark (Mission Control).
    static func darkRGB(_ index: Int) -> RGB {
        var result = RGB(r: 0.56, g: 0.56, b: 0.58)
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance {
            if let c = nsColor(index).usingColorSpace(.sRGB) {
                result = RGB(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
            }
        }
        return result
    }
}

struct RGB: Equatable, Sendable {
    var r: Double, g: Double, b: Double

    static let white = RGB(r: 1, g: 1, b: 1)

    /// `amount` of `other` mixed into this color.
    func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    func contrast(with other: RGB) -> Double {
        let (hi, lo) = (max(luminance, other.luminance), min(luminance, other.luminance))
        return (hi + 0.05) / (lo + 0.05)
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
}

enum SpaceSymbols {
    static let curated: [String] = [
        "briefcase", "hammer", "terminal", "chevron.left.forwardslash.chevron.right",
        "paintbrush", "pencil", "doc.text", "book", "graduationcap", "envelope",
        "bubble.left.and.bubble.right", "phone", "video", "music.note", "film",
        "gamecontroller", "cart", "dollarsign.circle", "chart.bar", "calendar",
        "checklist", "globe", "house", "person", "person.2", "heart", "star",
        "flame", "bolt", "leaf", "cloud", "moon", "sun.max", "airplane",
        "camera", "photo", "folder", "tray", "gearshape", "sparkles", "lightbulb", "flag",
    ]
}
