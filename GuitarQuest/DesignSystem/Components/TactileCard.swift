import SwiftUI

/// Card container with a thick bottom border (non-interactive counterpart of the tactile button).
struct TactileCardModifier: ViewModifier {
    var tone: Tone = .neutral
    var filled = false
    var padding: CGFloat = Metrics.spacing
    var depth: CGFloat = 4

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(filled ? tone.face : Palette.surface)
                    .overlay { if !filled { shape.strokeBorder(tone == .neutral ? Palette.border : tone.face, lineWidth: Metrics.border) } }
            }
            .background { shape.fill(filled ? tone.shadow : (tone == .neutral ? Palette.border : tone.face)).offset(y: depth) }
            .padding(.bottom, depth)
    }
}

extension View {
    func tactileCard(_ tone: Tone = .neutral, filled: Bool = false, padding: CGFloat = Metrics.spacing) -> some View {
        modifier(TactileCardModifier(tone: tone, filled: filled, padding: padding))
    }
}

// MARK: - Progress bar

/// Chunky rounded progress bar with a glossy highlight.
struct ChunkyProgressBar: View {
    var value: Double            // 0…1
    var tone: Tone = .green
    var height: CGFloat = 16

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Tone.locked.face)
                Capsule()
                    .fill(tone.face)
                    .frame(width: max(clamped > 0 ? height : 0, proxy.size.width * clamped))
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(.white.opacity(0.3))
                            .frame(height: height * 0.25)
                            .padding(.horizontal, height * 0.5)
                            .padding(.top, height * 0.2)
                    }
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.5, dampingFraction: 0.75), value: value)
        .accessibilityElement()
        .accessibilityValue(Text("\(Int(value * 100))%"))
    }
}

// MARK: - Stat pill (streak / hearts / XP)

struct StatPill: View {
    let systemImage: String
    let value: Int
    var tone: Tone = .orange
    var isActive = true

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .black))
                .foregroundStyle(isActive ? tone.face : Tone.locked.onFace)
                .symbolEffect(.bounce, value: value)
            Text(value, format: .number)
                .font(AppFont.fixed(18, weight: .heavy))
                .foregroundStyle(isActive ? tone.face : Tone.locked.onFace)
                .contentTransition(.numericText(value: Double(value)))
                .animation(.snappy, value: value)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}

extension StatPill {
    static func streak(_ days: Int) -> StatPill { StatPill(systemImage: "flame.fill", value: days, tone: Palette.streak, isActive: days > 0) }
    static func hearts(_ count: Int) -> StatPill { StatPill(systemImage: "heart.fill", value: count, tone: Palette.hearts, isActive: count > 0) }
    static func xp(_ amount: Int) -> StatPill { StatPill(systemImage: "bolt.fill", value: amount, tone: Palette.xp) }
}
