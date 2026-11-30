import AVFoundation

/// Plays a song's accompaniment in sample-accurate sync and reports the host-time anchor for `SongClock`.
///
/// Graph:
/// ```
/// synthGuitar ─┐
/// synthBacking ┼──────────────────────────────▶ mainMixer ▶ output
/// click ───────┘                                   ▲
/// stemBacking ─┐                                   │
/// stemVocals ──┼─▶ stemBus ─▶ timePitch (rate) ────┘
/// stemGuitar ──┘
/// ```
/// Imported stems are time-stretched by `AVAudioUnitTimePitch`, which keeps the pitch while slowing them to 50–100 %.
/// The synth parts are rendered directly at the target tempo, so they never need stretching.
final class BackingTrackPlayer {
    enum PlayerError: LocalizedError {
        case notLoaded
        var errorDescription: String? { "No song is loaded." }
    }

    let engine: AVAudioEngine

    private let synthGuitar = AVAudioPlayerNode()
    private let synthBacking = AVAudioPlayerNode()
    private let click = AVAudioPlayerNode()
    private let stemBacking = AVAudioPlayerNode()
    private let stemVocals = AVAudioPlayerNode()
    private let stemGuitar = AVAudioPlayerNode()
    private let stemBus = AVAudioMixerNode()
    private let timePitch = AVAudioUnitTimePitch()

    private var renderer: SynthRenderer?
    private var backingFile: AVAudioFile?
    private var vocalFile: AVAudioFile?
    private var guitarFile: AVAudioFile?
    private(set) var chart: SongChart?

    private(set) var guitarMuted = false
    private(set) var vocalsMuted = false
    /// Single-note charts through the speaker: the synth guide note sounds exactly on every target beat with the
    /// exact target pitch, and the kick/snare land on the same beats. Duck both so the mic hears the user's pluck,
    /// not our own guide. About −14 dB for the guide and −9 dB for the drums. The guide is still audible as a cue.
    private(set) var speakerSafeGuide = false
    static let speakerSafeGuideGain: Float = 0.2
    static let speakerSafeBackingGain: Float = 0.35

    init(engine: AVAudioEngine) {
        self.engine = engine
        let nodes: [AVAudioNode] = [synthGuitar, synthBacking, click, stemBacking, stemVocals, stemGuitar, stemBus, timePitch]
        nodes.forEach { engine.attach($0) }
    }

    /// True when imported audio replaces the synth accompaniment.
    var usesStems: Bool { backingFile != nil || vocalFile != nil || guitarFile != nil }
    /// A full mix without a separate guitar stem can't have its guitar removed.
    var canMuteGuitar: Bool { !usesStems || guitarFile != nil }
    var hasVocals: Bool { vocalFile != nil }

    // MARK: Setup

    /// Connects the graph for `chart`. Call while the engine is stopped.
    func load(_ chart: SongChart) throws {
        self.chart = chart
        var sampleRate = engine.mainMixerNode.outputFormat(forBus: 0).sampleRate
        if sampleRate <= 0 { sampleRate = 48_000 }

        let renderer = SynthRenderer(sampleRate: sampleRate)
        self.renderer = renderer
        for node in [synthGuitar, synthBacking, click] {
            engine.connect(node, to: engine.mainMixerNode, format: renderer.format)
        }

        backingFile = try chart.backingTrackURL.map { try AVAudioFile(forReading: $0) }
        vocalFile = try chart.vocalStemURL.map { try AVAudioFile(forReading: $0) }
        guitarFile = try chart.guitarStemURL.map { try AVAudioFile(forReading: $0) }

        let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        engine.connect(stemBus, to: timePitch, format: stereo)
        engine.connect(timePitch, to: engine.mainMixerNode, format: stereo)
        for (node, file) in stemPairs {
            // Each player must output its file's own format. The mixer handles sample-rate conversion.
            engine.connect(node, to: stemBus, format: file?.processingFormat ?? stereo)
        }
        applyVolumes()
    }

    private var stemPairs: [(AVAudioPlayerNode, AVAudioFile?)] {
        [(stemBacking, backingFile), (stemVocals, vocalFile), (stemGuitar, guitarFile)]
    }

    // MARK: Transport

    /// Off-main-thread synth rendering. Run this before `play` so the start isn't delayed.
    func renderAccompaniment(_ options: AccompanimentOptions) async -> SynthRenderer.Output? {
        guard let chart, let renderer else { return nil }
        return await Task.detached(priority: .userInitiated) {
            renderer.render(chart, options: options)
        }.value
    }

    /// Schedules everything and starts all players on one host-time anchor.
    /// - Returns: host time (seconds) at which beat `options.startBeat − options.countInBeats` is rendered.
    func play(_ output: SynthRenderer.Output, options: AccompanimentOptions) throws -> Double {
        guard let chart else { throw PlayerError.notLoaded }
        stop()
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }

        let synthParts: [(AVAudioPlayerNode, AVAudioPCMBuffer?)] = [
            (synthGuitar, output.guitar), (synthBacking, output.backing), (click, output.click),
        ]
        for (node, buffer) in synthParts {
            if let buffer { node.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil) }
        }

        // Start a little in the future so every node can start on the same render cycle.
        let anchor = HostClock.nowSeconds + 0.1
        let anchorTime = AVAudioTime(hostTime: HostClock.hostTime(anchor))
        for (node, buffer) in synthParts where buffer != nil {
            node.play(at: anchorTime)
        }

        if usesStems {
            timePitch.rate = Float(options.rate)
            let originBeat = options.startBeat - options.countInBeats
            // File position (seconds) that should sound at the anchor. If it's negative, the count-in is longer
            // than the file's intro, so start the file later instead.
            let filePosition = chart.audioOffsetSeconds + originBeat * chart.secondsPerBeat
            let wallDelay = filePosition < 0 ? -filePosition / options.rate : 0
            let startSeconds = max(0, filePosition)
            let stemStart = AVAudioTime(hostTime: HostClock.hostTime(anchor + wallDelay - timePitch.latency))
            for (node, file) in stemPairs {
                guard let file else { continue }
                let startFrame = AVAudioFramePosition(startSeconds * file.processingFormat.sampleRate)
                guard startFrame < file.length else { continue }
                node.scheduleSegment(file, startingFrame: startFrame,
                                     frameCount: AVAudioFrameCount(file.length - startFrame),
                                     at: nil, completionHandler: nil)
                node.play(at: stemStart)
            }
        }
        return anchor
    }

    func stop() {
        for node in [synthGuitar, synthBacking, click, stemBacking, stemVocals, stemGuitar] {
            node.stop()
        }
    }

    func shutdown() {
        stop()
        engine.stop()
    }

    // MARK: Mix

    func setGuitarMuted(_ muted: Bool) {
        guitarMuted = muted
        applyVolumes()
    }

    func setVocalsMuted(_ muted: Bool) {
        vocalsMuted = muted
        applyVolumes()
    }

    func setSpeakerSafeGuide(_ enabled: Bool) {
        speakerSafeGuide = enabled
        applyVolumes()
    }

    private func applyVolumes() {
        let guideScale: Float = speakerSafeGuide ? Self.speakerSafeGuideGain : 1
        let backingScale: Float = speakerSafeGuide ? Self.speakerSafeBackingGain : 1
        synthGuitar.volume = guitarMuted ? 0 : 0.9 * guideScale
        synthBacking.volume = 0.8 * backingScale
        click.volume = 0.9
        stemBacking.volume = 1
        stemGuitar.volume = guitarMuted ? 0 : 1
        stemVocals.volume = vocalsMuted ? 0 : 1
    }
}
