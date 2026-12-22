import CRaidMix
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// Where the score is at some moment: what is heard then, not what is being mixed.
public struct RaidBeat: Sendable, Equatable {
    /// What is playing, or nil in the silence between two tracks, which keeps a beat too.
    public var track: RaidTrack?
    /// Bars and beats since the track began, through every round of its loop; the beat counts from 0
    /// inside its bar.
    public var bar: Int
    public var beat: Int
    /// How far through the beat, from 0 up to but not 1.
    public var share: Double
    /// The bar of the piece itself, which is what its `peaks` are counted in.
    public var place: Int
    /// How long this beat lasts, in seconds.
    public var length: Double
    /// How many beats there have been since the mixer woke, over every track. It never goes back.
    public var count: Double

    public var isDownbeat: Bool { beat == 0 }
}

/// The mixer's C half, freed when the last of the mixer and its clock lets go.
final class RaidMixKernel: @unchecked Sendable {
    let raw: OpaquePointer

    init() {
        guard let made = ts_mix_new() else { fatalError("no memory for the raid's mixer") }
        raw = made
    }

    deinit { ts_mix_free(raw) }
}

/// The tracks that have played and the one that is about to, on the mixer's count of frames.
struct RaidTimeline {
    struct Stretch {
        var track: RaidTrack?
        var piece: RaidPiece
        /// The frame of the mix its first frame sounds on.
        var origin: Double
        /// How far into the track that is.
        var skipped: Double
        /// The count of beats at its start.
        var count: Double

        func played(at frame: Double) -> Double { frame - origin + skipped }
    }

    private(set) var stretches: [Stretch]

    init(at origin: Double = 0) {
        stretches = [Stretch(track: nil, piece: .still(bpm: 100), origin: origin, skipped: 0, count: 0)]
    }

    private func index(at frame: Double) -> Int { stretches.lastIndex { $0.origin <= frame } ?? 0 }

    func track(at frame: Double) -> RaidTrack? { stretches[index(at: frame)].track }

    var last: Stretch { stretches[stretches.count - 1] }

    /// Has `piece` begin at `origin`, in place of anything that was still to come.
    mutating func begin(_ track: RaidTrack?, _ piece: RaidPiece, at origin: Double, skipping skipped: Double) {
        let oldest = stretches[0].origin
        stretches.removeAll { $0.origin >= origin && $0.origin > oldest }
        let count = (beat(at: origin).count - 1e-4).rounded(.up)
        stretches.append(Stretch(track: track, piece: piece, origin: origin, skipped: skipped, count: count))
        if stretches.count > 4 { stretches.removeFirst(stretches.count - 4) }
    }

    func beat(at frame: Double) -> RaidBeat {
        let stretch = stretches[index(at: frame)]
        let piece = stretch.piece
        let (index, share) = piece.beat(at: max(0, stretch.played(at: frame)))
        let first = stretch.skipped > 0 ? piece.beat(at: stretch.skipped).index : 0
        let inPiece = index < piece.beats.count ? index : piece.introBeats + (index - piece.introBeats) % max(1, piece.loopBeats)
        return RaidBeat(
            track: stretch.track, bar: index / piece.beatsPerBar, beat: index % piece.beatsPerBar, share: share,
            place: inPiece / piece.beatsPerBar,
            length: (piece.played(beat: index + 1) - piece.played(beat: index)) / RaidMixer.rate,
            count: stretch.count + Double(index - first) + share)
    }

    /// The first frame after `frame` that falls on a beat cut into `division`, or on every
    /// `beats`th beat of a bar when that is asked for.
    func next(after frame: Double, division: Int, bars: Bool = false) -> Double {
        let at = index(at: frame)
        let stretch = stretches[at]
        let piece = stretch.piece
        let played = max(0, stretch.played(at: frame))
        var (index, share) = piece.beat(at: played)
        let found: Double
        if bars {
            index += piece.beatsPerBar - index % piece.beatsPerBar
            found = piece.played(beat: index)
        } else {
            let parts = Double(max(1, division))
            var part = (share * parts + 1e-6).rounded(.down) + 1
            if part >= parts {
                part = 0
                index += 1
            }
            let start = piece.played(beat: index)
            share = part / parts
            found = start + (piece.played(beat: index + 1) - start) * share
        }
        let mixed = stretch.origin - stretch.skipped + found
        if at + 1 < stretches.count, mixed > stretches[at + 1].origin { return stretches[at + 1].origin }
        return mixed
    }
}

/// The beat the fight is fitted to. It answers for what is being heard at a moment of the host's
/// clock, the sink's own delay and the limiter's included, and goes on answering when nothing is:
/// sound turned off, no device, another app's music.
public final class RaidClock: @unchecked Sendable {
    let kernel: RaidMixKernel
    private let lock = NSLock()
    private var timeline = RaidTimeline()
    private var lastHost = -Double.infinity
    private var lastFrame = -Double.infinity
    /// A beat less than this many frames away is the one the caller already has: the mapping moves by
    /// microseconds between two questions.
    private static let same = 48.0

    init(kernel: RaidMixKernel) { self.kernel = kernel }

    /// Seconds of the clock the frames are timed by: `CACurrentMediaTime` on Apple's systems,
    /// `CLOCK_MONOTONIC` elsewhere.
    public static func hostNow() -> Double {
        #if canImport(Darwin)
            return Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9
        #else
            var time = timespec()
            clock_gettime(CLOCK_MONOTONIC, &time)
            return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
        #endif
    }

    /// The frame of the mix that is heard at `host`.
    func frame(at host: Double) -> Double {
        let mapping = ts_mix_clock(kernel.raw)
        return Double(mapping.frame) + (host - mapping.host) * RaidMixer.rate
    }

    /// When frame `frame` of the mix is heard.
    func host(of frame: Double) -> Double {
        let mapping = ts_mix_clock(kernel.raw)
        return mapping.host + (frame - Double(mapping.frame)) / RaidMixer.rate
    }

    /// What is heard at `host`. Asked about later and later moments it never goes back, however the
    /// sink's idea of its own delay moves.
    public func beat(at host: Double) -> RaidBeat {
        var frame = frame(at: host)
        return lock.withLock {
            if host >= lastHost {
                frame = max(frame, lastFrame)
                lastHost = host
                lastFrame = frame
            }
            return timeline.beat(at: frame)
        }
    }

    /// The first moment after `host` that falls on a beat, or on a half of one with `division` 2, a
    /// quarter with 4.
    public func nextBeat(after host: Double, division: Int = 1) -> Double {
        let frame = frame(at: host) + Self.same
        return self.host(of: lock.withLock { timeline.next(after: frame, division: division) })
    }

    /// The first moment after `host` that a bar begins.
    public func nextBar(after host: Double) -> Double {
        let frame = frame(at: host) + Self.same
        return self.host(of: lock.withLock { timeline.next(after: frame, division: 1, bars: true) })
    }

    /// How long after a sound is mixed it is heard, as the sink last had it: what is asked for later
    /// than this ahead of its moment comes late.
    public var latency: Double {
        let mapping = ts_mix_clock(kernel.raw)
        guard mapping.sounding else { return 0 }
        return max(0, mapping.host + Double(mapping.next - mapping.frame) / RaidMixer.rate - Self.hostNow())
    }

    func restart() {
        lock.withLock {
            timeline = RaidTimeline()
            lastHost = -.infinity
            lastFrame = -.infinity
        }
    }

    func track(at frame: Double) -> RaidTrack? { lock.withLock { timeline.track(at: frame) } }

    var last: RaidTimeline.Stretch { lock.withLock { timeline.last } }

    /// Where a track that enters as `entry` says begins, no earlier than `soonest`.
    func entry(_ entry: RaidEntry, after soonest: Double) -> Double {
        lock.withLock {
            switch entry {
            case .now: soonest
            case .nextBeat: timeline.next(after: soonest - 1, division: 1)
            case .nextBar: timeline.next(after: soonest - 1, division: 1, bars: true)
            }
        }
    }

    func begin(_ track: RaidTrack?, _ piece: RaidPiece, at origin: Double, skipping skipped: Double) {
        lock.withLock { timeline.begin(track, piece, at: origin, skipping: skipped) }
    }
}
