import SwiftUI

/// Pre-lesson "pluck each string once" check and calibration.
///
/// It runs inside the lesson's own `PlayAlongSession` (same engine, speaker/headphone mode, echo cancellation
/// and detector), so a green row means the lesson will hear that string. Ready saves the calibration and
/// starts the count-in. Skip starts with the previous (or built-in) thresholds.
struct SoundCheckOverlay: View {
    let session: PlayAlongSession
    let check: SoundCheck
    /// Save the calibration and start the run.
    var onReady: () -> Void
    /// Start without changing the calibration.
    var onSkip: () -> Void

    @Environment(LocalizationManager.self) private var loc
    @State private var finishing = false

    private var anyVerified: Bool { check.items.contains(where: \.isVerified) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(check.items) { item in row(item) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 330)

            VStack(alignment: .leading, spacing: 6) {
                Text(loc.t("audio.strumMeter"))
                    .font(AppFont.caption)
                    .foregroundStyle(Palette.inkSecondary)
                InputLevelMeter(level: session.inputMeter, threshold: session.thresholdMeter)
            }
            if check.makeCalibration()?.isMarginal == true {
                Label(loc.t("soundcheck.tooQuiet"), systemImage: "exclamationmark.triangle.fill")
                    .font(AppFont.caption)
                    .foregroundStyle(Tone.orange.face)
            }

            HStack(spacing: 12) {
                Button(loc.t("soundcheck.skip"), action: skip)
                    .buttonStyle(.tactile(.neutral, kind: .outlined))
                Button(check.allVerified ? loc.t("soundcheck.allGood") : loc.t("soundcheck.ready"), action: ready)
                    .buttonStyle(.tactile(.green))
                    .disabled(!anyVerified || finishing)
                    .opacity(anyVerified ? 1 : 0.5)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Palette.background))
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.6).ignoresSafeArea())
        .onChange(of: check.verifiedCount) { _, _ in
            Haptics.click()
            guard check.allVerified, !finishing else { return }
            // Every string heard: save and roll into the 1 · 2 · 3 · 4 count-in on its own.
            finishing = true
            Haptics.success()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(900))
                onReady()
            }
        }
    }

    // MARK: Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "ear.fill")
                    .font(.system(size: 18, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Tone.blue.face))
                Text(loc.t("soundcheck.title"))
                    .font(AppFont.title)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Label(modeLabel, systemImage: session.audioPath == .headphones ? "headphones" : "speaker.wave.2.fill")
                    .font(AppFont.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(loc.t("soundcheck.subtitle"))
                .font(AppFont.body)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if session.calibration != nil {
                Text(loc.t("soundcheck.replaces"))
                    .font(AppFont.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    private var modeLabel: String {
        switch session.audioPath {
        case .speakerWithEchoCancellation: loc.t("soundcheck.mode.speakerAEC")
        case .speaker:                     loc.t("soundcheck.mode.speaker")
        case .headphones:                  loc.t("soundcheck.mode.headphones")
        }
    }

    private func row(_ item: SoundCheck.Item) -> some View {
        let active = item.string == check.activeString
        let look = appearance(item, active: active)
        return HStack(spacing: 12) {
            Image(systemName: look.icon)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(look.color)
                .symbolEffect(.pulse, isActive: active && item.status == .waiting)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(StringLabel.stringName(item.string, tuning: check.tuning, loc: loc) + " · " + loc.t("note.open"))
                    .font(AppFont.headline)
                    .foregroundStyle(Palette.ink)
                Text(look.detail)
                    .font(AppFont.caption)
                    .foregroundStyle(look.color)
            }
            Spacer(minLength: 4)
            Text(verbatim: MIDINote.name(of: item.midi))
                .font(AppFont.fixed(15, weight: .heavy))
                .foregroundStyle(Palette.inkSecondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(active ? Tone.blue.face.opacity(0.12) : Palette.ink.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(active ? Tone.blue.face : .clear, lineWidth: 2))
        .animation(.snappy, value: item.status)
    }

    private func appearance(_ item: SoundCheck.Item, active: Bool) -> (icon: String, color: Color, detail: String) {
        let heard = item.cents.map { String(format: "%@ · %+.0f ¢", MIDINote.name(of: item.midi), $0) } ?? ""
        switch item.status {
        case .verified:
            return ("checkmark.circle.fill", Tone.green.shadow, heard)
        case .verifiedOutOfTune:
            let advice = (item.cents ?? 0) < 0 ? loc.t("soundcheck.tuneUp") : loc.t("soundcheck.tuneDown")
            return ("checkmark.circle.fill", Tone.orange.face, "\(heard) · \(advice)")
        case .wrongNote(let name):
            return ("xmark.circle.fill", Tone.coral.face, loc.t("soundcheck.wrong \(name)"))
        case .unclear:
            return ("questionmark.circle.fill", Tone.orange.face, loc.t("soundcheck.unclear"))
        case .waiting:
            return active
                ? ("hand.point.right.fill", Tone.blue.face, loc.t("soundcheck.pluckNow"))
                : ("circle.dashed", Palette.inkSecondary, loc.t("soundcheck.waiting"))
        }
    }

    private func ready() {
        guard !finishing else { return }
        finishing = true
        onReady()
    }

    private func skip() {
        guard !finishing else { return }
        finishing = true
        onSkip()
    }
}
