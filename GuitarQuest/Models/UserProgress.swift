import Foundation
import SwiftData

/// Singleton-style progress record (exactly one row; see `ProgressRepository`).
@Model
final class UserProgress {
    var xp: Int = 0
    var hearts: Int = 5
    var maxHearts: Int = 5
    /// When the oldest missing heart started regenerating.
    var heartRegenStartedAt: Date?

    var currentStreak: Int = 0
    var longestStreak: Int = 0
    var lastPracticeDay: Date?

    var dailyGoalXP: Int = 50
    var todayXP: Int = 0
    var todayXPDate: Date?

    var completedLessonIDs: [String] = []
    var masteredChordIDs: [String] = []
    var createdAt: Date = Date()

    init() {}

    static let heartRegenInterval: TimeInterval = 30 * 60
    static let xpPerLevel = 1_000
}

// MARK: - Domain logic (pure, unit-testable via injected `now`/`calendar`)

extension UserProgress {
    var level: Int { xp / Self.xpPerLevel + 1 }
    var levelProgress: Double { Double(xp % Self.xpPerLevel) / Double(Self.xpPerLevel) }
    var dailyGoalProgress: Double { min(1, Double(todayXP) / Double(max(dailyGoalXP, 1))) }
    var hasHearts: Bool { hearts > 0 }

    func isCompleted(_ lessonID: String) -> Bool { completedLessonIDs.contains(lessonID) }

    func addXP(_ amount: Int, now: Date = .now, calendar: Calendar = .current) {
        guard amount > 0 else { return }
        rollDailyCounters(now: now, calendar: calendar)
        xp += amount
        todayXP += amount
        registerPractice(now: now, calendar: calendar)
    }

    /// Extends the streak once per calendar day.
    func registerPractice(now: Date = .now, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        if let last = lastPracticeDay {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: today).day ?? 0
            switch days {
            case ..<1: return               // already counted today
            case 1:    currentStreak += 1
            default:   currentStreak = 1    // streak broken, restart
            }
        } else {
            currentStreak = 1
        }
        lastPracticeDay = now
        longestStreak = max(longestStreak, currentStreak)
    }

    /// Call on launch / foreground: zeroes a broken streak and regenerates hearts.
    func refresh(now: Date = .now, calendar: Calendar = .current) {
        rollDailyCounters(now: now, calendar: calendar)
        if let last = lastPracticeDay {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last),
                                               to: calendar.startOfDay(for: now)).day ?? 0
            if days > 1 { currentStreak = 0 }
        }
        regenerateHearts(now: now)
    }

    /// Returns `false` if the user is out of hearts after this loss.
    @discardableResult
    func loseHeart(now: Date = .now) -> Bool {
        guard hearts > 0 else { return false }
        if hearts == maxHearts { heartRegenStartedAt = now }
        hearts -= 1
        return hearts > 0
    }

    func regenerateHearts(now: Date = .now) {
        guard hearts < maxHearts, let start = heartRegenStartedAt else { return }
        let gained = Int(now.timeIntervalSince(start) / Self.heartRegenInterval)
        guard gained > 0 else { return }
        hearts = min(maxHearts, hearts + gained)
        heartRegenStartedAt = hearts == maxHearts ? nil : start.addingTimeInterval(Double(gained) * Self.heartRegenInterval)
    }

    func refillHearts() {
        hearts = maxHearts
        heartRegenStartedAt = nil
    }

    func complete(_ lesson: Lesson, bonusXP: Int = 0, now: Date = .now) {
        if !completedLessonIDs.contains(lesson.id) {
            completedLessonIDs.append(lesson.id)
        }
        for chord in lesson.chordIDs where !masteredChordIDs.contains(chord) {
            masteredChordIDs.append(chord)
        }
        addXP(lesson.xpReward + bonusXP, now: now)
    }

    private func rollDailyCounters(now: Date, calendar: Calendar) {
        if let date = todayXPDate, calendar.isDate(date, inSameDayAs: now) { return }
        todayXP = 0
        todayXPDate = now
    }
}
