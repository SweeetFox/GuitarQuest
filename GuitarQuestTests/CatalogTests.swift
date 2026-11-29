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
}
