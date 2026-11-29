import SwiftUI

/// SF Rounded everywhere, Dynamic Type–aware.
enum AppFont {
    static func rounded(_ style: Font.TextStyle, weight: Font.Weight = .bold) -> Font {
        .system(style, design: .rounded, weight: weight)
    }

    /// Fixed-size rounded font for game HUD elements that must not reflow (tiles, ratings).
    static func fixed(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static let display  = rounded(.largeTitle, weight: .black)
    static let title    = rounded(.title2, weight: .heavy)
    static let headline = rounded(.headline, weight: .heavy)
    static let body     = rounded(.body, weight: .semibold)
    static let caption  = rounded(.caption, weight: .bold)
    static let button   = rounded(.headline, weight: .heavy)
}

enum Metrics {
    static let corner: CGFloat = 16
    static let cornerSmall: CGFloat = 12
    /// Height of the 3D bottom edge on tactile elements.
    static let depth: CGFloat = 5
    static let border: CGFloat = 2
    static let spacing: CGFloat = 16
}
