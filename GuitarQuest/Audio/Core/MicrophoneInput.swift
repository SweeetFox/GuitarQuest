import AVFoundation

/// Taps the engine's input node and forwards mono samples and the buffer's host time to a serial analysis queue.
/// DSP never runs on the audio thread.
final class MicrophoneInput {
    enum MicError: LocalizedError {
        case noInput
        var errorDescription: String? { "No microphone input is available." }
    }

    typealias Handler = (_ samples: [Float], _ hostTime: UInt64) -> Void

    /// All analysis state should be touched only on this queue.
    let queue = DispatchQueue(label: "guitarquest.audio.analysis", qos: .userInteractive)
    private weak var engine: AVAudioEngine?
    private(set) var sampleRate: Double = 0
    private(set) var isInstalled = false

    /// Call after the audio session is configured for recording.
    @discardableResult
    func install(on engine: AVAudioEngine, bufferSize: AVAudioFrameCount = 1024, handler: @escaping Handler) throws -> Double {
        if isInstalled { remove() }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw MicError.noInput }
        sampleRate = format.sampleRate

        let queue = self.queue
        input.installTap(onBus: 0, bufferSize: bufferSize, format: format) { buffer, time in
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            let hostTime = time.isHostTimeValid ? time.hostTime : mach_absolute_time()
            queue.async { handler(samples, hostTime) }
        }
        self.engine = engine
        isInstalled = true
        return format.sampleRate
    }

    func remove() {
        guard isInstalled else { return }
        engine?.inputNode.removeTap(onBus: 0)
        isInstalled = false
    }
}
