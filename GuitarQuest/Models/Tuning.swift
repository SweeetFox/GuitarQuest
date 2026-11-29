import Foundation

/// A 6-string guitar tuning. `midiNotes` are ordered from the low (6th) string to the high (1st) string.
struct Tuning: Identifiable, Hashable, Codable, Sendable {
    let id: String
    /// String Catalog key for the display name.
    let nameKey: String
    let midiNotes: [Int]

    var stringNames: [String] {
        midiNotes.enumerated().map { index, midi in
            let name = MIDINote.pitchClass(of: midi).name
            return index == midiNotes.count - 1 ? name.lowercased() : name   // "e" for the high string
        }
    }

    func frequency(ofString index: Int, a4: Double = 440) -> Double {
        MIDINote.frequency(of: midiNotes[index], a4: a4)
    }

    static let standard     = Tuning(id: "standard",     nameKey: "tuning.standard",     midiNotes: [40, 45, 50, 55, 59, 64]) // E2 A2 D3 G3 B3 E4
    static let dropD        = Tuning(id: "dropD",        nameKey: "tuning.dropD",        midiNotes: [38, 45, 50, 55, 59, 64]) // D2 A2 D3 G3 B3 E4
    static let halfStepDown = Tuning(id: "halfStepDown", nameKey: "tuning.halfStepDown", midiNotes: [39, 44, 49, 54, 58, 63]) // Eb Ab Db Gb Bb Eb

    static let wholeStepDown = Tuning(id: "wholeStepDown", nameKey: "tuning.wholeStepDown", midiNotes: [38, 43, 48, 53, 57, 62]) // D G C F A D

    static let all: [Tuning] = [.standard, .dropD, .halfStepDown, .wholeStepDown]

    static func with(id: String) -> Tuning {
        all.first { $0.id == id } ?? .standard
    }
}
