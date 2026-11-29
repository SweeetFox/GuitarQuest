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
    private(set) var inputLevel: Float = 0

    @ObservationIgnored private let engine: AVAudioEngine
    @ObservationIgnored private let player: BackingTrackPlayer
    @ObservationIgnored private let microphone = MicrophoneInput()
    @ObservationIgnored private var judge: PerformanceJudge?
    @ObservationIgnored private var clock: SongClock?
    @ObservationIgnored private var songStartBeat: Double = 0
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

    /// 0…1 through the chart.
    var progress: Double {
        guard chart.totalBeats > 0 else { return 0 }
        return min(1, max(0, currentBeat / chart.totalBeats))
    }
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
            try AudioSessionManager.shared.configure(for: .playAlong)
            try player.load(chart)
            if granted {
                try installMicrophone()
                gradingEnabled = true
            }
            speakerWarning = AudioSessionManager.shared.isUsingBuiltInSpeaker
            observeAudioSystem()
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func start(fromBeat beat: Double = 0) async {
        guard state == .ready || state == .finished else { return }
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
            let anchor = try player.play(output, options: options)
            let session = AudioSessionManager.shared
            clock = SongClock(anchorSeconds: anchor, startBeat: fromBeat - countIn, rate: rate,
                              secondsPerBeat: chart.secondsPerBeat, outputLatency: session.outputLatency,
                              inputLatency: session.inputLatency, calibrationOffset: calibrationMs / 1000)
            speakerWarning = session.isUsingBuiltInSpeaker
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
        let detector = StrumDetector(sampleRate: format.sampleRate)
        try microphone.install(on: engine) { [weak self] samples, hostTime in
            // Runs on the analysis queue.
            let strums = detector.process(samples: samples, hostTime: hostTime)
            let chroma = detector.latestChroma
            let level = detector.latestLevel
            Task { @MainActor in
                self?.receive(strums, chroma: chroma, level: level)
            }
        }
    }

    private func receive(_ strums: [DetectedStrum], chroma: [Float], level: Float) {
        heardChroma = chroma
        inputLevel = level
        guard gradingEnabled, isRunning, let clock, var judge else { return }
        for strum in strums {
            let beat = clock.beatForMicrophone(hostSeconds: strum.hostSeconds)
            if let judgement = judge.register(beat: beat, chroma: strum.chroma) {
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
            Task { @MainActor in self?.speakerWarning = AudioSessionManager.shared.isUsingBuiltInSpeaker }
        })
    }

    /// Headphones unplugged, a call came in, and so on. Stop cleanly: the engine's clock and latencies have changed.
    private func handleAudioSystemChange() {
        guard isRunning else { return }
        stop()
    }
}
