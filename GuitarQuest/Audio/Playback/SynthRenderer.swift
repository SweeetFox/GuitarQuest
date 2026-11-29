import AVFoundation
import Accelerate

struct AccompanimentOptions: Sendable {
    /// First chart beat to play.
    var startBeat: Double
    /// Click beats before `startBeat`.
    var countInBeats: Double
    /// 0.5 … 1.0 tempo.
    var rate: Double
    /// Keep clicking for the whole song, not only during the count-in.
    var metronome: Bool
    /// Synth guitar part (strums / riff notes). Off when real stems are loaded.
    var includeGuitar: Bool
    /// Synth bass + drums. Off when real stems are loaded.
    var includeBacking: Bool
}

/// Built-in accompaniment, used when a song has no imported audio.
///
/// Renders the chart offline into mono buffers at the requested tempo, so there is no time-stretch smearing:
/// • guitar: Karplus–Strong plucked strings, strummed across the actual voicing (↓ low→high, ↑ high→low)
/// • backing: root-note bass on every beat plus a simple kick/snare/hat groove
/// • click: count-in (and an optional metronome)
/// Each strum/note waveform is synthesized once and cached, so re-renders (tempo change, seek) are fast.
final class SynthRenderer {
    struct Output {
        let guitar: AVAudioPCMBuffer?
        let backing: AVAudioPCMBuffer?
        let click: AVAudioPCMBuffer?
    }

    let sampleRate: Double
    let format: AVAudioFormat

    private var strumCache: [String: [Float]] = [:]
    private var noteCache: [Int: [Float]] = [:]
    private var bassCache: [Int: [Float]] = [:]
    private lazy var kick: [Float] = makeKick()
    private lazy var snare: [Float] = makeSnare()
    private lazy var hat: [Float] = makeHat()
    private lazy var clickAccent: [Float] = makeClick(frequency: 1_760)
    private lazy var clickNormal: [Float] = makeClick(frequency: 1_320)

    private var fadeSamples: Int { Int(0.008 * sampleRate) }

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    }

    // MARK: Render

    func render(_ chart: SongChart, options: AccompanimentOptions) -> Output {
        let spb = chart.secondsPerBeat / max(0.1, options.rate)       // wall seconds per beat
        let origin = options.startBeat - options.countInBeats            // beat at sample 0
        let endBeat = max(chart.totalBeats, options.startBeat) + 1
        let songFrames = Int(((endBeat - origin) * spb + 2.5) * sampleRate)
        let sampleRate = self.sampleRate

        func index(_ beat: Double) -> Int { Int(((beat - origin) * spb * sampleRate).rounded()) }

        var guitar: AVAudioPCMBuffer?
        if options.includeGuitar, let buffer = makeBuffer(songFrames) {
            let data = buffer.floatChannelData![0]
            renderStrums(chart, from: options.startBeat, into: data, frames: songFrames, index: index)
            renderNotes(chart, from: options.startBeat, into: data, frames: songFrames, index: index)
            normalize(data, frames: songFrames, to: 0.8)
            guitar = buffer
        }

        var backing: AVAudioPCMBuffer?
        if options.includeBacking, let buffer = makeBuffer(songFrames) {
            let data = buffer.floatChannelData![0]
            renderBass(chart, from: options.startBeat, into: data, frames: songFrames, index: index)
            renderDrums(chart, from: options.startBeat, into: data, frames: songFrames, index: index)
            normalize(data, frames: songFrames, to: 0.75)
            backing = buffer
        }

        // The click buffer only needs to cover the count-in unless the metronome is on.
        let clickEnd = options.metronome ? endBeat - 1 : options.startBeat
        let clickFrames = options.metronome ? songFrames : index(options.startBeat) + Int(0.3 * sampleRate)
        var click: AVAudioPCMBuffer?
        if clickFrames > 0, clickEnd > origin, let buffer = makeBuffer(clickFrames) {
            let data = buffer.floatChannelData![0]
            var beat = origin
            var count = 0
            while beat < clickEnd - 0.001 {
                let accent = count % chart.beatsPerBar == 0
                mix(accent ? clickAccent : clickNormal, into: data, frames: clickFrames, at: index(beat),
                    gain: beat < options.startBeat ? 0.9 : 0.45)
                beat += 1
                count += 1
            }
            click = buffer
        }
        return Output(guitar: guitar, backing: backing, click: click)
    }

    private func renderStrums(_ chart: SongChart, from startBeat: Double, into data: UnsafeMutablePointer<Float>,
                              frames: Int, index: (Double) -> Int) {
        struct Hit { let beat: Double; let event: ChordEvent; let direction: StrumDirection }
        var hits: [Hit] = []
        for event in chart.chordEvents {
            for strum in event.strums where strum.direction != .hold {
                hits.append(Hit(beat: event.beat + strum.offset, event: event, direction: strum.direction))
            }
        }
        hits.sort { $0.beat < $1.beat }

        for (i, hit) in hits.enumerated() where hit.beat >= startBeat - 0.001 {
            guard let shape = hit.event.chord else { continue }
            let start = index(hit.beat)
            // Each strum rings until the next one (a real guitarist re-strikes the same strings).
            let next = i + 1 < hits.count ? index(hits[i + 1].beat) : start + Int(2.5 * sampleRate)
            let wave = strumWave(shape, direction: hit.direction, palmMuted: hit.event.palmMuted, tuning: chart.tuning)
            mix(wave, into: data, frames: frames, at: start, maxLength: max(1, next - start) + fadeSamples,
                gain: hit.direction == .up ? 0.7 : 1)
        }
    }

    private func renderNotes(_ chart: SongChart, from startBeat: Double, into data: UnsafeMutablePointer<Float>,
                             frames: Int, index: (Double) -> Int) {
        let notes = chart.noteEvents
        for (i, note) in notes.enumerated() where note.beat >= startBeat - 0.001 {
            let start = index(note.beat)
            var length = index(note.beat + note.durationBeats) - start
            if i + 1 < notes.count { length = min(length, index(notes[i + 1].beat) - start) }
            mix(noteWave(note.midiNote(in: chart.tuning)), into: data, frames: frames, at: start,
                maxLength: max(1, length) + fadeSamples, gain: 0.9)
        }
    }

    private func renderBass(_ chart: SongChart, from startBeat: Double, into data: UnsafeMutablePointer<Float>,
                            frames: Int, index: (Double) -> Int) {
        for event in chart.chordEvents where event.endBeat > startBeat {
            guard let shape = event.chord else { continue }
            let root = ChordTarget(shape: shape, tuning: chart.tuning).root
            var beat = event.beat
            while beat < event.endBeat - 0.001 {
                if beat >= startBeat - 0.001 {
                    let start = index(beat)
                    let length = index(min(beat + 1, event.endBeat)) - start
                    mix(bassWave(root), into: data, frames: frames, at: start, maxLength: max(1, length) + fadeSamples, gain: 0.6)
                }
                beat += 1
            }
        }
    }

    private func renderDrums(_ chart: SongChart, from startBeat: Double, into data: UnsafeMutablePointer<Float>,
                             frames: Int, index: (Double) -> Int) {
        let beatsPerBar = chart.beatsPerBar
        var beat = (max(0, startBeat) * 2).rounded(.up) / 2       // first eighth note at/after the start
        while beat < chart.totalBeats - 0.001 {
            let start = index(beat)
            let onBeat = beat.truncatingRemainder(dividingBy: 1) == 0
            mix(hat, into: data, frames: frames, at: start, gain: onBeat ? 0.35 : 0.22)
            if onBeat {
                let position = Int(beat) % beatsPerBar
                if position == 0 || (beatsPerBar == 4 && position == 2) {
                    mix(kick, into: data, frames: frames, at: start, gain: 0.9)
                } else if position % 2 == 1 {
                    mix(snare, into: data, frames: frames, at: start, gain: 0.55)
                }
            }
            beat += 0.5
        }
    }

    // MARK: Instruments

    /// Karplus–Strong plucked string. Brightness 0…1 low-passes the noise burst (pick vs. thumb).
    private func pluck(midi: Int, duration: Double, damping: Float, brightness: Float) -> [Float] {
        let frequency = MIDINote.frequency(of: midi)
        // The two-point average adds half a sample of delay; compensating keeps the synth in tune.
        let period = max(2, Int((sampleRate / frequency - 0.5).rounded()))
        let count = max(period, Int(duration * sampleRate))

        var delay = [Float](repeating: 0, count: period)
        var smooth: Float = 0
        for i in 0..<period {
            smooth += brightness * (Float.random(in: -1...1) - smooth)
            delay[i] = smooth
        }
        let mean = delay.reduce(0, +) / Float(period)
        for i in 0..<period { delay[i] -= mean }

        var out = [Float](repeating: 0, count: count)
        var position = 0
        for n in 0..<count {
            let next = position + 1 == period ? 0 : position + 1
            let current = delay[position]
            out[n] = current
            delay[position] = damping * 0.5 * (current + delay[next])
            position = next
        }
        let release = count / 5
        for i in 0..<release { out[count - release + i] *= Float(release - i) / Float(release) }
        return out
    }

    private func strumWave(_ shape: ChordShape, direction: StrumDirection, palmMuted: Bool, tuning: Tuning) -> [Float] {
        let key = "\(shape.id)|\(direction.rawValue)|\(palmMuted)|\(tuning.id)"
        if let cached = strumCache[key] { return cached }

        let isMute = direction == .mute
        let duration = isMute ? 0.06 : (palmMuted ? 0.3 : 2.0)
        let damping: Float = isMute ? 0.6 : (palmMuted ? 0.9 : 0.996)
        var notes = shape.frets.indices.compactMap { string -> Int? in
            shape.frets[string] < 0 ? nil : tuning.midiNotes[string] + shape.frets[string]
        }
        if direction == .up { notes = Array(notes.reversed().prefix(4)) }   // up-strums mostly catch the treble strings

        let spread = Int((direction == .up ? 0.008 : 0.012) * sampleRate)    // time between strings
        let length = Int(duration * sampleRate) + spread * notes.count
        var out = [Float](repeating: 0, count: length)
        for (i, midi) in notes.enumerated() {
            let wave = pluck(midi: midi, duration: duration, damping: damping, brightness: palmMuted ? 0.35 : 0.7)
            let offset = i * spread
            let n = min(wave.count, length - offset)
            for j in 0..<n { out[offset + j] += wave[j] * 0.3 }
        }
        strumCache[key] = out
        return out
    }

    private func noteWave(_ midi: Int) -> [Float] {
        if let cached = noteCache[midi] { return cached }
        let wave = pluck(midi: midi, duration: 1.6, damping: 0.995, brightness: 0.75).map { $0 * 0.6 }
        noteCache[midi] = wave
        return wave
    }

    private func bassWave(_ root: PitchClass) -> [Float] {
        if let cached = bassCache[root.rawValue] { return cached }
        let midi = 28 + (root.rawValue - PitchClass.e.rawValue + 12) % 12      // E1 … D#2
        let frequency = MIDINote.frequency(of: midi)
        let count = Int(0.9 * sampleRate)
        var out = [Float](repeating: 0, count: count)
        for n in 0..<count {
            let t = Double(n) / sampleRate
            let envelope = min(1, t / 0.005) * exp(-t * 3.5)
            let phase = 2 * Double.pi * frequency * t
            out[n] = Float(envelope * (sin(phase) + 0.45 * sin(2 * phase) + 0.2 * sin(3 * phase)) * 0.6)
        }
        bassCache[root.rawValue] = out
        return out
    }

    private func makeKick() -> [Float] {
        let count = Int(0.35 * sampleRate)
        var out = [Float](repeating: 0, count: count)
        var phase = 0.0
        for n in 0..<count {
            let t = Double(n) / sampleRate
            phase += 2 * Double.pi * (50 + 90 * exp(-t * 30)) / sampleRate
            out[n] = Float(sin(phase) * exp(-t * 9))
        }
        return out
    }

    private func makeSnare() -> [Float] {
        let count = Int(0.2 * sampleRate)
        return (0..<count).map { n in
            let t = Double(n) / sampleRate
            let noise = Double.random(in: -1...1) * exp(-t * 22) * 0.6
            let body = sin(2 * Double.pi * 180 * t) * exp(-t * 30) * 0.4
            return Float(noise + body)
        }
    }

    private func makeHat() -> [Float] {
        let count = Int(0.05 * sampleRate)
        var previous = 0.0
        return (0..<count).map { n in
            let t = Double(n) / sampleRate
            let noise = Double.random(in: -1...1)
            let highPassed = noise - previous                         // first difference: crude high-pass
            previous = noise
            return Float(highPassed * exp(-t * 70) * 0.4)
        }
    }

    private func makeClick(frequency: Double) -> [Float] {
        let count = Int(0.04 * sampleRate)
        return (0..<count).map { n in
            let t = Double(n) / sampleRate
            return Float(sin(2 * Double.pi * frequency * t) * exp(-t * 60))
        }
    }

    // MARK: Buffer helpers

    private func makeBuffer(_ frames: Int) -> AVAudioPCMBuffer? {
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        vDSP_vclr(buffer.floatChannelData![0], 1, vDSP_Length(frames))
        return buffer
    }

    /// dest[start…] += source × gain, optionally truncated to `maxLength` with a short fade (no clicks).
    private func mix(_ source: [Float], into dest: UnsafeMutablePointer<Float>, frames: Int, at start: Int,
                     maxLength: Int? = nil, gain: Float) {
        guard start < frames else { return }
        let sourceOffset = max(0, -start)
        let destStart = max(0, start)
        var length = source.count - sourceOffset
        if let maxLength { length = min(length, maxLength - sourceOffset) }
        length = min(length, frames - destStart)
        guard length > 0 else { return }

        let fade = min(length, fadeSamples)
        let body = length - fade
        var g = gain
        source.withUnsafeBufferPointer { src in
            let s = src.baseAddress! + sourceOffset
            let d = dest + destStart
            if body > 0 { vDSP_vsma(s, 1, &g, d, 1, d, 1, vDSP_Length(body)) }
            for i in 0..<fade {
                let ramp = Float(fade - i) / Float(fade)
                d[body + i] += s[body + i] * gain * ramp
            }
        }
    }

    private func normalize(_ data: UnsafeMutablePointer<Float>, frames: Int, to target: Float) {
        var peak: Float = 0
        vDSP_maxmgv(data, 1, &peak, vDSP_Length(frames))
        guard peak > 1e-6 else { return }
        var scale = target / peak
        vDSP_vsmul(data, 1, &scale, data, 1, vDSP_Length(frames))
    }
}
