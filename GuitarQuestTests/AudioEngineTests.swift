import XCTest
@testable import GuitarQuest

/// DSP and parsing tests. Pure computation, so no microphone or audio session is needed (they run in the simulator).
final class AudioEngineTests: XCTestCase {
    private let sampleRate = 48_000.0

    // MARK: Signal helpers

    /// Harmonic-rich tone (sawtooth-like), similar to a plucked string.
    private func tone(_ frequency: Double, count: Int, amplitude: Float = 0.3, harmonics: Int = 6, phase: Double = 0.4) -> [Float] {
        (0..<count).map { n in
            let t = Double(n) / sampleRate
            var value = 0.0
            for h in 1...harmonics { value += sin(2 * .pi * frequency * Double(h) * t + phase * Double(h)) / Double(h) }
            return Float(value) * amplitude / 2
        }
    }

    /// Additive strum of a chord voicing with decaying harmonics.
    private func strum(_ chordID: String, count: Int, tuning: Tuning = .standard) -> [Float] {
        let shape = ChordLibrary.shape(for: chordID)!
        var out = [Float](repeating: 0, count: count)
        for midi in shape.midiNotes(in: tuning).compactMap({ $0 }) {
            let f = MIDINote.frequency(of: midi)
            for h in 1...8 {
                let fh = f * Double(h)
                let amplitude = 0.12 / Double(h)
                for n in 0..<count {
                    let t = Double(n) / sampleRate
                    out[n] += Float(amplitude * sin(2 * .pi * fh * t) * exp(-t * (1.5 + Double(h))))
                }
            }
        }
        return out
    }

    // MARK: YIN

    func testYINTracksGuitarRangeWithinOneCent() throws {
        let yin = YINPitchDetector(sampleRate: sampleRate)
        // Drop D low D, E♭ (half-step down), standard E A D G B e.
        for frequency in [73.42, 77.78, 82.41, 110.0, 146.83, 196.0, 246.94, 329.63] {
            let estimate = try XCTUnwrap(yin.estimate(tone(frequency, count: yin.frameSize)), "\(frequency) Hz")
            let cents = 1200 * log2(estimate.frequency / frequency)
            XCTAssertLessThan(abs(cents), 1, "\(frequency) Hz read as \(estimate.frequency) Hz")
            XCTAssertGreaterThan(estimate.confidence, 0.9)
        }
    }

    func testYINIgnoresSilence() {
        let yin = YINPitchDetector(sampleRate: sampleRate)
        XCTAssertNil(yin.estimate([Float](repeating: 0, count: yin.frameSize)))
    }

    // MARK: Chord recognition

    func testChromagramRecognisesSongChordsAndRejectsWrongOnes() {
        let analyzer = ChromagramAnalyzer(sampleRate: sampleRate)
        let progressions = [["Am", "C", "Em", "G"], ["F5", "Bb5", "G#5", "C#5"], ["G", "B", "C", "Cm"]]
        for chords in progressions {
            let candidates = chords.map { ChordTarget(shape: ChordLibrary.shape(for: $0)!, tuning: .standard) }
            for expected in candidates {
                for played in chords {
                    let chroma = analyzer.chroma(of: strum(played, count: analyzer.fftSize))
                    let result = ChordRecognizer.evaluate(chroma: chroma, expected: expected, candidates: candidates)
                    if played == expected.id {
                        XCTAssertTrue(result.matched, "\(played) should match (score \(result.expectedScore), best \(result.bestID))")
                    } else {
                        XCTAssertFalse(result.matched, "\(played) wrongly accepted as \(expected.id)")
                    }
                }
            }
        }
    }

    func testHalfStepDownShiftsTargets() {
        let target = ChordTarget(shape: ChordLibrary.shape(for: "E5")!, tuning: .halfStepDown)
        XCTAssertEqual(target.root, .dSharp)
        XCTAssertEqual(target.tones, [.dSharp, .aSharp])
    }

    // MARK: Onsets

    func testOnsetDetectorFindsStrumsOnTime() {
        let detector = SpectralFluxOnsetDetector(sampleRate: sampleRate)
        let strumTimes = [0.30, 0.65, 0.90]
        let total = Int(1.4 * sampleRate)
        var signal = (0..<total).map { _ in Float.random(in: -0.003...0.003) }
        for (time, chord) in zip(strumTimes, ["Am", "C", "G"]) {
            let start = Int(time * sampleRate)
            let wave = strum(chord, count: Int(0.4 * sampleRate))
            for i in 0..<wave.count where start + i < total { signal[start + i] += wave[i] }
        }
        var framer = AnalysisFramer(frameSize: detector.frameSize, hop: detector.hop)
        framer.append(signal)
        var onsets: [Double] = []
        while let frame = framer.nextFrame() {
            if let onset = detector.process(frame.samples, startIndex: frame.start) { onsets.append(Double(onset) / sampleRate) }
        }
        XCTAssertEqual(onsets.count, strumTimes.count, "onsets: \(onsets)")
        for (detected, truth) in zip(onsets, strumTimes) {
            XCTAssertEqual(detected, truth, accuracy: TimingWindow.perfect, "onset at \(detected) for strum at \(truth)")
        }
    }

    // MARK: Judge

    @MainActor
    func testJudgeRatesTimingAndExpiresMisses() {
        let song = Song(id: "t", title: "T", artist: "A", bpm: 120, keySignature: "", difficulty: 1,
                        chordEvents: [ChordEvent(beat: 0, durationBeats: 4, chordID: "Em",
                                                 strums: StrumPatterns.quarterDowns, palmMuted: false)])
        let chart = SongChart(song: song)
        var judge = PerformanceJudge(chart: chart, rate: 1)
        let em = ChordTarget(shape: ChordLibrary.shape(for: "Em")!, tuning: .standard).template
        let am = ChordTarget(shape: ChordLibrary.shape(for: "Am")!, tuning: .standard).template

        // 120 BPM → 0.5 s per beat. +0.05 beats = +25 ms → PERFECT.
        XCTAssertEqual(judge.register(beat: 0.05, chroma: em)?.rating, .perfect)
        // +0.3 beats = +150 ms → GOOD.
        XCTAssertEqual(judge.register(beat: 1.3, chroma: em)?.rating, .good)
        // Right time, wrong chord.
        XCTAssertEqual(judge.register(beat: 2.0, chroma: am)?.rating, .wrongChord)
        // Beat 3 is never played.
        let misses = judge.expire(upToBeat: 10)
        XCTAssertEqual(misses.map(\.rating), [.miss])
        XCTAssertTrue(judge.isComplete)
    }

    // MARK: Import

    func testChordProParsing() {
        let text = """
        {title: Test Song}
        {artist: Someone}
        {tempo: 90}
        {strum: D-DU-UDU}
        [Am]Hello [C:2]wor[G:2]ld
        Plain line rings on
        """
        let sheet = ChordSheetParser.parse(text, fallbackTitle: "x")
        XCTAssertEqual(sheet.title, "Test Song")
        XCTAssertEqual(sheet.bpm, 90)
        XCTAssertEqual(sheet.chordEvents.map(\.chordID), ["Am", "C", "G"])
        XCTAssertEqual(sheet.chordEvents.map(\.beat), [0, 4, 6])
        XCTAssertEqual(sheet.chordEvents.last?.durationBeats, 6, "chordless line extends G by a bar")
        XCTAssertEqual(sheet.lyrics.first?.text, "Hello world")
        XCTAssertEqual(sheet.chordEvents.first?.strums.count, 6, "D-DU-UDU has 6 strums")
    }

    func testChordsOverLyricsAndRussianH() {
        let text = """
        Hm        G
        Белый снег, серый лёд
        """
        let sheet = ChordSheetParser.parse(text, fallbackTitle: "x")
        XCTAssertEqual(sheet.chordEvents.map(\.chordID), ["Bm", "G"])
        XCTAssertEqual(sheet.lyrics.first?.text, "Белый снег, серый лёд")
    }

    func testDynamicChordsContainOnlyChordTones() {
        for name in ["F#m", "C#7", "Ebm7", "A#5", "Gsus4", "D/F#", "Bbmaj7"] {
            let shape = try! XCTUnwrap(ChordLibrary.resolve(name), name)
            let sounding = Set(shape.midiNotes().compactMap { $0 }.map(MIDINote.pitchClass(of:)))
            XCTAssertTrue(sounding.isSubset(of: shape.chordTones), "\(name) → \(shape.id) \(shape.frets)")
        }
    }

    func testLRCParsing() {
        let lines = LRCParser.parse("[offset:+500]\n[00:01.50]First\n[00:03.00][00:10.00]Chorus")
        XCTAssertEqual(lines.map(\.text), ["First", "Chorus", "Chorus"])
        XCTAssertEqual(lines.first?.time ?? 0, 1.0, accuracy: 0.001)
        let beats = LRCParser.lyricLines(from: lines, bpm: 120, audioOffset: 0)
        XCTAssertEqual(beats.first?.beat ?? 0, 2, accuracy: 0.001)
    }
}
