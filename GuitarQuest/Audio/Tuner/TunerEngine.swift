import AVFoundation

/// Microphone → YIN pitch stream. `onPitch` is called on the analysis queue for every frame (~47 per second).
final class TunerEngine {
    var onPitch: ((PitchEstimate?) -> Void)?

    private let engine = AVAudioEngine()
    private let microphone = MicrophoneInput()
    // Only touched on `microphone.queue`.
    private var detector: YINPitchDetector?
    private var framer: AnalysisFramer?
    private var configurationObserver: NSObjectProtocol?
    private(set) var isRunning = false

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
        }
        isRunning = false
    }

    /// Analysis queue.
    private func process(_ samples: [Float]) {
        guard let detector, framer != nil else { return }
        framer?.append(samples)
        while let frame = framer?.nextFrame() {
            onPitch?(detector.estimate(frame.samples))
        }
    }
}
