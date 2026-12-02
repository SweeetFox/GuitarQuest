import Foundation

/// One graded moment in the chart: a strum inside a chord block, or a single riff note.
struct JudgeTarget: Identifiable, Sendable {
    /// Index in beat order. Stable across restarts, so the highway can colour tiles with `targetResults[id]`.
    var id: Int
    let beat: Double
    let expected: ChordTarget
    /// nil for single notes.
    let chordID: String?
    /// String for single notes (0 = low E).
    let string: Int?
    /// Muted "chk" strums are graded on timing only.
    let isPercussive: Bool
    /// Index into `chordEvents` or `noteEvents`.
    let eventIndex: Int
}

enum PerformanceHint: Equatable, Sendable {
    /// Strings (0 = low E) whose notes were missing: check those fingers.
    case checkStrings([Int])
    /// We heard a different chord or note.
    case heardOther(String)
    case early
    case late
}

struct Judgement: Sendable {
    let target: JudgeTarget
    let rating: HitRating
    /// Detected − target, in seconds. nil for misses.
    let timingError: TimeInterval?
    let match: ChordMatchResult?
    let hint: PerformanceHint?
}

/// Pairs detected strums with chart targets and rates them. Pure value type, so it is easy to unit-test.
struct PerformanceJudge {
    let targets: [JudgeTarget]
    let tuning: Tuning
    /// Wall-clock seconds per beat at the session's tempo.
    let secondsPerBeat: Double
    private let candidates: [ChordTarget]
    private var judged: Set<Int> = []
    private var nextToExpire = 0

    init(chart: SongChart, rate: Double, fromBeat: Double = 0) {
        let built = Self.buildTargets(for: chart)
        let wallSecondsPerBeat = chart.secondsPerBeat / max(0.1, rate)
        var seen = Set<String>()
        var uniqueChords: [ChordTarget] = []
        for target in built where target.chordID != nil && seen.insert(target.expected.id).inserted {
            uniqueChords.append(target.expected)
        }
        targets = built
        tuning = chart.tuning
        secondsPerBeat = wallSecondsPerBeat
        candidates = uniqueChords
        // Targets before the start point are skipped (not counted as misses).
        let tolerance = TimingWindow.almost / wallSecondsPerBeat
        while nextToExpire < built.count && built[nextToExpire].beat < fromBeat - tolerance {
            judged.insert(nextToExpire)
            nextToExpire += 1
        }
    }

    static func buildTargets(for chart: SongChart) -> [JudgeTarget] {
        var result: [JudgeTarget] = []
        for (index, event) in chart.chordEvents.enumerated() {
            guard let shape = event.chord else { continue }
            let expected = ChordTarget(shape: shape, tuning: chart.tuning)
            for strum in event.strums where strum.direction != .hold {
                result.append(JudgeTarget(id: 0, beat: event.beat + strum.offset, expected: expected, chordID: shape.id,
                                          string: nil, isPercussive: strum.direction == .mute, eventIndex: index))
            }
        }
        for (index, note) in chart.noteEvents.enumerated() {
            result.append(JudgeTarget(id: 0, beat: note.beat, expected: ChordTarget(note: note.midiNote(in: chart.tuning)),
                                      chordID: nil, string: note.string, isPercussive: false, eventIndex: index))
        }
        result.sort { $0.beat < $1.beat }
        for index in result.indices { result[index].id = index }
        return result
    }

    var isComplete: Bool { nextToExpire >= targets.count }

    /// Grades a detected strum or pluck against the nearest open target within the ALMOST window.
    /// - Parameters:
    ///   - pitch: YIN fundamental of the pluck, if it was clearly pitched. Single-note targets are graded on this.
    ///   - clearsChordGate: loud enough for a full strum. Quieter onsets can only hit single-note targets.
    ///   - pitchOctaveBelow: the detector's guarded one-octave-down alternative (weak low-E fundamental).
    ///     Single notes with a known string and fret must match their exact octave.
    mutating func register(beat: Double, chroma: [Float], pitch: Double? = nil, clearsChordGate: Bool = true,
                           pitchOctaveBelow: Double? = nil) -> Judgement? {
        let window = TimingWindow.almost / secondsPerBeat
        var bestIndex: Int?
        var bestDistance = Double.greatestFiniteMagnitude
        var index = lowerBound(beat - window)
        while index < targets.count && targets[index].beat <= beat + window {
            let eligible = clearsChordGate || targets[index].expected.isSingleNote
            if eligible && !judged.contains(index) {
                let distance = abs(targets[index].beat - beat)
                if distance < bestDistance {
                    bestDistance = distance
                    bestIndex = index
                }
            }
            index += 1
        }
        guard let bestIndex else { return nil }     // stray strum between targets: ignored, no penalty

        let target = targets[bestIndex]
        let match: ChordMatchResult?
        if target.isPercussive {
            match = nil
        } else if target.expected.isSingleNote {
            // Unpitched onsets (drum/click bleed, pick scrapes) neither score nor use up the note.
            guard let noteResult = ChordRecognizer.noteMatch(frequency: pitch, octaveBelow: pitchOctaveBelow,
                                                             chroma: chroma, expected: target.expected)
            else { return nil }
            match = noteResult
        } else {
            match = ChordRecognizer.evaluate(chroma: chroma, expected: target.expected, candidates: candidates)
        }
        judged.insert(bestIndex)

        let error = (beat - target.beat) * secondsPerBeat
        let rating = HitGrader.rate(timingError: error, chordMatched: match?.matched ?? true)
        return Judgement(target: target, rating: rating, timingError: error, match: match,
                         hint: hint(for: rating, error: error, match: match, target: target))
    }

    /// Targets whose window has passed without a strum become misses.
    mutating func expire(upToBeat beat: Double) -> [Judgement] {
        let window = TimingWindow.almost / secondsPerBeat
        var misses: [Judgement] = []
        while nextToExpire < targets.count && targets[nextToExpire].beat + window < beat {
            if judged.insert(nextToExpire).inserted {
                misses.append(Judgement(target: targets[nextToExpire], rating: .miss, timingError: nil, match: nil, hint: nil))
            }
            nextToExpire += 1
        }
        return misses
    }

    private func lowerBound(_ beat: Double) -> Int {
        var low = 0, high = targets.count
        while low < high {
            let mid = (low + high) / 2
            if targets[mid].beat < beat { low = mid + 1 } else { high = mid }
        }
        return low
    }

    private func hint(for rating: HitRating, error: TimeInterval, match: ChordMatchResult?, target: JudgeTarget) -> PerformanceHint? {
        switch rating {
        case .perfect, .good, .miss:
            return nil
        case .almost:
            return error < 0 ? .early : .late
        case .wrongChord:
            guard let match else { return nil }
            if let chordID = target.chordID, let shape = ChordLibrary.shape(for: chordID), !match.missingTones.isEmpty {
                let strings = shape.frets.indices.filter { string in
                    shape.frets[string] >= 0
                        && match.missingTones.contains(MIDINote.pitchClass(of: tuning.midiNotes[string] + shape.frets[string]))
                }
                if !strings.isEmpty { return .checkStrings(strings) }
            }
            if let string = target.string { return .checkStrings([string]) }
            return match.bestID.isEmpty ? nil : .heardOther(match.bestID)
        }
    }
}
