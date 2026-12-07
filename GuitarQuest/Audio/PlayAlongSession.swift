import Accelerate
import AVFoundation
import Observation
import SwiftData

/// A graded hit, ready for the UI (rating pop-up, mascot, combo, hint).
struct HitEvent: Identifiable, Sendable {
    let id = UUID()
    let targetID: Int
    let rating: HitRating
    let timingError: TimeInterval?
    let points: Int
    let combo: Int
    let multiplier: Int
    let heardChord: String?
    let hint: PerformanceHint?
}

/// One play-through of a song: backing audio + microphone grading, all on one engine and one clock.
///
/// Phase 4's Chord Highway reads `currentBeat` every frame (inside `TimelineView`), shows `lastHit`,
/// and colours tiles from `targetResults`.
@MainActor
@Observable
final class PlayAlongSession {
    enum State: Equatable {
        case idle, loading, ready, countingIn, playing, finished
        case failed(String)
    }

    static let calibrationKey = "audio.calibrationMs"

    let chart: SongChart
    /// Every graded target in beat order. `JudgeTarget.id` keys `targetResults`.
    let targets: [JudgeTarget]

    private(set) var state: State = .idle
    private(set) var rate: Double = 1
    private(set) var guitarMuted = false
    private(set) var vocalsMuted = false
    private(set) var metronomeOn = false
    private(set) var gradingEnabled = false
    private(set) var microphoneDenied = false
    /// Backing audio from the speaker leaks into the mic. The UI should suggest headphones.
    private(set) var speakerWarning = false
    private(set) var calibrationMs: Double

    private(set) var score = SessionScore()
    private(set) var lastHit: HitEvent?
    private(set) var targetResults: [Int: HitRating] = [:]
    private(set) var heardChroma = [Float](repeating: 0, count: 12)
    /// Post-gain input peak (raw RMS) of the latest buffer.
    private(set) var inputLevel: Float = 0
    /// "Input signal vs. strum threshold" meter, as 0…1 positions on a dBFS scale.
    private(set) var inputMeter: Double = 0
    private(set) var thresholdMeter: Double = 0
    /// Increments for every strum the detector accepts (graded or not). Use it to blink the meter.
    private(set) var acceptedStrums = 0
    /// Apple's speaker→mic echo cancellation (voice-processing I/O) is running. Set when playing out loud.
    private(set) var echoCancellationActive = false
    /// Mic Boost / Sensitivity slider (0…1), shared with the Tuner.
    private(set) var micSensitivity: Double = MicSensitivity.stored
    /// Audio path this session uses. Calibration is stored per path.
    private(set) var audioPath: AudioPathKind = .speaker
    /// Saved sound-check calibration for `audioPath`, if any.
    private(set) var calibration: MicCalibration?
    /// The running pre-lesson sound check, if any.
    private(set) var soundCheck: SoundCheck?

    @ObservationIgnored private let engine: AVAudioEngine
    @ObservationIgnored private let player: BackingTrackPlayer
    @ObservationIgnored private let microphone = MicrophoneInput()
    /// Used only on `microphone.queue` once installed.
    @ObservationIgnored private var detector: StrumDetector?
    @ObservationIgnored private var outputTapInstalled = false
    @ObservationIgnored private let calibrationStore = MicCalibrationStore()
    @ObservationIgnored private var judge: PerformanceJudge?
    @ObservationIgnored private var clock: SongClock?
    @ObservationIgnored private var songStartBeat: Double = 0
    @ObservationIgnored private var countInBeats: Double = 0
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(song: Song) {
        let chart = SongChart(song: song)
        let engine = AVAudioEngine()
        self.chart = chart
        self.targets = PerformanceJudge.buildTargets(for: chart)
        self.engine = engine
        self.player = BackingTrackPlayer(engine: engine)
        self.calibrationMs = UserDefaults.standard.double(forKey: Self.calibrationKey)
    }

    // MARK: Derived state

    /// Beat the user is hearing right now (negative during the count-in). Poll from `TimelineView`.
    var currentBeat: Double {
        clock?.currentBeat ?? songStartBeat - chart.leadInBeats
    }

    var isRunning: Bool { state == .countingIn || state == .playing }

    /// Beats left in the count-in (4, 3, 2, 1), or nil once the song is playing.
    var countInRemaining: Int? {
        guard state == .countingIn else { return nil }
        return max(1, Int((songStartBeat - currentBeat).rounded(.up)))
    }

    /// Count-in beat counted *up*, within the bar (1, 2, 3, 4), or nil once the song is playing.
    /// This matches the click: the accented click is "1".
    var countInBeat: Int? {
        guard state == .countingIn, countInBeats > 0 else { return nil }
        let elapsed = Int((currentBeat - (songStartBeat - countInBeats)).rounded(.down))
        let index = min(Int(countInBeats) - 1, max(0, elapsed))
        return index % max(1, chart.beatsPerBar) + 1
    }

    /// 0…1 progress through the current beat (0 on the click). Drives the pulsing beat dots.
    var beatPhase: Double {
        let beat = currentBeat
        return beat - beat.rounded(.down)
    }

    /// 0…1 through the chart.
    var progress: Double {
        guard chart.totalBeats > 0 else { return 0 }
        return min(1, max(0, currentBeat / chart.totalBeats))
    }
    /// Riff / single-string drill: every target is one note.
    var isSingleNoteChart: Bool { chart.chordEvents.isEmpty && !chart.noteEvents.isEmpty }
    var canMuteGuitar: Bool { player.canMuteGuitar }
    var hasVocalStem: Bool { player.hasVocals }
    var usesImportedAudio: Bool { player.usesStems }

    // MARK: Lifecycle

    func prepare() async {
        switch state {
        case .idle, .failed: break
        default: return
        }
        state = .loading
        let granted = await AudioSessionManager.shared.requestPermission()
        microphoneDenied = !granted
        do {
            let audio = AudioSessionManager.shared
            // Decided once per session, from the route before we start. If the route changes mid-song the run
            // stops (see `handleAudioSystemChange`). The speaker-bleed gate keeps working either way.
            let useEchoCancellation = granted && audio.outputIsOpenAir
            try audio.configure(for: .playAlong(echoCancellation: useEchoCancellation))
            // Voice processing must be switched on while the engine is stopped and before the graph is connected.
            if useEchoCancellation { setEchoCancellation(true) } else { echoCancellationActive = false }
            audioPath = echoCancellationActive ? .speakerWithEchoCancellation
                : (audio.outputIsOpenAir ? .speaker : .headphones)
            calibration = calibrationStore.load(audioPath)
            try player.load(chart)
            if granted {
                try installMicrophone()
                gradingEnabled = true
            }
            speakerWarning = audio.outputIsOpenAir
            updateGuideDucking()
            observeAudioSystem()
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func start(fromBeat beat: Double = 0) async {
        guard state == .ready || state == .finished else { return }
        if soundCheck != nil { finishSoundCheck(save: false) }
        let fromBeat = max(0, beat)
        let countIn = fromBeat <= 0 ? max(chart.leadInBeats, Double(chart.beatsPerBar)) : Double(chart.beatsPerBar)
        let options = AccompanimentOptions(startBeat: fromBeat, countInBeats: countIn, rate: rate, metronome: metronomeOn,
                                           includeGuitar: !player.usesStems, includeBacking: !player.usesStems)
        state = .loading
        guard let output = await player.renderAccompaniment(options) else {
            state = .failed("Could not render the accompaniment.")
            return
        }
        do {
            score = SessionScore()
            lastHit = nil
            targetResults = [:]
            judge = PerformanceJudge(chart: chart, rate: rate, fromBeat: fromBeat)
            songStartBeat = fromBeat
            countInBeats = countIn
            let anchor = try player.play(output, options: options)
            let session = AudioSessionManager.shared
            clock = SongClock(anchorSeconds: anchor, startBeat: fromBeat - countIn, rate: rate,
                              secondsPerBeat: chart.secondsPerBeat, outputLatency: session.outputLatency,
                              inputLatency: session.inputLatency, calibrationOffset: calibrationMs / 1000)
            speakerWarning = session.outputIsOpenAir
            updateGuideDucking()
            let delay = session.outputLatency + session.inputLatency
            let detector = self.detector
            microphone.queue.async { detector?.bleedGate?.delay = delay }
            state = .countingIn
            Haptics.prepare()
            startTicking()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Stops playback but keeps the engine and mic ready for another run.
    func stop() {
        tickTask?.cancel()
        tickTask = nil
        player.stop()
        clock = nil
        if isRunning || state == .loading { state = .ready }
    }

    /// Releases audio resources. Call when leaving the player screen.
    func shutdown() {
        stop()
        microphone.remove()
        removeOutputTap()
        player.shutdown()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        AudioSessionManager.shared.deactivate()
        state = .idle
    }

    /// Persists the run (score row + XP) once `state == .finished`.
    @discardableResult
    func saveResult(for song: Song, in context: ModelContext) -> SongScore {
        ProgressRepository.recordScore(score, for: song, tempoRate: rate, in: context)
    }

    // MARK: Settings

    /// 50–100 %. While playing, restarts from the current beat at the new tempo.
    func setRate(_ newRate: Double) {
        let clamped = min(1, max(0.5, (newRate * 20).rounded() / 20))   // 5 % steps
        guard clamped != rate else { return }
        rate = clamped
        restartIfRunning()
    }

    func setGuitarMuted(_ muted: Bool) {
        guitarMuted = muted
        player.setGuitarMuted(muted)
    }

    func setVocalsMuted(_ muted: Bool) {
        vocalsMuted = muted
        player.setVocalsMuted(muted)
    }

    func setMetronome(_ on: Bool) {
        metronomeOn = on
        restartIfRunning()
    }

    /// Positive values compensate strums that register late (e.g. Bluetooth headphones reporting low latency).
    func setCalibration(milliseconds: Double) {
        calibrationMs = min(300, max(-300, milliseconds))
        UserDefaults.standard.set(calibrationMs, forKey: Self.calibrationKey)
        clock?.calibrationOffset = calibrationMs / 1000
    }

    /// Mic Boost / Sensitivity (0…1). Live, persisted, shared with the Tuner.
    func setMicSensitivity(_ value: Double) {
        micSensitivity = min(1, max(0, value))
        MicSensitivity.stored = micSensitivity
        let gain = MicSensitivity.gain(for: micSensitivity)
        let detector = self.detector
        microphone.queue.async { detector?.gain = gain }
    }

    // MARK: Sound check & calibration

    /// Show the sound check automatically before playing: grading is on and this audio path was never calibrated.
    var needsSoundCheck: Bool { gradingEnabled && calibration == nil }

    /// Starts the pre-lesson "pluck each string once" check, in this session's exact audio mode
    /// (same engine, same echo cancellation and low-end boost, same detector and grading rules).
    func beginSoundCheck() {
        guard gradingEnabled, state == .ready || state == .finished else { return }
        do {
            if !engine.isRunning {          // the mic only delivers audio while the engine runs
                engine.prepare()
                try engine.start()
            }
        } catch {
            return
        }
        soundCheck = SoundCheck(chart: chart)
        let detector = self.detector
        microphone.queue.async { detector?.isMeasuring = true }
    }

    /// Ends the check. With `save`, stores and applies the measured calibration (if anything was verified).
    func finishSoundCheck(save: Bool) {
        if save, let measured = soundCheck?.makeCalibration() {
            calibration = measured
            calibrationStore.save(measured, for: audioPath)
        }
        soundCheck = nil
        let floors = calibration.map { (note: $0.noteFloorRaw, chord: $0.chordFloorRaw) }
        let detector = self.detector
        microphone.queue.async {
            detector?.isMeasuring = false
            detector?.calibratedFloors = floors
        }
    }

    /// Forget this audio path's calibration and go back to the built-in thresholds.
    func resetCalibration() {
        calibrationStore.reset(audioPath)
        calibration = nil
        let detector = self.detector
        microphone.queue.async { detector?.calibratedFloors = nil }
    }

    /// Single-note charts played out loud: duck the synth guide note and drums (see `BackingTrackPlayer`).
    private func updateGuideDucking() {
        player.setSpeakerSafeGuide(gradingEnabled && isSingleNoteChart && AudioSessionManager.shared.outputIsOpenAir)
    }

    private func restartIfRunning() {
        guard isRunning else { return }
        let resumeBeat = max(0, currentBeat - 1)
        stop()
        Task { await start(fromBeat: resumeBeat) }
    }

    // MARK: Microphone → judge

    private func installMicrophone() throws {
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw MicrophoneInput.MicError.noInput }
        let audio = AudioSessionManager.shared
        // Always on: with headphones it learns a negligible coupling and never gets in the way. Without them it
        // rejects whatever bleed the echo canceller leaves (or all of it, if voice processing is unavailable).
        let bleedGate = SpeakerBleedGate(delay: audio.outputLatency + audio.inputLatency)
        let detector = StrumDetector(sampleRate: format.sampleRate, gain: MicSensitivity.gain(for: micSensitivity),
                                     bleedGate: bleedGate)
        detector.meterShowsNoteThreshold = isSingleNoteChart
        // Voice processing (speaker mode) rolls off the bass: give the low strings back ~5 dB.
        detector.lowEndBoost = echoCancellationActive
        if let calibration {
            detector.calibratedFloors = (note: calibration.noteFloorRaw, chord: calibration.chordFloorRaw)
        }
        self.detector = detector
        try microphone.install(on: engine) { [weak self] samples, hostTime in
            // Runs on the analysis queue.
            let strums = detector.process(samples: samples, hostTime: hostTime)
            let chroma = detector.latestChroma
            let level = detector.latestLevel
            let threshold = detector.latestThreshold
            let backgroundRaw = detector.latestBackground / max(detector.gain, 1e-6)
            let gain = detector.gain
            Task { @MainActor in
                self?.receive(strums, chroma: chroma, level: level, threshold: threshold)
                self?.feedSoundCheck(strums, backgroundRaw: backgroundRaw, gain: gain)
            }
        }
        installOutputTap(feeding: bleedGate)
    }

    /// Measures what we send to the speaker, so `SpeakerBleedGate` can predict how much of it the mic hears.
    private func installOutputTap(feeding gate: SpeakerBleedGate) {
        removeOutputTap()
        let mixer = engine.mainMixerNode
        let queue = microphone.queue
        mixer.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, time in
            guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            let frames = vDSP_Length(buffer.frameLength)
            let channels = max(1, Int(buffer.format.channelCount))
            var sumOfSquares: Float = 0
            for channel in 0..<channels {
                var rms: Float = 0
                vDSP_rmsqv(data[channel], 1, &rms, frames)
                sumOfSquares += rms * rms
            }
            let rms = (sumOfSquares / Float(channels)).squareRoot()
            let hostTime = time.isHostTimeValid ? time.hostTime : mach_absolute_time()
            let seconds = HostClock.seconds(hostTime) + Double(buffer.frameLength) / 2 / buffer.format.sampleRate
            queue.async { gate.noteOutput(rms: rms, at: seconds) }
        }
        outputTapInstalled = true
    }

    private func removeOutputTap() {
        guard outputTapInstalled else { return }
        engine.mainMixerNode.removeTap(onBus: 0)
        outputTapInstalled = false
    }

    /// Hardware acoustic echo cancellation via the voice-processing I/O unit. Our backing track is rendered by
    /// this same engine, so it is exactly the reference signal the canceller subtracts from the mic.
    /// AGC is switched off: it would pump the level up in silence and make every gate less reliable.
    private func setEchoCancellation(_ enabled: Bool) {
        let input = engine.inputNode
        if input.isVoiceProcessingEnabled != enabled {
            do {
                try input.setVoiceProcessingEnabled(enabled)
            } catch {
                echoCancellationActive = false
                return
            }
        }
        if enabled {
            input.isVoiceProcessingAGCEnabled = false
            input.isVoiceProcessingBypassed = false
        }
        echoCancellationActive = enabled && input.isVoiceProcessingEnabled
    }

    /// While the sound check is open (before the run starts), every detection goes to it instead of the judge.
    private func feedSoundCheck(_ strums: [DetectedStrum], backgroundRaw: Float, gain: Float) {
        guard let soundCheck, !isRunning else { return }
        soundCheck.noteBackground(raw: backgroundRaw)
        for strum in strums { soundCheck.handle(strum, gain: gain) }
    }

    private func receive(_ strums: [DetectedStrum], chroma: [Float], level: Float, threshold: Float) {
        heardChroma = chroma
        inputLevel = level
        let position = LevelScale.position(level)
        // Fast attack, slower release, so the meter is readable at 47 updates per second.
        inputMeter = position > inputMeter ? position : inputMeter + 0.3 * (position - inputMeter)
        thresholdMeter = LevelScale.position(threshold)
        // Blink only for detections that can be graded on this chart.
        let noteChart = isSingleNoteChart
        let gradable = strums.filter { $0.clearsChordGate || (noteChart && $0.pitch != nil) }.count
        if gradable > 0 { acceptedStrums += gradable }
        guard gradingEnabled, isRunning, let clock, var judge else { return }
        for strum in strums {
            let beat = clock.beatForMicrophone(hostSeconds: strum.hostSeconds)
            if let judgement = judge.register(beat: beat, chroma: strum.chroma, pitch: strum.pitch,
                                              clearsChordGate: strum.clearsChordGate,
                                              pitchOctaveBelow: strum.pitchOctaveBelow) {
                apply(judgement)
            }
        }
        self.judge = judge
    }

    private func apply(_ judgement: Judgement) {
        let points = score.record(judgement.rating)
        targetResults[judgement.target.id] = judgement.rating
        lastHit = HitEvent(targetID: judgement.target.id, rating: judgement.rating, timingError: judgement.timingError,
                           points: points, combo: score.combo.combo, multiplier: score.combo.multiplier,
                           heardChord: judgement.match?.bestID, hint: judgement.hint)
        switch judgement.rating {
        case .perfect, .good:
            if score.combo.combo > 0 && score.combo.combo.isMultiple(of: 10) { Haptics.thump() }
        case .wrongChord:
            Haptics.warning()
        case .almost, .miss:
            break
        }
    }

    // MARK: Clock loop

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let keepGoing = self?.tick(), keepGoing else { return }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    /// Advances state, expires missed targets, and detects the end of the song.
    private func tick() -> Bool {
        guard let clock else { return false }
        let beat = clock.currentBeat
        if state == .countingIn && beat >= songStartBeat { state = .playing }

        if gradingEnabled, var judge {
            for miss in judge.expire(upToBeat: beat) { apply(miss) }
            self.judge = judge
        }

        if beat > chart.totalBeats + 1 {
            finish()
            return false
        }
        return true
    }

    private func finish() {
        tickTask = nil
        player.stop()
        state = .finished
        if score.stars > 0 { Haptics.success() }
    }

    // MARK: Interruptions & route changes

    private func observeAudioSystem() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleAudioSystemChange() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleAudioSystemChange() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.speakerWarning = AudioSessionManager.shared.outputIsOpenAir }
        })
    }

    /// Headphones unplugged, a call came in, and so on. Stop cleanly: the engine's clock and latencies have changed.
    private func handleAudioSystemChange() {
        guard isRunning else { return }
        stop()
    }
}
