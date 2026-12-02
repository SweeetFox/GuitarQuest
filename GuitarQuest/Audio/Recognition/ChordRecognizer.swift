import Foundation

/// What we expect to hear: the pitch classes of a chord, or a single note, as it sounds in the song's tuning.
struct ChordTarget: Hashable, Sendable {
    let id: String
    let root: PitchClass
    let tones: Set<PitchClass>
    /// Exact MIDI note for single notes with a known string and fret (e.g. 6th string open = 40, E2).
    /// nil means "this pitch class in any octave".
    let midi: Int?

    var isSingleNote: Bool { tones.count == 1 }

    init(id: String, root: PitchClass, tones: Set<PitchClass>, midi: Int? = nil) {
        self.id = id
        self.root = root
        self.tones = tones
        self.midi = midi
    }

    /// A chord shape played in `tuning`. A half-step-down tuning shifts every sounding pitch class by −1.
    init(shape: ChordShape, tuning: Tuning) {
        let shift = tuning.midiNotes[5] - shape.tuning.midiNotes[5]
        id = shape.id
        root = shape.root.transposed(by: shift)
        tones = Set(shape.chordTones.map { $0.transposed(by: shift) })
        midi = nil
    }

    /// A note on a specific string and fret: graded on its exact octave.
    init(note midi: Int) {
        let pitchClass = MIDINote.pitchClass(of: midi)
        id = MIDINote.name(of: midi)
        root = pitchClass
        tones = [pitchClass]
        self.midi = midi
    }

    /// Binary template with the root emphasised.
    var template: [Float] {
        var template = [Float](repeating: 0, count: 12)
        for tone in tones { template[tone.rawValue] = 1 }
        if !isSingleNote { template[root.rawValue] = 1.3 }
        return template
    }
}

struct ChordMatchResult: Sendable, Equatable {
    let matched: Bool
    let expectedScore: Float
    /// Best-scoring candidate. This is the chord we think the user actually played.
    let bestID: String
    let bestScore: Float
    /// Expected tones that were (nearly) absent: a string not fretted properly or muted by a finger.
    let missingTones: [PitchClass]
    /// Strong tones that don't belong to the chord: usually a wrong fret.
    let extraTones: [PitchClass]
}

/// Template-matching chord recognizer.
///
/// We don't ask "which of all chords is this?", which is hard. We ask "is this the chord the song expects right now,
/// and is no other chord from this song a clearly better fit?" That narrower question is far more robust.
enum ChordRecognizer {
    /// Minimum Pearson correlation between chroma and template. Raised from 0.45: a lone bass note
    /// (one-hot chroma on the root) already correlates ≈ 0.64 with a triad template, and room noise or faint
    /// speaker bleed often sat between 0.45 and 0.55.
    static let minimumScore: Float = 0.55
    /// The expected chord may score this much below the best competitor and still count as correct.
    static let margin: Float = 0.08
    /// A chord tone below this (normalised chroma) counts as absent for the coverage check.
    static let presentLevel: Float = 0.2
    /// Share of chroma energy on the chord's tones must be at least this × chance (tones / 12), capped at 0.45.
    /// Flat, noisy chroma sits right at chance level and is rejected.
    static let tonalFactor: Float = 1.7

    static func requiredTonalFraction(toneCount: Int) -> Float {
        min(0.45, tonalFactor * Float(toneCount) / 12)
    }

    /// Fraction of total chroma energy that falls on `tones`.
    static func tonalFraction(_ chroma: [Float], tones: Set<PitchClass>) -> Float {
        let total = chroma.reduce(0, +)
        guard total > 1e-9 else { return 0 }
        return tones.reduce(Float(0)) { $0 + chroma[$1.rawValue] } / total
    }

    static func evaluate(chroma: [Float], expected: ChordTarget, candidates: [ChordTarget]) -> ChordMatchResult {
        guard chroma.count == 12, let peak = chroma.max(), peak > 1e-6 else {
            return ChordMatchResult(matched: false, expectedScore: 0, bestID: "", bestScore: 0,
                                    missingTones: expected.tones.sorted { $0.rawValue < $1.rawValue }, extraTones: [])
        }
        let normalized = chroma.map { $0 / peak }

        if expected.isSingleNote {
            return evaluateNote(normalized, expected: expected)
        }

        let expectedScore = similarity(normalized, expected.template)
        var bestID = expected.id
        var bestScore = expectedScore
        for candidate in candidates where candidate.tones != expected.tones {
            let score = similarity(normalized, candidate.template)
            if score > bestScore {
                bestScore = score
                bestID = candidate.id
            }
        }

        // Confidence checks on top of the correlation: every chord tone must actually be there (one may be weak in
        // 4+ note chords), and the chord's tones must carry a clearly above-chance share of the energy.
        let absentTones = expected.tones.filter { normalized[$0.rawValue] < presentLevel }.count
        let coverageOK = absentTones <= (expected.tones.count >= 4 ? 1 : 0)
        let tonalOK = tonalFraction(normalized, tones: expected.tones) >= requiredTonalFraction(toneCount: expected.tones.count)
        let matched = expectedScore >= minimumScore && expectedScore >= bestScore - margin && coverageOK && tonalOK
        let missing = expected.tones
            .filter { normalized[$0.rawValue] < 0.3 }
            .sorted { $0.rawValue < $1.rawValue }
        let extra = PitchClass.allCases.filter { !expected.tones.contains($0) && normalized[$0.rawValue] > 0.65 }
        return ChordMatchResult(matched: matched, expectedScore: expectedScore, bestID: matched ? expected.id : bestID,
                                bestScore: bestScore, missingTones: matched ? [] : missing, extraTones: matched ? [] : extra)
    }

    /// How far (in semitones) a detected pitch may be from an exact target and still count: covers a guitar
    /// that is up to ~60 cents out of tune, but rejects the neighbouring fret (100 cents away).
    static let exactNoteTolerance: Double = 0.6

    /// Single-note targets: grade on the measured fundamental, not on chord completeness.
    ///
    /// - Target with a known string and fret (`expected.midi`): the pitch must be that exact note, in that octave.
    ///   6th string open (E2, MIDI 40) is *not* matched by the 1st string open (E4, MIDI 64).
    ///   `octaveBelow` is the detector's guarded "YIN locked onto the 2nd harmonic" alternative (see
    ///   `StrumDetector`). It is only ever one octave down, so E4 can never become E2.
    /// - Generic note target without an octave (`midi == nil`): any octave of the pitch class counts.
    /// - No pitch at all: generic targets fall back to chroma. Exact targets return nil, because chroma can't
    ///   tell octaves apart. nil means "ignore this onset" (drum or click bleed, pick noise), so it can't use up
    ///   the target before the real pluck arrives.
    static func noteMatch(frequency: Double?, octaveBelow: Double? = nil, chroma: [Float],
                          expected: ChordTarget) -> ChordMatchResult? {
        guard let frequency, frequency > 0 else {
            guard expected.midi == nil else { return nil }
            let fromChroma = evaluate(chroma: chroma, expected: expected, candidates: [])
            return fromChroma.matched ? fromChroma : nil
        }

        let heardValue = MIDINote.midiValue(for: frequency)
        if let target = expected.midi {
            if abs(heardValue - Double(target)) <= exactNoteTolerance {
                return noteResult(matched: true, heardMidi: target, expected: expected)
            }
            if let octaveBelow, octaveBelow > 0,
               abs(MIDINote.midiValue(for: octaveBelow) - Double(target)) <= exactNoteTolerance {
                return noteResult(matched: true, heardMidi: target, expected: expected)
            }
            return noteResult(matched: false, heardMidi: Int(heardValue.rounded()), expected: expected)
        }

        let heardMidi = Int(heardValue.rounded())
        return noteResult(matched: MIDINote.pitchClass(of: heardMidi) == expected.root, heardMidi: heardMidi,
                          expected: expected)
    }

    private static func noteResult(matched: Bool, heardMidi: Int, expected: ChordTarget) -> ChordMatchResult {
        let heard = MIDINote.pitchClass(of: heardMidi)
        // "Heard E4" (with the octave) makes a wrong-string pluck obvious.
        return ChordMatchResult(matched: matched, expectedScore: matched ? 1 : 0,
                                bestID: matched ? expected.id : MIDINote.name(of: heardMidi), bestScore: 1,
                                missingTones: matched ? [] : [expected.root],
                                extraTones: matched || heard == expected.root ? [] : [heard])
    }

    /// Single notes: the expected pitch class must be (close to) the strongest bin. Harmonics put energy on the
    /// fifth, but octaves 1, 2 and 4 keep the fundamental's pitch class on top.
    private static func evaluateNote(_ chroma: [Float], expected: ChordTarget) -> ChordMatchResult {
        let expectedValue = chroma[expected.root.rawValue]
        let dominantIndex = chroma.indices.max { chroma[$0] < chroma[$1] } ?? 0
        let dominant = PitchClass(rawValue: dominantIndex) ?? expected.root
        // ≥ 0.15 of all chroma energy on the note's pitch class (chance is 1/12 ≈ 0.08) rejects noisy frames.
        let matched = expectedValue >= 0.75 && tonalFraction(chroma, tones: expected.tones) >= 0.15
        return ChordMatchResult(matched: matched, expectedScore: expectedValue,
                                bestID: matched ? expected.id : dominant.name, bestScore: chroma[dominantIndex],
                                missingTones: matched ? [] : [expected.root], extraTones: matched ? [] : [dominant])
    }

    /// Pearson correlation. Mean-centering stops broadband noise from inflating every score.
    static func similarity(_ a: [Float], _ b: [Float]) -> Float {
        let n = Float(a.count)
        let meanA = a.reduce(0, +) / n
        let meanB = b.reduce(0, +) / n
        var numerator: Float = 0, varianceA: Float = 0, varianceB: Float = 0
        for i in a.indices {
            let x = a[i] - meanA, y = b[i] - meanB
            numerator += x * y
            varianceA += x * x
            varianceB += y * y
        }
        let denominator = (varianceA * varianceB).squareRoot()
        return denominator > 1e-9 ? numerator / denominator : 0
    }
}
