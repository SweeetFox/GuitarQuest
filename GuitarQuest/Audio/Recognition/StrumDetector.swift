import Accelerate

/// A strum (or plucked note) heard by the microphone: when it started, and what it sounded like.
struct DetectedStrum: Sendable {
    /// Host time (seconds) of the onset as timestamped by the input tap. Input latency is not yet removed.
    let hostSeconds: Double
    let chroma: [Float]
}

/// Combines onset detection (short frames, precise timing) with chroma analysis (a long frame starting at the
/// onset, for pitch content). A strum is reported once its chroma window is complete, ~180 ms after the onset.
///
/// Must be used from a single thread (the microphone analysis queue).
final class StrumDetector {
    let sampleRate: Double

    private var onsetFramer: AnalysisFramer
    private var chromaFramer: AnalysisFramer
    private let onsetDetector: SpectralFluxOnsetDetector
    private let chromagram: ChromagramAnalyzer
    /// Onsets still waiting for their chroma window.
    private var pendingOnsets: [Int] = []
    /// The chroma window may start this many samples before the onset (to include the attack).
    private let chromaLead: Int

    private var anchorIndex = 0
    private var anchorSeconds: Double = 0

    /// Latest chroma, for the "what I hear" meter.
    private(set) var latestChroma = [Float](repeating: 0, count: 12)
    /// RMS of the latest buffer (0…1), for the input-level meter.
    private(set) var latestLevel: Float = 0

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        onsetDetector = SpectralFluxOnsetDetector(sampleRate: sampleRate)
        let chromaSize = sampleRate > 30_000 ? 8192 : 4096
        chromagram = ChromagramAnalyzer(sampleRate: sampleRate, fftSize: chromaSize)
        onsetFramer = AnalysisFramer(frameSize: onsetDetector.frameSize, hop: onsetDetector.hop)
        chromaFramer = AnalysisFramer(frameSize: chromaSize, hop: chromaSize / 4)
        chromaLead = onsetDetector.frameSize / 2
    }

    var onsetSensitivity: Float {
        get { onsetDetector.sensitivity }
        set { onsetDetector.sensitivity = newValue }
    }

    func process(samples: [Float], hostTime: UInt64) -> [DetectedStrum] {
        anchorIndex = onsetFramer.totalSamples
        anchorSeconds = HostClock.seconds(hostTime)

        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        latestLevel = rms

        onsetFramer.append(samples)
        chromaFramer.append(samples)

        while let frame = onsetFramer.nextFrame() {
            if let onset = onsetDetector.process(frame.samples, startIndex: frame.start) {
                pendingOnsets.append(onset)
            }
        }

        var detections: [DetectedStrum] = []
        while let frame = chromaFramer.nextFrame() {
            let chroma = chromagram.chroma(of: frame.samples)
            latestChroma = chroma
            // The first chroma window that starts at (or just before) an onset describes that strum.
            while let onset = pendingOnsets.first, frame.start >= onset - chromaLead {
                pendingOnsets.removeFirst()
                detections.append(DetectedStrum(hostSeconds: seconds(forSample: onset), chroma: chroma))
            }
        }
        return detections
    }

    private func seconds(forSample index: Int) -> Double {
        anchorSeconds + Double(index - anchorIndex) / sampleRate
    }
}
