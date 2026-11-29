import Foundation

enum ChordQuality: String, Codable, Sendable {
    case major, minor, power, dominant7, minor7

    /// Semitone intervals above the root.
    var intervals: [Int] {
        switch self {
        case .major:     [0, 4, 7]
        case .minor:     [0, 3, 7]
        case .power:     [0, 7]
        case .dominant7: [0, 4, 7, 10]
        case .minor7:    [0, 3, 7, 10]
        }
    }
}

/// A playable chord voicing. Pure value type (not persisted) — songs reference chords by `id`.
struct ChordShape: Identifiable, Hashable, Sendable {
    struct Barre: Hashable, Sendable {
        let fret: Int
        /// String indices, 0 = low E … 5 = high e.
        let fromString: Int
        let toString: Int
    }

    let id: String              // "Am", "E5", "Bb5"
    let root: PitchClass
    let quality: ChordQuality
    /// 6 values, low E → high e. -1 = muted, 0 = open string.
    let frets: [Int]
    /// 6 values, 0 = no finger, 1 = index … 4 = pinky.
    let fingers: [Int]
    let barre: Barre?
    let tuningID: String

    var displayName: String { id }
    var tuning: Tuning { Tuning.with(id: tuningID) }

    /// First fret shown in the diagram (1 = show the nut).
    var baseFret: Int {
        let fretted = frets.filter { $0 > 0 }
        guard let low = fretted.min(), let high = fretted.max() else { return 1 }
        return high > 4 ? low : 1
    }

    /// Theoretical chord tones — the chromagram template.
    var chordTones: Set<PitchClass> {
        Set(quality.intervals.map { root.transposed(by: $0) })
    }

    /// The actual notes this voicing produces on the guitar (nil = muted string).
    func midiNotes(in tuning: Tuning? = nil) -> [Int?] {
        let t = tuning ?? self.tuning
        return frets.enumerated().map { index, fret in fret < 0 ? nil : t.midiNotes[index] + fret }
    }

    /// 12-bin binary chroma template (root weighted higher) for template-matching chord recognition.
    var chromaTemplate: [Float] {
        var template = [Float](repeating: 0, count: 12)
        for tone in chordTones { template[tone.rawValue] = 1 }
        template[root.rawValue] = 1.4
        return template
    }

    var isBarre: Bool { barre != nil }
}

enum ChordLibrary {
    static let all: [ChordShape] = openChords + barreChords + powerChords + dropDChords

    static let byID: [String: ChordShape] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// Library voicing for an id, or a generated movable shape for any parseable chord name
    /// (see `ChordNameParser.swift`).
    static func shape(for id: String) -> ChordShape? { resolve(id) }

    // MARK: Open chords

    private static let openChords: [ChordShape] = [
        open("Em", .e, .minor, frets: [0, 2, 2, 0, 0, 0],  fingers: [0, 2, 3, 0, 0, 0]),
        open("E",  .e, .major, frets: [0, 2, 2, 1, 0, 0],  fingers: [0, 2, 3, 1, 0, 0]),
        open("Am", .a, .minor, frets: [-1, 0, 2, 2, 1, 0], fingers: [0, 0, 2, 3, 1, 0]),
        open("A",  .a, .major, frets: [-1, 0, 2, 2, 2, 0], fingers: [0, 0, 1, 2, 3, 0]),
        open("C",  .c, .major, frets: [-1, 3, 2, 0, 1, 0], fingers: [0, 3, 2, 0, 1, 0]),
        open("G",  .g, .major, frets: [3, 2, 0, 0, 0, 3],  fingers: [2, 1, 0, 0, 0, 3]),
        open("D",  .d, .major, frets: [-1, -1, 0, 2, 3, 2], fingers: [0, 0, 0, 1, 3, 2]),
        open("Dm", .d, .minor, frets: [-1, -1, 0, 2, 3, 1], fingers: [0, 0, 0, 2, 3, 1]),
    ]

    // MARK: Barre chords

    private static let barreChords: [ChordShape] = [
        barre("F",  .f, .major, frets: [1, 3, 3, 2, 1, 1],   fingers: [1, 3, 4, 2, 1, 1], at: 1, from: 0),
        barre("Bm", .b, .minor, frets: [-1, 2, 4, 4, 3, 2],  fingers: [0, 1, 3, 4, 2, 1], at: 2, from: 1),
        barre("B",  .b, .major, frets: [-1, 2, 4, 4, 4, 2],  fingers: [0, 1, 2, 3, 4, 1], at: 2, from: 1),
        barre("Cm", .c, .minor, frets: [-1, 3, 5, 5, 4, 3],  fingers: [0, 1, 3, 4, 2, 1], at: 3, from: 1),
        barre("C#m", .cSharp, .minor, frets: [-1, 4, 6, 6, 5, 4], fingers: [0, 1, 3, 4, 2, 1], at: 4, from: 1),
        barre("G#", .gSharp, .major, frets: [4, 6, 6, 5, 4, 4], fingers: [1, 3, 4, 2, 1, 1], at: 4, from: 0),
        barre("F#", .fSharp, .major, frets: [2, 4, 4, 3, 2, 2], fingers: [1, 3, 4, 2, 1, 1], at: 2, from: 0),
        barre("F#m", .fSharp, .minor, frets: [2, 4, 4, 2, 2, 2], fingers: [1, 3, 4, 1, 1, 1], at: 2, from: 0),
        barre("Gm", .g, .minor, frets: [3, 5, 5, 3, 3, 3], fingers: [1, 3, 4, 1, 1, 1], at: 3, from: 0),
        barre("Bb", .aSharp, .major, frets: [-1, 1, 3, 3, 3, 1], fingers: [0, 1, 2, 3, 4, 1], at: 1, from: 1),
    ]

    // MARK: Power chords (root on 6th or 5th string, movable)

    private static let powerChords: [ChordShape] = [
        power("E5",  .e, rootString: 0, fret: 0),
        power("F5",  .f, rootString: 0, fret: 1),
        power("F#5", .fSharp, rootString: 0, fret: 2),
        power("G5",  .g, rootString: 0, fret: 3),
        power("G#5", .gSharp, rootString: 0, fret: 4),
        power("Ab5", .gSharp, rootString: 0, fret: 4),
        power("A5",  .a, rootString: 1, fret: 0),
        power("Bb5", .aSharp, rootString: 1, fret: 1),
        power("B5",  .b, rootString: 1, fret: 2),
        power("C5",  .c, rootString: 1, fret: 3),
        power("C#5", .cSharp, rootString: 1, fret: 4),
        power("Db5", .cSharp, rootString: 1, fret: 4),
        power("D5",  .d, rootString: 1, fret: 5),
        power("Eb5", .dSharp, rootString: 1, fret: 6),
    ]

    // MARK: Drop-D one-finger power chords

    private static let dropDChords: [ChordShape] = [
        ChordShape(id: "D5 (Drop D)", root: .d, quality: .power, frets: [0, 0, 0, -1, -1, -1], fingers: [0, 0, 0, 0, 0, 0], barre: nil, tuningID: Tuning.dropD.id),
        ChordShape(id: "F5 (Drop D)", root: .f, quality: .power, frets: [3, 3, 3, -1, -1, -1], fingers: [1, 1, 1, 0, 0, 0], barre: .init(fret: 3, fromString: 0, toString: 2), tuningID: Tuning.dropD.id),
        ChordShape(id: "G5 (Drop D)", root: .g, quality: .power, frets: [5, 5, 5, -1, -1, -1], fingers: [1, 1, 1, 0, 0, 0], barre: .init(fret: 5, fromString: 0, toString: 2), tuningID: Tuning.dropD.id),
        ChordShape(id: "A5 (Drop D)", root: .a, quality: .power, frets: [7, 7, 7, -1, -1, -1], fingers: [1, 1, 1, 0, 0, 0], barre: .init(fret: 7, fromString: 0, toString: 2), tuningID: Tuning.dropD.id),
    ]

    // MARK: Builders

    private static func open(_ id: String, _ root: PitchClass, _ quality: ChordQuality, frets: [Int], fingers: [Int]) -> ChordShape {
        ChordShape(id: id, root: root, quality: quality, frets: frets, fingers: fingers, barre: nil, tuningID: Tuning.standard.id)
    }

    private static func barre(_ id: String, _ root: PitchClass, _ quality: ChordQuality, frets: [Int], fingers: [Int], at fret: Int, from string: Int) -> ChordShape {
        ChordShape(id: id, root: root, quality: quality, frets: frets, fingers: fingers,
                   barre: .init(fret: fret, fromString: string, toString: 5), tuningID: Tuning.standard.id)
    }

    /// Root + fifth + octave shape.
    static func power(_ id: String, _ root: PitchClass, rootString: Int, fret: Int) -> ChordShape {
        var frets = [Int](repeating: -1, count: 6)
        var fingers = [Int](repeating: 0, count: 6)
        frets[rootString] = fret
        frets[rootString + 1] = fret + 2
        frets[rootString + 2] = fret + 2
        if fret > 0 {
            fingers[rootString] = 1
            fingers[rootString + 1] = 3
            fingers[rootString + 2] = 4
        } else {
            fingers[rootString + 1] = 1
            fingers[rootString + 2] = 2
        }
        return ChordShape(id: id, root: root, quality: .power, frets: frets, fingers: fingers, barre: nil, tuningID: Tuning.standard.id)
    }
}
