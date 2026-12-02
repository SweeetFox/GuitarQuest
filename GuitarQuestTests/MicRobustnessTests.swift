import XCTest
@testable import GuitarQuest

/// Distance sensitivity (tuner) and false-hit rejection (strum grading through the speaker).
final class MicRobustnessTests: XCTestCase {
    private let sampleRate = 48_000.0

    private func tone(_ frequency: Double, count: Int, amplitude: Float) -> [Float] {
        (0..<count).map { n in
            let t = Double(n) / sampleRate
            var value = 0.0
            for h in 1...6 { value += sin(2 * .pi * frequency * Double(h) * t + 0.4 * Double(h)) / Double(h) }
            return Float(value) * amplitude / 2
        }
    }

    private func strum(_ chordID: String, count: Int, gain: Double = 1) -> [Float] {
        let shape = ChordLibrary.shape(for: chordID)!
        var out = [Float](repeating: 0, count: count)
        for midi in shape.midiNotes(in: .standard).compactMap({ $0 }) {
            let f = MIDINote.frequency(of: midi)
            for h in 1...8 {
                let amplitude = gain * 0.12 / Double(h)
                for n in 0..<count {
                    let t = Double(n) / sampleRate
                    out[n] += Float(amplitude * sin(2 * .pi * f * Double(h) * t) * exp(-t * (1.5 + Double(h))))
                }
            }
        }
        return out
    }

    private func noise(_ count: Int, amplitude: Float) -> [Float] {
        (0..<count).map { _ in Float.random(in: -amplitude...amplitude) }
    }

    /// Feeds `signal` in 1024-sample buffers, like the mic tap does.
    private func strums(in signal: [Float], detector: StrumDetector) -> Int {
        var count = 0
        var start = 0
        while start < signal.count {
            let end = min(signal.count, start + 1024)
            count += detector.process(samples: Array(signal[start..<end]), hostTime: 0).count
            start = end
        }
        return count
    }

    // MARK: Tuner

    func testYINFindsAQuietDistantStringAfterNormalisation() throws {
        let yin = YINPitchDetector(sampleRate: sampleRate)
        // ≈ −70 dBFS: what a guitar a metre away can look like. The old −50 dBFS gate dropped this.
        let quiet = tone(110, count: yin.frameSize, amplitude: 0.000_6)
        let estimate = try XCTUnwrap(yin.estimate(TunerEngine.peakNormalized(quiet)))
        XCTAssertLessThan(abs(1200 * log2(estimate.frequency / 110)), 1)
    }

    func testNoiseFloorFallsFastAndRisesSlowly() {
        var floor = NoiseFloorTracker(fallTime: 0.12, riseDBPerSecond: 3)
        for _ in 0..<100 { floor.update(0.001, duration: 0.01) }
        XCTAssertEqual(floor.value, 0.001, accuracy: 0.000_05)
        // A one-second note 30 dB louder lifts the floor by only ~3 dB.
        for _ in 0..<100 { floor.update(0.03, duration: 0.01) }
        XCTAssertLessThan(floor.value, 0.0015)
        // Back to silence: the floor follows within a fraction of a second.
        for _ in 0..<50 { floor.update(0.001, duration: 0.01) }
        XCTAssertLessThan(floor.value, 0.0011)
    }

    // MARK: Strum gating

    func testRealStrumIsDetected() {
        let total = Int(2 * sampleRate)
        var signal = noise(total, amplitude: 0.001)
        let start = Int(0.8 * sampleRate)
        let wave = strum("G", count: Int(0.6 * sampleRate))
        for i in wave.indices where start + i < total { signal[start + i] += wave[i] }
        XCTAssertEqual(strums(in: signal, detector: StrumDetector(sampleRate: sampleRate)), 1)
    }

    func testRoomSilenceNeverTriggers() {
        let signal = noise(Int(3 * sampleRate), amplitude: 0.003)
        XCTAssertEqual(strums(in: signal, detector: StrumDetector(sampleRate: sampleRate)), 0)
    }

    func testSteadySustainedAudioNeverTriggers() {
        // A chord held at constant level, like a sustained pad from the speaker: no fresh attack, so no strum.
        let count = Int(3 * sampleRate)
        let shape = ChordLibrary.shape(for: "C")!
        let notes = shape.midiNotes(in: .standard).compactMap { $0 }.map { MIDINote.frequency(of: $0) }
        var signal = noise(count, amplitude: 0.001)
        for n in 0..<count {
            let t = Double(n) / sampleRate
            signal[n] += Float(notes.reduce(0.0) { $0 + 0.02 * sin(2 * .pi * $1 * t) })
        }
        XCTAssertEqual(strums(in: signal, detector: StrumDetector(sampleRate: sampleRate)), 0)
    }

    func testBleedGateRejectsSpeakerLevelAndAcceptsRealStrums() {
        let gate = SpeakerBleedGate(delay: 0)
        // The mic hears the speaker at 30 % of the output level.
        var t = 0.0
        while t < 3 {
            gate.noteOutput(rms: 0.1, at: t)
            gate.noteMicrophone(rms: 0.03, at: t)
            t += 0.02
        }
        XCTAssertEqual(gate.coupling ?? 0, 0.3, accuracy: 0.01)
        XCTAssertEqual(gate.expectedBleed(atMicrophoneTime: 2.5), 0.03, accuracy: 0.002)
        XCTAssertFalse(gate.allows(rawPeak: 0.045, atMicrophoneTime: 2.5), "bleed-level onset must be rejected")
        XCTAssertTrue(gate.allows(rawPeak: 0.2, atMicrophoneTime: 2.5), "a real strum over the bleed must pass")
    }

    // MARK: Single-note drills

    /// One plucked string: harmonic series with faster-decaying upper partials.
    private func pluck(_ frequency: Double, count: Int, amplitude: Double) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        for h in 1...8 {
            let a = amplitude / Double(h)
            let decay = 1.2 + 0.5 * Double(h)
            for n in 0..<count {
                let t = Double(n) / sampleRate
                out[n] += Float(a * sin(2 * .pi * frequency * Double(h) * t) * exp(-t * decay))
            }
        }
        return out
    }

    /// Feeds `signal` like the mic tap, with real host timestamps starting at `baseSeconds`.
    private func detections(in signal: [Float], detector: StrumDetector, baseSeconds: Double) -> [DetectedStrum] {
        var found: [DetectedStrum] = []
        var start = 0
        while start < signal.count {
            let end = min(signal.count, start + 1024)
            let hostTime = HostClock.hostTime(baseSeconds + Double(start) / sampleRate)
            found += detector.process(samples: Array(signal[start..<end]), hostTime: hostTime)
            start = end
        }
        return found
    }

    /// 120 BPM drill with one note on beat 2 (1.0 s into the signal).
    @MainActor
    private func singleNoteJudge(string: Int) -> PerformanceJudge {
        let song = Song(id: "drill", title: "Drill", artist: "Test", bpm: 120, keySignature: "", difficulty: 1,
                        noteEvents: [NoteEvent(beat: 2, durationBeats: 1, string: string, fret: 0)])
        return PerformanceJudge(chart: SongChart(song: song), rate: 1)
    }

    @MainActor
    func testQuietSingleStringPluckOnTheBeatIsPerfect() throws {
        let base = 100.0
        // Open low E and open A at single-string level: peak ≈ −50 dBFS, below the full-strum floor.
        for (string, frequency, amplitude) in [(0, 82.41, 0.004), (1, 110.0, 0.003)] {
            let total = Int(2 * sampleRate)
            var signal = noise(total, amplitude: 0.000_4)
            let wave = pluck(frequency, count: Int(0.9 * sampleRate), amplitude: amplitude)
            let start = Int(1.0 * sampleRate)
            for i in wave.indices where start + i < total { signal[start + i] += wave[i] }

            let found = detections(in: signal, detector: StrumDetector(sampleRate: sampleRate), baseSeconds: base)
            XCTAssertEqual(found.count, 1, "string \(string): \(found.map(\.hostSeconds))")
            let heard = try XCTUnwrap(found.first)
            XCTAssertFalse(heard.clearsChordGate, "a single string should be quieter than the strum gate")
            let pitch = try XCTUnwrap(heard.pitch, "the pluck must have a measurable pitch")
            XCTAssertLessThan(abs(1200 * log2(pitch / frequency)), 10)

            var judge = singleNoteJudge(string: string)
            let beat = (heard.hostSeconds - base) / 0.5
            let judgement = judge.register(beat: beat, chroma: heard.chroma, pitch: heard.pitch,
                                           clearsChordGate: heard.clearsChordGate)
            XCTAssertEqual(judgement?.rating, .perfect, "string \(string) graded \(String(describing: judgement?.rating))")
        }
    }

    @MainActor
    func testSilenceGivesNoHitsOnASingleNoteDrill() {
        for amplitude: Float in [0.000_4, 0.003] {
            let silence = noise(Int(2 * sampleRate), amplitude: amplitude)
            let found = detections(in: silence, detector: StrumDetector(sampleRate: sampleRate), baseSeconds: 100)
            XCTAssertEqual(found.count, 0, "room noise ±\(amplitude) produced \(found.count) detections")
        }
        var judge = singleNoteJudge(string: 0)
        XCTAssertEqual(judge.expire(upToBeat: 10).map(\.rating), [.miss])
    }

    @MainActor
    func testWrongPitchIsAWrongNoteAndUnpitchedBleedIsIgnored() {
        let flat: [Float] = [0.9, 0.7, 1.0, 0.8, 0.75, 0.95, 0.85, 0.7, 0.9, 1.0, 0.8, 0.75]
        var judge = singleNoteJudge(string: 0)                       // expects E
        // A drum or click from the speaker on the beat: no pitch, so it must not grade or use up the note.
        XCTAssertNil(judge.register(beat: 2, chroma: flat, pitch: nil, clearsChordGate: true))
        // The real pluck right after still scores.
        XCTAssertEqual(judge.register(beat: 2.04, chroma: flat, pitch: 82.5, clearsChordGate: false)?.rating, .perfect)

        var other = singleNoteJudge(string: 0)
        XCTAssertEqual(other.register(beat: 2, chroma: flat, pitch: 110, clearsChordGate: false)?.rating, .wrongChord)
    }

    @MainActor
    func testQuietOnsetCannotHitAChordTarget() {
        let song = Song(id: "c", title: "C", artist: "Test", bpm: 120, keySignature: "", difficulty: 1,
                        chordEvents: [ChordEvent(beat: 0, durationBeats: 4, chordID: "Em",
                                                 strums: StrumPatterns.quarterDowns, palmMuted: false)])
        var judge = PerformanceJudge(chart: SongChart(song: song), rate: 1)
        let em = ChordTarget(shape: ChordLibrary.shape(for: "Em")!, tuning: .standard).template
        XCTAssertNil(judge.register(beat: 0, chroma: em, pitch: nil, clearsChordGate: false),
                     "below strum level, an onset must not be graded against a chord")
        XCTAssertEqual(judge.register(beat: 0, chroma: em, pitch: nil, clearsChordGate: true)?.rating, .perfect)
    }

    // MARK: Exact string / octave

    /// A pluck with explicit harmonic amplitudes (index 0 = fundamental).
    private func pluck(_ frequency: Double, harmonics: [Double], count: Int, amplitude: Double) -> [Float] {
        var out = [Float](repeating: 0, count: count)
        for (index, weight) in harmonics.enumerated() {
            let h = Double(index + 1)
            let decay = 1.2 + 0.5 * h
            for n in 0..<count {
                let t = Double(n) / sampleRate
                out[n] += Float(amplitude * weight * sin(2 * .pi * frequency * h * t + 0.3 * h) * exp(-t * decay))
            }
        }
        return out
    }

    /// Detects one pluck placed at 1.0 s and grades it against "6th string, open" (E2, MIDI 40) at 120 BPM.
    @MainActor
    private func gradeAgainstLowE(_ wave: [Float], lowEndBoost: Bool = false,
                                  file: StaticString = #filePath, line: UInt = #line) throws -> (DetectedStrum, HitRating?) {
        let base = 200.0
        let total = Int(2 * sampleRate)
        var signal = noise(total, amplitude: 0.000_3)
        let start = Int(1.0 * sampleRate)
        for i in wave.indices where start + i < total { signal[start + i] += wave[i] }
        let detector = StrumDetector(sampleRate: sampleRate)
        detector.lowEndBoost = lowEndBoost
        let found = detections(in: signal, detector: detector, baseSeconds: base)
        XCTAssertEqual(found.count, 1, "detections: \(found.map(\.pitch))", file: file, line: line)
        let heard = try XCTUnwrap(found.first, file: file, line: line)
        var judge = singleNoteJudge(string: 0)
        let rating = judge.register(beat: (heard.hostSeconds - base) / 0.5, chroma: heard.chroma, pitch: heard.pitch,
                                    clearsChordGate: heard.clearsChordGate, pitchOctaveBelow: heard.pitchOctaveBelow)?.rating
        return (heard, rating)
    }

    @MainActor
    func testLowETargetAcceptsLowEEvenWithWeakFundamentalButRejectsHighE() throws {
        let count = Int(0.9 * sampleRate)
        let normal = (1...8).map { 1 / Double($0) }
        // Low E through a bass-shy phone path: the 82 Hz fundamental and odd harmonics almost gone, the 2nd harmonic
        // (E3, 165 Hz) dominant. Plain YIN reads this as E3.
        let bassShy: [Double] = [0.03, 1, 0.08, 0.5, 0.04, 0.2, 0.02, 0.1]

        for boost in [false, true] {
            let (lowE, lowERating) = try gradeAgainstLowE(pluck(82.41, harmonics: bassShy, count: count, amplitude: 0.01),
                                                          lowEndBoost: boost)
            let heardLow = [lowE.pitch, lowE.pitchOctaveBelow].compactMap { $0 }
                .contains { abs(1200 * log2($0 / 82.41)) < 50 }
            XCTAssertTrue(heardLow, "E2 not recovered (boost \(boost)): pitch \(String(describing: lowE.pitch)), " +
                          "below \(String(describing: lowE.pitchOctaveBelow))")
            XCTAssertEqual(lowERating, .perfect, "weak-fundamental low E should be PERFECT (boost \(boost))")

            // 1st string open, E4 (two octaves up): same pitch class, wrong string.
            let (highE, highERating) = try gradeAgainstLowE(pluck(329.63, harmonics: normal, count: count, amplitude: 0.006),
                                                            lowEndBoost: boost)
            XCTAssertEqual(highE.pitch ?? 0, 329.63, accuracy: 3)
            XCTAssertEqual(highERating, .wrongChord, "E4 must not pass as E2 (boost \(boost))")

            // 4th string 2nd fret, E3 (one octave up, a real note): no evidence of a lower fundamental.
            let (e3, e3Rating) = try gradeAgainstLowE(pluck(164.81, harmonics: normal, count: count, amplitude: 0.006),
                                                      lowEndBoost: boost)
            XCTAssertNil(e3.pitchOctaveBelow, "a real E3 must not be 'corrected' to E2")
            XCTAssertEqual(e3Rating, .wrongChord)
        }

        // And a normal, healthy low E is of course PERFECT.
        let (_, rating) = try gradeAgainstLowE(pluck(82.41, harmonics: normal, count: count, amplitude: 0.006))
        XCTAssertEqual(rating, .perfect)
    }

    func testExactNoteMatchingRules() {
        let lowE = ChordTarget(note: 40)                                  // 6th string open
        let flat = [Float](repeating: 0.5, count: 12)
        XCTAssertEqual(lowE.midi, 40)
        XCTAssertTrue(ChordRecognizer.noteMatch(frequency: 82.4, chroma: flat, expected: lowE)?.matched == true)
        XCTAssertTrue(ChordRecognizer.noteMatch(frequency: 80.5, chroma: flat, expected: lowE)?.matched == true,
                      "≈ 40 cents flat still counts (guitar slightly out of tune)")
        XCTAssertFalse(ChordRecognizer.noteMatch(frequency: 87.3, chroma: flat, expected: lowE)?.matched ?? true,
                       "F2, the next fret, is a wrong note")
        XCTAssertFalse(ChordRecognizer.noteMatch(frequency: 329.63, chroma: flat, expected: lowE)?.matched ?? true,
                       "E4 (1st string) is not E2")
        XCTAssertEqual(ChordRecognizer.noteMatch(frequency: 329.63, chroma: flat, expected: lowE)?.bestID, "E4")
        XCTAssertFalse(ChordRecognizer.noteMatch(frequency: 164.81, chroma: flat, expected: lowE)?.matched ?? true,
                       "E3 without octave evidence is not E2")
        XCTAssertTrue(ChordRecognizer.noteMatch(frequency: 164.81, octaveBelow: 82.4, chroma: flat,
                                                expected: lowE)?.matched == true)
        XCTAssertFalse(ChordRecognizer.noteMatch(frequency: 329.63, octaveBelow: 164.81, chroma: flat,
                                                 expected: lowE)?.matched ?? true, "never more than one octave")
        XCTAssertNil(ChordRecognizer.noteMatch(frequency: nil, chroma: flat, expected: lowE),
                     "chroma can't tell octaves apart, so an exact target is not graded without a pitch")

        // A generic note with no octave keeps the any-octave rule.
        let anyE = ChordTarget(id: "E", root: .e, tones: [.e])
        XCTAssertTrue(ChordRecognizer.noteMatch(frequency: 329.63, chroma: flat, expected: anyE)?.matched == true)
    }

    // MARK: Chroma confidence

    func testNoisyChromaAndLoneBassNoteAreNotAChord() {
        let am = ChordTarget(shape: ChordLibrary.shape(for: "Am")!, tuning: .standard)
        let candidates = ["Am", "C", "Em", "G"].map { ChordTarget(shape: ChordLibrary.shape(for: $0)!, tuning: .standard) }

        var bass = [Float](repeating: 0, count: 12)
        bass[PitchClass.a.rawValue] = 1
        XCTAssertFalse(ChordRecognizer.evaluate(chroma: bass, expected: am, candidates: candidates).matched,
                       "a lone root (e.g. backing bass bleed) correlates ≈ 0.64 with the triad but is not the chord")

        let noisy: [Float] = [0.9, 0.7, 1.0, 0.8, 0.75, 0.95, 0.85, 0.7, 0.9, 1.0, 0.8, 0.75]
        XCTAssertFalse(ChordRecognizer.evaluate(chroma: noisy, expected: am, candidates: candidates).matched)
    }
}
