import Accelerate

/// 12-bin pitch-class profile (chromagram) from a long FFT frame.
///
/// Only spectral *peaks* are counted, each weighted by how close it sits to an equal-tempered semitone
/// and log-compressed. Loud low strings therefore don't drown out the quieter chord tones above them.
final class ChromagramAnalyzer {
    let sampleRate: Double
    let fftSize: Int
    private let fft: FFTProcessor
    private let binPitchClass: [Int]
    private let binWeight: [Float]
    private let minBin: Int
    private let maxBin: Int

    init(sampleRate: Double, fftSize: Int = 8192, minFrequency: Double = 70, maxFrequency: Double = 2_500) {
        self.sampleRate = sampleRate
        self.fftSize = fftSize
        fft = FFTProcessor(size: fftSize)

        let binHz = sampleRate / Double(fftSize)
        let half = fftSize / 2
        let lo = max(2, Int(minFrequency / binHz))
        let hi = min(half - 2, Int(maxFrequency / binHz))
        var pitchClasses = [Int](repeating: -1, count: half)
        var weights = [Float](repeating: 0, count: half)
        for k in lo...hi {
            let midi = MIDINote.midiValue(for: Double(k) * binHz)
            let nearest = midi.rounded()
            let deviation = abs(midi - nearest)                         // 0 … 0.5 semitone
            pitchClasses[k] = (Int(nearest) % 12 + 12) % 12
            weights[k] = Float(max(0, cos(deviation * .pi)))            // 1 at the centre, 0 halfway between semitones
        }
        binPitchClass = pitchClasses
        binWeight = weights
        minBin = lo
        maxBin = hi
    }

    /// Normalized chroma (max = 1). All zeros means silence.
    func chroma(of frame: [Float]) -> [Float] {
        let power = fft.powerSpectrum(of: frame)
        var peak: Float = 0
        vDSP_maxv(power, 1, &peak, vDSP_Length(power.count))
        var chroma = [Float](repeating: 0, count: 12)
        guard peak > 1e-12 else { return chroma }

        let floor = peak * 1e-4                                        // ignore anything 40 dB below the peak
        let scale = 1 / Float(fftSize)
        for k in minBin...maxBin {
            let p = power[k]
            guard p > floor, p > power[k - 1], p >= power[k + 1], binWeight[k] > 0 else { continue }
            let magnitude = sqrtf(p) * scale
            chroma[binPitchClass[k]] += binWeight[k] * log1pf(1_000 * magnitude)
        }
        let maxValue = chroma.max() ?? 0
        guard maxValue > 0 else { return chroma }
        return chroma.map { $0 / maxValue }
    }
}
