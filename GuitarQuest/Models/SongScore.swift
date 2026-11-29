import Foundation
import SwiftData

/// One completed play-through of a song (feeds the Scorecard and Profile high scores).
@Model
final class SongScore {
    var date: Date
    var score: Int
    /// 0…1
    var accuracy: Double
    var maxCombo: Int
    /// 0…3
    var stars: Int
    var xpEarned: Int
    var perfectCount: Int
    var goodCount: Int
    var almostCount: Int
    var missCount: Int
    /// Playback rate used (0.5 … 1.0) — scores at reduced tempo are shown with a badge.
    var tempoRate: Double

    var song: Song?

    init(date: Date = .now,
         score: Int,
         accuracy: Double,
         maxCombo: Int,
         stars: Int,
         xpEarned: Int,
         perfectCount: Int,
         goodCount: Int,
         almostCount: Int,
         missCount: Int,
         tempoRate: Double,
         song: Song? = nil) {
        self.date = date
        self.score = score
        self.accuracy = accuracy
        self.maxCombo = maxCombo
        self.stars = stars
        self.xpEarned = xpEarned
        self.perfectCount = perfectCount
        self.goodCount = goodCount
        self.almostCount = almostCount
        self.missCount = missCount
        self.tempoRate = tempoRate
        self.song = song
    }
}
