import Foundation

/// The 12 pitch classes. Raw value = semitones above C. Used by the chromagram chord matcher (Phase 3).
enum PitchClass: Int, CaseIterable, Codable, Hashable, Sendable {
    case c = 0, cSharp, d, dSharp, e, f, fSharp, g, gSharp, a, aSharp, b

    private static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let flatNames  = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]

    var name: String { Self.sharpNames[rawValue] }
    var flatName: String { Self.flatNames[rawValue] }

    func transposed(by semitones: Int) -> PitchClass {
        PitchClass(rawValue: ((rawValue + semitones) % 12 + 12) % 12)!
    }

    /// Parses "C", "C#", "Db", "Bb", "B♭", "F♯"...
    init?(name: String) {
        let normalized = name
            .replacingOccurrences(of: "♯", with: "#")
            .replacingOccurrences(of: "♭", with: "b")
        guard let letter = normalized.first,
              let natural = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][String(letter).uppercased()]
        else { return nil }
        var value = natural
        for accidental in normalized.dropFirst() {
            if accidental == "#" { value += 1 } else if accidental == "b" { value -= 1 } else { break }
        }
        self = PitchClass(rawValue: (value % 12 + 12) % 12)!
    }
}

/// MIDI note helpers (A4 = MIDI 69).
enum MIDINote {
    static func frequency(of midi: Int, a4: Double = 440) -> Double {
        a4 * pow(2, Double(midi - 69) / 12)
    }

    /// Fractional MIDI number for a frequency — the tuner uses the fractional part to compute cents.
    static func midiValue(for frequency: Double, a4: Double = 440) -> Double {
        69 + 12 * log2(frequency / a4)
    }

    static func pitchClass(of midi: Int) -> PitchClass {
        PitchClass(rawValue: ((midi % 12) + 12) % 12)!
    }

    /// "E2", "A#3"...
    static func name(of midi: Int) -> String {
        "\(pitchClass(of: midi).name)\(midi / 12 - 1)"
    }
}
