import AVFoundation

/// Owns `AVAudioSession` configuration and microphone permission.
@MainActor
final class AudioSessionManager {
    static let shared = AudioSessionManager()

    enum Purpose {
        /// Mic only. `.measurement` disables AGC/EQ, which would otherwise bend the pitch estimate.
        case tuner
        /// Mic + playback at the same time.
        case playAlong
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
        case .playAlong:
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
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
}
