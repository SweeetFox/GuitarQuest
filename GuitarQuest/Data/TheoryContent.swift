import Foundation

/// Card-based content for theory lessons ("Holding the Guitar", "Reading Tabs").
struct TheoryPage: Hashable {
    let systemImage: String
    let textKey: String
    var showsTabExample = false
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
        case "u1.tabs":
            return TheoryQuiz(questionKey: "theory.u1.tabs.q",
                              answerKeys: ["theory.u1.tabs.a1", "theory.u1.tabs.a2", "theory.u1.tabs.a3"])
        default:
            return nil
        }
    }
}
