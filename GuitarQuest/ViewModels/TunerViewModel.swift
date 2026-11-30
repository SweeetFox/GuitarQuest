import Foundation
import Observation

@MainActor
@Observable
final class TunerViewModel {
    enum Mode: String, CaseIterable, Identifiable {
        case strings, chromatic
        var id: String { rawValue }
    }

    enum Status: Equatable {
        case idle, listening, denied
        case failed(String)
    }

    struct Reading: Equatable {
        var noteName: String
        var octave: Int
        var frequency: Double
        var targetFrequency: Double
        /// Smoothed deviation from the target (−50 … +50 shown on the gauge).
        var cents: Double
        /// String being tuned (strings mode).
        var stringIndex: Int?
    }

    nonisolated static let inTuneCents: Double = 3
    /// Hysteresis: once green, stay green until the pitch drifts past this.
    nonisolated static let releaseCents: Double = 7
    /// Must stay within ±3 ¢ this long before we call it "in tune" (no flicker).
    nonisolated static let holdTime: TimeInterval = 0.35
    /// Distant playing has more room reverb in it, so periodicity is a little lower than right at the strings.
    /// The 5-frame median below removes the occasional bad frame this lets through.
    nonisolated static let minimumConfidence: Double = 0.8
    private static let referenceKey = "tuner.referenceA4"
    private static let tuningKey = "tuner.tuningID"

    private(set) var status: Status = .idle
    private(set) var mode: Mode = .strings
    private(set) var tuning: Tuning
    /// nil = auto-detect the nearest string.
    private(set) var selectedString: Int?
    private(set) var reading: Reading?
    private(set) var hasSignal = false
    private(set) var isInTune = false
    private(set) var tunedStrings: Set<Int> = []
    private(set) var referenceA4: Double
    /// Mic Boost / Sensitivity slider value (0…1).
    private(set) var sensitivity: Double = MicSensitivity.stored
    /// Input meter, 0…1 on a dBFS scale: current level and the gate it must cross.
    private(set) var inputLevel: Double = 0
    private(set) var gateLevel: Double = 0

    @ObservationIgnored private let engine = TunerEngine()
    @ObservationIgnored private var recentFrequencies: [Double] = []
    @ObservationIgnored private var smoothedCents: Double?
    @ObservationIgnored private var currentTargetMidi: Int?
    @ObservationIgnored private var inTuneSince: Date?
    @ObservationIgnored private var lastSignalDate = Date.distantPast
    @ObservationIgnored private var wantsToRun = false

    init(tuning: Tuning? = nil) {
        let defaults = UserDefaults.standard
        let storedA4 = defaults.double(forKey: Self.referenceKey)
        referenceA4 = (430...450).contains(storedA4) ? storedA4 : 440
        self.tuning = tuning ?? Tuning.with(id: defaults.string(forKey: Self.tuningKey) ?? Tuning.standard.id)
    }

    var allStringsTuned: Bool { tunedStrings.count == tuning.midiNotes.count }

    // MARK: Lifecycle

    func start() async {
        wantsToRun = true
        guard status != .listening else { return }
        let granted = await AudioSessionManager.shared.requestPermission()
        guard wantsToRun else { return }              // the view disappeared while the permission prompt was up
        guard granted else {
            status = .denied
            return
        }
        do {
            try AudioSessionManager.shared.configure(for: .tuner)
            engine.onFrame = { [weak self] frame in
                Task { @MainActor in self?.handle(frame) }
            }
            engine.setSensitivity(sensitivity)
            try engine.start()
            Haptics.prepare()
            status = .listening
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func stop() {
        wantsToRun = false
        engine.stop()
        engine.onFrame = nil
        inputLevel = 0
        if status == .listening {
            status = .idle
            AudioSessionManager.shared.deactivate()
        }
        resetSignal()
    }

    // MARK: User actions

    func setMode(_ newMode: Mode) {
        guard newMode != mode else { return }
        mode = newMode
        Haptics.select()
        resetSignal()
    }

    func select(_ newTuning: Tuning) {
        guard newTuning != tuning else { return }
        tuning = newTuning
        tunedStrings = []
        selectedString = nil
        UserDefaults.standard.set(newTuning.id, forKey: Self.tuningKey)
        Haptics.select()
        resetSignal()
    }

    func selectString(_ index: Int?) {
        selectedString = index
        Haptics.select()
        resetSignal()
    }

    func adjustReference(by delta: Double) {
        referenceA4 = min(450, max(430, referenceA4 + delta))
        UserDefaults.standard.set(referenceA4, forKey: Self.referenceKey)
        Haptics.select()
        resetSignal()
    }

    /// Live slider updates; persisted for the Tuner and Song Play.
    func setSensitivity(_ value: Double) {
        sensitivity = min(1, max(0, value))
        MicSensitivity.stored = sensitivity
        engine.setSensitivity(sensitivity)
    }

    // MARK: Pitch handling

    private func handle(_ frame: TunerFrame) {
        guard status == .listening else { return }
        // Fast attack, slower release, so the meter is readable.
        let level = LevelScale.position(frame.level)
        inputLevel = level > inputLevel ? level : inputLevel + 0.25 * (level - inputLevel)
        gateLevel = LevelScale.position(frame.gate)
        handle(frame.estimate)
    }

    private func handle(_ estimate: PitchEstimate?) {
        guard status == .listening else { return }
        let now = Date()
        guard let estimate, estimate.confidence >= Self.minimumConfidence,
              (50...1_500).contains(estimate.frequency) else {
            // Hold the last reading briefly so the needle doesn't drop between frames.
            if now.timeIntervalSince(lastSignalDate) > 0.6 { resetSignal() }
            return
        }
        lastSignalDate = now

        // Median of the last 5 estimates removes single-frame octave glitches. A real jump resets it.
        if let median = recentFrequencies.median, abs(1200 * log2(estimate.frequency / median)) > 50 {
            recentFrequencies.removeAll()
            smoothedCents = nil
        }
        recentFrequencies.append(estimate.frequency)
        if recentFrequencies.count > 5 { recentFrequencies.removeFirst() }
        guard let frequency = recentFrequencies.median else { return }

        let target = resolveTarget(for: frequency)
        if target.midi != currentTargetMidi {
            currentTargetMidi = target.midi
            smoothedCents = nil
            inTuneSince = nil
            isInTune = false
        }
        let rawCents = 1200 * log2(frequency / target.frequency)
        let cents = smoothedCents.map { $0 + 0.3 * (rawCents - $0) } ?? rawCents
        smoothedCents = cents

        let pitchClass = MIDINote.pitchClass(of: target.midi)
        let useFlats = tuning == .halfStepDown && mode == .strings
        reading = Reading(noteName: useFlats ? pitchClass.flatName : pitchClass.name,
                          octave: target.midi / 12 - 1,
                          frequency: frequency,
                          targetFrequency: target.frequency,
                          cents: cents,
                          stringIndex: target.string)
        hasSignal = true
        updateInTune(cents: cents, string: target.string, now: now)
    }

    private func resolveTarget(for frequency: Double) -> (midi: Int, frequency: Double, string: Int?) {
        let midiValue = MIDINote.midiValue(for: frequency, a4: referenceA4)
        switch mode {
        case .chromatic:
            let midi = Int(midiValue.rounded())
            return (midi, MIDINote.frequency(of: midi, a4: referenceA4), nil)
        case .strings:
            let notes = tuning.midiNotes
            let index = selectedString ?? notes.indices.min {
                abs(midiValue - Double(notes[$0])) < abs(midiValue - Double(notes[$1]))
            } ?? 0
            let midi = notes[index]
            return (midi, MIDINote.frequency(of: midi, a4: referenceA4), index)
        }
    }

    private func updateInTune(cents: Double, string: Int?, now: Date) {
        let deviation = abs(cents)
        if deviation <= Self.inTuneCents {
            if inTuneSince == nil { inTuneSince = now }
            if !isInTune, let since = inTuneSince, now.timeIntervalSince(since) >= Self.holdTime {
                isInTune = true
                Haptics.click()
                if let string {
                    let wasComplete = allStringsTuned
                    tunedStrings.insert(string)
                    if !wasComplete && allStringsTuned { Haptics.success() }
                }
            }
        } else {
            inTuneSince = nil
            if deviation > Self.releaseCents { isInTune = false }
        }
    }

    private func resetSignal() {
        hasSignal = false
        isInTune = false
        inTuneSince = nil
        smoothedCents = nil
        currentTargetMidi = nil
        recentFrequencies.removeAll()
    }
}

private extension Array where Element == Double {
    var median: Double? {
        guard !isEmpty else { return nil }
        let sorted = self.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}
