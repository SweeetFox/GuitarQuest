import Accelerate

/// A strum (or plucked note) heard by the microphone: when it started, and what it sounded like.
struct DetectedStrum: Sendable {
    /// Host time (seconds) of the onset as timestamped by the input tap. Input latency is not yet removed.
    let hostSeconds: Double
    let chroma: [Float]
    /// Post-gain peak frame RMS in the first 80 ms.
    let peak: Float
    /// YIN fundamental (Hz) measured just after the attack, if the sound was clearly pitched.
    /// Drums, clicks and pick noise give nil.
    let pitch: Double?
    /// Loud enough to count as a full strum. Below this it may only be graded against single-note targets.
    let clearsChordGate: Bool
    /// `pitch / 2`, but only when the sound carries real evidence of that lower fundamental: periodic at the
    /// lower period *and* energy at the lower fundamental or its 3rd harmonic. This is the classic YIN octave slip
    /// on a low E whose 82 Hz fundamental the phone barely picks up. Never more than one octave.
    var pitchOctaveBelow: Double? = nil
}

/// Combines onset detection (short frames, precise timing) with chroma and pitch analysis (a long frame starting
/// at the onset). A detection is reported once its chroma window is complete, ~180 ms after the onset.
///
/// A spectral-flux onset is only a *candidate*. Its peak level (first 80 ms) is checked at two levels:
/// - **Strum level** (`clearsChordGate`): above `minimumPeak`, the rolling background × `backgroundRatio`, and the
///   predicted speaker bleed × `SpeakerBleedGate.safetyFactor`. Chord targets need this.
/// - **Note level**: one plucked string is ~10 dB quieter than a strum, so it needs only `singleNoteMinimumPeak`,
///   background × `singleNoteBackgroundRatio`, and bleed × `singleNoteBleedFactor`. Detections that pass only this
///   level are graded against single-note targets, and only on their *pitch*. Room silence and steady audio are
///   still rejected by the relative background check, and unpitched bleed (drums, clicks) carries no pitch.
///
/// Must be used from a single thread (the microphone analysis queue).
final class StrumDetector {
    /// Strum peak must be this far above the background (2 ≈ 6 dB).
    static let backgroundRatio: Float = 2.0
    /// Absolute floor for a strum's peak, post-gain (≈ −48 dBFS). The Mic Sensitivity slider effectively moves
    /// it: at the default +6 dB it corresponds to ≈ −54 dBFS at the mic.
    static let minimumPeak: Float = 0.004
    /// Single plucked string: ≈ −63 dBFS post-gain (≈ −69 dBFS at the mic by default). Lowered from 0.0012 so
    /// the low E, whose energy sits where the iPhone mic path is weakest, still triggers. Silence is kept out
    /// by the relative background gate, not by this floor.
    static let singleNoteMinimumPeak: Float = 0.000_7
    /// A pluck's attack must still clearly rise out of the background (≈ 5 dB).
    static let singleNoteBackgroundRatio: Float = 1.8
    /// Used instead of `SpeakerBleedGate.safetyFactor` for notes. Pitch matching does the rest: bleed of the
    /// (ducked) guide note is far below this, and drum or click bleed has no pitch.
    static let singleNoteBleedFactor: Float = 1.4
    /// Peak is measured over this long after the onset.
    static let peakWindow: Double = 0.08
    /// YIN runs on a ~59 ms window (enough for ~5 cycles of the 82 Hz low E) starting at each of these delays
    /// after the onset, and keeps the most confident result. So the window covers 20–110 ms, past the pick noise,
    /// and a low string has time to settle.
    static let pitchDelays: [Double] = [0.020, 0.035, 0.050]
    /// Minimum YIN confidence for a pitch to be reported.
    static let minimumPitchConfidence: Double = 0.7
    /// Octave-below evidence: (power at f/2 + power at 1.5·f) ÷ power at f. A real E2 heard as E3 scores
    /// ≈ 0.007 in simulation, while E3 next to a ringing open A scores ≈ 0.002 and a pure E3 or E4 scores 0.
    static let octaveBelowEvidence: Float = 0.004
    /// …and the frame must also be periodic at the lower period (YIN CMNDF there). E2 heard as E3 gives ≈ 0.001,
    /// E3 next to a ringing open A gives ≈ 0.18.
    static let octaveBelowMaxAperiodicity: Float = 0.1

    /// During the pre-lesson sound check the absolute floor drops to this (post-gain), so even a quiet pluck is
    /// detected and *measured*. The relative background gate still keeps room noise out.
    static let soundCheckMinimumPeak: Float = 0.000_2

    let sampleRate: Double
    let bleedGate: SpeakerBleedGate?
    /// Show the note-level threshold on the meter (riff and single-note charts).
    var meterShowsNoteThreshold = false
    /// Raw (pre-gain) floors measured by the sound check (`MicCalibration`). nil uses the built-in defaults.
    /// Stored pre-gain, so moving the Mic Sensitivity slider afterwards still behaves as expected.
    var calibratedFloors: (note: Float, chord: Float)?
    /// Sound-check mode: accept quieter plucks so their level can be measured.
    var isMeasuring = false
    /// Background (room + steady bleed) level of the latest buffer, post-gain. The sound check reads it.
    private(set) var latestBackground: Float = 0

    /// Absolute floors (post-gain) currently in force.
    func floors(gain: Float) -> (note: Float, chord: Float) {
        if isMeasuring { return (Self.soundCheckMinimumPeak, Self.minimumPeak) }
        if let calibratedFloors { return (calibratedFloors.note * gain, calibratedFloors.chord * gain) }
        return (Self.singleNoteMinimumPeak, Self.minimumPeak)
    }

    private var conditioner: InputConditioner
    private var background = NoiseFloorTracker(fallTime: 0.15, riseDBPerSecond: 3, minimum: 0.000_05)
    private var onsetFramer: AnalysisFramer
    private var chromaFramer: AnalysisFramer
    private let onsetDetector: SpectralFluxOnsetDetector
    private let chromagram: ChromagramAnalyzer
    private let pitchDetector: YINPitchDetector
    /// Onsets still waiting for their chroma window, with the background level just before each.
    private var pendingOnsets: [(index: Int, background: Float)] = []
    /// Recent onset-frame levels, for measuring each candidate's peak.
    private var frameLevels: [(start: Int, rms: Float)] = []
    /// The chroma window may start this many samples before the onset (to include the attack).
    private let chromaLead: Int
    private let hopSeconds: Double

    private var anchorIndex = 0
    private var anchorSeconds: Double = 0

    /// Latest chroma, for the "what I hear" meter.
    private(set) var latestChroma = [Float](repeating: 0, count: 12)
    /// Peak frame RMS of the latest buffer (post-gain), for the input meter.
    private(set) var latestLevel: Float = 0
    /// Level a strum (or a note, see `meterShowsNoteThreshold`) must reach right now, post-gain.
    private(set) var latestThreshold: Float = StrumDetector.minimumPeak

    init(sampleRate: Double, gain: Float = 1, bleedGate: SpeakerBleedGate? = nil) {
        self.sampleRate = sampleRate
        self.bleedGate = bleedGate
        conditioner = InputConditioner(sampleRate: sampleRate, cutoff: 50, gain: gain)
        let detector = SpectralFluxOnsetDetector(sampleRate: sampleRate)
        // The final level decisions happen here, against the peak. The detector's own gate only skips silence.
        detector.noiseGateRMS = Self.singleNoteMinimumPeak * 0.5
        // At low levels log-spectral flux scales with amplitude, so the default absolute flux floor (0.008) acted as
        // a hidden loudness gate that a single quiet pluck never crossed. The relative gates below (background,
        // bleed, energy jump) keep silence and steady audio out. In simulation, plucks down to ≈ −56 dBFS peak
        // are found, with 0 detections in quiet or noisy rooms.
        detector.minimumFlux = 0.002
        detector.delta = 0.001
        onsetDetector = detector
        let chromaSize = sampleRate > 30_000 ? 8192 : 4096
        chromagram = ChromagramAnalyzer(sampleRate: sampleRate, fftSize: chromaSize)
        pitchDetector = YINPitchDetector(sampleRate: sampleRate)
        onsetFramer = AnalysisFramer(frameSize: detector.frameSize, hop: detector.hop)
        chromaFramer = AnalysisFramer(frameSize: chromaSize, hop: chromaSize / 4)
        chromaLead = detector.frameSize / 2
        hopSeconds = Double(detector.hop) / sampleRate
    }

    var gain: Float {
        get { conditioner.gain }
        set { conditioner.gain = newValue }
    }

    /// +6 dB low shelf for speaker mode (voice processing rolls off the bass). See `InputConditioner`.
    var lowEndBoost: Bool {
        get { conditioner.lowShelfEnabled }
        set { conditioner.lowShelfEnabled = newValue }
    }

    var onsetSensitivity: Float {
        get { onsetDetector.sensitivity }
        set { onsetDetector.sensitivity = newValue }
    }

    func process(samples: [Float], hostTime: UInt64) -> [DetectedStrum] {
        anchorIndex = onsetFramer.totalSamples
        anchorSeconds = HostClock.seconds(hostTime)
        let clean = conditioner.process(samples)
        let gain = max(conditioner.gain, 1e-6)
        let activeFloors = floors(gain: gain)
        // The onset detector's own gate only skips silence: keep it below whichever note floor is in force.
        onsetDetector.noiseGateRMS = activeFloors.note * 0.5

        if let bleedGate {
            var rms: Float = 0
            vDSP_rmsqv(clean, 1, &rms, vDSP_Length(clean.count))
            bleedGate.noteMicrophone(rms: rms / gain, at: anchorSeconds + Double(clean.count) / 2 / sampleRate)
        }

        onsetFramer.append(clean)
        chromaFramer.append(clean)

        var bufferPeak: Float = 0
        while let frame = onsetFramer.nextFrame() {
            let onset = onsetDetector.process(frame.samples, startIndex: frame.start)
            let rms = onsetDetector.lastFrameRMS
            if let onset { pendingOnsets.append((index: onset, background: background.value)) }
            background.update(rms, duration: hopSeconds)
            frameLevels.append((start: frame.start, rms: rms))
            bufferPeak = max(bufferPeak, rms)
        }
        let keepFrom = onsetFramer.totalSamples - Int(0.6 * sampleRate)
        if let first = frameLevels.firstIndex(where: { $0.start >= keepFrom }), first > 0 {
            frameLevels.removeFirst(first)
        }

        latestLevel = bufferPeak
        latestBackground = background.value
        latestThreshold = meterShowsNoteThreshold || isMeasuring
            ? noteThreshold(background: background.value, atSeconds: anchorSeconds, gain: gain, floor: activeFloors.note)
            : chordThreshold(background: background.value, atSeconds: anchorSeconds, gain: gain, floor: activeFloors.chord)

        var detections: [DetectedStrum] = []
        while let frame = chromaFramer.nextFrame() {
            let chroma = chromagram.chroma(of: frame.samples)
            latestChroma = chroma
            // The first chroma window that starts at (or just before) an onset describes that strum.
            while let pending = pendingOnsets.first, frame.start >= pending.index - chromaLead {
                pendingOnsets.removeFirst()
                let time = seconds(forSample: pending.index)
                let peak = peakLevel(after: pending.index)
                guard peak > noteThreshold(background: pending.background, atSeconds: time, gain: gain,
                                           floor: activeFloors.note) else { continue }
                let isStrum = peak > chordThreshold(background: pending.background, atSeconds: time, gain: gain,
                                                    floor: activeFloors.chord)
                let measured = measurePitch(in: frame.samples, frameStart: frame.start, onset: pending.index)
                // Only a strum, or a clearly pitched note, tells the bleed gate "the user is playing now".
                if isStrum || measured != nil { bleedGate?.noteStrum(at: time) }
                detections.append(DetectedStrum(hostSeconds: time, chroma: chroma, peak: peak, pitch: measured?.pitch,
                                                clearsChordGate: isStrum, pitchOctaveBelow: measured?.octaveBelow))
            }
        }
        return detections
    }

    /// Post-gain level a full strum must exceed at `seconds` (microphone host time).
    private func chordThreshold(background: Float, atSeconds seconds: Double, gain: Float, floor: Float) -> Float {
        var level = max(floor, background * Self.backgroundRatio)
        if let bleedGate {
            level = max(level, bleedGate.expectedBleed(atMicrophoneTime: seconds) * bleedGate.safetyFactor * gain)
        }
        return level
    }

    /// Post-gain level a single plucked note must exceed.
    private func noteThreshold(background: Float, atSeconds seconds: Double, gain: Float, floor: Float) -> Float {
        var level = max(floor, background * Self.singleNoteBackgroundRatio)
        if let bleedGate {
            level = max(level, bleedGate.expectedBleed(atMicrophoneTime: seconds) * Self.singleNoteBleedFactor * gain)
        }
        return level
    }

    /// Most confident YIN pitch over several post-onset windows, plus a guarded one-octave-down alternative.
    private func measurePitch(in frame: [Float], frameStart: Int, onset: Int) -> (pitch: Double, octaveBelow: Double?)? {
        let size = pitchDetector.frameSize
        var best: (begin: Int, estimate: PitchEstimate, aperiodicityBelow: Float?)?
        for delay in Self.pitchDelays {
            let begin = max(0, onset + Int(delay * sampleRate) - frameStart)
            guard begin + size <= frame.count else { continue }
            let window = TunerEngine.peakNormalized(Array(frame[begin ..< begin + size]))
            guard let estimate = pitchDetector.estimate(window), estimate.confidence >= Self.minimumPitchConfidence
            else { continue }
            if best == nil || estimate.confidence > best!.estimate.confidence {
                // Read now: the next `estimate` call overwrites the detector's CMNDF.
                best = (begin: begin, estimate: estimate,
                        aperiodicityBelow: pitchDetector.aperiodicity(atFrequency: estimate.frequency / 2))
            }
        }
        guard let chosen = best else { return nil }

        let frequency = chosen.estimate.frequency
        var octaveBelow: Double?
        if let aperiodicity = chosen.aperiodicityBelow, aperiodicity <= Self.octaveBelowMaxAperiodicity {
            let window = Array(frame[chosen.begin ..< chosen.begin + size])
            let atPitch = YINPitchDetector.bandPower(window, frequency: frequency, sampleRate: sampleRate)
            let below = YINPitchDetector.bandPower(window, frequency: frequency / 2, sampleRate: sampleRate)
            let oddHarmonic = YINPitchDetector.bandPower(window, frequency: frequency * 1.5, sampleRate: sampleRate)
            if atPitch > 0, (below + oddHarmonic) / atPitch >= Self.octaveBelowEvidence {
                octaveBelow = frequency / 2
            }
        }
        return (frequency, octaveBelow)
    }

    private func peakLevel(after onset: Int) -> Float {
        let low = onset - onsetDetector.frameSize / 2
        let high = onset + Int(Self.peakWindow * sampleRate)
        var peak: Float = 0
        for entry in frameLevels where entry.start >= low && entry.start <= high {
            peak = max(peak, entry.rms)
        }
        return peak
    }

    private func seconds(forSample index: Int) -> Double {
        anchorSeconds + Double(index - anchorIndex) / sampleRate
    }
}
