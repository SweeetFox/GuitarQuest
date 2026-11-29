import SwiftUI

// MARK: - Strum pattern

/// Row of ↓ ↑ arrows with "1 & 2 &" counting. `activeBeat` highlights the strum being played.
struct StrumPatternView: View {
    let strums: [Strum]
    var beats: Int = 4
    var activeBeat: Double? = nil
    var tone: Tone = .blue
    var showCounting = true

    private var slots: [Double] { (0..<(beats * 2)).map { Double($0) * 0.5 } }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(slots, id: \.self) { slot in
                let strum = strums.first { abs($0.offset - slot) < 0.01 }
                let isActive = activeBeat.map { abs($0 - slot) < 0.25 } ?? false
                VStack(spacing: 2) {
                    Group {
                        if let strum {
                            Image(systemName: symbol(for: strum.direction))
                        } else {
                            Image(systemName: "circle.fill").font(.system(size: 5))
                        }
                    }
                    .font(.system(size: 18, weight: .black))
                    .foregroundStyle(strum == nil ? Tone.locked.onFace : (isActive ? tone.onFace : tone.face))
                    .frame(width: 30, height: 30)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isActive ? tone.face : Color.clear)
                    }
                    .scaleEffect(isActive ? 1.15 : 1)
                    .animation(.spring(response: 0.2, dampingFraction: 0.5), value: isActive)

                    if showCounting {
                        Text(countLabel(slot))
                            .font(AppFont.fixed(11, weight: .bold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
        }
    }

    private func symbol(for direction: StrumDirection) -> String {
        switch direction {
        case .down: "arrow.down"
        case .up:   "arrow.up"
        case .mute: "xmark"
        case .hold: "minus"
        }
    }

    private func countLabel(_ slot: Double) -> String {
        slot.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(slot) + 1)" : "&"
    }
}

// MARK: - Combo badge

struct ComboBadge: View {
    let combo: Int
    let multiplier: Int
    var label: String = "COMBO"

    private var tone: Tone {
        switch multiplier {
        case 1: .blue
        case 2: .green
        case 3: .orange
        default: .purple
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "×\(multiplier)")
                .font(AppFont.fixed(20, weight: .black))
                .foregroundStyle(tone.onFace)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(tone.face))
            VStack(alignment: .leading, spacing: -2) {
                Text(combo, format: .number)
                    .font(AppFont.fixed(22, weight: .black))
                    .contentTransition(.numericText(value: Double(combo)))
                Text(label)
                    .font(AppFont.fixed(10, weight: .heavy))
                    .tracking(1)
            }
            .foregroundStyle(tone.face)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Palette.surface).shadow(color: .black.opacity(0.08), radius: 6, y: 3))
        .scaleEffect(combo > 0 && combo % 10 == 0 ? 1.18 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.45), value: combo)
        .opacity(combo > 1 ? 1 : 0.0)
    }
}

// MARK: - Hit rating pop-up

/// "PERFECT!" / "GOOD!" label that pops, wobbles and fades — drive with `.id(hitID)` for re-trigger.
struct HitRatingLabel: View {
    let rating: HitRating
    let title: String
    var points: Int? = nil

    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(AppFont.fixed(34, weight: .black))
                .foregroundStyle(rating.tone.face)
                .shadow(color: rating.tone.shadow, radius: 0, x: 0, y: 3)
            if let points, points > 0 {
                Text(verbatim: "+\(points) XP")
                    .font(AppFont.fixed(16, weight: .heavy))
                    .foregroundStyle(Tone.gold.shadow)
            }
        }
        .scaleEffect(appeared ? 1 : 0.4)
        .rotationEffect(.degrees(appeared ? 0 : -8))
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.5)) { appeared = true }
        }
    }
}
