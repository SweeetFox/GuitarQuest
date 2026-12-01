import Foundation
import SwiftData

/// Visual theme token for a unit. Mapped to colors in the Design System (keeps models UI-free).
enum UnitTheme: String, Codable, CaseIterable, Sendable {
    case green, blue, coral, purple, gold
}

enum LessonKind: String, Codable, CaseIterable, Sendable {
    case theory          // holding the guitar, reading tabs
    case riff            // single-note exercises
    case chordDrill      // learn one or two new shapes
    case chordChange     // switch between shapes on the beat
    case strumming       // rhythm patterns
    case songCheckpoint  // full song on the Chord Highway

    var systemImage: String {
        switch self {
        case .theory:         "book.fill"
        case .riff:           "music.note"
        case .chordDrill:     "hand.raised.fingers.spread.fill"
        case .chordChange:    "arrow.left.arrow.right"
        case .strumming:      "waveform"
        case .songCheckpoint: "trophy.fill"
        }
    }

    var titleKey: String { "lesson.kind.\(rawValue)" }
}

@Model
final class LessonUnit {
    @Attribute(.unique) var number: Int
    var titleKey: String
    var subtitleKey: String
    var themeRaw: String

    @Relationship(deleteRule: .cascade, inverse: \Lesson.unit)
    var lessons: [Lesson] = []

    init(number: Int, titleKey: String, subtitleKey: String, theme: UnitTheme) {
        self.number = number
        self.titleKey = titleKey
        self.subtitleKey = subtitleKey
        self.themeRaw = theme.rawValue
    }

    var theme: UnitTheme { UnitTheme(rawValue: themeRaw) ?? .green }
    var sortedLessons: [Lesson] { lessons.sorted { $0.order < $1.order } }
}

@Model
final class Lesson {
    @Attribute(.unique) var id: String
    var order: Int
    var titleKey: String
    var kindRaw: String
    var xpReward: Int
    /// Chords introduced/practiced — added to "mastered" on completion.
    var chordIDs: [String]
    /// For riff lessons and song checkpoints.
    var songID: String?

    var unit: LessonUnit?

    init(id: String, order: Int, titleKey: String, kind: LessonKind, xpReward: Int = 20,
         chordIDs: [String] = [], songID: String? = nil) {
        self.id = id
        self.order = order
        self.titleKey = titleKey
        self.kindRaw = kind.rawValue
        self.xpReward = xpReward
        self.chordIDs = chordIDs
        self.songID = songID
    }

    var kind: LessonKind { LessonKind(rawValue: kindRaw) ?? .theory }
    var isCheckpoint: Bool { kind == .songCheckpoint }
}
