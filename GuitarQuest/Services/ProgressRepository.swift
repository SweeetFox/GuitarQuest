import Foundation
import SwiftData

/// Fetch-or-create access to the single `UserProgress` row.
@MainActor
enum ProgressRepository {
    static func current(in context: ModelContext) -> UserProgress {
        var descriptor = FetchDescriptor<UserProgress>(sortBy: [SortDescriptor(\.createdAt)])
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let progress = UserProgress()
        context.insert(progress)
        try? context.save()
        return progress
    }

    static func recordScore(_ session: SessionScore, for song: Song, tempoRate: Double, in context: ModelContext) -> SongScore {
        let xp = session.xpEarned(tempoRate: tempoRate)
        let score = SongScore(score: session.points,
                              accuracy: session.accuracy,
                              maxCombo: session.combo.maxCombo,
                              stars: session.stars,
                              xpEarned: xp,
                              perfectCount: session.count(.perfect),
                              goodCount: session.count(.good),
                              almostCount: session.count(.almost),
                              missCount: session.count(.miss) + session.count(.wrongChord),
                              tempoRate: tempoRate,
                              song: song)
        context.insert(score)
        current(in: context).addXP(xp)
        try? context.save()
        return score
    }
}
