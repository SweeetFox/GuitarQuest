import AVFoundation

/// Owns `AVAudioSession` configuration and microphone permission.
@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    enum Purpose {
        /// Mic only. `.measurement` disables AGC, EQ and voice noise suppression. Noise suppression would
        /// otherwise eat the guitar's sustain and AGC would bend the level the gates see.
        case tuner
        /// Mic + playback at the same time.
        /// - `echoCancellation: true` (backing plays out loud): `.voiceChat`, which pairs with the engine's
        ///   voice-processing I/O so Apple's speaker→mic echo canceller removes our own playback.
        /// - `false` (headphones): `.measurement`, a clean, unprocessed mic.
        case playAlong(echoCancellation: Bool)
    }

    enum Permission { case granted, denied, undetermined }

    private let session = AVAudioSession.sharedInstance()

    private init() {}

    var permission: Permission {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied:  .denied
        default:       .undetermined
        }
    }

    func requestPermission() async -> Bool {
        switch permission {
        case .granted: return true
        case .denied:  return false
        case .undetermined: return await AVAudioApplication.requestRecordPermission()
        }
    }

    func configure(for purpose: Purpose) throws {
        switch purpose {
        case .tuner:
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        case .playAlong(let echoCancellation):
            try session.setCategory(.playAndRecord, mode: echoCancellation ? .voiceChat : .measurement,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP])
        }
        try? session.setPreferredSampleRate(48_000)
        try? session.setPreferredIOBufferDuration(0.005)   // ~5 ms buffers → tighter timing
        // iOS mutes haptics while recording unless we opt in. The tuner's "in tune" click depends on this.
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
    }

    func deactivate() {
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Time from "rendered by the engine" to "reaches the user's ears".
    var outputLatency: TimeInterval { session.outputLatency + session.ioBufferDuration }
    /// Time from "sound hits the mic" to "timestamped buffer in our tap".
    var inputLatency: TimeInterval { session.inputLatency + session.ioBufferDuration }

    /// The speaker leaks backing audio into the mic and confuses chord detection. Headphones avoid that.
    var isUsingBuiltInSpeaker: Bool {
        session.currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }

    /// True when playback reaches the room (speaker, AirPlay, car, HDMI…) and can leak into the mic.
    /// Only headphone-type outputs keep the backing track out of the microphone.
    var outputIsOpenAir: Bool {
        let headphonePorts: Set<AVAudioSession.Port> = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE]
        let outputs = session.currentRoute.outputs
        return outputs.isEmpty || !outputs.contains { headphonePorts.contains($0.portType) }
    }
}
