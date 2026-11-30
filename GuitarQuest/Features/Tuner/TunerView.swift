import SwiftUI
import UIKit

struct TunerView: View {
    @Environment(LocalizationManager.self) private var loc
    @Environment(\.openURL) private var openURL
    @State private var model = TunerViewModel()
    @State private var celebration = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    modePicker
                    if model.mode == .strings { tuningPicker }
                    gaugeCard
                    if model.mode == .strings { stringSelector }
                    TunerSensitivityCard(model: model)
                    referenceControl
                }
                .padding()
            }
            .background(Palette.background)
            .navigationTitle(loc.t("tuner.title"))
            .overlay {
                if model.status == .denied { permissionView }
            }
        }
        .confetti(trigger: celebration)
        .task { await model.start() }
        .onDisappear { model.stop() }
        .onChange(of: model.allStringsTuned) { _, done in
            if done { celebration += 1 }
        }
    }

    // MARK: Controls

    private var modePicker: some View {
        HStack(spacing: 12) {
            ForEach(TunerViewModel.Mode.allCases) { mode in
                let selected = model.mode == mode
                Button(loc.t(key: "tuner.mode.\(mode.rawValue)")) { model.setMode(mode) }
                    .buttonStyle(.tactile(selected ? .blue : .neutral, kind: selected ? .filled : .outlined))
            }
        }
    }

    private var tuningPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Tuning.all) { tuning in
                    let selected = model.tuning == tuning
                    Button(loc.t(key: tuning.nameKey)) { model.select(tuning) }
                        .buttonStyle(.tactile(selected ? .purple : .neutral, kind: selected ? .filled : .outlined, fullWidth: false))
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var gaugeCard: some View {
        VStack(spacing: 12) {
            TunerGauge(cents: model.hasSignal ? model.reading?.cents : nil, inTune: model.isInTune)
                .frame(height: 170)
            noteBadge
            HStack(spacing: 10) {
                MascotView(mood: mascotMood, size: 44, reactionTrigger: model.tunedStrings.count)
                Text(statusText)
                    .font(AppFont.headline)
                    .foregroundStyle(statusColor)
                    .multilineTextAlignment(.leading)
                    .animation(.snappy, value: statusText)
            }
            if let reading = model.reading, model.hasSignal {
                Text(verbatim: String(format: "%.1f Hz  •  %+.0f ¢", reading.frequency, reading.cents))
                    .font(AppFont.fixed(15, weight: .bold))
                    .foregroundStyle(Palette.inkSecondary)
                    .monospacedDigit()
            }
        }
        .tactileCard(model.isInTune ? .green : .neutral)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: model.isInTune)
    }

    private var noteBadge: some View {
        let tone = noteTone
        return ZStack {
            Circle().fill(tone.shadow).offset(y: 6)
            Circle().fill(tone.face)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(verbatim: model.reading?.noteName ?? "–")
                    .font(AppFont.fixed(44, weight: .black))
                if let octave = model.reading?.octave, model.mode == .chromatic {
                    Text(verbatim: "\(octave)").font(AppFont.fixed(18, weight: .heavy))
                }
            }
            .foregroundStyle(tone.onFace)
        }
        .frame(width: 96, height: 96)
        .padding(.bottom, 6)
        .scaleEffect(model.isInTune ? 1.08 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.5), value: model.isInTune)
    }

    private var stringSelector: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(0..<model.tuning.midiNotes.count, id: \.self) { index in
                    let tuned = model.tunedStrings.contains(index)
                    let selected = model.selectedString == index
                    let active = model.hasSignal && model.reading?.stringIndex == index
                    Button {
                        model.selectString(selected ? nil : index)
                    } label: {
                        VStack(spacing: 1) {
                            Text(verbatim: model.tuning.stringNames[index])
                                .font(AppFont.fixed(19, weight: .black))
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .black))
                                .opacity(tuned ? 1 : 0)
                        }
                    }
                    .buttonStyle(TactileIconButtonStyle(tone: tuned ? .green : (selected || active ? .blue : .neutral), size: 50))
                }
            }
            Button(loc.t("tuner.auto")) { model.selectString(nil) }
                .buttonStyle(.tactile(model.selectedString == nil ? .blue : .neutral,
                                      kind: model.selectedString == nil ? .filled : .outlined, fullWidth: false))
            if model.allStringsTuned {
                MascotSpeechBubble(text: loc.t("tuner.allTuned"), mood: .ecstatic, mascotSize: 56)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring, value: model.allStringsTuned)
    }

    private var referenceControl: some View {
        HStack {
            Text(loc.t("tuner.reference"))
                .font(AppFont.headline)
                .foregroundStyle(Palette.ink)
            Spacer()
            Button { model.adjustReference(by: -1) } label: { Image(systemName: "minus") }
                .buttonStyle(TactileIconButtonStyle(size: 38))
            Text(verbatim: "A4 = \(Int(model.referenceA4)) Hz")
                .font(AppFont.fixed(16, weight: .heavy))
                .foregroundStyle(Palette.ink)
                .monospacedDigit()
                .frame(minWidth: 110)
            Button { model.adjustReference(by: 1) } label: { Image(systemName: "plus") }
                .buttonStyle(TactileIconButtonStyle(size: 38))
        }
        .tactileCard(padding: 12)
    }

    private var permissionView: some View {
        VStack(spacing: 18) {
            MascotView(mood: .sad, size: 100)
            Text(loc.t("tuner.permission.title"))
                .font(AppFont.title)
                .foregroundStyle(Palette.ink)
            Text(loc.t("tuner.permission.message"))
                .font(AppFont.body)
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
            Button(loc.t("tuner.permission.button")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.tactile(.blue))
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background)
    }

    // MARK: Derived presentation

    private var statusText: String {
        if case .failed = model.status { return loc.t("tuner.error") }
        guard model.hasSignal, let cents = model.reading?.cents else { return loc.t("tuner.playString") }
        if model.isInTune { return loc.t("tuner.inTune") }
        return cents < 0 ? loc.t("tuner.tuneUp") : loc.t("tuner.tuneDown")
    }

    private var statusColor: Color {
        guard model.hasSignal, let cents = model.reading?.cents else { return Palette.inkSecondary }
        if model.isInTune { return Tone.green.shadow }
        return cents < 0 ? Tone.blue.face : Tone.orange.face
    }

    private var noteTone: Tone {
        guard model.hasSignal, let cents = model.reading?.cents else { return .locked }
        if model.isInTune { return .green }
        return cents < 0 ? .blue : .orange
    }

    private var mascotMood: MascotMood {
        if model.allStringsTuned { return .ecstatic }
        if model.isInTune { return .happy }
        return model.hasSignal ? .thinking : .idle
    }
}

/// Mic Boost / Sensitivity + live input meter. A separate view so the meter's per-frame updates
/// don't re-render the whole tuner screen.
private struct TunerSensitivityCard: View {
    let model: TunerViewModel
    @Environment(LocalizationManager.self) private var loc

    var body: some View {
        MicSensitivityControl(title: loc.t("audio.sensitivity"), hint: loc.t("audio.sensitivityHint.tuner"),
                              value: model.sensitivity, level: model.inputLevel,
                              threshold: model.gateLevel) { model.setSensitivity($0) }
            .tactileCard(padding: 12)
    }
}

#Preview {
    TunerView().environment(LocalizationManager(language: .english))
}
