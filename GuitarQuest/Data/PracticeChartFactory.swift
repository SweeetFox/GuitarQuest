import Foundation

/// Builds the playable chart for a lesson. Song checkpoints use the real song; drills get a short generated
/// exercise that runs on the same Chord Highway.
/// Generated songs are *not* inserted into SwiftData (they are throwaway practice charts).
@MainActor
enum PracticeChartFactory {
    typealias RiffNote = (beat: Double, length: Double, string: Int, fret: Int)

    static func song(for lesson: Lesson, catalog: [Song]) -> Song? {
        if lesson.isCheckpoint, let id = lesson.songID {
            return catalog.first { $0.id == id }
        }

        var t = TimelineBuilder()
        var bpm = 72.0
        let chords = lesson.chordIDs

        switch lesson.id {
        case "u1.timing":
            // Open low E, then open A, on every beat: pure timing practice.
            bpm = 70
            t.riff(quarters(string: 0, fret: 0), loopBeats: 4, repeats: 4)
            t.riff(quarters(string: 1, fret: 0), loopBeats: 4, repeats: 4)
        case "u1.firstRiff":
            bpm = 96
            t.riff(sevenNationArmyRiff, loopBeats: 8, repeats: 4)
        case "u4.arp":
            bpm = 76
            let am: [(Int, Int)] = [(1, 0), (2, 2), (3, 2), (4, 1), (5, 0), (4, 1), (3, 2), (2, 2)]
            let c: [(Int, Int)] = [(1, 3), (2, 2), (3, 0), (4, 1), (5, 0), (4, 1), (3, 0), (2, 2)]
            for _ in 0..<2 {
                t.riff(eighths(am), loopBeats: 4, repeats: 2)
                t.riff(eighths(c), loopBeats: 4, repeats: 2)
            }
        case "u3.palm":
            bpm = 84
            t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.quarterDowns, repeats: 2, palmMuted: true)
            t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.eighthDowns, repeats: 4, palmMuted: true)
        case "u3.dynamics":
            bpm = 84
            for _ in 0..<3 {
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.eighthDowns, palmMuted: true)   // quiet
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.eighthDowns)                    // LOUD
            }
        default:
            guard !chords.isEmpty else { return nil }
            switch lesson.kind {
            case .chordDrill:
                bpm = 66
                let cycles = chords.count == 1 ? 4 : 2
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.halfDowns, repeats: cycles)
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.quarterDowns, repeats: cycles)
            case .chordChange:
                bpm = 70
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.wholeDown)
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.halfDowns)
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.quarterDowns, repeats: 2)
            case .strumming:
                bpm = 76
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.quarterDowns, repeats: 2)
                t.chords(chords, beatsPerChord: 4, pattern: StrumPatterns.eighthsDownUp, repeats: 3)
            case .riff, .theory, .songCheckpoint:
                return nil
            }
        }

        return Song(id: "practice-\(lesson.id)", title: lesson.titleKey, artist: "GuitarQuest", bpm: bpm,
                    keySignature: "", difficulty: 1, arrangementNote: "", leadInBeats: 4,
                    chordEvents: t.chordEvents, noteEvents: t.noteEvents)
    }

    /// The riff shown on the intro sheet's tab preview.
    static let sevenNationArmyRiff: [RiffNote] = [
        (0, 1.5, 1, 7), (1.5, 0.5, 1, 7), (2, 0.75, 1, 10), (2.75, 0.75, 1, 7),
        (3.5, 0.5, 1, 5), (4, 2, 1, 3), (6, 2, 1, 2),
    ]

    private static func quarters(string: Int, fret: Int) -> [RiffNote] {
        (0..<4).map { (beat: Double($0), length: 1.0, string: string, fret: fret) }
    }

    private static func eighths(_ notes: [(Int, Int)]) -> [RiffNote] {
        notes.enumerated().map { index, note in
            (beat: Double(index) * 0.5, length: 0.5, string: note.0, fret: note.1)
        }
    }
}
