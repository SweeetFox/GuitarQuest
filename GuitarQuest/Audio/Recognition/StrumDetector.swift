import Accelerate

/// A strum (or plucked note) heard by the microphone: when it started, and what it sounded like.
struct DetectedStrum: Sendable {
    /// Host time (seconds) of the onset as timestamped by the input tap. Input latency is not yet removed.
    let hostSeconds: Double
    let chroma: [Float]
    /// Post-gain peak frame RMS in the first 80 ms.
    let peak: Float
}

/// Combines onset detection (short frames, precise timing) with chroma analysis (a long frame starting at the
/// onset, for pitch content). A strum is reported once its chroma window is complete, ~180 ms after the onset.
///
/// A spectral-flux onset is only a *candidate*. It becomes a strum when its peak level (first 80 ms) clears all of:
/// 1. `minimumPeak`, an absolute floor (room silence never qualifies);
/// 2. the rolling background × `backgroundRatio`. The background tracks room noise *and* steady speaker bleed,
///    so sustained audio can never trigger, only a fresh, sharp attack well above it;
/// 3. the predicted speaker bleed × `SpeakerBleedGate.safetyFactor`, when playing out loud. This catches the guide
///    guitar's own strums, which land exactly on the beat with the right chord.
///
/// Must be used from a single thread (the microphone analysis queue).
final class StrumDetector {
    /// Strum peak must be this far above the background (2 ≈ 6 dB).
    static let backgroundRatio: Float = 2.0
    /// Absolute floor for a strum's peak, post-gain (≈ −48 dBFS). The Mic Sensitivity slider effectively moves
    /// it: at the default +6 dB it corresponds to ≈ −54 dBFS at the mic.
    static let minimumPeak: Float = 0.004
    /// Peak is measured over this long after the onset.
    static let peakWindow: Double = 0.08

    let sampleRate: Double
    let bleedGate: SpeakerBleedGate?

    private var conditioner: InputConditioner
    private var background = NoiseFloorTracker(fallTime: 0.15, riseDBPerSecond: 3, minimum: 0.000_05)
    private var onsetFramer: AnalysisFramer
    private var chromaFramer: AnalysisFramer
    private let onsetDetector: SpectralFluxOnsetDetector
    private let chromagram: ChromagramAnalyzer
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
    /// Level a strum must reach right now (post-gain), for the meter's threshold marker.
    private(set) var latestThreshold: Float = StrumDetector.minimumPeak

    init(sampleRate: Double, gain: Float = 1, bleedGate: SpeakerBleedGate? = nil) {
        self.sampleRate = sampleRate
        self.bleedGate = bleedGate
        conditioner = InputConditioner(sampleRate: sampleRate, cutoff: 50, gain: gain)
        let detector = SpectralFluxOnsetDetector(sampleRate: sampleRate)
        // The final level decision happens here, against the peak. The detector's own gate only skips silence.
        detector.noiseGateRMS = Self.minimumPeak * 0.5
        onsetDetector = detector
        let chromaSize = sampleRate > 30_000 ? 8192 : 4096
        chromagram = ChromagramAnalyzer(sampleRate: sampleRate, fftSize: chromaSize)
        onsetFramer = AnalysisFramer(frameSize: detector.frameSize, hop: detector.hop)
        chromaFramer = AnalysisFramer(frameSize: chromaSize, hop: chromaSize / 4)
        chromaLead = detector.frameSize / 2
        hopSeconds = Double(detector.hop) / sampleRate
    }

    var gain: Float {
        get { conditioner.gain }
        set { conditioner.gain = newValue }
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
        latestThreshold = threshold(background: background.value, atSeconds: anchorSeconds, gain: gain)

        var detections: [DetectedStrum] = []
        while let frame = chromaFramer.nextFrame() {
            let chroma = chromagram.chroma(of: frame.samples)
            latestChroma = chroma
            // The first chroma window that starts at (or just before) an onset describes that strum.
            while let pending = pendingOnsets.first, frame.start >= pending.index - chromaLead {
                pendingOnsets.removeFirst()
                let time = seconds(forSample: pending.index)
                let peak = peakLevel(after: pending.index)
                guard peak > threshold(background: pending.background, atSeconds: time, gain: gain) else { continue }
                bleedGate?.noteStrum(at: time)
                detections.append(DetectedStrum(hostSeconds: time, chroma: chroma, peak: peak))
            }
        }
        return detections
    }

    /// Post-gain level a strum must exceed at `seconds` (microphone host time).
    private func threshold(background: Float, atSeconds seconds: Double, gain: Float) -> Float {
        var level = max(Self.minimumPeak, background * Self.backgroundRatio)
        if let bleedGate {
            level = max(level, bleedGate.expectedBleed(atMicrophoneTime: seconds) * bleedGate.safetyFactor * gain)
        }
        return level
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
