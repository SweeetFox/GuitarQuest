import Accelerate
import Foundation

/// The user's "Mic Boost / Sensitivity" setting (0…1), shared by the Tuner and Song Play.
///
/// iPhone's built-in mic gain usually can't be changed in `.measurement` or voice-processing mode, so this is a
/// digital pre-gain applied *before* every gate and threshold. Raising it lets quieter (more distant) playing
/// cross the fixed gates. The adaptive, ratio-based gates (noise floor, strum jump, speaker bleed) are unaffected,
/// so a higher setting does not let room noise or speaker bleed through.
enum MicSensitivity {
    static let key = "audio.micSensitivity"
    static let defaultValue: Double = 0.5

    static var stored: Double {
        get {
            let defaults = UserDefaults.standard
            guard defaults.object(forKey: key) != nil else { return defaultValue }
            return min(1, max(0, defaults.double(forKey: key)))
        }
        set { UserDefaults.standard.set(min(1, max(0, newValue)), forKey: key) }
    }

    /// 0 → −12 dB, 0.5 → +6 dB, 1 → +24 dB.
    static func gainDB(for value: Double) -> Double { -12 + 36 * min(1, max(0, value)) }
    static func gain(for value: Double) -> Float { Float(pow(10, gainDB(for: value) / 20)) }
}

/// Maps RMS to a 0…1 meter position on a dBFS scale.
enum LevelScale {
    static let floorDB: Float = -72
    static let ceilingDB: Float = -6

    static func position(_ rms: Float) -> Double {
        guard rms > 0 else { return 0 }
        let db = 20 * log10f(rms)
        return Double(min(1, max(0, (db - floorDB) / (ceilingDB - floorDB))))
    }
}

/// DC blocker / gentle high-pass (one pole, one zero) followed by a gain stage.
/// It removes handling rumble and air-conditioning hum below `cutoff` before gating. Analysis queue only.
struct InputConditioner {
    var gain: Float
    /// Low-end compensation for speaker mode. Apple's voice processing (`.voiceChat` echo cancellation) rolls
    /// off the bass, so the low E string's 82 Hz fundamental arrives weak. This +6 dB low shelf (corner
    /// ≈ 140 Hz) restores 70–130 Hz before onset detection and YIN. It only changes the tonal balance; every
    /// level gate stays relative to the (equally boosted) background, so room silence still doesn't trigger.
    var lowShelfEnabled = false
    private let pole: Float
    private var previousInput: Float = 0
    private var previousOutput: Float = 0
    private let shelf: Biquad
    private var shelfState = (x1: Float(0), x2: Float(0), y1: Float(0), y2: Float(0))

    init(sampleRate: Double, cutoff: Double = 45, gain: Float = 1) {
        pole = Float(exp(-2 * .pi * cutoff / sampleRate))
        self.gain = gain
        shelf = Biquad.lowShelf(sampleRate: sampleRate, corner: 140, gainDB: 6)
    }

    mutating func process(_ samples: [Float]) -> [Float] {
        var output = [Float](repeating: 0, count: samples.count)
        var x1 = previousInput, y1 = previousOutput
        let r = pole
        let g = gain
        let useShelf = lowShelfEnabled
        var s = shelfState
        let c = shelf
        for i in samples.indices {
            let x = samples[i]
            var y = x - x1 + r * y1      // high-pass state stays pre-shelf, pre-gain
            x1 = x
            y1 = y
            if useShelf {
                let shelved = c.b0 * y + c.b1 * s.x1 + c.b2 * s.x2 - c.a1 * s.y1 - c.a2 * s.y2
                s = (x1: y, x2: s.x1, y1: shelved, y2: s.y1)
                y = shelved
            }
            output[i] = y * g
        }
        previousInput = x1
        previousOutput = y1.isFinite ? y1 : 0
        shelfState = s.y1.isFinite && s.y2.isFinite ? s : (x1: 0, x2: 0, y1: 0, y2: 0)
        return output
    }
}

/// Normalised biquad coefficients (a0 = 1).
struct Biquad {
    let b0, b1, b2, a1, a2: Float

    /// RBJ audio-EQ-cookbook low shelf, slope 1.
    static func lowShelf(sampleRate: Double, corner: Double, gainDB: Double) -> Biquad {
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * corner / sampleRate
        let cosW = cos(w0)
        let alpha = sin(w0) / 2 * 2.0.squareRoot()
        let twoSqrtAAlpha = 2 * a.squareRoot() * alpha
        let b0 = a * ((a + 1) - (a - 1) * cosW + twoSqrtAAlpha)
        let b1 = 2 * a * ((a - 1) - (a + 1) * cosW)
        let b2 = a * ((a + 1) - (a - 1) * cosW - twoSqrtAAlpha)
        let a0 = (a + 1) + (a - 1) * cosW + twoSqrtAAlpha
        let a1 = -2 * ((a - 1) + (a + 1) * cosW)
        let a2 = (a + 1) + (a - 1) * cosW - twoSqrtAAlpha
        return Biquad(b0: Float(b0 / a0), b1: Float(b1 / a0), b2: Float(b2 / a0),
                      a1: Float(a1 / a0), a2: Float(a2 / a0))
    }

    /// Magnitude response in dB at `frequency` (for tests).
    func gainDB(at frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        func magnitude(_ c0: Double, _ c1: Double, _ c2: Double) -> Double {
            let re = c0 + c1 * cos(w) + c2 * cos(2 * w)
            let im = -(c1 * sin(w) + c2 * sin(2 * w))
            return (re * re + im * im).squareRoot()
        }
        let numerator = magnitude(Double(b0), Double(b1), Double(b2))
        let denominator = magnitude(1, Double(a1), Double(a2))
        return 20 * log10(numerator / max(1e-12, denominator))
    }
}

/// Estimates the background level (room noise, mic hiss, steady speaker bleed).
///
/// It drops quickly when the signal gets quieter (time constant `fallTime`) and rises slowly (`riseDBPerSecond`).
/// A plucked note or strum is far too short to lift it, but a lasting change in the room catches up in a few seconds.
struct NoiseFloorTracker {
    var fallTime: Double = 0.12
    var riseDBPerSecond: Double = 3
    /// Lowest value the floor may report, so digital silence doesn't make the gate infinitely sensitive.
    var minimum: Float = 0.000_02
    private(set) var level: Float?

    init(fallTime: Double = 0.12, riseDBPerSecond: Double = 3, minimum: Float = 0.000_02) {
        self.fallTime = fallTime
        self.riseDBPerSecond = riseDBPerSecond
        self.minimum = minimum
    }

    var value: Float { max(minimum, level ?? minimum) }

    mutating func update(_ rms: Float, duration: Double) {
        guard rms.isFinite else { return }
        guard let current = level else {
            level = max(minimum, rms)
            return
        }
        if rms < current {
            let alpha = Float(1 - exp(-duration / fallTime))
            level = max(minimum, current + (rms - current) * alpha)
        } else {
            let riseFactor = Float(pow(10, riseDBPerSecond * duration / 20))
            level = min(rms, current * riseFactor)
        }
    }

    mutating func reset() { level = nil }
}

/// Learns how strongly the app's own speaker output leaks into the microphone and predicts the bleed level at any
/// moment, so a strum is only accepted if it is clearly louder than the bleed it coincides with.
///
/// This catches what echo cancellation leaves behind (and works when AEC is unavailable): the synth guide guitar
/// strums the expected chord exactly on the beat, so its bleed would otherwise grade as PERFECT.
///
/// Coupling = a low percentile of (mic level ÷ time-aligned output level), collected only while the user is
/// not strumming (the count-in and gaps between strums), so the user's playing doesn't inflate it. Analysis queue only.
final class SpeakerBleedGate {
    /// A strum's peak must exceed the predicted bleed by this factor (2 ≈ 6 dB).
    var safetyFactor: Float = 2
    /// Output → microphone delay (output latency + input latency).
    var delay: Double
    /// Coupling samples are only taken while the output is at least this loud.
    private let minimumOutput: Float = 0.002
    private let historySeconds: Double = 4
    private let maxRatios = 240
    private let percentile: Float = 0.3

    /// A strum is confirmed ~200 ms after its onset (once its chroma window is complete), so microphone samples
    /// wait this long before they may count as bleed-only.
    private let commitDelay: Double = 0.35

    private var output: [(time: Double, rms: Float)] = []
    private var pendingMicrophone: [(time: Double, rms: Float)] = []
    private var strumTimes: [Double] = []
    private var ratios: [Float] = []
    private(set) var coupling: Float?

    init(delay: Double) {
        self.delay = max(0, delay)
    }

    func noteOutput(rms: Float, at time: Double) {
        output.append((time: time, rms: rms))
        while let first = output.first, first.time < time - historySeconds { output.removeFirst() }
    }

    /// Call for each raw (pre-gain) microphone buffer.
    func noteMicrophone(rms: Float, at time: Double) {
        pendingMicrophone.append((time: time, rms: rms))
        while let first = pendingMicrophone.first, first.time < time - commitDelay {
            pendingMicrophone.removeFirst()
            commit(first)
        }
        strumTimes.removeAll { $0 < time - 2 }
    }

    /// Tell the gate a real (accepted) strum started, so the next half second isn't mistaken for bleed.
    func noteStrum(at time: Double) {
        strumTimes.append(time)
    }

    private func commit(_ sample: (time: Double, rms: Float)) {
        // The user is strumming: not a bleed-only sample.
        if strumTimes.contains(where: { sample.time >= $0 - 0.03 && sample.time < $0 + 0.5 }) { return }
        let reference = outputPeak(aroundMicrophoneTime: sample.time)
        guard reference > minimumOutput else { return }
        ratios.append(sample.rms / reference)
        if ratios.count > maxRatios { ratios.removeFirst(ratios.count - maxRatios) }
        if ratios.count >= 12 {
            let sorted = ratios.sorted()
            coupling = sorted[min(sorted.count - 1, Int(Float(sorted.count) * percentile))]
        }
    }

    /// Predicted raw (pre-gain) bleed level at a microphone timestamp.
    func expectedBleed(atMicrophoneTime time: Double) -> Float {
        guard let coupling else { return 0 }
        return coupling * outputPeak(aroundMicrophoneTime: time)
    }

    func allows(rawPeak: Float, atMicrophoneTime time: Double) -> Bool {
        rawPeak > safetyFactor * expectedBleed(atMicrophoneTime: time)
    }

    func reset() {
        output.removeAll()
        pendingMicrophone.removeAll()
        strumTimes.removeAll()
        ratios.removeAll()
        coupling = nil
    }

    /// Loudest output buffer that could be arriving at the mic around `time`.
    private func outputPeak(aroundMicrophoneTime time: Double) -> Float {
        let center = time - delay
        let low = center - 0.08, high = center + 0.04
        var peak: Float = 0
        for entry in output.reversed() {
            if entry.time < low { break }
            if entry.time <= high { peak = max(peak, entry.rms) }
        }
        return peak
    }
}
