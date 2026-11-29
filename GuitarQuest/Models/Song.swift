import Foundation
import SwiftData

// MARK: - Timeline value types (stored inside Song as Codable composite attributes)

enum StrumDirection: String, Codable, Hashable, Sendable {
    case down, up, mute, hold

    var glyph: String {
        switch self {
        case .down: "↓"
        case .up:   "↑"
        case .mute: "×"
        case .hold: "—"
        }
    }
}

/// One strum inside a chord block. `offset` is in beats from the block start.
struct Strum: Codable, Hashable, Sendable {
    var offset: Double
    var direction: StrumDirection
}

/// A chord "tile" on the highway: one chord held for `durationBeats`, strummed per `strums`.
/// All times are in beats so tempo scaling (50–100%) is a pure multiply.
struct ChordEvent: Codable, Hashable, Sendable {
    var beat: Double
    var durationBeats: Double
    var chordID: String
    var strums: [Strum]
    var palmMuted: Bool

    var endBeat: Double { beat + durationBeats }
    /// Absolute beat positions of every strum — these are the graded hit targets.
    var strumBeats: [Double] { strums.map { beat + $0.offset } }
    var chord: ChordShape? { ChordLibrary.shape(for: chordID) }
}

/// A single-note event for riff lessons (Unit 1, arpeggios).
struct NoteEvent: Codable, Hashable, Sendable {
    var beat: Double
    var durationBeats: Double
    /// 0 = low E … 5 = high e
    var string: Int
    var fret: Int

    func midiNote(in tuning: Tuning) -> Int { tuning.midiNotes[string] + fret }
}

/// A karaoke line. `endBeat` drives the left-to-right highlight sweep.
struct LyricLine: Codable, Hashable, Sendable {
    var beat: Double
    var endBeat: Double
    var text: String
}

enum SongSection: String, Codable, Sendable {
    case intro, verse, chorus, bridge, solo, outro
}

// MARK: - Song

@Model
final class Song {
    @Attribute(.unique) var id: String
    var title: String
    var artist: String
    var bpm: Double
    var beatsPerBar: Int
    var keySignature: String
    var tuningID: String
    /// 1 (easiest) … 5
    var difficulty: Int
    /// Curriculum unit this song is a checkpoint for (nil = Songbook only).
    var unitNumber: Int?
    var isCustom: Bool
    /// Honest note about the arrangement (simplified / teaching version / user import).
    var arrangementNote: String
    /// Count-in before the first event, in beats.
    var leadInBeats: Double

    var chordEvents: [ChordEvent]
    var noteEvents: [NoteEvent]
    var lyrics: [LyricLine]

    /// Audio stems in the bundle or Documents (licensed audio only). nil → MIDI/synth fallback in Phase 3.
    var backingTrackFile: String?
    var vocalStemFile: String?
    var guitarStemFile: String?
    /// Seconds into the imported audio where beat 0 of the chart falls (aligns stems with the chart).
    var audioOffsetSeconds: Double = 0
    /// Set when the user replaced a built-in chart. Catalog updates then leave this song alone.
    var chartEditedByUser: Bool = false

    var dateAdded: Date

    @Relationship(deleteRule: .cascade, inverse: \SongScore.song)
    var scores: [SongScore] = []

    init(id: String,
         title: String,
         artist: String,
         bpm: Double,
         beatsPerBar: Int = 4,
         keySignature: String,
         tuningID: String = Tuning.standard.id,
         difficulty: Int,
         unitNumber: Int? = nil,
         isCustom: Bool = false,
         arrangementNote: String = "",
         leadInBeats: Double = 4,
         chordEvents: [ChordEvent] = [],
         noteEvents: [NoteEvent] = [],
         lyrics: [LyricLine] = [],
         backingTrackFile: String? = nil,
         vocalStemFile: String? = nil,
         guitarStemFile: String? = nil,
         audioOffsetSeconds: Double = 0,
         dateAdded: Date = .now) {
        self.id = id
        self.title = title
        self.artist = artist
        self.bpm = bpm
        self.beatsPerBar = beatsPerBar
        self.keySignature = keySignature
        self.tuningID = tuningID
        self.difficulty = difficulty
        self.unitNumber = unitNumber
        self.isCustom = isCustom
        self.arrangementNote = arrangementNote
        self.leadInBeats = leadInBeats
        self.chordEvents = chordEvents
        self.noteEvents = noteEvents
        self.lyrics = lyrics
        self.backingTrackFile = backingTrackFile
        self.vocalStemFile = vocalStemFile
        self.guitarStemFile = guitarStemFile
        self.audioOffsetSeconds = audioOffsetSeconds
        self.dateAdded = dateAdded
    }
}

// MARK: - Timing helpers

extension Song {
    var tuning: Tuning { Tuning.with(id: tuningID) }

    var isRiff: Bool { chordEvents.isEmpty && !noteEvents.isEmpty }

    var totalBeats: Double {
        let chordEnd = chordEvents.map(\.endBeat).max() ?? 0
        let noteEnd = noteEvents.map { $0.beat + $0.durationBeats }.max() ?? 0
        return max(chordEnd, noteEnd)
    }

    /// Seconds per beat at a given playback rate (0.5 … 1.0).
    func secondsPerBeat(rate: Double = 1) -> Double { 60 / (bpm * rate) }

    /// Song-clock time (seconds, after lead-in) for a beat position.
    func time(forBeat beat: Double, rate: Double = 1) -> TimeInterval {
        (beat + leadInBeats) * secondsPerBeat(rate: rate)
    }

    func beat(atTime time: TimeInterval, rate: Double = 1) -> Double {
        time / secondsPerBeat(rate: rate) - leadInBeats
    }

    func durationSeconds(rate: Double = 1) -> TimeInterval {
        time(forBeat: totalBeats, rate: rate)
    }

    /// Unique chords in order of first appearance.
    var uniqueChordIDs: [String] {
        var seen = Set<String>()
        return chordEvents.compactMap { seen.insert($0.chordID).inserted ? $0.chordID : nil }
    }

    var totalStrumTargets: Int {
        chordEvents.reduce(0) { $0 + $1.strums.count } + noteEvents.count
    }

    var bestScore: SongScore? { scores.max { $0.score < $1.score } }

    func lyricLine(atBeat beat: Double) -> LyricLine? {
        lyrics.last { $0.beat <= beat && beat < $0.endBeat }
    }

    /// True while the lyrics are only built-in "♪ Verse 1" markers (nothing imported by the user).
    var hasOnlySectionMarkers: Bool { lyrics.allSatisfy { $0.text.hasPrefix("♪") } }

    /// Copies chart data from a newer catalog version. The user's audio stems, offset, scores and imported
    /// lyrics are kept.
    func refreshChart(from catalog: Song) {
        title = catalog.title
        artist = catalog.artist
        bpm = catalog.bpm
        beatsPerBar = catalog.beatsPerBar
        keySignature = catalog.keySignature
        tuningID = catalog.tuningID
        difficulty = catalog.difficulty
        unitNumber = catalog.unitNumber
        arrangementNote = catalog.arrangementNote
        leadInBeats = catalog.leadInBeats
        chordEvents = catalog.chordEvents
        noteEvents = catalog.noteEvents
        if hasOnlySectionMarkers { lyrics = catalog.lyrics }
    }
}
