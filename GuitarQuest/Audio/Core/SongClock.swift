import AVFoundation

/// Host-time helpers (mach_absolute_time ↔ seconds). Audio playback and mic timestamps share this clock.
enum HostClock {
    static var now: UInt64 { mach_absolute_time() }
    static var nowSeconds: Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }
    static func seconds(_ hostTime: UInt64) -> Double { AVAudioTime.seconds(forHostTime: hostTime) }
    static func hostTime(_ seconds: Double) -> UInt64 { AVAudioTime.hostTime(forSeconds: max(0, seconds)) }
}

/// Maps host time ↔ song beats for one playback run.
///
/// `anchorSeconds` is the host time at which the engine *renders* `startBeat`.
/// The user *hears* it `outputLatency` later, and a strum is *timestamped* `inputLatency` after it happens.
/// Grading uses heard time, because that is what the player reacts to.
struct SongClock: Sendable {
    let anchorSeconds: Double
    /// Beat at the anchor (includes the count-in, so it is usually negative).
    let startBeat: Double
    let rate: Double
    /// Seconds per beat at 100 % tempo.
    let secondsPerBeat: Double
    let outputLatency: Double
    let inputLatency: Double
    /// User calibration in seconds. Positive values mean "my strums register late, shift them earlier".
    var calibrationOffset: Double = 0

    var wallSecondsPerBeat: Double { secondsPerBeat / rate }

    func heardBeat(atHostSeconds t: Double) -> Double {
        startBeat + (t - anchorSeconds - outputLatency) / wallSecondsPerBeat
    }

    func beatForMicrophone(hostSeconds t: Double) -> Double {
        heardBeat(atHostSeconds: t - inputLatency - calibrationOffset)
    }

    var currentBeat: Double { heardBeat(atHostSeconds: HostClock.nowSeconds) }
}

/// Immutable, thread-safe snapshot of a `Song` for the audio threads (SwiftData models must stay on the main actor).
struct SongChart: Sendable {
    let id: String
    let title: String
    let bpm: Double
    let beatsPerBar: Int
    let leadInBeats: Double
    let tuning: Tuning
    let chordEvents: [ChordEvent]
    let noteEvents: [NoteEvent]
    let lyrics: [LyricLine]
    let totalBeats: Double
    let audioOffsetSeconds: Double
    let backingTrackURL: URL?
    let vocalStemURL: URL?
    let guitarStemURL: URL?

    var secondsPerBeat: Double { 60 / bpm }
    var hasStems: Bool { backingTrackURL != nil || vocalStemURL != nil || guitarStemURL != nil }

    @MainActor
    init(song: Song) {
        id = song.id
        title = song.title
        bpm = max(20, song.bpm)
        beatsPerBar = max(1, song.beatsPerBar)
        leadInBeats = song.leadInBeats
        tuning = song.tuning
        chordEvents = song.chordEvents.sorted { $0.beat < $1.beat }
        noteEvents = song.noteEvents.sorted { $0.beat < $1.beat }
        lyrics = song.lyrics.sorted { $0.beat < $1.beat }
        totalBeats = song.totalBeats
        audioOffsetSeconds = song.audioOffsetSeconds
        backingTrackURL = AudioFileLocator.url(for: song.backingTrackFile)
        vocalStemURL = AudioFileLocator.url(for: song.vocalStemFile)
        guitarStemURL = AudioFileLocator.url(for: song.guitarStemFile)
    }
}

/// Resolves a stored audio file name: imported files in Documents first, then the app bundle.
enum AudioFileLocator {
    static var importDirectory: URL {
        URL.documentsDirectory.appending(path: "ImportedAudio", directoryHint: .isDirectory)
    }

    static func url(for name: String?) -> URL? {
        guard let name, !name.isEmpty else { return nil }
        let imported = importDirectory.appending(path: name)
        if FileManager.default.fileExists(atPath: imported.path(percentEncoded: false)) { return imported }
        let ns = name as NSString
        return Bundle.main.url(forResource: ns.deletingPathExtension, withExtension: ns.pathExtension)
    }
}
