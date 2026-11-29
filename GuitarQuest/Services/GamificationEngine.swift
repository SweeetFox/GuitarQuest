import Foundation

// MARK: - Hit rating

enum HitRating: String, CaseIterable, Codable, Sendable {
    case perfect, good, almost, wrongChord, miss

    /// Points before the combo multiplier.
    var basePoints: Int {
        switch self {
        case .perfect:    100
        case .good:       60
        case .almost:     20
        case .wrongChord: 0
        case .miss:       0
        }
    }

    /// Weight toward the accuracy percentage.
    var accuracyWeight: Double {
        switch self {
        case .perfect:    1.0
        case .good:       0.75
        case .almost:     0.25
        case .wrongChord: 0
        case .miss:       0
        }
    }

    var breaksCombo: Bool { self == .almost || self == .wrongChord || self == .miss }
    var titleKey: String { "rating.\(rawValue)" }
}

/// Timing tolerances (seconds). Spec: PERFECT ±80 ms, GOOD ±180 ms.
enum TimingWindow {
    static let perfect: TimeInterval = 0.080
    static let good: TimeInterval = 0.180
    /// Beyond this a strum isn't matched to the target at all (counts as a miss when the target expires).
    static let almost: TimeInterval = 0.300
}

enum HitGrader {
    /// - Parameters:
    ///   - timingError: detected onset time − target time (seconds, signed).
    ///   - chordMatched: chromagram matched the expected chord.
    static func rate(timingError: TimeInterval, chordMatched: Bool) -> HitRating {
        let error = abs(timingError)
        guard error <= TimingWindow.almost else { return .miss }
        guard chordMatched else { return .wrongChord }
        if error <= TimingWindow.perfect { return .perfect }
        if error <= TimingWindow.good { return .good }
        return .almost
    }
}

// MARK: - Combo & session scoring

struct ComboTracker: Sendable {
    private(set) var combo = 0
    private(set) var maxCombo = 0

    /// x1 → x2 at 10, x3 at 20, x4 at 30+ consecutive hits.
    var multiplier: Int { min(4, combo / 10 + 1) }

    /// Registers a hit and returns the points awarded (base × multiplier).
    mutating func register(_ rating: HitRating) -> Int {
        if rating.breaksCombo {
            combo = 0
            return rating.basePoints
        }
        combo += 1
        maxCombo = max(maxCombo, combo)
        return rating.basePoints * multiplier
    }

    mutating func reset() { combo = 0; maxCombo = 0 }
}

struct SessionScore: Sendable {
    private(set) var counts: [HitRating: Int] = [:]
    private(set) var points = 0
    private(set) var combo = ComboTracker()

    @discardableResult
    mutating func record(_ rating: HitRating) -> Int {
        counts[rating, default: 0] += 1
        let awarded = combo.register(rating)
        points += awarded
        return awarded
    }

    var totalJudged: Int { counts.values.reduce(0, +) }

    var accuracy: Double {
        guard totalJudged > 0 else { return 0 }
        let weighted = counts.reduce(0.0) { $0 + $1.key.accuracyWeight * Double($1.value) }
        return weighted / Double(totalJudged)
    }

    var stars: Int { StarRating.stars(for: accuracy) }

    /// Profile XP = points (spec: PERFECT = +100 XP), scaled by tempo so 50 % speed earns half.
    func xpEarned(tempoRate: Double) -> Int { Int((Double(points) * tempoRate).rounded()) }

    func count(_ rating: HitRating) -> Int { counts[rating, default: 0] }
}

enum StarRating {
    static func stars(for accuracy: Double) -> Int {
        switch accuracy {
        case 0.95...: 3
        case 0.80..<0.95: 2
        case 0.60..<0.80: 1
        default: 0
        }
    }
}

// MARK: - Path progression

enum LessonState: Sendable {
    case locked, current, completed
}

enum ProgressionRules {
    /// Linear unlock: everything before the first incomplete lesson is done, that one is `current`, the rest are locked.
    static func states(units: [LessonUnit], completed: Set<String>) -> [String: LessonState] {
        var result: [String: LessonState] = [:]
        var foundCurrent = false
        for unit in units.sorted(by: { $0.number < $1.number }) {
            for lesson in unit.sortedLessons {
                if completed.contains(lesson.id) {
                    result[lesson.id] = .completed
                } else if !foundCurrent {
                    result[lesson.id] = .current
                    foundCurrent = true
                } else {
                    result[lesson.id] = .locked
                }
            }
        }
        return result
    }
}
