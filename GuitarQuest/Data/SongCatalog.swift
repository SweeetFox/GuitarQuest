import Foundation

/// How much to trust a built-in chart. Shown at the start of the song's arrangement note.
enum ChartConfidence: String, CaseIterable {
    /// Well-known, widely agreed chords/riff.
    case high
    /// Core progression or riff is right. Section order, rhythm or details are simplified or from memory.
    case medium
    /// Recollection only. Check it by ear before relying on it.
    case low
    /// I don't reliably know this song: a playable stand-in in a plausible key. Replace it via
    /// Song ▸ "Replace chart from chord sheet".
    case placeholder

    var label: String {
        switch self {
        case .high:        "Confidence: HIGH"
        case .medium:      "Confidence: MEDIUM (core part right, details simplified)"
        case .low:         "Confidence: LOW (from memory, check by ear)"
        case .placeholder: "PLACEHOLDER (not the real chords; use Replace chart)"
        }
    }
}

/// Built-in song charts: chord blocks with strum patterns, or single-note riffs, arranged in sections.
///
/// • Lyrics are not bundled. Each section gets a "♪ Verse 1" marker, and you can import real lyrics per song.
/// • Every song carries a `ChartConfidence` (see CHARTS.md). Anything below HIGH should be checked by ear.
///   Replacing a chart from a chord sheet sets `chartEditedByUser`, so later catalog updates won't overwrite it.
/// • A chart is either all chords or all riff notes. The highway draws one style per song.
enum SongCatalog {
    typealias Note = (beat: Double, length: Double, string: Int, fret: Int)

    // MARK: DSL

    struct Part {
        enum Content {
            case chords([String], beats: Double, pattern: [Strum], palmMuted: Bool)
            case riff([Note], loopBeats: Double)
        }
        let name: String
        let content: Content
        let repeats: Int
    }

    private static let Q = StrumPatterns.quarterDowns
    private static let H = StrumPatterns.halfDowns
    private static let W = StrumPatterns.wholeDown
    private static let D8 = StrumPatterns.eighthDowns
    private static let DU = StrumPatterns.eighthsDownUp
    private static let FOLK = StrumPatterns.folk

    private static func chords(_ name: String, _ ids: [String], beats: Double = 4, _ pattern: [Strum],
                               x repeats: Int = 1, pm: Bool = false) -> Part {
        Part(name: name, content: .chords(ids, beats: beats, pattern: pattern, palmMuted: pm), repeats: repeats)
    }

    private static func riff(_ name: String, _ notes: [Note], loop: Double, x repeats: Int = 1) -> Part {
        Part(name: name, content: .riff(notes, loopBeats: loop), repeats: repeats)
    }

    private static func song(_ id: String, _ title: String, _ artist: String, bpm: Double, key: String,
                             tuning: Tuning = .standard, difficulty: Int, unit: Int? = nil,
                             confidence: ChartConfidence, note: String = "", _ parts: [Part]) -> Song {
        var timeline = TimelineBuilder()
        var lyrics: [LyricLine] = []
        var counts: [String: Int] = [:]
        for part in parts {
            let start = timeline.cursor
            switch part.content {
            case .chords(let ids, let beats, let pattern, let palmMuted):
                timeline.chords(ids, beatsPerChord: beats, pattern: pattern, repeats: part.repeats, palmMuted: palmMuted)
            case .riff(let notes, let loopBeats):
                timeline.riff(notes, loopBeats: loopBeats, repeats: part.repeats)
            }
            counts[part.name, default: 0] += 1
            let numbered = ["Verse", "Chorus", "Pre-chorus", "Bridge"].contains(part.name)
            let label = numbered ? "\(part.name) \(counts[part.name] ?? 1)" : part.name
            lyrics.append(LyricLine(beat: start, endBeat: timeline.cursor, text: "♪ \(label)"))
        }
        let fullNote = note.isEmpty ? confidence.label : "\(confidence.label). \(note)"
        return Song(id: id, title: title, artist: artist, bpm: bpm, keySignature: key, tuningID: tuning.id,
                    difficulty: difficulty, unitNumber: unit, arrangementNote: fullNote,
                    chordEvents: timeline.chordEvents, noteEvents: timeline.noteEvents, lyrics: lyrics)
    }

    static func makeSongs() -> [Song] {
        // flatMap rather than a chain of `+`, so the type checker doesn't time out.
        let groups: [[Song]] = [kino, nervy, smetana, poshlayaMolly, agataKristi, nirvana, deftones,
                                smiths, radiohead, pixies, whiteStripes]
        return groups.flatMap { $0 }
    }

    /// Confidence per song id, for tests and the CHARTS.md table.
    static func confidence(of song: Song) -> ChartConfidence? {
        ChartConfidence.allCases.first { song.arrangementNote.hasPrefix($0.label) }
    }

    // MARK: Кино

    private static var kino: [Song] {
        let am = ["Am", "C", "Em", "G"]
        // Stand-in intro figure for "Звезда": chord-tone arpeggios over Am–C–Dm–G (not the transcribed melody).
        let zvezdaFigure: [Note] = [
            (0, 0.5, 1, 0), (0.5, 0.5, 2, 2), (1, 0.5, 3, 2), (1.5, 0.5, 4, 1),
            (2, 0.5, 1, 3), (2.5, 0.5, 2, 2), (3, 0.5, 3, 0), (3.5, 0.5, 4, 1),
            (4, 0.5, 2, 0), (4.5, 0.5, 3, 2), (5, 0.5, 4, 3), (5.5, 0.5, 5, 1),
            (6, 0.5, 0, 3), (6.5, 0.5, 1, 2), (7, 0.5, 2, 0), (7.5, 0.5, 3, 0),
        ]
        let zvezdaRoots: [Note] = [(0, 1, 1, 0), (1, 1, 1, 0), (2, 1, 1, 0), (3, 1, 1, 0),
                                   (4, 1, 1, 3), (5, 1, 1, 3), (6, 1, 1, 3), (7, 1, 1, 3),
                                   (8, 1, 2, 0), (9, 1, 2, 0), (10, 1, 2, 0), (11, 1, 2, 0),
                                   (12, 1, 0, 3), (13, 1, 0, 3), (14, 1, 0, 3), (15, 1, 0, 3)]
        return [
            song("gruppa-krovi", "Группа крови", "Кино", bpm: 128, key: "A minor", difficulty: 2, unit: 2,
                 confidence: .low, note: "Am–C–Em–G loop throughout. The real verse and chorus may differ.", [
                    chords("Intro", am, Q), chords("Verse", am, DU, x: 2), chords("Chorus", am, D8, x: 2),
                    chords("Verse", am, DU, x: 2), chords("Chorus", am, D8, x: 2), chords("Solo", am, D8, x: 2),
                    chords("Chorus", am, D8, x: 2), chords("Outro", am, H),
                 ]),
            song("zvezda-po-imeni-solntse", "Звезда по имени Солнце", "Кино", bpm: 120, key: "A minor", difficulty: 1, unit: 1,
                 confidence: .low, note: "Chords Am–C–Dm–G (medium). The intro is a chord-tone stand-in, NOT the real melody.", [
                    riff("Intro", zvezdaFigure, loop: 8, x: 2), riff("Verse", zvezdaRoots, loop: 16, x: 2),
                    riff("Chorus", zvezdaFigure, loop: 8, x: 2), riff("Verse", zvezdaRoots, loop: 16, x: 2),
                    riff("Chorus", zvezdaFigure, loop: 8, x: 2), riff("Outro", zvezdaFigure, loop: 8),
                 ]),
            song("pachka-sigaret", "Пачка сигарет", "Кино", bpm: 112, key: "A minor", difficulty: 3,
                 confidence: .placeholder, [
                    chords("Intro", ["Am", "F", "C", "G"], H), chords("Verse", ["Am", "F", "C", "G"], FOLK, x: 2),
                    chords("Chorus", ["F", "G", "Am", "Am"], DU, x: 2), chords("Verse", ["Am", "F", "C", "G"], FOLK, x: 2),
                    chords("Chorus", ["F", "G", "Am", "Am"], DU, x: 2), chords("Outro", ["Am"], W),
                 ]),
            song("kukushka", "Кукушка", "Кино", bpm: 104, key: "A minor", difficulty: 3,
                 confidence: .placeholder, [
                    chords("Intro", ["Am", "C", "G", "Am"], H), chords("Verse", ["Am", "C", "G", "Am"], FOLK, x: 2),
                    chords("Chorus", ["Am", "F", "C", "G"], DU, x: 2), chords("Verse", ["Am", "C", "G", "Am"], FOLK, x: 2),
                    chords("Chorus", ["Am", "F", "C", "G"], DU, x: 2), chords("Outro", ["Am"], W),
                 ]),
        ]
    }

    // MARK: Нервы

    private static var nervy: [Song] {
        [
            song("kofe-moy-drug", "Кофе мой друг", "Нервы", bpm: 100, key: "E minor", difficulty: 2, unit: 2,
                 confidence: .low, note: "Em–C–G–D, the usual pop-rock loop. The original may use other voicings.", [
                    chords("Intro", ["Em", "C", "G", "D"], H), chords("Verse", ["Em", "C", "G", "D"], FOLK, x: 2),
                    chords("Chorus", ["Em", "C", "G", "D"], DU, x: 2), chords("Verse", ["Em", "C", "G", "D"], FOLK, x: 2),
                    chords("Chorus", ["Em", "C", "G", "D"], DU, x: 2), chords("Outro", ["Em"], W),
                 ]),
            song("batarei", "Батареи", "Нервы", bpm: 96, key: "A minor", difficulty: 3,
                 confidence: .placeholder, [
                    chords("Intro", ["Am", "F", "C", "G"], H), chords("Verse", ["Am", "F", "C", "G"], FOLK, x: 2),
                    chords("Chorus", ["F", "C", "G", "Am"], DU, x: 2), chords("Verse", ["Am", "F", "C", "G"], FOLK, x: 2),
                    chords("Chorus", ["F", "C", "G", "Am"], DU, x: 2), chords("Outro", ["Am"], W),
                 ]),
            song("vorony", "Вороны", "Нервы", bpm: 90, key: "E minor", difficulty: 2,
                 confidence: .placeholder, [
                    chords("Intro", ["Em", "G", "D", "A"], H), chords("Verse", ["Em", "G", "D", "A"], FOLK, x: 2),
                    chords("Chorus", ["C", "G", "D", "Em"], DU, x: 2), chords("Verse", ["Em", "G", "D", "A"], FOLK, x: 2),
                    chords("Chorus", ["C", "G", "D", "Em"], DU, x: 2), chords("Outro", ["Em"], W),
                 ]),
        ]
    }

    // MARK: Сметана band

    private static var smetana: [Song] {
        let note = "I don't know this song's chart. This is a punk power-chord stand-in."
        return [
            song("vokha-i-lyokha", "Воха и Лёха", "Сметана band", bpm: 168, key: "E", difficulty: 3,
                 confidence: .placeholder, note: note, [
                    chords("Intro", ["E5", "A5", "B5", "A5"], beats: 2, D8, x: 2), chords("Verse", ["E5", "A5", "B5", "A5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["A5", "B5", "E5", "E5"], beats: 2, D8, x: 4), chords("Verse", ["E5", "A5", "B5", "A5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["A5", "B5", "E5", "E5"], beats: 2, D8, x: 4),
                 ]),
            song("konstruktory", "Конструкторы", "Сметана band", bpm: 160, key: "A minor", difficulty: 3,
                 confidence: .placeholder, note: note, [
                    chords("Intro", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 2), chords("Verse", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["F5", "G5", "A5", "A5"], beats: 2, D8, x: 4), chords("Verse", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["F5", "G5", "A5", "A5"], beats: 2, D8, x: 4),
                 ]),
            song("zapoy", "Запой", "Сметана band", bpm: 150, key: "D", difficulty: 3,
                 confidence: .placeholder, note: note, [
                    chords("Intro", ["D5", "A5", "B5", "G5"], beats: 2, D8, x: 2), chords("Verse", ["D5", "A5", "B5", "G5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["G5", "A5", "D5", "D5"], beats: 2, D8, x: 4), chords("Verse", ["D5", "A5", "B5", "G5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["G5", "A5", "D5", "D5"], beats: 2, D8, x: 4),
                 ]),
        ]
    }

    // MARK: Пошлая Молли

    private static var poshlayaMolly: [Song] {
        let note = "Pop-punk stand-in. Replace it with the real chords."
        return [
            song("non-stop", "Нон стоп", "Пошлая Молли", bpm: 150, key: "A minor", difficulty: 3, unit: 3,
                 confidence: .placeholder, note: note, [
                    chords("Intro", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 2), chords("Verse", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 4), chords("Verse", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["A5", "F5", "C5", "G5"], beats: 2, D8, x: 4),
                 ]),
            song("tipichnaya-vecherinka", "Типичная вечеринка с бассейном", "Пошлая Молли", bpm: 140, key: "E minor", difficulty: 3,
                 confidence: .placeholder, note: note, [
                    chords("Intro", ["E5", "C5", "G5", "D5"], beats: 2, D8, x: 2), chords("Verse", ["E5", "C5", "G5", "D5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["E5", "C5", "G5", "D5"], beats: 2, D8, x: 4), chords("Verse", ["E5", "C5", "G5", "D5"], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", ["E5", "C5", "G5", "D5"], beats: 2, D8, x: 4),
                 ]),
            song("lyubimaya-pesnya-tvoey-sestry", "Любимая песня твоей сестры", "Пошлая Молли", bpm: 130, key: "A minor", difficulty: 3,
                 confidence: .placeholder, note: note, [
                    chords("Intro", ["Am", "F", "C", "G"], H), chords("Verse", ["Am", "F", "C", "G"], DU, x: 2),
                    chords("Chorus", ["F5", "G5", "A5", "A5"], beats: 2, D8, x: 4), chords("Verse", ["Am", "F", "C", "G"], DU, x: 2),
                    chords("Chorus", ["F5", "G5", "A5", "A5"], beats: 2, D8, x: 4),
                 ]),
        ]
    }

    // MARK: Агата Кристи

    private static var agataKristi: [Song] {
        [
            song("kak-na-voyne", "Как на войне", "Агата Кристи", bpm: 120, key: "B minor", difficulty: 4, unit: 4,
                 confidence: .low, note: "Teaching arrangement around the Bm barre. Check the real progression.", [
                    chords("Intro", ["Bm", "G", "D", "A"], H), chords("Verse", ["Bm", "G", "D", "A"], FOLK, x: 2),
                    chords("Chorus", ["G", "A", "Bm", "Bm"], DU, x: 2), chords("Verse", ["Bm", "G", "D", "A"], FOLK, x: 2),
                    chords("Chorus", ["G", "A", "Bm", "Bm"], DU, x: 2), chords("Outro", ["Bm"], W),
                 ]),
            song("opium-dlya-nikogo", "Опиум для никого", "Агата Кристи", bpm: 116, key: "A minor", difficulty: 2,
                 confidence: .placeholder, [
                    chords("Intro", ["Am", "Dm", "E", "Am"], H), chords("Verse", ["Am", "Dm", "E", "Am"], DU, x: 2),
                    chords("Chorus", ["Dm", "Am", "E", "Am"], D8, x: 2), chords("Verse", ["Am", "Dm", "E", "Am"], DU, x: 2),
                    chords("Chorus", ["Dm", "Am", "E", "Am"], D8, x: 2),
                 ]),
            song("skazochnaya-tayga", "Сказочная тайга", "Агата Кристи", bpm: 124, key: "A minor", difficulty: 3,
                 confidence: .placeholder, [
                    chords("Intro", ["Am", "G", "F", "E"], H), chords("Verse", ["Am", "G", "F", "E"], DU, x: 2),
                    chords("Chorus", ["Am", "F", "C", "G"], D8, x: 2), chords("Verse", ["Am", "G", "F", "E"], DU, x: 2),
                    chords("Chorus", ["Am", "F", "C", "G"], D8, x: 2),
                 ]),
        ]
    }

    // MARK: Nirvana

    private static var nirvana: [Song] {
        let teen = ["F5", "Bb5", "Ab5", "Db5"]
        // Usually tabbed in E-standard fret numbers. Played in Whole Step Down. The first bar is reliable; the end
        // of the second bar is approximate.
        let comeAsYouAre: [Note] = [
            (0, 0.5, 0, 0), (0.5, 0.5, 0, 0), (1, 0.5, 0, 1), (1.5, 0.5, 0, 2),
            (2, 0.5, 1, 0), (2.5, 0.5, 0, 2), (3, 0.5, 1, 0), (3.5, 0.5, 0, 2),
            (4, 0.5, 0, 2), (4.5, 0.5, 0, 1), (5, 1, 0, 0), (6, 1, 0, 2), (7, 1, 1, 0),
        ]
        return [
            song("about-a-girl", "About a Girl", "Nirvana", bpm: 132, key: "E minor", difficulty: 2, unit: 2,
                 confidence: .medium, note: "Verse riff simplified to Em ↔ G strums. The chorus is not charted separately.", [
                    chords("Intro", ["Em", "G"], beats: 2, DU, x: 4), chords("Verse", ["Em", "G"], beats: 2, DU, x: 8),
                    chords("Chorus", ["Em", "G"], beats: 2, D8, x: 4), chords("Verse", ["Em", "G"], beats: 2, DU, x: 8),
                    chords("Chorus", ["Em", "G"], beats: 2, D8, x: 4), chords("Outro", ["Em"], W),
                 ]),
            song("smells-like-teen-spirit", "Smells Like Teen Spirit", "Nirvana", bpm: 117, key: "F minor", difficulty: 3, unit: 3,
                 confidence: .high, note: "F5–Bb5–Ab5–Db5 throughout. The verse is palm-muted for the quiet–loud dynamic.", [
                    chords("Intro", teen, beats: 2, D8, x: 4), chords("Verse", teen, beats: 2, Q, x: 4, pm: true),
                    chords("Pre-chorus", teen, beats: 2, Q, x: 2), chords("Chorus", teen, beats: 2, D8, x: 4),
                    chords("Verse", teen, beats: 2, Q, x: 4, pm: true), chords("Pre-chorus", teen, beats: 2, Q, x: 2),
                    chords("Chorus", teen, beats: 2, D8, x: 4), chords("Solo", teen, beats: 2, D8, x: 4),
                    chords("Verse", teen, beats: 2, Q, x: 4, pm: true), chords("Chorus", teen, beats: 2, D8, x: 4),
                    chords("Outro", teen, beats: 2, D8, x: 4),
                 ]),
            song("come-as-you-are", "Come As You Are", "Nirvana", bpm: 120, key: "E minor (sounds D)", tuning: .wholeStepDown,
                 difficulty: 2, unit: 1, confidence: .medium,
                 note: "Main riff only (the chorus is also replaced by the riff). Tune down a whole step (D G C F A D).", [
                    riff("Intro", comeAsYouAre, loop: 8, x: 2), riff("Verse", comeAsYouAre, loop: 8, x: 4),
                    riff("Chorus", comeAsYouAre, loop: 8, x: 2), riff("Verse", comeAsYouAre, loop: 8, x: 4),
                    riff("Chorus", comeAsYouAre, loop: 8, x: 2), riff("Outro", comeAsYouAre, loop: 8, x: 2),
                 ]),
            song("polly", "Polly", "Nirvana", bpm: 120, key: "G", difficulty: 3, unit: 3,
                 confidence: .medium, note: "G5–D5–Bb5–C5 power-chord loop. The original is acoustic, so strum lightly.", [
                    chords("Intro", ["G5", "D5", "Bb5", "C5"], beats: 2, DU, x: 2), chords("Verse", ["G5", "D5", "Bb5", "C5"], beats: 2, DU, x: 4),
                    chords("Chorus", ["G5", "D5", "Bb5", "C5"], beats: 2, DU, x: 2), chords("Verse", ["G5", "D5", "Bb5", "C5"], beats: 2, DU, x: 4),
                    chords("Chorus", ["G5", "D5", "Bb5", "C5"], beats: 2, DU, x: 2), chords("Outro", ["G5"], W),
                 ]),
        ]
    }

    // MARK: Deftones

    private static var deftones: [Song] {
        let d = "D5 (Drop D)", f = "F5 (Drop D)", g = "G5 (Drop D)", a = "A5 (Drop D)"
        let adaptation = "Drop D one-finger adaptation. The original tuning is likely lower."
        return [
            song("change-in-the-house-of-flies", "Change (In the House of Flies)", "Deftones", bpm: 76, key: "D minor",
                 tuning: .dropD, difficulty: 4, unit: 4, confidence: .low, note: adaptation, [
                    chords("Intro", [d, f, g, a], H, pm: true), chords("Verse", [d, f, g, a], H, x: 2, pm: true),
                    chords("Chorus", [d, f, g, a], D8, x: 2), chords("Verse", [d, f, g, a], H, x: 2, pm: true),
                    chords("Chorus", [d, f, g, a], D8, x: 2), chords("Outro", [d], W),
                 ]),
            song("my-own-summer", "My Own Summer (Shove It)", "Deftones", bpm: 100, key: "D", tuning: .dropD,
                 difficulty: 3, confidence: .placeholder, note: adaptation, [
                    chords("Intro", [d, d, f, g], beats: 2, D8, x: 2, pm: true), chords("Verse", [d, d, f, g], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", [d, f, g, a], D8, x: 2), chords("Verse", [d, d, f, g], beats: 2, D8, x: 4, pm: true),
                    chords("Chorus", [d, f, g, a], D8, x: 2),
                 ]),
            song("be-quiet-and-drive", "Be Quiet and Drive (Far Away)", "Deftones", bpm: 92, key: "D", tuning: .dropD,
                 difficulty: 3, confidence: .placeholder, note: adaptation, [
                    chords("Intro", [d, a, g, f], H), chords("Verse", [d, a, g, f], DU, x: 2),
                    chords("Chorus", [g, a, d, d], D8, x: 2), chords("Verse", [d, a, g, f], DU, x: 2),
                    chords("Chorus", [g, a, d, d], D8, x: 2),
                 ]),
        ]
    }

    // MARK: The Smiths

    private static var smiths: [Song] {
        [
            song("there-is-a-light", "There Is a Light That Never Goes Out", "The Smiths", bpm: 136, key: "F", difficulty: 4, unit: 4,
                 confidence: .low, note: "F–G–Am–C teaching loop with the F barre.", [
                    chords("Intro", ["F", "G", "Am", "C"], H), chords("Verse", ["F", "G", "Am", "C"], DU, x: 2),
                    chords("Chorus", ["F", "G", "Am", "C"], DU, x: 2), chords("Verse", ["F", "G", "Am", "C"], DU, x: 2),
                    chords("Chorus", ["F", "G", "Am", "C"], DU, x: 2), chords("Outro", ["F"], W),
                 ]),
            song("how-soon-is-now", "How Soon Is Now?", "The Smiths", bpm: 98, key: "F# minor", difficulty: 3,
                 confidence: .low, note: "F# drone with A and B moves. The original's tremolo guitar can't be graded as strums.", [
                    chords("Intro", ["F#5", "F#5", "A5", "B5"], Q, x: 2), chords("Verse", ["F#5", "F#5", "A5", "B5"], Q, x: 2),
                    chords("Chorus", ["F#m", "A", "B", "F#m"], DU, x: 2), chords("Verse", ["F#5", "F#5", "A5", "B5"], Q, x: 2),
                    chords("Chorus", ["F#m", "A", "B", "F#m"], DU, x: 2),
                 ]),
            song("heaven-knows-im-miserable-now", "Heaven Knows I'm Miserable Now", "The Smiths", bpm: 112, key: "G", difficulty: 2,
                 confidence: .placeholder, [
                    chords("Intro", ["G", "Em", "C", "D"], H), chords("Verse", ["G", "Em", "C", "D"], DU, x: 2),
                    chords("Chorus", ["C", "D", "G", "Em"], DU, x: 2), chords("Verse", ["G", "Em", "C", "D"], DU, x: 2),
                    chords("Chorus", ["C", "D", "G", "Em"], DU, x: 2),
                 ]),
        ]
    }

    // MARK: Radiohead

    private static var radiohead: [Song] {
        let creep = ["G", "B", "C", "Cm"]
        return [
            song("creep", "Creep", "Radiohead", bpm: 92, key: "G", difficulty: 4, unit: 4,
                 confidence: .high, note: "G–B–C–Cm throughout. Clean arpeggio feel in the verse, heavy in the chorus.", [
                    chords("Intro", creep, H), chords("Verse", creep, FOLK, x: 2), chords("Chorus", creep, D8, x: 2),
                    chords("Verse", creep, FOLK, x: 2), chords("Chorus", creep, D8, x: 2), chords("Bridge", creep, D8, x: 2),
                    chords("Chorus", creep, H, x: 2), chords("Outro", ["G"], W),
                 ]),
            song("karma-police", "Karma Police", "Radiohead", bpm: 75, key: "A minor", difficulty: 2, unit: 2,
                 confidence: .medium, note: "Verse Am–D–G–Am is close. The chorus and the ending are simplified.", [
                    chords("Intro", ["Am", "D", "G", "Am"], H), chords("Verse", ["Am", "D", "G", "Am"], FOLK, x: 2),
                    chords("Chorus", ["C", "D", "G", "G"], FOLK, x: 2), chords("Verse", ["Am", "D", "G", "Am"], FOLK, x: 2),
                    chords("Chorus", ["C", "D", "G", "G"], FOLK, x: 2), chords("Outro", ["C", "D", "G", "G"], H, x: 2),
                 ]),
            song("no-surprises", "No Surprises", "Radiohead", bpm: 76, key: "F", difficulty: 4,
                 confidence: .low, note: "F–Dm–Am–Bb. The original is a picked arpeggio.", [
                    chords("Intro", ["F", "Dm", "Am", "Bb"], H), chords("Verse", ["F", "Dm", "Am", "Bb"], FOLK, x: 2),
                    chords("Chorus", ["Bb", "F", "Bb", "F"], FOLK, x: 2), chords("Verse", ["F", "Dm", "Am", "Bb"], FOLK, x: 2),
                    chords("Chorus", ["Bb", "F", "Bb", "F"], FOLK, x: 2), chords("Outro", ["F"], W),
                 ]),
        ]
    }

    // MARK: Pixies

    private static var pixies: [Song] {
        let mind = ["E5", "C#5", "G#5", "A5"]
        return [
            song("where-is-my-mind", "Where Is My Mind?", "Pixies", bpm: 80, key: "E", difficulty: 2, unit: 3,
                 confidence: .high, note: "E–C#m–G#–A, played here as power chords for Unit 3.", [
                    chords("Intro", mind, Q, x: 2), chords("Verse", mind, Q, x: 2), chords("Chorus", mind, D8, x: 2),
                    chords("Verse", mind, Q, x: 2), chords("Chorus", mind, D8, x: 2), chords("Outro", mind, Q, x: 2),
                 ]),
            song("here-comes-your-man", "Here Comes Your Man", "Pixies", bpm: 126, key: "E", difficulty: 3,
                 confidence: .low, [
                    chords("Intro", ["E", "C#m", "A", "B"], DU), chords("Verse", ["E", "C#m", "A", "B"], DU, x: 2),
                    chords("Chorus", ["A", "B", "E", "E"], DU, x: 2), chords("Verse", ["E", "C#m", "A", "B"], DU, x: 2),
                    chords("Chorus", ["A", "B", "E", "E"], DU, x: 2),
                 ]),
            song("debaser", "Debaser", "Pixies", bpm: 144, key: "D", difficulty: 3,
                 confidence: .placeholder, [
                    chords("Intro", ["D5", "A5", "B5", "G5"], beats: 2, D8, x: 2), chords("Verse", ["D5", "A5", "B5", "G5"], beats: 2, D8, x: 4),
                    chords("Chorus", ["G5", "A5", "D5", "D5"], beats: 2, D8, x: 4), chords("Verse", ["D5", "A5", "B5", "G5"], beats: 2, D8, x: 4),
                    chords("Chorus", ["G5", "A5", "D5", "D5"], beats: 2, D8, x: 4),
                 ]),
        ]
    }

    // MARK: The White Stripes

    private static var whiteStripes: [Song] {
        let seven: [Note] = [(0, 1.5, 1, 7), (1.5, 0.5, 1, 7), (2, 0.75, 1, 10), (2.75, 0.75, 1, 7),
                             (3.5, 0.5, 1, 5), (4, 2, 1, 3), (6, 2, 1, 2)]
        return [
            song("seven-nation-army", "Seven Nation Army", "The White Stripes", bpm: 124, key: "E minor", difficulty: 1, unit: 1,
                 confidence: .high, note: "Main riff on the A string (E E G E D C B), rhythm slightly simplified. The original uses an octave pedal.", [
                    riff("Intro", seven, loop: 8, x: 2), riff("Verse", seven, loop: 8, x: 4), riff("Chorus", seven, loop: 8, x: 4),
                    riff("Verse", seven, loop: 8, x: 4), riff("Chorus", seven, loop: 8, x: 4), riff("Outro", seven, loop: 8, x: 2),
                 ]),
            song("fell-in-love-with-a-girl", "Fell in Love with a Girl", "The White Stripes", bpm: 160, key: "B", difficulty: 3,
                 confidence: .placeholder, [
                    chords("Intro", ["B5", "E5", "A5", "F#5"], beats: 2, Q, x: 2), chords("Verse", ["B5", "E5", "A5", "F#5"], beats: 2, Q, x: 4),
                    chords("Chorus", ["E5", "F#5", "B5", "B5"], beats: 2, Q, x: 2), chords("Verse", ["B5", "E5", "A5", "F#5"], beats: 2, Q, x: 4),
                    chords("Chorus", ["E5", "F#5", "B5", "B5"], beats: 2, Q, x: 2),
                 ]),
            song("hardest-button-to-button", "The Hardest Button to Button", "The White Stripes", bpm: 128, key: "B", difficulty: 2,
                 confidence: .placeholder, [
                    chords("Intro", ["B5", "B5", "G5", "A5"], H, x: 2), chords("Verse", ["B5", "B5", "G5", "A5"], Q, x: 2),
                    chords("Chorus", ["E5", "G5", "A5", "B5"], D8, x: 2), chords("Verse", ["B5", "B5", "G5", "A5"], Q, x: 2),
                    chords("Chorus", ["E5", "G5", "A5", "B5"], D8, x: 2),
                 ]),
        ]
    }
}
