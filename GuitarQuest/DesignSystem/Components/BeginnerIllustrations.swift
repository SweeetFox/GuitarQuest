import SwiftUI

/// Big numbered beat dots: `1 · 2 · 3 · 4`. The active beat grows and lights up.
/// `pulse` (0…1, 1 at the start of the beat) makes the active dot flare and shrink back within each beat.
struct BeatDotsView: View {
    let count: Int
    /// 1-based active beat, or nil for none.
    let active: Int?
    var pulse: Double = 0
    var size: CGFloat = 44
    var onDark = true

    var body: some View {
        HStack(spacing: size * 0.35) {
            ForEach(1...max(1, count), id: \.self) { beat in
                let isActive = beat == active
                ZStack {
                    Circle()
                        .fill(isActive ? (beat == 1 ? Tone.gold.face : Tone.green.face) : idle)
                    Text(verbatim: "\(beat)")
                        .font(AppFont.fixed(size * 0.45, weight: .black))
                        .foregroundStyle(isActive ? .white : label)
                }
                .frame(width: size, height: size)
                .scaleEffect(isActive ? 1.1 + 0.25 * pulse : 0.85)
                .shadow(color: isActive ? Tone.gold.face.opacity(0.6 * pulse) : .clear, radius: 12 * pulse)
                .animation(.spring(response: 0.18, dampingFraction: 0.55), value: active)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: active.map { "\($0) / \(count)" } ?? ""))
    }

    private var idle: Color { onDark ? .white.opacity(0.15) : Palette.ink.opacity(0.1) }
    private var label: Color { onDark ? .white.opacity(0.7) : Palette.inkSecondary }
}

/// "Pluck the 6th string, 3rd fret": a guitarist-friendly label for a note block.
enum StringLabel {
    /// e.g. "6th string (Low E) · Open 0" / "5th string (A) · Fret 3".
    @MainActor
    static func text(string: Int, fret: Int, tuning: Tuning, loc: LocalizationManager) -> String {
        "\(stringName(string, tuning: tuning, loc: loc)) · \(fretName(fret, loc: loc))"
    }

    /// "6th string (Low E)". `string` is 0 for the low (6th) string.
    @MainActor
    static func stringName(_ string: Int, tuning: Tuning, loc: LocalizationManager) -> String {
        let number = 6 - string
        let names = tuning.stringNames
        var name = string < names.count ? names[string] : "?"
        if string == 0 { name = loc.t("string.low \(name)") }
        if string == 5 { name = loc.t("string.high \(name)") }
        return "\(loc.t(key: "string.ordinal.\(number)")) (\(name))"
    }

    @MainActor
    static func fretName(_ fret: Int, loc: LocalizationManager) -> String {
        fret == 0 ? loc.t("note.open") : loc.t("note.fret \(fret)")
    }
}

/// Illustration for a theory page or guide card.
struct TheoryIllustrationView: View {
    let illustration: TheoryIllustration
    @Environment(LocalizationManager.self) private var loc

    var body: some View {
        switch illustration {
        case .strings:
            StringsIllustration(thickest: loc.t("illus.thickest"), thinnest: loc.t("illus.thinnest"))
        case .frets:
            FretsIllustration(openLabel: loc.t("illus.open"), pressLabel: loc.t("illus.pressHere"))
        case .strikeLine:
            StrikeLineIllustration(cue: loc.t("player.pluckNow"), lineLabel: loc.t("illus.strikeLine"),
                                   blockLabel: StringLabel.text(string: 0, fret: 0, tuning: .standard, loc: loc))
        case .countIn:
            BeatDotsView(count: 4, active: 1, pulse: 0.6, size: 46, onDark: false)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
    }
}

/// The six strings as you see them looking down at the guitar: 6th (thickest, low E) at the top.
private struct StringsIllustration: View {
    let thickest: String
    let thinnest: String
    private let names = ["E", "A", "D", "G", "B", "e"]

    var body: some View {
        VStack(spacing: 9) {
            ForEach(0..<6, id: \.self) { string in
                HStack(spacing: 8) {
                    Text(verbatim: "\(6 - string)")
                        .font(AppFont.fixed(13, weight: .black))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 16)
                    Text(verbatim: names[string])
                        .font(AppFont.fixed(16, weight: .black))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 18)
                    Capsule()
                        .fill(Tone.gold.shadow)
                        .frame(height: CGFloat(6 - string) * 0.9 + 1.5)
                    Text(string == 0 ? thickest : (string == 5 ? thinnest : ""))
                        .font(AppFont.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 92, alignment: .leading)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "6 E · 5 A · 4 D · 3 G · 2 B · 1 e"))
    }
}

/// A short neck: nut ("0 = open") and frets 1–5, with a fingertip just behind the 3rd fret wire.
private struct FretsIllustration: View {
    let openLabel: String
    let pressLabel: String

    var body: some View {
        VStack(spacing: 6) {
            Canvas { context, size in
                let neck = CGRect(x: 16, y: 10, width: size.width - 24, height: size.height - 34)
                context.fill(Path(roundedRect: neck, cornerRadius: 6), with: .color(Tone.orange.face.opacity(0.25)))
                // Nut
                context.fill(Path(CGRect(x: neck.minX - 6, y: neck.minY, width: 6, height: neck.height)),
                             with: .color(Palette.ink.opacity(0.7)))
                let fretGap = neck.width / 5
                for fret in 1...5 {
                    let x = neck.minX + CGFloat(fret) * fretGap
                    var wire = Path()
                    wire.move(to: CGPoint(x: x, y: neck.minY))
                    wire.addLine(to: CGPoint(x: x, y: neck.maxY))
                    context.stroke(wire, with: .color(Palette.inkSecondary), lineWidth: 3)
                    context.draw(Text(verbatim: "\(fret)").font(AppFont.fixed(14, weight: .black))
                                    .foregroundColor(Palette.ink),
                                 at: CGPoint(x: x - fretGap / 2, y: neck.maxY + 14))
                }
                // Strings
                for string in 0..<6 {
                    let y = neck.minY + (CGFloat(string) + 0.5) * neck.height / 6
                    var line = Path()
                    line.move(to: CGPoint(x: neck.minX - 6, y: y))
                    line.addLine(to: CGPoint(x: neck.maxX, y: y))
                    context.stroke(line, with: .color(Tone.gold.shadow), lineWidth: CGFloat(6 - string) * 0.4 + 0.8)
                }
                // Fingertip on the A string (2nd row from the top), just behind fret wire 3.
                let y = neck.minY + 1.5 * neck.height / 6
                let x = neck.minX + 3 * fretGap - 13
                context.fill(Path(ellipseIn: CGRect(x: x - 10, y: y - 10, width: 20, height: 20)), with: .color(Tone.blue.face))
                context.draw(Text(verbatim: "0").font(AppFont.fixed(14, weight: .black)).foregroundColor(Palette.ink),
                             at: CGPoint(x: neck.minX - 3, y: neck.maxY + 14))
            }
            .frame(height: 130)
            HStack {
                Label(openLabel, systemImage: "0.circle.fill")
                Spacer()
                Label(pressLabel, systemImage: "circle.fill").foregroundStyle(Tone.blue.face)
            }
            .font(AppFont.caption)
            .foregroundStyle(Palette.inkSecondary)
        }
    }
}

/// A note block touching the strike line, with the "PLUCK NOW!" cue.
private struct StrikeLineIllustration: View {
    let cue: String
    let lineLabel: String
    let blockLabel: String

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16).fill(Palette.highway)
            VStack(spacing: 0) {
                Spacer()
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Tone.coral.face)
                        .frame(width: 44, height: 54)
                        .overlay(Text(verbatim: "0").font(AppFont.fixed(20, weight: .black)).foregroundStyle(.white))
                    Text(blockLabel)
                        .font(AppFont.fixed(13, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.white.opacity(0.15)))
                    Spacer()
                }
                .padding(.horizontal, 18)
                Rectangle().fill(.white).frame(height: 4)
                    .shadow(color: Tone.green.face, radius: 8)
                Text(lineLabel)
                    .font(AppFont.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.vertical, 8)
            }
            Text(cue)
                .font(AppFont.fixed(26, weight: .black))
                .foregroundStyle(Tone.gold.face)
                .offset(y: -50)
        }
        .frame(height: 190)
    }
}
