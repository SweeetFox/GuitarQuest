import SwiftUI
import SwiftData

/// Full-screen rhythm game. Lyrics on top, the scrolling highway, live feedback at the hit line, and transport
/// controls at the bottom. Grading comes from `PlayAlongSession`. This view only presents it and persists results.
struct ChordHighwayView: View {
    enum Mode {
        /// Songbook play: saves a `SongScore` and awards XP.
        case song(Song)
        /// Learn path: passing completes the lesson, failing costs a heart.
        case lesson(Lesson, practice: Song)

        var song: Song {
            switch self {
            case .song(let song): song
            case .lesson(_, let song): song
            }
        }

        var lesson: Lesson? {
            if case .lesson(let lesson, _) = self { return lesson }
            return nil
        }
    }

    let mode: Mode
    var initialRate: Double = 1
    var startGuitarMuted = false

    @Environment(LocalizationManager.self) private var loc
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var progressRows: [UserProgress]

    @State private var session: PlayAlongSession?
    @State private var model: HighwayModel?
    @State private var tempo: Double = 1
    @State private var mood: MascotMood = .encouraging
    @State private var reactions = 0
    @State private var flash: HitEvent?
    @State private var hintStrings: Set<Int> = []
    @State private var hintText: String?
    @State private var result: RunResult?
    @State private var showSettings = false

    private var title: String {
        if let lesson = mode.lesson, !lesson.isCheckpoint { return loc.t(key: lesson.titleKey) }
        return mode.song.title
    }

    var body: some View {
        ZStack {
            Palette.highway.ignoresSafeArea()
            if let session, let model {
                content(session, model)
            } else {
                ProgressView().tint(.white)
            }
            if let result {
                ScorecardView(result: result, songTitle: title, onRetry: retry, onDone: close)
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
            }
            if let session, let check = session.soundCheck {
                SoundCheckOverlay(session: session, check: check,
                                  onReady: { finishSoundCheck(session, save: true) },
                                  onSkip: { finishSoundCheck(session, save: false) })
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .animation(.easeOut(duration: 0.25), value: session?.soundCheck == nil)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: result)
        .statusBarHidden()
        .task { await setUp() }
        .onDisappear { session?.shutdown() }
    }

    // MARK: Layout

    private func content(_ session: PlayAlongSession, _ model: HighwayModel) -> some View {
        VStack(spacing: 0) {
            topBar(session)
            banners(session)
            TimelineView(.animation(paused: !session.isRunning)) { _ in
                let beat = session.currentBeat
                VStack(spacing: 0) {
                    LyricsBar(lyrics: model.lyrics, beat: beat)
                    GeometryReader { geometry in
                        ZStack(alignment: .top) {
                            HighwayCanvas(model: model, beat: beat, results: session.targetResults)
                            strikeCue(session, model: model, beat: beat, height: geometry.size.height)
                            feedback(session, height: geometry.size.height)
                            if session.isRunning {
                                beatDots(session, model: model, beat: beat)
                            }
                            if let count = session.countInBeat {
                                countIn(count, phase: session.beatPhase, model: model)
                            }
                        }
                    }
                }
            }
            controls(session)
        }
        .onChange(of: session.lastHit?.id) { _, _ in
            if let hit = session.lastHit { handle(hit, model: model, beat: session.currentBeat) }
        }
        .onChange(of: session.state) { _, state in
            if state == .finished { finishRun(session) }
        }
        .sheet(isPresented: $showSettings) {
            PlayerSettingsSheet(session: session) {
                showSettings = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))     // let the sheet finish closing
                    openSoundCheck()
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func topBar(_ session: PlayAlongSession) -> some View {
        HStack(spacing: 12) {
            Button(action: close) { Image(systemName: "xmark") }
                .buttonStyle(TactileIconButtonStyle(tone: .neutral, size: 40))
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                ChunkyProgressBar(value: session.progress, tone: .green, height: 14)
            }
            if mode.lesson != nil {
                StatPill.hearts(progressRows.first?.hearts ?? 0)
            } else {
                Text(session.score.points, format: .number)
                    .font(AppFont.fixed(18, weight: .black))
                    .foregroundStyle(Tone.gold.face)
                    .contentTransition(.numericText(value: Double(session.score.points)))
                    .animation(.snappy, value: session.score.points)
                    .frame(minWidth: 60, alignment: .trailing)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    @ViewBuilder
    private func banners(_ session: PlayAlongSession) -> some View {
        if session.microphoneDenied {
            InfoPill(systemImage: "mic.slash.fill", text: loc.t("player.noMic"), tone: .coral)
        } else if session.speakerWarning {
            if session.echoCancellationActive {
                InfoPill(systemImage: "speaker.wave.2.fill", text: loc.t("player.echoCancel"), tone: .blue)
            } else {
                InfoPill(systemImage: "headphones", text: loc.t("player.headphones"), tone: .blue)
            }
        }
        if mode.song.tuningID != Tuning.standard.id {
            InfoPill(systemImage: "tuningfork",
                     text: loc.t("player.tuningWarning \(loc.t(key: mode.song.tuning.nameKey))"), tone: .purple)
        }
        if case .failed(let message) = session.state {
            InfoPill(systemImage: "exclamationmark.triangle.fill", text: message, tone: .coral)
        }
    }

    /// Hit-zone flash, rating pop-up, hint, combo, mascot, and the "current chord" card.
    private func feedback(_ session: PlayAlongSession, height: CGFloat) -> some View {
        let hitY = height * HighwayCanvas.hitLineFraction
        return ZStack(alignment: .top) {
            if let flash {
                HitZoneFlash(tone: flash.rating.tone)
                    .frame(height: 90)
                    .offset(y: hitY - 45)
                    .id(flash.id)
                    .allowsHitTesting(false)

                FadingHitLabel(hit: flash, title: loc.t(key: flash.rating.titleKey), hint: hintText)
                    .offset(y: max(0, hitY - 150))
                    .id("label-\(flash.id)")
            }

            VStack {
                HStack(alignment: .top) {
                    Spacer()
                    ComboBadge(combo: session.score.combo.combo, multiplier: session.score.combo.multiplier,
                               label: loc.t("combo.label"))
                }
                Spacer()
                HStack(alignment: .bottom) {
                    MascotView(mood: mood, size: 64, reactionTrigger: reactions)
                    Spacer()
                    if let shape = currentShape(session) {
                        ChordDiagramView(shape: shape, ink: .white, dotColor: Tone.gold.face, highlightedStrings: hintStrings)
                            .frame(width: 76, height: 96)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.08)))
                            .animation(.snappy, value: hintStrings)
                    } else if let next = nextNote(session) {
                        // Riffs and single-string drills: which string and fret comes next, in words.
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(loc.t("player.next"))
                                .font(AppFont.fixed(12, weight: .heavy))
                                .textCase(.uppercase)
                                .foregroundStyle(.white.opacity(0.6))
                            Text(next.string)
                                .font(AppFont.fixed(17, weight: .black))
                                .foregroundStyle(.white)
                            Text(next.fret)
                                .font(AppFont.fixed(24, weight: .black))
                                .foregroundStyle(Tone.gold.face)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.1)))
                    }
                }
            }
            .padding(12)
        }
    }

    // MARK: Timing cues

    /// Big count-in in time with the click: "Get ready", the beat number counting up, and 1 · 2 · 3 · 4 dots.
    private func countIn(_ count: Int, phase: Double, model: HighwayModel) -> some View {
        let pulse = max(0, 1 - phase * 2.5)
        return VStack(spacing: 16) {
            Text(loc.t("player.getReady"))
                .font(AppFont.fixed(20, weight: .heavy))
                .foregroundStyle(.white.opacity(0.85))
            Text(verbatim: "\(count)")
                .font(AppFont.fixed(104, weight: .black))
                .foregroundStyle(.white)
                .shadow(color: Tone.blue.face, radius: 0, y: 6)
                .scaleEffect(1 + 0.15 * pulse)
                .contentTransition(.numericText(value: Double(count)))
                .animation(.snappy, value: count)
            BeatDotsView(count: max(1, model.beatsPerBar), active: count, pulse: pulse, size: 50)
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.black.opacity(0.45)))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    /// Small 1 · 2 · 3 · 4 dots at the top of the highway while playing, so "1" is always visible.
    private func beatDots(_ session: PlayAlongSession, model: HighwayModel, beat: Double) -> some View {
        let beatsPerBar = max(1, model.beatsPerBar)
        let whole = Int(beat.rounded(.down))
        let active = ((whole % beatsPerBar) + beatsPerBar) % beatsPerBar + 1
        let pulse = max(0, 1 - (beat - Double(whole)) * 2.5)
        return BeatDotsView(count: beatsPerBar, active: active, pulse: pulse, size: 22)
            .padding(.top, 8)
            .opacity(session.state == .playing ? 1 : 0)
            .allowsHitTesting(false)
    }

    /// When a target reaches the strike line: a gold glow on the line and "PLUCK NOW!" / "STRUM NOW!".
    /// Driven by the chart, not the mic, so it shows exactly when to play.
    private func strikeCue(_ session: PlayAlongSession, model: HighwayModel, beat: Double, height: CGFloat) -> some View {
        let secondsPerBeat = session.chart.secondsPerBeat / max(0.1, session.rate)
        let window = TimingWindow.good / max(0.01, secondsPerBeat)      // ±180 ms, in beats
        let proximity = session.state == .playing ? model.strikeProximity(at: beat, window: window) : 0
        let hitY = height * HighwayCanvas.hitLineFraction
        return ZStack(alignment: .top) {
            LinearGradient(colors: [.clear, Tone.gold.face.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 70)
                .offset(y: hitY - 35)
                .opacity(proximity)
                .blendMode(.plusLighter)
            if proximity > 0.2 {
                Text(model.isRiff ? loc.t("player.pluckNow") : loc.t("player.strumNow"))
                    .font(AppFont.fixed(30, weight: .black))
                    .foregroundStyle(Tone.gold.face)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .scaleEffect(0.9 + 0.2 * proximity)
                    .offset(y: hitY - 84)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    private func nextNote(_ session: PlayAlongSession) -> (string: String, fret: String)? {
        guard let model, model.isRiff, let index = model.nextNoteIndex(at: session.currentBeat) else { return nil }
        let note = model.notes[index]
        return (StringLabel.stringName(note.string, tuning: model.tuning, loc: loc),
                StringLabel.fretName(note.fret, loc: loc))
    }

    // MARK: Controls

    /// Quick tempo presets for practice. The slider below still allows any 50–100 % value.
    private func speedChips(_ session: PlayAlongSession) -> some View {
        HStack(spacing: 8) {
            ForEach(SpeedPreset.all) { preset in
                let selected = abs(tempo - preset.rate) < 0.01
                Button {
                    tempo = preset.rate
                    session.setRate(preset.rate)
                    Haptics.select()
                } label: {
                    Text(loc.t(key: preset.titleKey))
                        .font(AppFont.fixed(14, weight: .heavy))
                        .foregroundStyle(selected ? Palette.highway : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(Capsule().fill(selected ? Tone.green.face : .white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func controls(_ session: PlayAlongSession) -> some View {
        VStack(spacing: 12) {
            if session.gradingEnabled {
                // Its own view, so 47 meter updates per second only redraw the bar, not the whole screen.
                StrumMeterBar(session: session, label: loc.t("audio.strumMeter"))
            }
            speedChips(session)
            HStack(spacing: 10) {
                Image(systemName: "tortoise.fill").foregroundStyle(.white.opacity(0.6))
                Slider(value: $tempo, in: 0.5...1, step: 0.05) { editing in
                    if !editing { session.setRate(tempo) }
                }
                .tint(Tone.green.face)
                Text(verbatim: "\(Int((tempo * 100).rounded()))%")
                    .font(AppFont.fixed(15, weight: .heavy))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                    .frame(width: 48)
            }
            HStack(spacing: 10) {
                toggleButton(systemImage: session.guitarMuted ? "guitars" : "guitars.fill",
                             label: loc.t("player.guitar"), isOn: !session.guitarMuted, enabled: session.canMuteGuitar) {
                    session.setGuitarMuted(!session.guitarMuted)
                }
                if session.hasVocalStem {
                    toggleButton(systemImage: session.vocalsMuted ? "mic.slash.fill" : "music.mic",
                                 label: loc.t("player.vocals"), isOn: !session.vocalsMuted, enabled: true) {
                        session.setVocalsMuted(!session.vocalsMuted)
                    }
                }
                toggleButton(systemImage: "metronome.fill", label: loc.t("player.metronome"),
                             isOn: session.metronomeOn, enabled: true) {
                    session.setMetronome(!session.metronomeOn)
                }
                Spacer(minLength: 4)
                if session.gradingEnabled && !session.isRunning {
                    // Verify the strings / recalibrate at any time before a run.
                    Button(action: openSoundCheck) {
                        Image(systemName: session.calibration == nil ? "ear.trianglebadge.exclamationmark" : "ear")
                    }
                    .buttonStyle(TactileIconButtonStyle(tone: session.calibration == nil ? .orange : .neutral, size: 44))
                    .accessibilityLabel(Text(loc.t("soundcheck.title")))
                }
                Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                    .buttonStyle(TactileIconButtonStyle(tone: .neutral, size: 44))
                playButton(session)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.35).ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private func playButton(_ session: PlayAlongSession) -> some View {
        switch session.state {
        case .countingIn, .playing:
            Button { session.stop() } label: { Image(systemName: "stop.fill") }
                .buttonStyle(TactileIconButtonStyle(tone: .coral, size: 54))
        case .ready, .finished:
            Button {
                Task { await session.start() }
            } label: {
                Label(loc.t("player.play"), systemImage: "play.fill")
            }
            .buttonStyle(.tactile(.green, fullWidth: false))
        case .idle, .loading, .failed:
            ProgressView().tint(.white).frame(width: 54, height: 54)
        }
    }

    private func toggleButton(systemImage: String, label: String, isOn: Bool, enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
        }
        .buttonStyle(TactileIconButtonStyle(tone: isOn ? .blue : .neutral, size: 44))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: isOn ? "on" : "off"))
    }

    // MARK: Behaviour

    private func setUp() async {
        guard session == nil else { return }
        let newSession = PlayAlongSession(song: mode.song)
        var highway = HighwayModel(chart: newSession.chart, targets: newSession.targets)
        let tuning = highway.tuning
        let labels = highway.notes.map { StringLabel.text(string: $0.string, fret: $0.fret, tuning: tuning, loc: loc) }
        highway.noteLabels = labels
        model = highway
        tempo = initialRate
        newSession.setRate(initialRate)
        newSession.setGuitarMuted(startGuitarMuted)
        session = newSession
        await newSession.prepare()
        Haptics.prepare()
        // First time on this audio path (speaker / headphones): check the strings and calibrate before playing.
        if newSession.state == .ready && newSession.needsSoundCheck {
            newSession.beginSoundCheck()
        }
    }

    /// Closes the sound check and rolls straight into the 1 · 2 · 3 · 4 count-in.
    private func finishSoundCheck(_ session: PlayAlongSession, save: Bool) {
        session.finishSoundCheck(save: save)
        Task { await session.start() }
    }

    private func openSoundCheck() {
        guard let session, session.state == .ready || session.state == .finished else { return }
        result = nil
        session.beginSoundCheck()
    }

    private func currentShape(_ session: PlayAlongSession) -> ChordShape? {
        guard let model, !model.isRiff else { return nil }
        return model.tile(at: session.currentBeat).flatMap { ChordLibrary.shape(for: $0.event.chordID) }
    }

    private func handle(_ hit: HitEvent, model: HighwayModel, beat: Double) {
        flash = hit
        mood = MascotMood(rating: hit.rating)
        reactions += 1
        hintText = hintMessage(hit.hint, model: model)
        if case .checkStrings(let strings) = hit.hint {
            hintStrings = Set(strings)
            let id = hit.id
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.6))
                if flash?.id == id { hintStrings = [] }
            }
        } else if hit.rating == .perfect || hit.rating == .good {
            hintStrings = []
        }
    }

    private func hintMessage(_ hint: PerformanceHint?, model: HighwayModel) -> String? {
        guard let hint else { return nil }
        switch hint {
        case .early:
            return loc.t("hint.early")
        case .late:
            return loc.t("hint.late")
        case .heardOther(let name):
            return loc.t("hint.heard \(name)")
        case .checkStrings(let strings):
            // Guitarists number strings from the high e (1) to the low E (6).
            let names = strings.sorted(by: >).map { "\(6 - $0) (\(model.tuning.stringNames[$0]))" }
            return loc.t("hint.checkStrings \(names.joined(separator: ", "))")
        }
    }

    private func finishRun(_ session: PlayAlongSession) {
        let score = session.score
        let graded = session.gradingEnabled && score.totalJudged > 0
        let earned = graded ? score.xpEarned(tempoRate: session.rate) : 0
        var passed = graded && score.stars >= 1
        var heartLost = false
        var xp = 0

        switch mode {
        case .song(let song):
            if graded {
                session.saveResult(for: song, in: context)
                xp = earned
            }
            passed = graded
        case .lesson(let lesson, let song):
            let progress = ProgressRepository.current(in: context)
            if passed {
                if lesson.isCheckpoint {
                    session.saveResult(for: song, in: context)       // stores the high score and adds the run XP
                    progress.complete(lesson)                         // adds the lesson reward
                } else {
                    progress.complete(lesson, bonusXP: earned)
                }
                xp = earned + lesson.xpReward
            } else if graded {
                progress.loseHeart()
                heartLost = true
            }
            try? context.save()
        }

        if passed { Haptics.success() } else if heartLost { Haptics.error() }
        result = RunResult(score: score, rate: session.rate, graded: graded, isLesson: mode.lesson != nil,
                           passed: passed, heartLost: heartLost, xp: xp)
    }

    private func retry() {
        if mode.lesson != nil, (progressRows.first?.hearts ?? 0) == 0 {
            close()          // out of hearts: back to the path, which offers a refill
            return
        }
        result = nil
        flash = nil
        hintStrings = []
        Task { await session?.start() }
    }

    private func close() {
        session?.shutdown()
        dismiss()
    }
}

// MARK: - Pieces

/// 0.5x Slow / 0.75x Practice / 1.0x Normal.
struct SpeedPreset: Identifiable {
    let rate: Double
    let titleKey: String
    var id: Double { rate }

    static let all = [
        SpeedPreset(rate: 0.5, titleKey: "speed.slow"),
        SpeedPreset(rate: 0.75, titleKey: "speed.practice"),
        SpeedPreset(rate: 1.0, titleKey: "speed.normal"),
    ]
}

/// Coloured glow band at the hit line that fades out right after a strum.
private struct HitZoneFlash: View {
    let tone: Tone
    @State private var opacity = 0.75

    var body: some View {
        LinearGradient(colors: [.clear, tone.face.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom)
            .opacity(opacity)
            .blendMode(.plusLighter)
            .onAppear {
                withAnimation(.easeOut(duration: 0.45)) { opacity = 0 }
            }
    }
}

/// Rating pop-up ("PERFECT!" / "WRONG CHORD" + hint) that fades after a moment.
private struct FadingHitLabel: View {
    let hit: HitEvent
    let title: String
    let hint: String?
    @State private var visible = true

    var body: some View {
        VStack(spacing: 6) {
            HitRatingLabel(rating: hit.rating, title: title, points: hit.points)
            if let hint {
                Text(hint)
                    .font(AppFont.fixed(15, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(hit.rating.tone.shadow))
            }
        }
        .opacity(visible ? 1 : 0)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(for: .milliseconds(hint == nil ? 650 : 1500))
            withAnimation(.easeOut(duration: 0.3)) { visible = false }
        }
    }
}

struct InfoPill: View {
    let systemImage: String
    let text: String
    let tone: Tone

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(AppFont.fixed(13, weight: .heavy))
            .foregroundStyle(.white)
            .lineLimit(2)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(tone.face.opacity(0.85)))
            .padding(.top, 6)
    }
}

/// Live "Input signal vs. strum threshold" bar above the transport controls. The bar turns green above the white
/// line, and the dot blinks for every strum the detector accepts. Sitting still should keep the bar below the line.
private struct StrumMeterBar: View {
    let session: PlayAlongSession
    let label: String
    @State private var lit = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(.white.opacity(0.7))
            InputLevelMeter(level: session.inputMeter, threshold: session.thresholdMeter, height: 8,
                            track: .white.opacity(0.15), marker: .white)
            Circle()
                .fill(lit ? Tone.green.face : Color.white.opacity(0.2))
                .frame(width: 10, height: 10)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(label))
        .onChange(of: session.acceptedStrums) { _, _ in
            lit = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                lit = false
            }
        }
    }
}

/// Mic sensitivity, latency calibration and detector info.
private struct PlayerSettingsSheet: View {
    let session: PlayAlongSession
    var onSoundCheck: () -> Void
    @Environment(LocalizationManager.self) private var loc

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if session.gradingEnabled { soundCheckCard }
                MicSensitivityControl(title: loc.t("audio.sensitivity"), hint: loc.t("audio.sensitivityHint.player"),
                                      value: session.micSensitivity, level: session.inputMeter,
                                      threshold: session.thresholdMeter) { session.setMicSensitivity($0) }
                    .tactileCard()
                calibration
            }
            .padding(24)
        }
        .background(Palette.background)
    }

    /// Saved sound-check calibration for this speaker/headphone mode, with re-run and reset.
    private var soundCheckCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(loc.t("soundcheck.title"), systemImage: "ear.fill")
                .font(AppFont.headline)
                .foregroundStyle(Palette.ink)
            if let saved = session.calibration {
                Text(loc.t("soundcheck.calibratedOn \(saved.date.formatted(date: .abbreviated, time: .shortened))"))
                    .font(AppFont.caption)
                    .foregroundStyle(Palette.inkSecondary)
            } else {
                Text(loc.t("soundcheck.notCalibrated"))
                    .font(AppFont.caption)
                    .foregroundStyle(Tone.orange.face)
            }
            HStack(spacing: 10) {
                Button(loc.t("soundcheck.rerun"), action: onSoundCheck)
                    .buttonStyle(.tactile(.blue, fullWidth: false))
                    .disabled(session.isRunning)
                if session.calibration != nil {
                    Button(loc.t("soundcheck.reset")) { session.resetCalibration() }
                        .buttonStyle(.tactile(.neutral, kind: .outlined, fullWidth: false))
                }
            }
        }
        .tactileCard()
    }

    private var calibration: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(loc.t("player.calibration"))
                .font(AppFont.title)
                .foregroundStyle(Palette.ink)
            Text(loc.t("player.calibrationHint"))
                .font(AppFont.body)
                .foregroundStyle(Palette.inkSecondary)
            HStack {
                Button { session.setCalibration(milliseconds: session.calibrationMs - 10) } label: { Image(systemName: "minus") }
                    .buttonStyle(TactileIconButtonStyle(size: 44))
                Spacer()
                Text(verbatim: String(format: "%+.0f ms", session.calibrationMs))
                    .font(AppFont.fixed(28, weight: .black))
                    .foregroundStyle(Palette.ink)
                    .monospacedDigit()
                Spacer()
                Button { session.setCalibration(milliseconds: session.calibrationMs + 10) } label: { Image(systemName: "plus") }
                    .buttonStyle(TactileIconButtonStyle(size: 44))
            }
            .tactileCard()
        }
    }
}
