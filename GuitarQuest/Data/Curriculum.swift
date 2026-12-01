import Foundation

/// Static blueprint of the learning path. Seeded into SwiftData once (see `SeedDataService`).
enum Curriculum {
    struct LessonBlueprint {
        let id: String
        let titleKey: String
        let kind: LessonKind
        var xp: Int = 20
        var chords: [String] = []
        var songID: String? = nil
    }

    struct UnitBlueprint {
        let number: Int
        let theme: UnitTheme
        let lessons: [LessonBlueprint]
        var titleKey: String { "unit\(number).title" }
        var subtitleKey: String { "unit\(number).subtitle" }
    }

    private static func checkpoint(_ songID: String) -> LessonBlueprint {
        LessonBlueprint(id: "checkpoint.\(songID)", titleKey: "common.checkpoint", kind: .songCheckpoint, xp: 50, songID: songID)
    }

    /// Absolute-beginner drills: tempo (BPM) of each generated practice chart. Kept slow on purpose (55–65).
    static let beginnerDrillBPM: [String: Double] = [
        "u0.beatOne": 60, "u0.twoStrings": 60, "u0.firstFret": 60, "u0.riffPrep": 65,
    ]

    static let units: [UnitBlueprint] = [
        // Absolute Beginner: tiny steps, each with a short text guide, before the first real riff.
        // "u1.hold" moved here from Unit 1 (holding the guitar comes first); `SeedDataService` re-parents it.
        UnitBlueprint(number: 0, theme: .gold, lessons: [
            .init(id: "u1.hold",       titleKey: "lesson.u1.hold",       kind: .theory, xp: 10),
            .init(id: "u0.screen",     titleKey: "lesson.u0.screen",     kind: .theory, xp: 10),
            .init(id: "u0.beatOne",    titleKey: "lesson.u0.beatOne",    kind: .riff,   xp: 10),
            .init(id: "u0.twoStrings", titleKey: "lesson.u0.twoStrings", kind: .riff,   xp: 10),
            .init(id: "u0.firstFret",  titleKey: "lesson.u0.firstFret",  kind: .riff,   xp: 15),
            .init(id: "u0.riffPrep",   titleKey: "lesson.u0.riffPrep",   kind: .riff,   xp: 15),
        ]),
        UnitBlueprint(number: 1, theme: .green, lessons: [
            .init(id: "u1.tabs",      titleKey: "lesson.u1.tabs",      kind: .theory, xp: 10),
            .init(id: "u1.timing",    titleKey: "lesson.u1.timing",    kind: .riff),
            .init(id: "u1.firstRiff", titleKey: "lesson.u1.firstRiff", kind: .riff),
            checkpoint("seven-nation-army"),
            checkpoint("zvezda-po-imeni-solntse"),
            checkpoint("come-as-you-are"),
        ]),
        UnitBlueprint(number: 2, theme: .blue, lessons: [
            .init(id: "u2.em",      titleKey: "lesson.u2.em",      kind: .chordDrill,  chords: ["Em"]),
            .init(id: "u2.am",      titleKey: "lesson.u2.am",      kind: .chordDrill,  chords: ["Am"]),
            .init(id: "u2.strum",   titleKey: "lesson.u2.strum",   kind: .strumming,   chords: ["Em", "Am"]),
            .init(id: "u2.cg",      titleKey: "lesson.u2.cg",      kind: .chordDrill,  chords: ["C", "G"]),
            .init(id: "u2.d",       titleKey: "lesson.u2.d",       kind: .chordDrill,  chords: ["D"]),
            .init(id: "u2.changes", titleKey: "lesson.u2.changes", kind: .chordChange, chords: ["G", "C", "D", "Em"]),
            checkpoint("gruppa-krovi"),
            checkpoint("kofe-moy-drug"),
            checkpoint("about-a-girl"),
            checkpoint("karma-police"),
        ]),
        UnitBlueprint(number: 3, theme: .coral, lessons: [
            .init(id: "u3.e5",       titleKey: "lesson.u3.e5",       kind: .chordDrill,  chords: ["E5", "A5"]),
            .init(id: "u3.movable",  titleKey: "lesson.u3.movable",  kind: .chordChange, chords: ["F5", "Bb5", "G5", "C5"]),
            .init(id: "u3.palm",     titleKey: "lesson.u3.palm",     kind: .strumming,   chords: ["E5"]),
            .init(id: "u3.dynamics", titleKey: "lesson.u3.dynamics", kind: .strumming,   chords: ["A5", "E5"]),
            checkpoint("smells-like-teen-spirit"),
            checkpoint("where-is-my-mind"),
            checkpoint("non-stop"),
            checkpoint("polly"),
        ]),
        UnitBlueprint(number: 4, theme: .purple, lessons: [
            .init(id: "u4.f",     titleKey: "lesson.u4.f",     kind: .chordDrill,  xp: 30, chords: ["F"]),
            .init(id: "u4.bm",    titleKey: "lesson.u4.bm",    kind: .chordDrill,  xp: 30, chords: ["Bm"]),
            .init(id: "u4.arp",   titleKey: "lesson.u4.arp",   kind: .riff,        chords: ["Am", "C"]),
            .init(id: "u4.moody", titleKey: "lesson.u4.moody", kind: .chordChange, chords: ["B", "Cm"]),
            checkpoint("creep"),
            checkpoint("kak-na-voyne"),
            checkpoint("there-is-a-light"),
            checkpoint("change-in-the-house-of-flies"),
        ]),
    ]
}
