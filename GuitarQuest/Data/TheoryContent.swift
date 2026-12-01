import Foundation

/// Small drawings that can accompany a text card.
enum TheoryIllustration: String, Hashable, CaseIterable {
    /// The six strings, thickest (6th, low E) to thinnest (1st, high e).
    case strings
    /// Fret numbers along the neck and where to press.
    case frets
    /// A note block falling onto the strike line.
    case strikeLine
    /// The 1 · 2 · 3 · 4 count-in dots.
    case countIn
}

/// Card-based content for theory lessons and the short guide cards shown before drills.
struct TheoryPage: Hashable {
    let systemImage: String
    let textKey: String
    var showsTabExample = false
    var illustration: TheoryIllustration? = nil
}

struct TheoryQuiz {
    let questionKey: String
    /// Index 0 is the correct answer. The view shuffles the order.
    let answerKeys: [String]
}

enum TheoryContent {
    static func pages(for lessonID: String) -> [TheoryPage] {
        switch lessonID {
        case "u1.hold":
            return [
                TheoryPage(systemImage: "figure.seated.side", textKey: "theory.u1.hold.1"),
                TheoryPage(systemImage: "hand.raised.fill", textKey: "theory.u1.hold.2"),
                TheoryPage(systemImage: "hand.point.up.left.fill", textKey: "theory.u1.hold.3"),
            ]
        case "u0.screen":
            return [
                TheoryPage(systemImage: "guitars.fill", textKey: "theory.u0.screen.1", illustration: .strings),
                TheoryPage(systemImage: "number", textKey: "theory.u0.screen.2", illustration: .frets),
                TheoryPage(systemImage: "arrow.down.to.line", textKey: "theory.u0.screen.3", illustration: .strikeLine),
                TheoryPage(systemImage: "metronome.fill", textKey: "theory.u0.screen.4", illustration: .countIn),
            ]
        case "u1.tabs":
            return [
                TheoryPage(systemImage: "line.3.horizontal", textKey: "theory.u1.tabs.1"),
                TheoryPage(systemImage: "number", textKey: "theory.u1.tabs.2"),
                TheoryPage(systemImage: "music.note.list", textKey: "theory.u1.tabs.3", showsTabExample: true),
            ]
        default:
            return []
        }
    }

    static func quiz(for lessonID: String) -> TheoryQuiz? {
        switch lessonID {
        case "u1.hold":
            return TheoryQuiz(questionKey: "theory.u1.hold.q",
                              answerKeys: ["theory.u1.hold.a1", "theory.u1.hold.a2", "theory.u1.hold.a3"])
        case "u0.screen":
            return TheoryQuiz(questionKey: "theory.u0.screen.q",
                              answerKeys: ["theory.u0.screen.a1", "theory.u0.screen.a2", "theory.u0.screen.a3"])
        case "u1.tabs":
            return TheoryQuiz(questionKey: "theory.u1.tabs.q",
                              answerKeys: ["theory.u1.tabs.a1", "theory.u1.tabs.a2", "theory.u1.tabs.a3"])
        default:
            return nil
        }
    }

    /// Short, skippable text guide shown on a drill's intro sheet, before START.
    static func guide(for lessonID: String) -> [TheoryPage] {
        switch lessonID {
        case "u0.beatOne":
            return [
                TheoryPage(systemImage: "hand.point.down.fill", textKey: "guide.u0.beatOne.1", illustration: .strings),
                TheoryPage(systemImage: "metronome.fill", textKey: "guide.u0.beatOne.2", illustration: .countIn),
            ]
        case "u0.twoStrings":
            return [
                TheoryPage(systemImage: "arrow.down", textKey: "guide.u0.twoStrings.1", illustration: .strings),
                TheoryPage(systemImage: "eye.fill", textKey: "guide.u0.twoStrings.2"),
            ]
        case "u0.firstFret":
            return [
                TheoryPage(systemImage: "hand.point.up.left.fill", textKey: "guide.u0.firstFret.1", illustration: .frets),
                TheoryPage(systemImage: "speaker.wave.2.fill", textKey: "guide.u0.firstFret.2"),
                TheoryPage(systemImage: "music.note.list", textKey: "guide.u0.firstFret.3"),
            ]
        case "u0.riffPrep":
            return [
                TheoryPage(systemImage: "music.note", textKey: "guide.u0.riffPrep.1"),
                TheoryPage(systemImage: "tortoise.fill", textKey: "guide.u0.riffPrep.2"),
            ]
        case "u1.timing":
            return [TheoryPage(systemImage: "metronome.fill", textKey: "guide.u1.timing.1")]
        case "u1.firstRiff":
            return [TheoryPage(systemImage: "tortoise.fill", textKey: "guide.u1.firstRiff.1")]
        default:
            return []
        }
    }

    /// Every lesson ID that has text content (for tests).
    static let lessonsWithText = ["u1.hold", "u0.screen", "u1.tabs", "u0.beatOne", "u0.twoStrings",
                                  "u0.firstFret", "u0.riffPrep", "u1.timing", "u1.firstRiff"]
}
