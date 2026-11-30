import Accelerate

/// Strum onset detector: log-spectral flux against the frame `lag` hops back, an adaptive median threshold,
/// and an energy-rise gate.
///
/// First tuned in simulation over loud, quiet and noisy-room strums, including up-strums and re-strikes of the same
/// chord (47/48 detected, no false triggers, mean timing error +2 ms). `energyRise` has since been raised from 1.1
/// to 1.3 to reject swelling speaker bleed, and the final strum/no-strum decision is made in `StrumDetector`.
/// Two details matter:
/// • Comparing with the spectrum 3 hops (~15 ms) back, not the previous frame: a strum spreads over ~50 ms of
///   strings, so frame-to-frame changes are too small to stand out.
/// • Reporting the first frame that crosses the threshold, not the flux peak: the peak lands on a later string
///   and reads 30–50 ms late.
final class SpectralFluxOnsetDetector {
    let sampleRate: Double
    let frameSize: Int
    let hop: Int

    /// Threshold = max(minimumFlux, median(recent flux) × sensitivity + delta).
    var sensitivity: Float = 2.0
    var minimumFlux: Float = 0.008
    var delta: Float = 0.002
    /// Absolute gate: frames quieter than this (≈ −50 dBFS) never trigger.
    var noiseGateRMS: Float = 0.003
    /// Frame energy must exceed the minimum of the last ~20 ms by this factor (a sudden upward jump, ≈ 2.3 dB).
    /// This rejects flux spikes in steady noise and in sustained or slowly swelling audio.
    var energyRise: Float = 1.3
    /// Ignore re-triggers within this time. A single strum smears over ~50 ms.
    var minimumInterOnset: Double = 0.07

    private let lag = 3
    private let historyLength = 32
    private let rmsHistoryLength = 4
    private let warmupFrames = 6

    private let fft: FFTProcessor
    private let bandLow: Int
    private let bandHigh: Int
    /// Ring of the last `lag` log-magnitude spectra (band bins only).
    private var spectra: [[Float]] = []
    private var fluxHistory: [Float] = []
    private var rmsHistory: [Float] = []
    private var framesSeen = 0
    private var lastOnsetStart = Int.min / 2
    /// RMS of the most recent frame passed to `process`.
    private(set) var lastFrameRMS: Float = 0

    init(sampleRate: Double, frameSize: Int = 1024, hop: Int = 256) {
        self.sampleRate = sampleRate
        self.frameSize = frameSize
        self.hop = hop
        fft = FFTProcessor(size: frameSize)
        let binHz = sampleRate / Double(frameSize)
        bandLow = max(1, Int(60 / binHz))
        bandHigh = min(frameSize / 2 - 1, Int(6_000 / binHz))
    }

    /// Feed consecutive frames spaced by `hop`. Returns the onset's absolute sample index when this frame triggers.
    func process(_ frame: [Float], startIndex: Int) -> Int? {
        let power = fft.powerSpectrum(of: frame)
        let scale = 1 / Float(frameSize)
        var logSpectrum = [Float](repeating: 0, count: bandHigh - bandLow + 1)
        for k in bandLow...bandHigh {
            logSpectrum[k - bandLow] = log1pf(100 * sqrtf(power[k]) * scale)
        }

        var rms: Float = 0
        vDSP_rmsqv(frame, 1, &rms, vDSP_Length(frame.count))
        lastFrameRMS = rms
        defer {
            spectra.append(logSpectrum)
            if spectra.count > lag { spectra.removeFirst() }
            rmsHistory.append(rms)
            if rmsHistory.count > rmsHistoryLength { rmsHistory.removeFirst() }
            framesSeen += 1
        }

        guard spectra.count == lag, let reference = spectra.first else { return nil }
        var flux: Float = 0
        for k in logSpectrum.indices {
            let rise = logSpectrum[k] - reference[k]
            if rise > 0 { flux += rise }
        }
        flux /= Float(logSpectrum.count)

        let threshold = max(minimumFlux, Self.median(fluxHistory) * sensitivity + delta)
        let energyFloor = rmsHistory.min() ?? rms
        fluxHistory.append(flux)
        if fluxHistory.count > historyLength { fluxHistory.removeFirst() }

        guard framesSeen >= warmupFrames,
              flux > threshold,
              rms > noiseGateRMS,
              rms > energyFloor * energyRise,
              startIndex - lastOnsetStart >= Int(minimumInterOnset * sampleRate) else { return nil }
        lastOnsetStart = startIndex
        return startIndex + frameSize / 2
    }

    private static func median(_ values: [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}
