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
