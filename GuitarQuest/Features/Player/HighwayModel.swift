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
    /// Beat of every graded target, ascending. Drives the "PLUCK NOW" cue.
    let targetBeats: [Double]
    /// Guitarist-friendly label for each entry in `notes` ("6th string (Low E) · Open 0").
    /// Filled in by the view, which has the localization manager.
    var noteLabels: [String] = []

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
        .sorted { $0.beat < $1.beat }
        targetBeats = targets.map(\.beat).sorted()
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

    /// 1 when a target sits exactly on the strike line, falling to 0 at ±`window` beats; 0 if none is near.
    func strikeProximity(at beat: Double, window: Double) -> Double {
        guard window > 0, !targetBeats.isEmpty else { return 0 }
        // Binary search for the first target at or after `beat - window`.
        var low = 0, high = targetBeats.count
        while low < high {
            let mid = (low + high) / 2
            if targetBeats[mid] < beat - window { low = mid + 1 } else { high = mid }
        }
        var best = 0.0
        var index = low
        while index < targetBeats.count && targetBeats[index] <= beat + window {
            best = max(best, 1 - abs(targetBeats[index] - beat) / window)
            index += 1
        }
        return best
    }

    /// Index into `notes` of the note to play next (the one on the strike line, or the next to arrive).
    func nextNoteIndex(at beat: Double, tolerance: Double = 0.25) -> Int? {
        notes.firstIndex { $0.beat >= beat - tolerance }
    }

    private static func key(_ eventIndex: Int, _ beat: Double) -> String {
        "\(eventIndex)|\(Int((beat * 1000).rounded()))"
    }
}
