import SwiftUI

/// Live "Input signal vs. threshold" bar. Both values are 0…1 meter positions (see `LevelScale`).
/// The bar turns green while the input is above the threshold marker.
struct InputLevelMeter: View {
    let level: Double
    let threshold: Double
    var height: CGFloat = 10
    var track: Color = Palette.ink.opacity(0.12)
    var marker: Color = Palette.ink

    private var above: Bool { level >= threshold }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                    .frame(height: height)
                Capsule()
                    .fill(above ? Tone.green.face : Tone.blue.face.opacity(0.75))
                    .frame(width: max(height, width * min(1, max(0, level))), height: height)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(marker)
                    .frame(width: 3, height: height + 8)
                    .offset(x: min(width - 3, max(0, width * min(1, max(0, threshold)) - 1.5)))
            }
            .frame(height: height + 8)
        }
        .frame(height: height + 8)
        .animation(.linear(duration: 0.06), value: level)
        .animation(.easeOut(duration: 0.2), value: threshold)
        .accessibilityElement()
        .accessibilityValue(Text(verbatim: "\(Int(level * 100))% / \(Int(threshold * 100))%"))
    }
}

/// Mic Boost / Sensitivity slider with its live meter. Used in the Tuner and the Song Play settings.
struct MicSensitivityControl: View {
    let title: String
    let hint: String
    let value: Double
    let level: Double
    let threshold: Double
    let onChange: (Double) -> Void

    @State private var draft: Double = MicSensitivity.defaultValue

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: "mic.fill")
                    .font(AppFont.headline)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text(verbatim: String(format: "%+.0f dB", MicSensitivity.gainDB(for: draft)))
                    .font(AppFont.fixed(15, weight: .heavy))
                    .foregroundStyle(Palette.inkSecondary)
                    .monospacedDigit()
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.1.fill").foregroundStyle(Palette.inkSecondary)
                Slider(value: $draft, in: 0...1)
                    .tint(Tone.blue.face)
                    .onChange(of: draft) { _, newValue in onChange(newValue) }
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(Palette.inkSecondary)
            }
            InputLevelMeter(level: level, threshold: threshold)
            Text(hint)
                .font(AppFont.caption)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { draft = value }
    }
}
