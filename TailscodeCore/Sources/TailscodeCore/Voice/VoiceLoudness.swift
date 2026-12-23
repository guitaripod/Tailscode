import Foundation

/// How loud a stretch of sound was from moment to moment, played back over the time it took.
///
/// A microphone hands its sound over about twelve times a second, so one loudness for each hand-over
/// makes everything drawn from it step twelve times a second, however often it is drawn. A run keeps
/// a loudness for every `slice` of what was handed over and is read against the clock, so what is
/// drawn moves with the syllables. The last slice stands until the next run comes, and nothing stands
/// longer than `hold` past the run's end, so a stopped stream never leaves the last word glowing.
public struct VoiceLoudness: Sendable, Equatable {
    public static let slice: TimeInterval = 0.016

    private var levels: [Double] = []
    private var start: TimeInterval = 0
    private var until: TimeInterval = 0

    public init() {}

    /// - Parameter levels: a loudness for each slice, oldest first.
    public init(levels: [Double], from start: TimeInterval, hold: TimeInterval) {
        self.levels = levels
        self.start = start
        until = start + Double(levels.count) * Self.slice + hold
    }

    public func value(at time: TimeInterval) -> Double {
        guard time < until, let last = levels.last else { return 0 }
        let index = Int(max(0, time - start) / Self.slice)
        return index < levels.count ? levels[index] : last
    }
}

extension VoicePCM {
    /// How loud each `VoiceLoudness.slice` of a chunk is, on the scale of `rms(of:)`. What is left over at
    /// the end counts as a slice when it is at least half of one, and always when it is all there is.
    public static func loudness(of pcm: Data) -> [Double] {
        let step = max(1, Int(VoiceLoudness.slice * Double(sampleRate))) * bytesPerSample
        let end = pcm.endIndex
        var levels: [Double] = []
        levels.reserveCapacity(pcm.count / step + 1)
        var at = pcm.startIndex
        while end - at >= step / 2 || (levels.isEmpty && end - at >= bytesPerSample) {
            let next = min(at + step, end)
            levels.append(rms(of: pcm[at..<next]))
            at = next
        }
        return levels
    }
}
