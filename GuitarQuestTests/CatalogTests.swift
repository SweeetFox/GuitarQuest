import XCTest
@testable import GuitarQuest

final class CatalogTests: XCTestCase {
    func testEveryCatalogChordHasAValidVoicing() {
        for song in SongCatalog.makeSongs() {
            for id in song.uniqueChordIDs {
                guard let shape = ChordLibrary.shape(for: id) else {
                    XCTFail("\(song.title): chord \(id) has no voicing")
                    continue
                }
                let sounding = Set(shape.midiNotes().compactMap { $0 }.map(MIDINote.pitchClass(of:)))
                XCTAssertTrue(sounding.isSubset(of: shape.chordTones), "\(song.title): \(id) contains non-chord tones")
            }
        }
    }

    func testCatalogSongsAreWellFormed() {
        let songs = SongCatalog.makeSongs()
        XCTAssertEqual(Set(songs.map(\.id)).count, songs.count, "duplicate song ids")
        for song in songs {
            XCTAssertNotNil(SongCatalog.confidence(of: song), "\(song.title) has no confidence label")
            XCTAssertTrue(song.chordEvents.isEmpty || song.noteEvents.isEmpty, "\(song.title) mixes chords and riff notes")
            XCTAssertGreaterThan(song.totalStrumTargets, 8, song.title)
            XCTAssertTrue(Tuning.all.contains(song.tuning), "\(song.title) tuning missing from tuner presets")
            for note in song.noteEvents {
                XCTAssertTrue((0...5).contains(note.string) && (0...22).contains(note.fret), "\(song.title) bad note")
            }
        }
    }

    func testEveryCheckpointPointsToACatalogSong() {
        let ids = Set(SongCatalog.makeSongs().map(\.id))
        for unit in Curriculum.units {
            for lesson in unit.lessons where lesson.kind == .songCheckpoint {
                XCTAssertTrue(ids.contains(lesson.songID ?? ""), "missing song for \(lesson.id)")
            }
        }
    }

    // MARK: Curriculum

    private static let beginnerLessons = ["u0.screen", "u0.beatOne", "u0.twoStrings", "u0.firstFret", "u0.riffPrep"]

    private func lesson(_ item: Curriculum.LessonBlueprint, order: Int = 0) -> Lesson {
        Lesson(id: item.id, order: order, titleKey: item.titleKey, kind: item.kind, xpReward: item.xp,
               chordIDs: item.chords, songID: item.songID)
    }

    private func blueprint(_ id: String) -> Curriculum.LessonBlueprint? {
        Curriculum.units.flatMap(\.lessons).first { $0.id == id }
    }

    func testLessonIDsAreUniqueAndUnitsAreOrdered() {
        let ids = Curriculum.units.flatMap { $0.lessons.map(\.id) }
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate lesson ids")
        let numbers = Curriculum.units.map(\.number)
        XCTAssertEqual(numbers, numbers.sorted())
        XCTAssertEqual(Set(numbers).count, numbers.count, "duplicate unit numbers")
    }

    func testAbsoluteBeginnerStepsComeBeforeTheFirstRiff() throws {
        let ordered = Curriculum.units.sorted { $0.number < $1.number }.flatMap { $0.lessons.map(\.id) }
        let firstRiff = try XCTUnwrap(ordered.firstIndex(of: "u1.firstRiff"))
        let unitZero = try XCTUnwrap(Curriculum.units.first { $0.number == 0 })
        XCTAssertEqual(unitZero.lessons.first?.id, "u1.hold", "holding the guitar comes first")
        var previous = -1
        for id in Self.beginnerLessons {
            let index = try XCTUnwrap(ordered.firstIndex(of: id), "\(id) missing from the curriculum")
            XCTAssertGreaterThan(index, previous, "\(id) is out of order")
            XCTAssertLessThan(index, firstRiff, "\(id) must come before Your First Riff")
            XCTAssertTrue(unitZero.lessons.contains { $0.id == id }, "\(id) should be in Unit 0")
            previous = index
        }
    }

    func testTheoryLessonsAndBeginnerDrillsHaveTextGuides() {
        for item in Curriculum.units.flatMap(\.lessons) where item.kind == .theory {
            XCTAssertFalse(TheoryContent.pages(for: item.id).isEmpty, "\(item.id) has no cards")
            XCTAssertNotNil(TheoryContent.quiz(for: item.id), "\(item.id) has no quiz")
        }
        let screen = TheoryContent.pages(for: "u0.screen")
        XCTAssertEqual(Set(screen.compactMap(\.illustration)), [.strings, .frets, .strikeLine, .countIn])
        for id in Self.beginnerLessons.dropFirst() + ["u1.timing", "u1.firstRiff"] {
            XCTAssertFalse(TheoryContent.guide(for: id).isEmpty, "\(id) has no guide cards")
        }
    }

    @MainActor
    func testEveryPlayableLessonBuildsAValidPracticeChart() {
        let catalog = SongCatalog.makeSongs()
        for unit in Curriculum.units {
            for (order, item) in unit.lessons.enumerated() where item.kind != .theory {
                guard let song = PracticeChartFactory.song(for: lesson(item, order: order), catalog: catalog) else {
                    XCTFail("no playable chart for \(item.id)")
                    continue
                }
                XCTAssertGreaterThanOrEqual(song.totalStrumTargets, 4, item.id)
                XCTAssertTrue(song.chordEvents.isEmpty || song.noteEvents.isEmpty, "\(item.id) mixes chords and notes")
                for note in song.noteEvents {
                    XCTAssertTrue((0...5).contains(note.string) && (0...22).contains(note.fret), "\(item.id) bad note")
                }
                for id in song.uniqueChordIDs {
                    XCTAssertNotNil(ChordLibrary.shape(for: id), "\(item.id): no voicing for \(id)")
                }
                // A 4-beat count-in before the first note.
                XCTAssertGreaterThanOrEqual(song.leadInBeats, 4, item.id)
            }
        }
    }

    @MainActor
    func testBeginnerDrillsAreSlowAndMatchTheirDescriptions() throws {
        let catalog = SongCatalog.makeSongs()
        func chart(_ id: String) throws -> Song {
            let item = try XCTUnwrap(blueprint(id), id)
            return try XCTUnwrap(PracticeChartFactory.song(for: lesson(item), catalog: catalog), id)
        }

        for id in Self.beginnerLessons.dropFirst() {
            let song = try chart(id)
            XCTAssertTrue((55...65).contains(song.bpm), "\(id) is \(song.bpm) BPM")
            XCTAssertTrue(song.chordEvents.isEmpty, "\(id) should be single notes")
        }

        // Lesson 2: open low E on beat 1 only.
        let beatOne = try chart("u0.beatOne").noteEvents
        XCTAssertTrue(beatOne.allSatisfy { $0.string == 0 && $0.fret == 0 })
        XCTAssertTrue(beatOne.allSatisfy { $0.beat.truncatingRemainder(dividingBy: 4) == 0 }, "only on beat 1")

        // Lesson 3: alternating open low E and open A, two beats of rest between plucks.
        let twoStrings = try chart("u0.twoStrings").noteEvents.sorted { $0.beat < $1.beat }
        XCTAssertEqual(Set(twoStrings.map(\.string)), [0, 1])
        XCTAssertTrue(twoStrings.allSatisfy { $0.fret == 0 })
        for (a, b) in zip(twoStrings, twoStrings.dropFirst()) {
            XCTAssertNotEqual(a.string, b.string, "strings should alternate")
            XCTAssertEqual(b.beat - a.beat, 3, accuracy: 0.001, "pluck + two beats of rest")
        }

        // Lesson 4: A string, open → 2nd fret → 3rd fret.
        let firstFret = try chart("u0.firstFret").noteEvents.sorted { $0.beat < $1.beat }
        XCTAssertTrue(firstFret.allSatisfy { $0.string == 1 })
        XCTAssertEqual(Array(firstFret.prefix(3).map(\.fret)), [0, 2, 3])

        // Lesson 5: a 3-note riff at 65 BPM.
        let prep = try chart("u0.riffPrep")
        XCTAssertEqual(prep.bpm, 65)
        XCTAssertEqual(Set(prep.noteEvents.map(\.fret)).count, 3)

        // "Your first riff" got slower (was 96 BPM).
        let firstRiff = try chart("u1.firstRiff")
        XCTAssertLessThanOrEqual(firstRiff.bpm, 80)
    }

    func testBeginnerTextExistsInEnglishAndRussian() throws {
        var keys = ["player.getReady", "player.pluckNow", "player.strumNow", "player.next", "note.open", "note.fret %lld",
                    "string.low %@", "string.high %@", "intro.guide", "intro.guideSkip",
                    "illus.thickest", "illus.thinnest", "illus.open", "illus.pressHere", "illus.strikeLine"]
        keys += (1...6).map { "string.ordinal.\($0)" }
        keys += SpeedPreset.all.map(\.titleKey)
        for unit in Curriculum.units {
            keys += [unit.titleKey, unit.subtitleKey]
            keys += unit.lessons.filter { $0.kind != .songCheckpoint }.map(\.titleKey)
        }
        for id in TheoryContent.lessonsWithText {
            keys += TheoryContent.pages(for: id).map(\.textKey)
            keys += TheoryContent.guide(for: id).map(\.textKey)
            if let quiz = TheoryContent.quiz(for: id) { keys += [quiz.questionKey] + quiz.answerKeys }
        }

        for language in ["en", "ru"] {
            guard let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else {
                throw XCTSkip("\(language).lproj is not in the app bundle")
            }
            for key in Set(keys) {
                let value = bundle.localizedString(forKey: key, value: "\u{1}missing", table: nil)
                XCTAssertNotEqual(value, "\u{1}missing", "\(language): missing \(key)")
            }
        }
    }
}
