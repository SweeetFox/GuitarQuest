import Foundation

/// Reusable one-bar (4/4) strumming patterns. Offsets are in beats.
enum StrumPatterns {
    static let wholeDown: [Strum] = [Strum(offset: 0, direction: .down)]
    static let halfDowns: [Strum] = [0.0, 2.0].map { Strum(offset: $0, direction: .down) }
    static let quarterDowns: [Strum] = (0..<4).map { Strum(offset: Double($0), direction: .down) }
    static let eighthDowns: [Strum] = (0..<8).map { Strum(offset: Double($0) * 0.5, direction: .down) }
    static let eighthsDownUp: [Strum] = (0..<8).map {
        Strum(offset: Double($0) * 0.5, direction: $0.isMultiple(of: 2) ? .down : .up)
    }
    /// The classic "D – D U – U D U" campfire pattern.
    static let folk: [Strum] = [
        Strum(offset: 0, direction: .down),
        Strum(offset: 1, direction: .down), Strum(offset: 1.5, direction: .up),
        Strum(offset: 2.5, direction: .up),
        Strum(offset: 3, direction: .down), Strum(offset: 3.5, direction: .up),
    ]
}

/// Appends chord blocks / notes / lyric lines on a running beat cursor.
struct TimelineBuilder {
    private(set) var cursor: Double = 0
    private(set) var chordEvents: [ChordEvent] = []
    private(set) var noteEvents: [NoteEvent] = []

    /// Adds `chords` in order, each lasting `beatsPerChord`, repeated `repeats` times.
    /// The one-bar `pattern` is cut short for shorter chords and repeated for longer ones.
    mutating func chords(_ chords: [String], beatsPerChord: Double = 4, pattern: [Strum],
                         repeats: Int = 1, palmMuted: Bool = false) {
        let strums = ChordSheetParser.strums(pattern, length: beatsPerChord, beatsPerBar: 4)
        for _ in 0..<repeats {
            for chord in chords {
                chordEvents.append(ChordEvent(beat: cursor, durationBeats: beatsPerChord, chordID: chord,
                                              strums: strums, palmMuted: palmMuted))
                cursor += beatsPerChord
            }
        }
    }

    /// Adds a riff loop. Each tuple's `beat` is relative to the loop start.
    mutating func riff(_ notes: [(beat: Double, length: Double, string: Int, fret: Int)],
                       loopBeats: Double, repeats: Int = 1) {
        for _ in 0..<repeats {
            for note in notes {
                noteEvents.append(NoteEvent(beat: cursor + note.beat, durationBeats: note.length,
                                            string: note.string, fret: note.fret))
            }
            cursor += loopBeats
        }
    }

    mutating func rest(beats: Double) { cursor += beats }
}

enum LyricsBuilder {
    /// Placeholder karaoke lines (section markers) so the timeline UI works without bundling copyrighted lyrics.
    /// Users can attach their own lyric sheets through the Songbook importer.
    static func sectionMarkers(_ sections: [(name: String, startBeat: Double, bars: Int)], beatsPerBar: Int = 4) -> [LyricLine] {
        sections.flatMap { section -> [LyricLine] in
            let barsPerLine = 2
            let lineCount = max(1, section.bars / barsPerLine)
            let beatsPerLine = Double(barsPerLine * beatsPerBar)
            return (0..<lineCount).map { index in
                let start = section.startBeat + Double(index) * beatsPerLine
                return LyricLine(beat: start, endBeat: start + beatsPerLine,
                                 text: "♪ \(section.name) · \(index + 1)/\(lineCount)")
            }
        }
    }
}
