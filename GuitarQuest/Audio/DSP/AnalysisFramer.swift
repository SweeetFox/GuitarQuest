import Foundation

/// Turns a stream of arbitrarily sized input buffers into overlapping fixed-size frames
/// and tracks each frame's absolute sample index (used for timestamps).
struct AnalysisFramer {
    let frameSize: Int
    let hop: Int

    private var storage: [Float] = []
    /// Absolute sample index of `storage[0]`.
    private var storageStart = 0
    private var nextFrameStart = 0
    /// Absolute index one past the last appended sample.
    private(set) var totalSamples = 0

    init(frameSize: Int, hop: Int) {
        precondition(frameSize > 0 && hop > 0)
        self.frameSize = frameSize
        self.hop = hop
        storage.reserveCapacity(frameSize * 2)
    }

    mutating func append(_ samples: [Float]) {
        storage.append(contentsOf: samples)
        totalSamples += samples.count
    }

    /// The next complete frame, or nil if more input is needed.
    mutating func nextFrame() -> (start: Int, samples: [Float])? {
        guard nextFrameStart + frameSize <= totalSamples else {
            trim()
            return nil
        }
        let local = nextFrameStart - storageStart
        let frame = Array(storage[local ..< local + frameSize])
        let start = nextFrameStart
        nextFrameStart += hop
        return (start, frame)
    }

    mutating func reset() {
        storage.removeAll(keepingCapacity: true)
        storageStart = totalSamples
        nextFrameStart = totalSamples
    }

    private mutating func trim() {
        let drop = min(nextFrameStart - storageStart, storage.count)
        guard drop > 0 else { return }
        storage.removeFirst(drop)
        storageStart += drop
    }
}
