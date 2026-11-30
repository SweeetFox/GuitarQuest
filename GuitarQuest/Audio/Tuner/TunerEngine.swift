import Accelerate
import AVFoundation

/// One analysis frame from the tuner: the pitch (if any) plus levels for the input meter.
struct TunerFrame: Sendable {
    let estimate: PitchEstimate?
    /// Post-gain frame RMS.
    let level: Float
    /// Level the signal must reach to be analysed (adaptive noise-floor gate).
    let gate: Float
}

/// Microphone → conditioning → adaptive gate → peak-normalised YIN.
/// `onFrame` is called on the analysis queue for every frame (~47 per second).
///
/// Distance sensitivity: a guitar 0.5–1 m from an iPhone in `.measurement` mode arrives at roughly −55…−70 dBFS.
/// A fixed −50 dBFS silence gate (the old design) threw all of that away. Now:
/// • the gate sits a few dB above a *tracked* noise floor, so it is as low as the room allows;
/// • every frame is peak-normalised before YIN, so the pitch detector sees the same waveform whether the guitar
///   is loud or quiet (YIN's CMNDF is scale-invariant, so this only guards numerical precision, but it also
///   makes the confidence threshold mean the same thing at every level);
/// • a 45 Hz high-pass removes handling rumble that would otherwise hold the gate open or bias the period.
final class TunerEngine {
    var onFrame: ((TunerFrame) -> Void)?

    /// Gate opens this far above the noise floor (≈ 5 dB) and closes at ≈ 2 dB (hysteresis follows the sustain).
    static let openRatio: Float = 1.8
    static let closeRatio: Float = 1.25
    /// Absolute floor (post-gain, ≈ −74 dBFS) so digital silence never opens the gate.
    static let absoluteGate: Float = 0.000_2

    private let engine = AVAudioEngine()
    private let microphone = MicrophoneInput()
    // Only touched on `microphone.queue`.
    private var detector: YINPitchDetector?
    private var framer: AnalysisFramer?
    private var conditioner: InputConditioner?
    private var noiseFloor = NoiseFloorTracker(fallTime: 0.15, riseDBPerSecond: 2)
    private var gateOpen = false
    private var hopSeconds: Double = 0.02
    private var gain: Float = MicSensitivity.gain(for: MicSensitivity.stored)

    private var configurationObserver: NSObjectProtocol?
    private(set) var isRunning = false

    /// 0…1 slider value. Thread-safe; takes effect on the next buffer.
    func setSensitivity(_ value: Double) {
        let newGain = MicSensitivity.gain(for: value)
        microphone.queue.async { [weak self] in
            guard let self else { return }
            self.gain = newGain
            self.conditioner?.gain = newGain
        }
    }

    func start() throws {
        guard !isRunning else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw MicrophoneInput.MicError.noInput }

        let detector = YINPitchDetector(sampleRate: format.sampleRate)
        let hop = max(256, Int(format.sampleRate / 47))
        microphone.queue.sync {
            self.detector = detector
            self.framer = AnalysisFramer(frameSize: detector.frameSize, hop: hop)
            self.conditioner = InputConditioner(sampleRate: format.sampleRate, cutoff: 45, gain: self.gain)
            self.noiseFloor.reset()
            self.gateOpen = false
            self.hopSeconds = Double(hop) / format.sampleRate
        }

        // A muted path to the output keeps the graph valid on every iOS version. Nothing is heard.
        engine.connect(input, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0

        try microphone.install(on: engine, bufferSize: 1024) { [weak self] samples, _ in
            self?.process(samples)
        }
        engine.prepare()
        try engine.start()
        isRunning = true

        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            // The route changed (headphones, Bluetooth…). Rebuild with the new input format.
            self?.stop()
            try? self?.start()
        }
    }

    func stop() {
        guard isRunning else { return }
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        microphone.remove()
        engine.stop()
        engine.disconnectNodeOutput(engine.inputNode)
        microphone.queue.sync {
            self.framer = nil
            self.detector = nil
            self.conditioner = nil
        }
        isRunning = false
    }

    /// Analysis queue.
    private func process(_ samples: [Float]) {
        guard let detector, framer != nil, var conditioner else { return }
        let clean = conditioner.process(samples)
        self.conditioner = conditioner
        framer?.append(clean)

        while let frame = framer?.nextFrame() {
            var rms: Float = 0
            vDSP_rmsqv(frame.samples, 1, &rms, vDSP_Length(frame.samples.count))
            noiseFloor.update(rms, duration: hopSeconds)

            let background = noiseFloor.value
            let openLevel = max(Self.absoluteGate, background * Self.openRatio)
            let closeLevel = max(Self.absoluteGate, background * Self.closeRatio)
            gateOpen = rms >= (gateOpen ? closeLevel : openLevel)

            var estimate: PitchEstimate?
            if gateOpen, let raw = detector.estimate(Self.peakNormalized(frame.samples)) {
                estimate = PitchEstimate(frequency: raw.frequency, confidence: raw.confidence, rms: rms)
            }
            onFrame?(TunerFrame(estimate: estimate, level: rms, gate: openLevel))
        }
    }

    /// Scales the frame so its largest sample is ±1 (automatic input normalisation).
    static func peakNormalized(_ samples: [Float]) -> [Float] {
        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(samples.count))
        guard peak > 1e-9 else { return samples }
        var scale = 1 / peak
        var output = [Float](repeating: 0, count: samples.count)
        vDSP_vsmul(samples, 1, &scale, &output, 1, vDSP_Length(samples.count))
        return output
    }
}
