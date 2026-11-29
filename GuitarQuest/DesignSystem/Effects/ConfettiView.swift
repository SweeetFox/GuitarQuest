import SwiftUI

/// Lightweight Canvas confetti burst. Change `trigger` to fire; no hit-testing, auto-stops.
struct ConfettiView: View {
    var trigger: Int
    var particleCount = 90
    var duration: TimeInterval = 2.8

    @State private var particles: [Particle] = []
    @State private var startDate: Date?

    private static let colors: [Color] = [Tone.green.face, Tone.blue.face, Tone.gold.face,
                                          Tone.coral.face, Tone.purple.face, Tone.orange.face]

    var body: some View {
        TimelineView(.animation(paused: startDate == nil)) { timeline in
            Canvas { context, size in
                guard let start = startDate else { return }
                let t = timeline.date.timeIntervalSince(start)
                guard t < duration else { return }
                for p in particles {
                    let elapsed = max(0, t - p.delay)
                    guard elapsed > 0 else { continue }
                    // Ballistic motion with drag + gravity, origin at the top-center burst point.
                    let drag: Double = exp(-1.4 * elapsed)
                    let width = Double(size.width), height = Double(size.height)
                    let x: Double = width * p.originX + p.vx * (1 - drag) / 1.4
                    let y: Double = height * 0.25 + p.vy * (1 - drag) / 1.4 + 160 * elapsed * elapsed
                    let fade: Double = max(0, 1 - elapsed / (duration - p.delay))
                    var ctx = context
                    ctx.opacity = fade
                    ctx.translateBy(x: CGFloat(x), y: CGFloat(y))
                    ctx.rotate(by: .radians(p.spin * elapsed + p.rotation))
                    // Flutter: squash on one axis over time.
                    ctx.scaleBy(x: 1, y: CGFloat(max(0.15, abs(cos(elapsed * p.flutter)))))
                    let rect = CGRect(x: -p.size / 2, y: -p.size * 0.3, width: p.size, height: p.size * 0.6)
                    ctx.fill(p.isCircle ? Path(ellipseIn: rect) : Path(roundedRect: rect, cornerRadius: 1.5),
                             with: .color(p.color))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { _, _ in fire() }
    }

    private func fire() {
        particles = (0..<particleCount).map { _ in
            let angle = Double.random(in: -Double.pi * 0.95 ... -Double.pi * 0.05)  // upward fan
            let speed = Double.random(in: 350...900)
            return Particle(originX: Double.random(in: 0.35...0.65),
                            vx: cos(angle) * speed,
                            vy: sin(angle) * speed,
                            rotation: Double.random(in: 0...(2 * .pi)),
                            spin: Double.random(in: -8...8),
                            flutter: Double.random(in: 4...12),
                            size: Double.random(in: 7...13),
                            delay: Double.random(in: 0...0.15),
                            isCircle: Bool.random() && Bool.random(),
                            color: Self.colors.randomElement()!)
        }
        startDate = .now
        Haptics.success()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            startDate = nil
        }
    }

    private struct Particle {
        let originX: Double
        let vx: Double
        let vy: Double
        let rotation: Double
        let spin: Double
        let flutter: Double
        let size: Double
        let delay: Double
        let isCircle: Bool
        let color: Color
    }
}

extension View {
    func confetti(trigger: Int) -> some View {
        overlay { ConfettiView(trigger: trigger).ignoresSafeArea() }
    }
}
