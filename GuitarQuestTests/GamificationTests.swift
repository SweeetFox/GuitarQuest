import XCTest
@testable import GuitarQuest

final class GamificationTests: XCTestCase {
    func testHitWindows() {
        XCTAssertEqual(HitGrader.rate(timingError: 0.05, chordMatched: true), .perfect)
        XCTAssertEqual(HitGrader.rate(timingError: -0.08, chordMatched: true), .perfect)
        XCTAssertEqual(HitGrader.rate(timingError: 0.15, chordMatched: true), .good)
        XCTAssertEqual(HitGrader.rate(timingError: -0.25, chordMatched: true), .almost)
        XCTAssertEqual(HitGrader.rate(timingError: 0.02, chordMatched: false), .wrongChord)
        XCTAssertEqual(HitGrader.rate(timingError: 0.5, chordMatched: true), .miss)
    }

    func testComboMultiplier() {
        var combo = ComboTracker()
        for _ in 0..<10 { _ = combo.register(.perfect) }
        XCTAssertEqual(combo.multiplier, 2)
        XCTAssertEqual(combo.register(.perfect), 200)
        _ = combo.register(.miss)
        XCTAssertEqual(combo.combo, 0)
        XCTAssertEqual(combo.maxCombo, 11)
    }

    func testAccuracyAndStars() {
        var session = SessionScore()
        for _ in 0..<19 { session.record(.perfect) }
        session.record(.good)
        XCTAssertEqual(session.accuracy, (19 + 0.75) / 20, accuracy: 0.0001)
        XCTAssertEqual(session.stars, 3)
    }

    @MainActor
    func testStreak() {
        let calendar = Calendar(identifier: .gregorian)
        let day1 = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 20))!
        let progress = UserProgress()
        progress.addXP(10, now: day1, calendar: calendar)
        progress.addXP(10, now: day1.addingTimeInterval(3600), calendar: calendar)
        XCTAssertEqual(progress.currentStreak, 1)
        progress.addXP(10, now: day1.addingTimeInterval(86_400), calendar: calendar)
        XCTAssertEqual(progress.currentStreak, 2)
        progress.refresh(now: day1.addingTimeInterval(86_400 * 3), calendar: calendar)
        XCTAssertEqual(progress.currentStreak, 0)
        XCTAssertEqual(progress.longestStreak, 2)
    }

    func testChordTemplates() {
        let am = ChordLibrary.shape(for: "Am")!
        XCTAssertEqual(am.chordTones, [.a, .c, .e])
        let soundingPitchClasses = Set(am.midiNotes().compactMap { $0 }.map(MIDINote.pitchClass(of:)))
        XCTAssertEqual(soundingPitchClasses, am.chordTones, "Voicing must only contain chord tones")
    }

    func testAllVoicingsMatchTheirChordTones() {
        for shape in ChordLibrary.all {
            let sounding = Set(shape.midiNotes().compactMap { $0 }.map(MIDINote.pitchClass(of:)))
            XCTAssertTrue(sounding.isSubset(of: shape.chordTones), "\(shape.id) has non-chord tones: \(sounding)")
        }
    }
}
