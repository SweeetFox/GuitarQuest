import Foundation

/// Precomputed, render-ready view of a chart. Built once per session so the per-frame `Canvas` pass only
/// culls and draws.
struct HighwayModel {
    struct StrumMark {
        let beat: Double
        let direction: StrumDirection
        /// `JudgeTarget.id`. Looks up this strum's rating in `PlayAlongSession.targetResults`.
        let targetID: Int?
    }

    struct Tile {
        let event: ChordEvent
        let label: String
        let tone: Tone
        let strums: [StrumMark]
    }

    struct NoteMark {
        let beat: Double
        let duration: Double
        let string: Int
        let fret: Int
        let targetID: Int?
    }

    let tiles: [Tile]
    let notes: [NoteMark]
    let chordIDs: [String]
    let isRiff: Bool
    let tuning: Tuning
    let beatsPerBar: Int
    let lyrics: [LyricLine]
    let totalBeats: Double

    private static let tileTones: [Tone] = [.blue, .purple, .orange, .coral, .gold]

    init(chart: SongChart, targets: [JudgeTarget]) {
        var chordTargetIDs: [String: Int] = [:]
        var noteTargetIDs: [Int: Int] = [:]
        for target in targets {
            if target.chordID != nil {
                chordTargetIDs[Self.key(target.eventIndex, target.beat)] = target.id
            } else {
                noteTargetIDs[target.eventIndex] = target.id
            }
        }

        var order: [String] = []
        for event in chart.chordEvents where !order.contains(event.chordID) { order.append(event.chordID) }
        chordIDs = order

        tiles = chart.chordEvents.enumerated().map { index, event in
            let tone = Self.tileTones[(order.firstIndex(of: event.chordID) ?? 0) % Self.tileTones.count]
            let strums = event.strums.map { strum in
                StrumMark(beat: event.beat + strum.offset, direction: strum.direction,
                          targetID: chordTargetIDs[Self.key(index, event.beat + strum.offset)])
            }
            return Tile(event: event, label: event.chordID.replacingOccurrences(of: " (Drop D)", with: ""),
                        tone: tone, strums: strums)
        }
        notes = chart.noteEvents.enumerated().map { index, note in
            NoteMark(beat: note.beat, duration: note.durationBeats, string: note.string, fret: note.fret,
                     targetID: noteTargetIDs[index])
        }
        isRiff = chart.chordEvents.isEmpty && !chart.noteEvents.isEmpty
        tuning = chart.tuning
        beatsPerBar = chart.beatsPerBar
        lyrics = chart.lyrics
        totalBeats = chart.totalBeats
    }

    /// The chord block sounding at `beat` (or the next one, during gaps and the count-in).
    func tile(at beat: Double) -> Tile? {
        tiles.first { $0.event.endBeat > beat }
    }

    private static func key(_ eventIndex: Int, _ beat: Double) -> String {
        "\(eventIndex)|\(Int((beat * 1000).rounded()))"
    }
}
