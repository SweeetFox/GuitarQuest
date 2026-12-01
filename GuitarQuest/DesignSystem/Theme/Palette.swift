import SwiftUI
import UIKit

// MARK: - Hex helpers

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(uiColor: UIColor(hex: hex, alpha: opacity))
    }

    /// Adaptive light/dark color.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }
}

// MARK: - Tone (face + 3D shadow + soft tint)

/// Every tactile element is drawn from a Tone: the bright face, a darker "extruded" bottom edge,
/// and a pale tint for banners/backgrounds.
struct Tone: Hashable, Sendable {
    /// Identity for equality (dynamic UIColor-backed Colors don't compare reliably).
    let name: String
    let face: Color
    let shadow: Color
    let tint: Color
    /// Text/icon color on top of `face`.
    let onFace: Color

    static func == (lhs: Tone, rhs: Tone) -> Bool { lhs.name == rhs.name }
    func hash(into hasher: inout Hasher) { hasher.combine(name) }

    init(_ name: String, face: Color, shadow: Color, tint: Color, onFace: Color) {
        self.name = name
        self.face = face
        self.shadow = shadow
        self.tint = tint
        self.onFace = onFace
    }

    static let green  = Tone("green", face: Color(hex: 0x34D146), shadow: Color(hex: 0x23A033),
                             tint: Color(light: 0xDDF8E1, dark: 0x163A1F), onFace: .white)
    static let blue   = Tone("blue", face: Color(hex: 0x22A6F2), shadow: Color(hex: 0x1679BA),
                             tint: Color(light: 0xD8EFFD, dark: 0x0F2F45), onFace: .white)
    static let gold   = Tone("gold", face: Color(hex: 0xFFC61A), shadow: Color(hex: 0xD99B00),
                             tint: Color(light: 0xFFF5D1, dark: 0x3D3110), onFace: Color(hex: 0x5A3D00))
    static let coral  = Tone("coral", face: Color(hex: 0xFF5B61), shadow: Color(hex: 0xCF3B42),
                             tint: Color(light: 0xFFE1E2, dark: 0x45191C), onFace: .white)
    static let orange = Tone("orange", face: Color(hex: 0xFF9A1F), shadow: Color(hex: 0xD27507),
                             tint: Color(light: 0xFFEBD3, dark: 0x432A0D), onFace: .white)
    static let purple = Tone("purple", face: Color(hex: 0xA867F5), shadow: Color(hex: 0x7C41C9),
                             tint: Color(light: 0xF0E4FF, dark: 0x2E1B47), onFace: .white)

    /// White card with gray edge (secondary buttons, cards).
    static let neutral = Tone("neutral", face: Palette.surface, shadow: Palette.border,
                              tint: Palette.background, onFace: Palette.ink)
    /// Disabled / locked.
    static let locked  = Tone("locked", face: Color(light: 0xE6E8EA, dark: 0x34434B),
                              shadow: Color(light: 0xC5C9CD, dark: 0x24313A),
                              tint: Color(light: 0xF3F4F5, dark: 0x1E2A31),
                              onFace: Color(light: 0xA4AAB0, dark: 0x6D7F89))
}

// MARK: - Semantic palette

enum Palette {
    static let background    = Color(light: 0xFFFFFF, dark: 0x111C22)
    static let surface       = Color(light: 0xFFFFFF, dark: 0x1A272E)
    static let surfaceRaised = Color(light: 0xF7F8F9, dark: 0x22323A)
    static let border        = Color(light: 0xE3E6E8, dark: 0x34444D)
    static let ink           = Color(light: 0x34383C, dark: 0xF0F5F8)
    static let inkSecondary  = Color(light: 0x7A8187, dark: 0x9BAEB8)
    static let highway       = Color(light: 0x1C2630, dark: 0x0B1217)

    static let streak = Tone.orange
    static let xp     = Tone.gold
    static let hearts = Tone.coral
}

// MARK: - Domain → Tone mapping (keeps models UI-free)

extension UnitTheme {
    var tone: Tone {
        switch self {
        case .green:  .green
        case .blue:   .blue
        case .coral:  .coral
        case .purple: .purple
        case .gold:   .gold
        }
    }
}

extension HitRating {
    var tone: Tone {
        switch self {
        case .perfect:    .green
        case .good:       .blue
        case .almost:     .orange
        case .wrongChord: .coral
        case .miss:       .coral
        }
    }
}
