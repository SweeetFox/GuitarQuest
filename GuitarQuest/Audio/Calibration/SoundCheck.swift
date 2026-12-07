import Foundation
import Observation

/// Detection floors measured by the pre-lesson sound check, for one audio mode.
///
/// All levels are raw (pre-gain) RMS, so the Mic Sensitivity slider keeps working after calibration.
struct MicCalibration: Codable, Equatable, Sendable {
    /// A single plucked note must peak above this.
    var noteFloorRaw: Float
    /// A full strum must peak above this.
    var chordFloorRaw: Float
    /// Room noise measured during the check.
    var noiseRaw: Float
    /// The quietest verified pluck.
    var weakestPluckRaw: Float
    var date: Date

    /// Floor = 30 % (−10 dB) of the quietest real pluck: headroom for softer playing in the lesson.
    static let pluckHeadroom: Float = 0.3
    /// …but at least ~10 dB above the measured room noise.
    static let noiseMargin: Float = 3
    /// Plucks less than ~16 dB above the room are too close to the noise to grade reliably.
    static let minimumSignalToNoise: Float = 6

    /// Built-in floors expressed as raw levels at the default sensitivity.
    static var defaultNoteFloorRaw: Float {
        StrumDetector.singleNoteMinimumPeak / MicSensitivity.gain(for: MicSensitivity.defaultValue)
    }
    static var defaultChordFloorRaw: Float {
        StrumDetector.minimumPeak / MicSensitivity.gain(for: MicSensitivity.defaultValue)
    }

    /// nil when no pluck was measured.
    static func make(noiseRaw: Float, pluckPeaksRaw: [Float], date: Date = Date()) -> MicCalibration? {
        guard let weakest = pluckPeaksRaw.filter({ $0 > 0 }).min() else { return nil }
        let base = defaultNoteFloorRaw
        var note = weakest * pluckHeadroom
        note = max(note, noiseRaw * noiseMargin)
        // Stay within ¼× … 3× of the built-in floor: a loud player gets a stricter gate (less speaker bleed),
        // a quiet one a more sensitive gate. Never anything absurd.
        note = min(max(note, base * 0.25), base * 3)
        // Strums scale with the same factor, within ½× … 1½×.
        let scale = min(1.5, max(0.5, note / base))
        return MicCalibration(noteFloorRaw: note, chordFloorRaw: defaultChordFloorRaw * scale,
                              noiseRaw: noiseRaw, weakestPluckRaw: weakest, date: date)
    }

    /// The quietest pluck is uncomfortably close to the room noise.
    var isMarginal: Bool { weakestPluckRaw < noiseRaw * Self.minimumSignalToNoise }
}

/// Which audio path a calibration belongs to. Levels differ a lot between them (echo cancellation rolls off
/// the bass and changes the mic gain), so each one is calibrated separately.
enum AudioPathKind: String, CaseIterable, Sendable {
    case speakerWithEchoCancellation = "speaker-aec"
    case speaker
    case headphones
}

/// UserDefaults-backed calibration per audio path.
struct MicCalibrationStore {
    var defaults: UserDefaults = .standard

    private func key(_ path: AudioPathKind) -> String { "audio.calibration.\(path.rawValue)" }

    func load(_ path: AudioPathKind) -> MicCalibration? {
        guard let data = defaults.data(forKey: key(path)) else { return nil }
        return try? JSONDecoder().decode(MicCalibration.self, from: data)
    }

    func save(_ calibration: MicCalibration, for path: AudioPathKind) {
        if let data = try? JSONEncoder().encode(calibration) { defaults.set(data, forKey: key(path)) }
    }

    func reset(_ path: AudioPathKind) { defaults.removeObject(forKey: key(path)) }
}

/// Pre-lesson "pluck each string once" check. Driven by real detections from the lesson's own
/// `StrumDetector`, in the lesson's own audio mode, so passing it means the lesson will hear you.
@MainActor
@Observable
final class SoundCheck {
    enum Status: Equatable {
        case waiting
        /// Heard the right note, in tune enough to be graded.
        case verified
        /// Heard the right note but noticeably out of tune (still within the grading tolerance).
        case verifiedOutOfTune
        /// Heard a clearly different note (another string, or not open).
        case wrongNote(String)
        /// Heard a sound without a clear pitch.
        case unclear
    }

    struct Item: Identifiable, Equatable {
        /// 0 = low (6th) string.
        let string: Int
        /// Open-string MIDI note in the lesson's tuning.
        let midi: Int
        var status: Status = .waiting
        /// Detected deviation from the open-string pitch.
        var cents: Double?
        /// Raw (pre-gain) peak of the verifying pluck.
        var peakRaw: Float?
        var id: Int { string }

        var isVerified: Bool { status == .verified || status == .verifiedOutOfTune }
    }

    /// |cents| beyond this shows a "tune it" warning.
    static let tuneWarningCents: Double = 20

    private(set) var items: [Item]
    let tuning: Tuning
    /// Increments on every verified string (haptics, animation).
    private(set) var verifiedCount = 0
    @ObservationIgnored private var noiseSamples: [Float] = []

    init(strings: [Int], tuning: Tuning) {
        self.tuning = tuning
        items = strings.sorted().map { Item(string: $0, midi: tuning.midiNotes[$0]) }
    }

    convenience init(chart: SongChart) {
        self.init(strings: Self.requiredStrings(for: chart), tuning: chart.tuning)
    }

    /// The strings a chart actually uses: riff notes' strings, or every sounding string of its chord voicings.
    nonisolated static func requiredStrings(for chart: SongChart) -> [Int] {
        var strings = Set(chart.noteEvents.map(\.string))
        for event in chart.chordEvents {
            guard let shape = event.chord else { continue }
            for (string, fret) in shape.frets.enumerated() where fret >= 0 { strings.insert(string) }
        }
        return strings.filter { (0...5).contains($0) }.sorted()
    }

    var allVerified: Bool { !items.isEmpty && items.allSatisfy(\.isVerified) }
    /// The string the user should pluck next.
    var activeString: Int? { items.first { !$0.isVerified }?.string }

    /// Median room/background level seen so far (raw).
    var noiseRaw: Float {
        guard !noiseSamples.isEmpty else { return 0 }
        let sorted = noiseSamples.sorted()
        return sorted[sorted.count / 2]
    }

    /// Call for every analysis buffer with the detector's background level (raw, pre-gain).
    func noteBackground(raw: Float) {
        guard raw.isFinite, raw > 0 else { return }
        noiseSamples.append(raw)
        if noiseSamples.count > 600 { noiseSamples.removeFirst(noiseSamples.count - 600) }
    }

    /// Feed one detection. `gain` converts its post-gain peak to raw.
    func handle(_ strum: DetectedStrum, gain: Float) {
        guard let active = items.firstIndex(where: { !$0.isVerified }) else { return }
        guard let pitch = strum.pitch else {
            items[active].status = .unclear
            return
        }
        // Any still-unverified string may be the one plucked; the highlighted one is only a suggestion.
        for index in items.indices where !items[index].isVerified {
            let target = ChordTarget(note: items[index].midi)
            guard let match = ChordRecognizer.noteMatch(frequency: pitch, octaveBelow: strum.pitchOctaveBelow,
                                                        chroma: strum.chroma, expected: target),
                  match.matched else { continue }
            let heard = [pitch, strum.pitchOctaveBelow].compactMap { $0 }
                .min { abs(MIDINote.midiValue(for: $0) - Double(items[index].midi))
                       < abs(MIDINote.midiValue(for: $1) - Double(items[index].midi)) } ?? pitch
            let cents = 100 * (MIDINote.midiValue(for: heard) - Double(items[index].midi))
            items[index].cents = cents
            items[index].peakRaw = strum.peak / max(gain, 1e-6)
            items[index].status = abs(cents) > Self.tuneWarningCents ? .verifiedOutOfTune : .verified
            verifiedCount += 1
            return
        }
        // Plucking a string that is already green again is fine, not a wrong note.
        let repeatsVerified = items.contains { item in
            item.isVerified && ChordRecognizer.noteMatch(frequency: pitch, octaveBelow: strum.pitchOctaveBelow,
                                                         chroma: strum.chroma,
                                                         expected: ChordTarget(note: item.midi))?.matched == true
        }
        guard !repeatsVerified else { return }
        items[active].status = .wrongNote(MIDINote.name(of: Int(MIDINote.midiValue(for: pitch).rounded())))
    }

    /// Calibration from the verified plucks and the room noise. nil if nothing was verified.
    func makeCalibration(date: Date = Date()) -> MicCalibration? {
        MicCalibration.make(noiseRaw: noiseRaw, pluckPeaksRaw: items.compactMap(\.peakRaw), date: date)
    }
}
