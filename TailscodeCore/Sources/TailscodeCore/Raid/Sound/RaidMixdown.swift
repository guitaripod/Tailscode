import Foundation

/// The raid's sound made without a speaker, as fast as it can be: the same mixer on a clock that only
/// moves when it is told to. A film is given its sound by it, and so is a test.
public final class RaidMixdown {
    private final class Time: @unchecked Sendable {
        private let lock = NSLock()
        private var held = 0.0
        var seconds: Double {
            get { lock.withLock { held } }
            set { lock.withLock { held = newValue } }
        }
    }

    public let mixer: RaidMixer
    private let time = Time()
    private var frames = 0
    /// What has been mixed so far, left and right in turn.
    public private(set) var samples: [Float] = []

    public convenience init() { self.init(pieces: RaidScore.pieces) }

    init(pieces: [RaidTrack: RaidPiece]) {
        mixer = RaidMixer(pieces: pieces, live: false, now: { [time] in time.seconds })
        mixer.wake()
        for family in RaidFamily.allCases { mixer.prepare(family) }
        while !mixer.isReady { _ = mixer.keepUp() }
        advance(to: Self.opening)
        samples.removeAll()
    }

    /// The mixer hears its first sink a moment before the first sound is asked of it.
    private static let opening = 0.05

    /// Seconds from the beginning of what `samples` holds.
    public var now: Double { time.seconds - Self.opening }

    /// Mixes up to `seconds` from the beginning. The mixer's own times are `opening` later than these;
    /// `run` takes care of that for a script.
    public func advance(to seconds: Double) {
        let goal = Int(((samples.isEmpty && frames == 0 ? 0 : Self.opening) + seconds) * RaidMixer.rate)
        var room = [Float](repeating: 0, count: 1024)
        while frames < goal {
            let count = min(512, goal - frames)
            _ = mixer.keepUp()
            room.withUnsafeMutableBufferPointer {
                mixer.render(into: $0.baseAddress!, frames: count, at: Double(frames) / RaidMixer.rate)
            }
            samples.append(contentsOf: room[0..<count * 2])
            frames += count
            time.seconds = Double(frames) / RaidMixer.rate
        }
    }

    /// Plays a script through and `tail` seconds past its last call.
    public func run(_ calls: [RaidSoundCall], tail: Double = 4) {
        for call in calls {
            if call.time - Self.ahead > now { advance(to: call.time - Self.ahead) }
            call.moved(by: Self.opening).say(to: mixer)
        }
        advance(to: (calls.last?.time ?? 0) + tail)
    }

    /// How long before its moment a call is made, so a blow falls on its sample and a track that is
    /// asked for now begins now.
    private static let ahead = 0.03

    /// What was mixed as a WAV file of 24 bits.
    public func wav() -> Data {
        var data = Data(capacity: 44 + samples.count * 3)
        func put(_ text: String) { data.append(contentsOf: Array(text.utf8)) }
        func put32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func put16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }
        let bytes = samples.count * 3
        put("RIFF")
        put32(36 + bytes)
        put("WAVEfmt ")
        put32(16)
        put16(1)
        put16(2)
        put32(Int(RaidMixer.rate))
        put32(Int(RaidMixer.rate) * 6)
        put16(6)
        put16(24)
        put("data")
        put32(bytes)
        for sample in samples {
            let value = Int32((max(-1, min(1, sample)) * 8_388_607).rounded())
            data.append(UInt8(truncatingIfNeeded: value))
            data.append(UInt8(truncatingIfNeeded: value >> 8))
            data.append(UInt8(truncatingIfNeeded: value >> 16))
        }
        return data
    }
}
