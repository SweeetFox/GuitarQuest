import SwiftUI

/// Round 3D node on the skill-tree path.
struct LessonNodeView: View {
    let kind: LessonKind
    let state: LessonState
    var tone: Tone = .green
    var startLabel: String = "START"
    var action: () -> Void = {}

    @State private var bob = false

    private var isCheckpoint: Bool { kind == .songCheckpoint }
    private var size: CGFloat { isCheckpoint ? 84 : 72 }

    private var faceTone: Tone {
        switch state {
        case .locked:    .locked
        case .completed: isCheckpoint ? .gold : tone
        case .current:   isCheckpoint ? .gold : tone
        }
    }

    private var symbol: String {
        switch state {
        case .completed: isCheckpoint ? "crown.fill" : "checkmark"
        case .locked:    isCheckpoint ? "trophy.fill" : "lock.fill"
        case .current:   kind.systemImage
        }
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .black))
                .foregroundStyle(faceTone.onFace)
        }
        .buttonStyle(NodeButtonStyle(tone: faceTone, size: size))
        .disabled(state == .locked)
        .padding(10)
        .background {
            if state == .current {
                // Halo ring around the active node.
                Circle()
                    .stroke(faceTone.face.opacity(0.3), lineWidth: 7)
                    .offset(y: -2)
            }
        }
        .overlay(alignment: .top) {
            if state == .current {
                StartBubble(text: startLabel, tone: faceTone)
                    .offset(y: bob ? -50 : -44)
                    .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: bob)
                    .onAppear { bob = true }
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(Text(kind.rawValue))
    }
}

struct NodeButtonStyle: ButtonStyle {
    let tone: Tone
    let size: CGFloat
    var depth: CGFloat = 7

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .frame(width: size, height: size * 0.92)
            .background {
                Ellipse().fill(tone.face)
                    .overlay(alignment: .top) {
                        Ellipse().fill(.white.opacity(0.22))
                            .frame(width: size * 0.5, height: size * 0.16)
                            .offset(x: -size * 0.08, y: size * 0.1)
                    }
            }
            .offset(y: pressed ? depth : 0)
            .background { Ellipse().fill(tone.shadow).offset(y: depth) }
            .padding(.bottom, depth)
            .animation(.spring(response: 0.15, dampingFraction: 0.6), value: pressed)
            .onChange(of: pressed) { _, isDown in if isDown { Haptics.tap() } }
    }
}

/// Little bouncing speech bubble above the current node.
private struct StartBubble: View {
    let text: String
    let tone: Tone

    var body: some View {
        VStack(spacing: -1) {
            Text(text)
                .font(AppFont.fixed(15, weight: .black))
                .textCase(.uppercase)
                .foregroundStyle(tone.shadow)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.surface)
                        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.border, lineWidth: 2) }
                }
            Triangle()
                .fill(Palette.surface)
                .overlay { Triangle().stroke(Palette.border, lineWidth: 2) }
                .frame(width: 16, height: 9)
        }
        .fixedSize()
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}
