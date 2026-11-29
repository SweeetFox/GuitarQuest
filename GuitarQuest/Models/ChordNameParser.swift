import Foundation

extension ChordQuality {
    /// Canonical suffix used in generated chord ids ("F#m", "A#7", "C#5").
    var suffix: String {
        switch self {
        case .major:     ""
        case .minor:     "m"
        case .power:     "5"
        case .dominant7: "7"
        case .minor7:    "m7"
        }
    }
}

/// Parses chord names from imported sheets: "F#m", "Bb7", "C/G", "Asus4", "Hm" (Russian/German H = B)…
/// Extended chords are approximated to the nearest supported quality (sus/add/maj7 → major, 9/13 → 7).
enum ChordNameParser {
    struct Parsed: Equatable {
        let root: PitchClass
        let quality: ChordQuality
        let canonicalID: String
    }

    static func parse(_ raw: String) -> Parsed? {
        var name = raw.trimmingCharacters(in: .whitespaces)
        if let slash = name.firstIndex(of: "/") { name = String(name[..<slash]) }   // drop slash bass
        guard let first = name.first else { return nil }

        var letter = String(first).uppercased()
        if letter == "H" { letter = "B" }
        guard "ABCDEFG".contains(letter) else { return nil }

        var rest = name.dropFirst()
        var accidental = ""
        if let mark = rest.first, "#♯b♭".contains(mark) {
            accidental = (mark == "#" || mark == "♯") ? "#" : "b"
            rest = rest.dropFirst()
        }
        guard let root = PitchClass(name: letter + accidental),
              let quality = quality(for: String(rest)) else { return nil }
        return Parsed(root: root, quality: quality, canonicalID: root.name + quality.suffix)
    }

    private static func quality(for suffix: String) -> ChordQuality? {
        if suffix.isEmpty { return .major }
        // Case-sensitive checks first: "maj7"/"M7"/"Δ" are major-family, "m7" is minor.
        if suffix.hasPrefix("maj") || suffix.hasPrefix("M") || suffix.hasPrefix("Δ") { return .major }
        let s = suffix.lowercased()
        if s == "5" { return .power }
        if s.hasPrefix("m7") || s.hasPrefix("min7") || s.hasPrefix("-7") { return .minor7 }
        if s.hasPrefix("m") || s.hasPrefix("min") || s.hasPrefix("-") || s.hasPrefix("dim") { return .minor }
        if s.hasPrefix("7") || s.hasPrefix("9") || s.hasPrefix("11") || s.hasPrefix("13") { return .dominant7 }
        if s.hasPrefix("sus") || s.hasPrefix("add") || s.hasPrefix("6") || s.hasPrefix("2")
            || s.hasPrefix("4") || s.hasPrefix("aug") || s.hasPrefix("+") { return .major }
        return nil
    }
}

extension ChordLibrary {
    /// Library shape → cached generated shape → parse + generate.
    static func resolve(_ name: String) -> ChordShape? {
        if let exact = byID[name] { return exact }
        if let cached = DynamicChordCache.shared.cached(name) { return cached }
        guard let parsed = ChordNameParser.parse(name) else { return nil }
        let shape = byID[parsed.canonicalID]
            ?? DynamicChordCache.shared.cached(parsed.canonicalID)
            ?? movableShape(id: parsed.canonicalID, root: parsed.root, quality: parsed.quality)
        DynamicChordCache.shared.store(shape, as: name)
        DynamicChordCache.shared.store(shape, as: parsed.canonicalID)
        return shape
    }

    /// E-shape or A-shape barre (whichever sits lower on the neck); fret 0 gives the open voicing.
    static func movableShape(id: String, root: PitchClass, quality: ChordQuality) -> ChordShape {
        let eFret = (root.rawValue - PitchClass.e.rawValue + 12) % 12
        let aFret = (root.rawValue - PitchClass.a.rawValue + 12) % 12
        let useE = eFret <= aFret
        let r = useE ? eFret : aFret

        if quality == .power {
            return power(id, root, rootString: useE ? 0 : 1, fret: r)
        }

        let frets: [Int]
        var fingers: [Int]
        switch (useE, quality) {
        case (true, .minor):      frets = [r, r + 2, r + 2, r, r, r];          fingers = [1, 3, 4, 1, 1, 1]
        case (true, .dominant7):  frets = [r, r + 2, r, r + 1, r, r];          fingers = [1, 3, 1, 2, 1, 1]
        case (true, .minor7):     frets = [r, r + 2, r, r, r, r];              fingers = [1, 3, 1, 1, 1, 1]
        case (true, _):           frets = [r, r + 2, r + 2, r + 1, r, r];      fingers = [1, 3, 4, 2, 1, 1]
        case (false, .minor):     frets = [-1, r, r + 2, r + 2, r + 1, r];     fingers = [0, 1, 3, 4, 2, 1]
        case (false, .dominant7): frets = [-1, r, r + 2, r, r + 2, r];         fingers = [0, 1, 3, 1, 4, 1]
        case (false, .minor7):    frets = [-1, r, r + 2, r, r + 1, r];         fingers = [0, 1, 3, 1, 2, 1]
        case (false, _):          frets = [-1, r, r + 2, r + 2, r + 2, r];     fingers = [0, 1, 2, 3, 4, 1]
        }
        if r == 0 {
            for index in frets.indices where frets[index] == 0 { fingers[index] = 0 }
        }
        let barre: ChordShape.Barre? = r > 0 ? .init(fret: r, fromString: useE ? 0 : 1, toString: 5) : nil
        return ChordShape(id: id, root: root, quality: quality, frets: frets, fingers: fingers,
                          barre: barre, tuningID: Tuning.standard.id)
    }
}

/// Thread-safe cache of generated shapes (looked up every frame by the highway, from any thread).
final class DynamicChordCache: @unchecked Sendable {
    static let shared = DynamicChordCache()
    private let lock = NSLock()
    private var shapes: [String: ChordShape] = [:]

    func cached(_ id: String) -> ChordShape? {
        lock.lock(); defer { lock.unlock() }
        return shapes[id]
    }

    func store(_ shape: ChordShape, as id: String) {
        lock.lock(); defer { lock.unlock() }
        shapes[id] = shape
    }
}
