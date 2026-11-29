import SwiftUI

enum MascotMood: String, CaseIterable, Sendable {
    case idle, happy, ecstatic, encouraging, worried, sad, thinking

    init(rating: HitRating) {
        switch rating {
        case .perfect:    self = .ecstatic
        case .good:       self = .happy
        case .almost:     self = .worried
        case .wrongChord: self = .sad
        case .miss:       self = .sad
        }
    }

    /// Reaction intensity (jump height, squash amount).
    var energy: CGFloat {
        switch self {
        case .ecstatic:    1.0
        case .happy:       0.6
        case .encouraging: 0.45
        case .idle:        0.0
        case .thinking:    0.15
        case .worried:     0.3
        case .sad:         0.2
        }
    }

    var bodyTone: Tone {
        switch self {
        case .sad, .worried: .orange
        default:             .gold
        }
    }
}

/// "Picky" — a guitar-pick mascot drawn entirely with SwiftUI shapes (no assets needed).
/// Changes face with `mood`, idles with a gentle bob, blinks, and does a squash-and-stretch hop
/// whenever `reactionTrigger` changes.
struct MascotView: View {
    var mood: MascotMood = .idle
    var size: CGFloat = 120
    /// Increment to make Picky react (e.g. on every graded strum).
    var reactionTrigger: Int = 0

    @State private var bob = false
    @State private var blinking = false

    var body: some View {
        let tone = mood.bodyTone
        ZStack {
            // Ground shadow
            Ellipse()
                .fill(.black.opacity(0.12))
                .frame(width: size * 0.55, height: size * 0.08)
                .offset(y: size * 0.56)
                .scaleEffect(bob ? 0.9 : 1)

            ZStack {
                // 3D edge + face
                PickShape().fill(tone.shadow).offset(y: size * 0.04)
                PickShape().fill(tone.face)
                PickShape()
                    .fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .topLeading, endPoint: .center))
                    .padding(size * 0.06)

                face
                    .offset(y: -size * 0.04)
            }
            .frame(width: size, height: size * 1.05)
            .offset(y: bob ? -size * 0.03 : 0)
            .keyframeAnimator(initialValue: Reaction(), trigger: reactionTrigger) { content, value in
                content
                    .scaleEffect(x: value.scaleX, y: value.scaleY, anchor: .bottom)
                    .rotationEffect(.degrees(value.rotation))
                    .offset(y: value.offsetY)
            } keyframes: { _ in
                let e = mood.energy
                KeyframeTrack(\.offsetY) {
                    CubicKeyframe(0, duration: 0.08)
                    SpringKeyframe(-size * 0.35 * e, duration: 0.22, spring: .snappy)
                    SpringKeyframe(0, duration: 0.3, spring: .bouncy)
                }
                KeyframeTrack(\.scaleY) {
                    CubicKeyframe(1 - 0.15 * e, duration: 0.08)
                    CubicKeyframe(1 + 0.12 * e, duration: 0.18)
                    SpringKeyframe(1, duration: 0.34, spring: .bouncy)
                }
                KeyframeTrack(\.scaleX) {
                    CubicKeyframe(1 + 0.12 * e, duration: 0.08)
                    CubicKeyframe(1 - 0.08 * e, duration: 0.18)
                    SpringKeyframe(1, duration: 0.34, spring: .bouncy)
                }
                KeyframeTrack(\.rotation) {
                    CubicKeyframe(0, duration: 0.1)
                    CubicKeyframe(-8 * Double(e), duration: 0.12)
                    CubicKeyframe(8 * Double(e), duration: 0.12)
                    SpringKeyframe(0, duration: 0.25)
                }
            }
        }
        .frame(width: size, height: size * 1.2)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { bob = true }
        }
        .task {
            // Blink loop — cancelled automatically when the view disappears.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 2.5...4.5)))
                blinking = true
                try? await Task.sleep(for: .milliseconds(130))
                blinking = false
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: mood)
        .accessibilityHidden(true)
    }

    // MARK: Face

    private var face: some View {
        VStack(spacing: size * 0.05) {
            HStack(spacing: size * 0.16) {
                eye(isLeft: true)
                eye(isLeft: false)
            }
            ZStack {
                HStack(spacing: size * 0.38) {
                    Ellipse().fill(Tone.coral.face.opacity(mood == .sad ? 0 : 0.35))
                        .frame(width: size * 0.12, height: size * 0.07)
                    Ellipse().fill(Tone.coral.face.opacity(mood == .sad ? 0 : 0.35))
                        .frame(width: size * 0.12, height: size * 0.07)
                }
                MouthShape(mood: mood)
                    .fill(Color(hex: 0x4A2A00))
                    .overlay {
                        MouthShape(mood: mood).stroke(Color(hex: 0x4A2A00), style: StrokeStyle(lineWidth: size * 0.025, lineCap: .round, lineJoin: .round))
                    }
                    .frame(width: size * 0.26, height: size * 0.14)
            }
        }
    }

    private func eye(isLeft: Bool) -> some View {
        let eyeW = size * 0.15
        let eyeH = size * (mood == .ecstatic ? 0.12 : 0.19)
        return ZStack {
            if mood == .ecstatic {
                // Happy closed "^ ^" eyes
                HappyEyeShape()
                    .stroke(Color(hex: 0x4A2A00), style: StrokeStyle(lineWidth: size * 0.035, lineCap: .round))
            } else {
                Ellipse().fill(.white)
                Ellipse()
                    .fill(Color(hex: 0x2A1A05))
                    .frame(width: eyeW * 0.55, height: eyeH * 0.55)
                    .offset(x: mood == .thinking ? eyeW * 0.15 : 0,
                            y: mood == .thinking ? -eyeH * 0.18 : (mood == .sad ? eyeH * 0.12 : 0))
                Circle().fill(.white).frame(width: eyeW * 0.18).offset(x: eyeW * 0.1, y: -eyeH * 0.12)
            }
        }
        .frame(width: eyeW, height: eyeH)
        .scaleEffect(y: blinking && mood != .ecstatic ? 0.1 : 1)
        .overlay(alignment: .top) {
            if mood == .worried || mood == .sad {
                Capsule()
                    .fill(Color(hex: 0x4A2A00))
                    .frame(width: eyeW * 0.9, height: size * 0.025)
                    .rotationEffect(.degrees(isLeft ? -18 : 18))
                    .offset(y: -size * 0.05)
            }
        }
    }

    private struct Reaction {
        var offsetY: CGFloat = 0
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
        var rotation: Double = 0
    }
}

// MARK: - Shapes

/// Rounded-triangle guitar pick, point down.
struct PickShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.minX + w * 0.03, y: r.minY + h * 0.28),
                   control1: CGPoint(x: r.minX + w * 0.28, y: r.maxY - h * 0.1),
                   control2: CGPoint(x: r.minX - w * 0.03, y: r.minY + h * 0.55))
        p.addCurve(to: CGPoint(x: r.maxX - w * 0.03, y: r.minY + h * 0.28),
                   control1: CGPoint(x: r.minX + w * 0.1, y: r.minY - h * 0.07),
                   control2: CGPoint(x: r.maxX - w * 0.1, y: r.minY - h * 0.07))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   control1: CGPoint(x: r.maxX + w * 0.03, y: r.minY + h * 0.55),
                   control2: CGPoint(x: r.maxX - w * 0.28, y: r.maxY - h * 0.1))
        p.closeSubpath()
        return p
    }
}

struct HappyEyeShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height * 0.6))
        return p
    }
}

struct MouthShape: Shape {
    var mood: MascotMood

    func path(in r: CGRect) -> Path {
        var p = Path()
        switch mood {
        case .ecstatic, .happy, .encouraging:
            // Open "D" smile; wider when ecstatic.
            let depth = mood == .ecstatic ? r.height * 1.6 : r.height * 1.1
            let inset = mood == .encouraging ? r.width * 0.15 : 0
            p.move(to: CGPoint(x: r.minX + inset, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - inset, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX + inset, y: r.minY), control: CGPoint(x: r.midX, y: r.minY + depth))
            p.closeSubpath()
        case .idle:
            p.move(to: CGPoint(x: r.minX + r.width * 0.15, y: r.minY + r.height * 0.3))
            p.addQuadCurve(to: CGPoint(x: r.maxX - r.width * 0.15, y: r.minY + r.height * 0.3),
                           control: CGPoint(x: r.midX, y: r.maxY))
        case .thinking:
            p.move(to: CGPoint(x: r.minX + r.width * 0.25, y: r.midY))
            p.addLine(to: CGPoint(x: r.maxX - r.width * 0.2, y: r.midY - r.height * 0.15))
        case .worried:
            let d = min(r.width, r.height) * 0.7
            p.addEllipse(in: CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d))
        case .sad:
            p.move(to: CGPoint(x: r.minX + r.width * 0.15, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX - r.width * 0.15, y: r.maxY),
                           control: CGPoint(x: r.midX, y: r.minY))
        }
        return p
    }
}

#Preview("Picky moods") {
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 24) {
            ForEach(MascotMood.allCases, id: \.self) { mood in
                VStack {
                    MascotView(mood: mood, size: 90)
                    Text(mood.rawValue).font(AppFont.caption)
                }
            }
        }
        .padding()
    }
}
