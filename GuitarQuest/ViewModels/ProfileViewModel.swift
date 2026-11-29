import Foundation
import Observation

/// Derives display-ready stats for the Profile screen from SwiftData models.
@MainActor
@Observable
final class ProfileViewModel {
    struct HighScoreRow: Identifiable {
        let id: String        // song id
        let title: String
        let artist: String
        let score: Int
        let stars: Int
        let accuracy: Double
        let tempoRate: Double
    }

    private(set) var highScores: [HighScoreRow] = []
    private(set) var masteredChords: [ChordShape] = []

    func update(progress: UserProgress?, songs: [Song]) {
        masteredChords = (progress?.masteredChordIDs ?? []).compactMap(ChordLibrary.shape(for:))
        highScores = songs
            .compactMap { song -> HighScoreRow? in
                guard let best = song.bestScore else { return nil }
                return HighScoreRow(id: song.id, title: song.title, artist: song.artist, score: best.score,
                                    stars: best.stars, accuracy: best.accuracy, tempoRate: best.tempoRate)
            }
            .sorted { $0.score > $1.score }
    }
}
