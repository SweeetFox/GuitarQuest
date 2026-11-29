import SwiftUI

/// Semicircular cents gauge: ♭ on the left, ♯ on the right, and a green zone in the middle.
/// The dial is drawn with `Canvas`. The needle is a separate view so it can spring-animate.
struct TunerGauge: View {
    /// nil = no signal (needle rests at centre, dimmed).
    let cents: Double?
    let inTune: Bool
    var range: Double = 50
    var greenZoneCents: Double = 5

    /// Degrees from vertical at ±range.
    private let sweep: Double = 75

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let radius = max(10, min(size.width / 2 - 14, size.height - 24))
            let center = CGPoint(x: size.width / 2, y: size.height - 12)
            ZStack {
                Canvas { context, _ in
                    drawDial(in: &context, center: center, radius: radius)
                }
                needle(center: center, length: radius - 20)
                Circle()
                    .fill(inTune ? Tone.green.face : Palette.ink)
                    .frame(width: 20, height: 20)
                    .overlay { Circle().fill(.white.opacity(0.35)).frame(width: 7, height: 7).offset(x: -3, y: -3) }
                    .position(center)
            }
        }
        .accessibilityElement()
        .accessibilityValue(Text(verbatim: cents.map { String(format: "%+.0f cents", $0) } ?? "—"))
    }

    private func angle(for cents: Double) -> Double {
        max(-1, min(1, cents / range)) * sweep
    }

    private func point(_ center: CGPoint, _ radius: CGFloat, _ degrees: Double) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: center.x + radius * CGFloat(sin(radians)), y: center.y - radius * CGFloat(cos(radians)))
    }

    /// Polyline arc, which avoids SwiftUI's flipped `clockwise` semantics.
    private func arc(_ center: CGPoint, _ radius: CGFloat, from start: Double, to end: Double) -> Path {
        Path { path in
            let steps = max(2, Int(abs(end - start) / 2))
            for i in 0...steps {
                let degrees = start + (end - start) * Double(i) / Double(steps)
                let p = point(center, radius, degrees)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
        }
    }

    private func drawDial(in context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let band = StrokeStyle(lineWidth: 14, lineCap: .round)
        context.stroke(arc(center, radius, from: -sweep, to: sweep), with: .color(Tone.locked.face), style: band)
        let zone = angle(for: greenZoneCents)
        context.stroke(arc(center, radius, from: -zone, to: zone),
                       with: .color(inTune ? Tone.green.face : Tone.green.face.opacity(0.45)), style: band)

        for cents in stride(from: -range, through: range, by: 5) {
            let major = Int(cents) % 10 == 0
            let degrees = angle(for: cents)
            var tick = Path()
            tick.move(to: point(center, radius - 14, degrees))
            tick.addLine(to: point(center, radius - (major ? 30 : 22), degrees))
            context.stroke(tick, with: .color(Palette.inkSecondary.opacity(major ? 0.9 : 0.45)),
                           style: StrokeStyle(lineWidth: major ? 3 : 2, lineCap: .round))
        }

        context.draw(Text(verbatim: "♭").font(AppFont.fixed(24, weight: .black)).foregroundColor(Tone.blue.face),
                     at: point(center, radius - 50, -sweep + 6))
        context.draw(Text(verbatim: "♯").font(AppFont.fixed(24, weight: .black)).foregroundColor(Tone.orange.face),
                     at: point(center, radius - 50, sweep - 6))
    }

    private func needle(center: CGPoint, length: CGFloat) -> some View {
        let degrees = cents.map(angle(for:)) ?? 0
        let tone: Tone
        if inTune {
            tone = .green
        } else if let cents {
            tone = abs(cents) < 10 ? .gold : .coral
        } else {
            tone = .locked
        }
        // Offset upward so the capsule's bottom end sits on the pivot, then rotate about that pivot.
        return Capsule()
            .fill(tone.face)
            .frame(width: 6, height: max(1, length))
            .offset(y: -length / 2)
            .rotationEffect(.degrees(degrees))
            .position(center)
            .opacity(cents == nil ? 0.4 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.72), value: degrees)
    }
}

#Preview {
    VStack(spacing: 30) {
        TunerGauge(cents: -18, inTune: false).frame(height: 170)
        TunerGauge(cents: 1, inTune: true).frame(height: 170)
        TunerGauge(cents: nil, inTune: false).frame(height: 170)
    }
    .padding()
}
