import XCTest
@testable import GuitarQuest

/// Pre-lesson sound check: which strings are checked, how plucks are judged, and the calibration it saves.
@MainActor
final class SoundCheckTests: XCTestCase {
    private let sampleRate = 48_000.0

    private func chart(notes: [NoteEvent] = [], chords: [ChordEvent] = []) -> SongChart {
        SongChart(song: Song(id: "t", title: "T", artist: "A", bpm: 60, keySignature: "", difficulty: 1,
                             chordEvents: chords, noteEvents: notes))
    }

    private func strum(peak: Float, pitch: Double?, below: Double? = nil) -> DetectedStrum {
        DetectedStrum(hostSeconds: 0, chroma: [Float](repeating: 0.5, count: 12), peak: peak, pitch: pitch,
                      clearsChordGate: false, pitchOctaveBelow: below)
    }

    // MARK: Which strings

    func testOnlyTheStringsTheLessonUsesAreChecked() {
        let drill = chart(notes: [NoteEvent(beat: 0, durationBeats: 3, string: 0, fret: 0),
                                  NoteEvent(beat: 3, durationBeats: 3, string: 1, fret: 0),
                                  NoteEvent(beat: 6, durationBeats: 3, string: 0, fret: 0)])
        XCTAssertEqual(SoundCheck.requiredStrings(for: drill), [0, 1], "low E and A only")

        let riff = chart(notes: [NoteEvent(beat: 0, durationBeats: 1, string: 1, fret: 7),
                                 NoteEvent(beat: 1, durationBeats: 1, string: 1, fret: 3)])
        XCTAssertEqual(SoundCheck.requiredStrings(for: riff), [1])

        let c = chart(chords: [ChordEvent(beat: 0, durationBeats: 4, chordID: "C",
                                          strums: StrumPatterns.quarterDowns, palmMuted: false)])
        XCTAssertEqual(SoundCheck.requiredStrings(for: c), [1, 2, 3, 4, 5], "C doesn't use the low E")

        let check = SoundCheck(chart: drill)
        XCTAssertEqual(check.items.map(\.midi), [40, 45], "open E2 and A2 in standard tuning")
        XCTAssertEqual(check.activeString, 0)
    }

    // MARK: Plucks

    func testPlucksVerifyTheRightStringsAndRejectWrongOnes() {
        let check = SoundCheck(strings: [0, 1], tuning: .standard)

        check.handle(strum(peak: 0.004, pitch: nil), gain: 2)
        XCTAssertEqual(check.items[0].status, .unclear)

        check.handle(strum(peak: 0.004, pitch: 329.63), gain: 2)          // high e instead of low E
        XCTAssertEqual(check.items[0].status, .wrongNote("E4"))

        check.handle(strum(peak: 0.004, pitch: 82.5), gain: 2)
        XCTAssertEqual(check.items[0].status, .verified)
        XCTAssertEqual(check.items[0].cents ?? 99, 2, accuracy: 3)
        XCTAssertEqual(check.items[0].peakRaw ?? 0, 0.002, accuracy: 1e-6, "peak stored pre-gain")
        XCTAssertEqual(check.activeString, 1)

        // Re-plucking the low E is not a wrong note for the A row.
        check.handle(strum(peak: 0.004, pitch: 82.4), gain: 2)
        XCTAssertEqual(check.items[1].status, .waiting)

        // Low E heard an octave up with evidence of the real fundamental still counts (and isn't the A).
        let octave = SoundCheck(strings: [0], tuning: .standard)
        octave.handle(strum(peak: 0.003, pitch: 164.8, below: 82.4), gain: 1)
        XCTAssertEqual(octave.items[0].status, .verified)

        // A, ~35 cents flat: heard and gradeable, but flagged to tune.
        check.handle(strum(peak: 0.003, pitch: 107.8), gain: 2)          // 110 Hz × 2^(−35/1200)
        XCTAssertEqual(check.items[1].status, .verifiedOutOfTune)
        XCTAssertTrue(check.allVerified)
        XCTAssertEqual(check.verifiedCount, 2)
    }

    func testAnyUnverifiedStringMayBePluckedFirst() {
        let check = SoundCheck(strings: [0, 1], tuning: .standard)
        check.handle(strum(peak: 0.004, pitch: 110), gain: 1)              // the A, before the highlighted low E
        XCTAssertEqual(check.items[1].status, .verified)
        XCTAssertEqual(check.items[0].status, .waiting)
        XCTAssertEqual(check.activeString, 0)
    }

    // MARK: Calibration

    func testCalibrationFloorFollowsTheQuietestPluckWithinLimits() throws {
        let base = MicCalibration.defaultNoteFloorRaw
        let normal = try XCTUnwrap(MicCalibration.make(noiseRaw: 0.000_05, pluckPeaksRaw: [0.004, 0.002]))
        XCTAssertEqual(normal.weakestPluckRaw, 0.002)
        XCTAssertEqual(normal.noteFloorRaw, min(base * 3, max(base * 0.25, 0.002 * 0.3)), accuracy: 1e-7)
        XCTAssertFalse(normal.isMarginal)
        XCTAssertLessThanOrEqual(normal.chordFloorRaw, MicCalibration.defaultChordFloorRaw * 1.5 + 1e-7)
        XCTAssertGreaterThanOrEqual(normal.chordFloorRaw, MicCalibration.defaultChordFloorRaw * 0.5 - 1e-7)

        // Noisy room: the floor stays well above the noise, capped at 3× the built-in floor, and is flagged.
        let noisy = try XCTUnwrap(MicCalibration.make(noiseRaw: 0.000_5, pluckPeaksRaw: [0.001]))
        XCTAssertEqual(noisy.noteFloorRaw, base * 3, accuracy: 1e-7)
        XCTAssertTrue(noisy.isMarginal)

        // Very quiet but clean: more sensitive than built-in, never below ¼×.
        let quiet = try XCTUnwrap(MicCalibration.make(noiseRaw: 0.000_001, pluckPeaksRaw: [0.000_2]))
        XCTAssertEqual(quiet.noteFloorRaw, base * 0.25, accuracy: 1e-7)

        XCTAssertNil(MicCalibration.make(noiseRaw: 0.000_1, pluckPeaksRaw: []))
    }

    func testCalibrationIsStoredPerAudioPath() throws {
        let suite = "SoundCheckTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = MicCalibrationStore(defaults: defaults)
        let saved = try XCTUnwrap(MicCalibration.make(noiseRaw: 0.000_05, pluckPeaksRaw: [0.003],
                                                      date: Date(timeIntervalSince1970: 1_800_000_000)))
        store.save(saved, for: .speakerWithEchoCancellation)
        XCTAssertEqual(store.load(.speakerWithEchoCancellation), saved)
        XCTAssertNil(store.load(.headphones), "headphone levels are different and need their own check")
        store.reset(.speakerWithEchoCancellation)
        XCTAssertNil(store.load(.speakerWithEchoCancellation))
    }

    // MARK: Detector floors

    func testDetectorUsesMeasuringCalibratedOrBuiltInFloors() {
        let detector = StrumDetector(sampleRate: sampleRate)
        XCTAssertEqual(detector.floors(gain: 2).note, StrumDetector.singleNoteMinimumPeak)
        detector.calibratedFloors = (note: 0.001, chord: 0.002)
        XCTAssertEqual(detector.floors(gain: 2).note, 0.002, accuracy: 1e-7, "calibration is raw × gain")
        XCTAssertEqual(detector.floors(gain: 2).chord, 0.004, accuracy: 1e-7)
        detector.isMeasuring = true
        XCTAssertEqual(detector.floors(gain: 2).note, StrumDetector.soundCheckMinimumPeak)
    }

    func testACalibratedFloorIsActuallyApplied() {
        // An open A at modest single-string level, over light room noise.
        let total = Int(2 * sampleRate)
        var signal = (0..<total).map { _ in Float.random(in: -0.000_3...0.000_3) }
        let start = Int(1.0 * sampleRate)
        for n in 0..<Int(0.9 * sampleRate) {
            let t = Double(n) / sampleRate
            var value = 0.0
            for h in 1...8 { value += sin(2 * .pi * 110 * Double(h) * t) / Double(h) * exp(-t * (1.2 + 0.5 * Double(h))) }
            signal[start + n] += Float(0.003 * value)
        }
        func count(_ detector: StrumDetector) -> Int {
            stride(from: 0, to: total, by: 1024).reduce(0) { sum, offset in
                sum + detector.process(samples: Array(signal[offset..<min(total, offset + 1024)]), hostTime: 0).count
            }
        }
        XCTAssertEqual(count(StrumDetector(sampleRate: sampleRate)), 1, "built-in floor hears it")
        let strict = StrumDetector(sampleRate: sampleRate)
        strict.calibratedFloors = (note: 0.01, chord: 0.02)                 // calibrated for a much louder guitar
        XCTAssertEqual(count(strict), 0, "a floor above this pluck rejects it")
    }
}
