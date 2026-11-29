import SwiftUI

/// The signature chunky button: a bright face sitting on a darker extruded edge.
/// On press, the face slides down onto the edge (the edge stays put), with a light haptic.
struct TactileButtonStyle: ButtonStyle {
    enum Kind { case filled, outlined }

    var tone: Tone = .green
    var kind: Kind = .filled
    var fullWidth = true
    var depth: CGFloat = Metrics.depth
    var cornerRadius: CGFloat = Metrics.corner

    func makeBody(configuration: Configuration) -> some View {
        TactileButtonBody(configuration: configuration, tone: tone, kind: kind,
                          fullWidth: fullWidth, depth: depth, cornerRadius: cornerRadius)
    }
}

/// Separate View so we can read `isEnabled` from the environment reliably.
private struct TactileButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let tone: Tone
    let kind: TactileButtonStyle.Kind
    let fullWidth: Bool
    let depth: CGFloat
    let cornerRadius: CGFloat

    @Environment(\.isEnabled) private var isEnabled

    private var effectiveTone: Tone { isEnabled ? tone : .locked }
    private var pressed: Bool { configuration.isPressed && isEnabled }

    private var faceColor: Color { kind == .filled ? effectiveTone.face : Palette.surface }
    private var edgeColor: Color { kind == .filled ? effectiveTone.shadow : Palette.border }
    private var labelColor: Color {
        switch kind {
        case .filled:   effectiveTone.onFace
        case .outlined: isEnabled ? tone.face : Tone.locked.onFace
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        configuration.label
            .font(AppFont.button)
            .textCase(.uppercase)
            .tracking(0.8)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(labelColor)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 14)
            .padding(.horizontal, 22)
            .background {
                shape.fill(faceColor)
                    .overlay(alignment: .top) {
                        // Glossy highlight strip, the "flat 2.0" touch.
                        if kind == .filled {
                            Capsule()
                                .fill(.white.opacity(0.22))
                                .frame(height: 5)
                                .padding(.horizontal, 12)
                                .padding(.top, 6)
                        }
                    }
                    .overlay {
                        if kind == .outlined { shape.strokeBorder(Palette.border, lineWidth: Metrics.border) }
                    }
            }
            .offset(y: pressed ? depth : 0)
            .background {
                shape.fill(edgeColor).offset(y: depth)
            }
            .padding(.bottom, depth)
            .contentShape(shape)
            .animation(.spring(response: 0.16, dampingFraction: 0.65), value: pressed)
            .onChange(of: configuration.isPressed) { _, isDown in
                if isDown && isEnabled { Haptics.tap() }
            }
    }
}

extension ButtonStyle where Self == TactileButtonStyle {
    static func tactile(_ tone: Tone = .green, kind: TactileButtonStyle.Kind = .filled,
                        fullWidth: Bool = true) -> TactileButtonStyle {
        TactileButtonStyle(tone: tone, kind: kind, fullWidth: fullWidth)
    }
}

/// Square icon button (close, settings, mute toggle) with the same 3D feel.
struct TactileIconButtonStyle: ButtonStyle {
    var tone: Tone = .neutral
    var size: CGFloat = 48

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cornerSmall, style: .continuous)
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
            .foregroundStyle(tone == .neutral ? Palette.inkSecondary : tone.onFace)
            .frame(width: size, height: size)
            .background {
                shape.fill(tone.face)
                    .overlay { if tone == .neutral { shape.strokeBorder(Palette.border, lineWidth: Metrics.border) } }
            }
            .offset(y: pressed ? 4 : 0)
            .background { shape.fill(tone.shadow).offset(y: 4) }
            .padding(.bottom, 4)
            .animation(.spring(response: 0.16, dampingFraction: 0.65), value: pressed)
    }
}
