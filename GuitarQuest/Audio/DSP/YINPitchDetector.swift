import Accelerate

struct PitchEstimate: Sendable, Equatable {
    let frequency: Double
    /// 1 − CMNDF value at the chosen lag (1 = perfectly periodic).
    let confidence: Double
    let rms: Float
}

/// YIN fundamental-frequency estimator (de Cheveigné & Kawahara, 2002).
///
/// The difference function uses the identity d(τ) = e₀ + e_τ − 2·r(τ):
/// the autocorrelation r(τ) comes from one `vDSP_conv` call, and the energies from a running sum of squares.
/// For 48 kHz input with a 60 Hz floor (low enough for Drop D and below), one frame is ~2850 samples (~60 ms).
final class YINPitchDetector {
    let sampleRate: Double
    let windowSize: Int
    let maxLag: Int
    let minLag: Int
    /// CMNDF threshold. Lower values are stricter and cause fewer octave errors. 0.15 tolerates the room
    /// reverb that a distant (0.5–1 m) guitar picks up; the tuner's 5-frame median absorbs the rare glitch.
    var threshold: Float = 0.15
    /// Global-minimum fallback: accept a dip this deep when nothing crosses `threshold`.
    var fallbackThreshold: Float = 0.35
    /// Only rejects digital silence. Level gating happens *before* YIN (see `TunerEngine`), against an
    /// adaptive noise floor, and frames arrive peak-normalised, so a raw-volume gate here would be wrong.
    var silenceRMS: Float = 0.000_01

    var frameSize: Int { windowSize + maxLag }

    private var correlation: [Float]
    private var squares: [Float]
    private var cumulative: [Double]
    private var cmnd: [Float]

    init(sampleRate: Double, minFrequency: Double = 60, maxFrequency: Double = 1_400) {
        self.sampleRate = sampleRate
        maxLag = Int((sampleRate / minFrequency).rounded(.up)) + 2
        minLag = max(2, Int((sampleRate / maxFrequency).rounded(.down)))
        // Integration window ≥ 2.5 periods of the lowest note, rounded up to a power of two.
        windowSize = 1 << Int(log2(Double(maxLag) * 2.5).rounded(.up))
        correlation = [Float](repeating: 0, count: maxLag)
        squares = [Float](repeating: 0, count: windowSize + maxLag)
        cumulative = [Double](repeating: 0, count: windowSize + maxLag + 1)
        cmnd = [Float](repeating: 1, count: maxLag)
    }

    func estimate(_ frame: [Float]) -> PitchEstimate? {
        guard frame.count >= frameSize else { return nil }
        let w = windowSize
        let lags = maxLag
        let total = w + lags

        var rms: Float = 0
        vDSP_rmsqv(frame, 1, &rms, vDSP_Length(w))
        guard rms >= silenceRMS else { return nil }

        // r(τ) = Σ_{j<W} x[j]·x[j+τ]   for τ in 0..<lags
        frame.withUnsafeBufferPointer { x in
            correlation.withUnsafeMutableBufferPointer { r in
                vDSP_conv(x.baseAddress!, 1, x.baseAddress!, 1, r.baseAddress!, 1, vDSP_Length(lags), vDSP_Length(w))
            }
        }

        // Prefix sums of x² give every window energy e_τ = Σ_{j<W} x[j+τ]² in O(1).
        vDSP_vsq(frame, 1, &squares, 1, vDSP_Length(total))
        cumulative[0] = 0
        for i in 0..<total { cumulative[i + 1] = cumulative[i] + Double(squares[i]) }
        let e0 = cumulative[w]

        // Cumulative mean normalized difference d'(τ).
        cmnd[0] = 1
        var running: Double = 0
        for tau in 1..<lags {
            let eTau = cumulative[tau + w] - cumulative[tau]
            let d = max(0, e0 + eTau - 2 * Double(correlation[tau]))
            running += d
            cmnd[tau] = running > 0 ? Float(d * Double(tau) / running) : 1
        }

        // Absolute threshold: take the first dip under the threshold, then walk down to its local minimum.
        var best = -1
        var tau = minLag
        while tau < lags - 1 {
            if cmnd[tau] < threshold {
                while tau + 1 < lags - 1 && cmnd[tau + 1] < cmnd[tau] { tau += 1 }
                best = tau
                break
            }
            tau += 1
        }
        if best < 0 {
            // No clear dip, so fall back to the global minimum, but only if the signal is still fairly periodic.
            var minValue = Float.greatestFiniteMagnitude
            for t in minLag..<(lags - 1) where cmnd[t] < minValue {
                minValue = cmnd[t]
                best = t
            }
            guard minValue < fallbackThreshold else { return nil }
        }
        guard best > 0, best < lags - 1 else { return nil }

        // Parabolic interpolation gives sub-sample lag precision (needed for ±1 cent accuracy).
        let a = cmnd[best - 1], b = cmnd[best], c = cmnd[best + 1]
        let denominator = a - 2 * b + c
        let shift = abs(denominator) > 1e-9 ? 0.5 * (a - c) / denominator : 0
        let period = Double(best) + Double(max(-1, min(1, shift)))
        guard period > 0 else { return nil }

        return PitchEstimate(frequency: sampleRate / period, confidence: Double(max(0, 1 - b)), rms: rms)
    }

    /// How periodic the *last estimated frame* is at `frequency`'s period: the smallest CMNDF value within
    /// ±2 lags (0 = perfectly periodic, ≥ 1 = not at all). nil if that period is outside the analysed range.
    /// Call right after `estimate`, before analysing another frame.
    func aperiodicity(atFrequency frequency: Double) -> Float? {
        guard frequency > 0 else { return nil }
        let lag = Int((sampleRate / frequency).rounded())
        guard lag - 2 >= 1, lag + 2 < maxLag else { return nil }
        return cmnd[(lag - 2)...(lag + 2)].min()
    }

    /// Hann-windowed Goertzel power at one frequency. Used for harmonic evidence, so only ratios matter.
    static func bandPower(_ samples: [Float], frequency: Double, sampleRate: Double) -> Float {
        let count = samples.count
        guard count > 1, frequency > 0 else { return 0 }
        let coefficient = 2 * cos(2 * Double.pi * frequency / sampleRate)
        var s1 = 0.0, s2 = 0.0
        let denominator = Double(count - 1)
        for (index, sample) in samples.enumerated() {
            let window = 0.5 * (1 - cos(2 * Double.pi * Double(index) / denominator))
            let s = Double(sample) * window + coefficient * s1 - s2
            s2 = s1
            s1 = s
        }
        return Float(max(0, s1 * s1 + s2 * s2 - coefficient * s1 * s2))
    }
}
