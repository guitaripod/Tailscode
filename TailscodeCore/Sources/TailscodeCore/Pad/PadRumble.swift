import Foundation

/// What a pad can be felt to do, by name. A pattern is told as beats and played by whatever the pad has: two
/// motors, one of them deep and one of them sharp, or an engine that takes both together.
public enum PadRumble: String, CaseIterable, Sendable {
    /// The ring came to something.
    case tick
    /// A button did what it says.
    case press
    /// There is nothing that way, or it may not be done.
    case refuse
    /// Something was held for as long as it takes.
    case settled
    case blow
    case heavy
    case `break`
    case roar
    case heartbeat
    case victory

    /// One push of the motors.
    public struct Beat: Equatable, Sendable {
        public let at: TimeInterval
        public let lasts: TimeInterval
        /// The heavy motor and the light one, each from 0 to 1.
        public let deep: Double
        public let sharp: Double
        /// What is left of it at its end, so a beat can die away or swell.
        public let ends: Double

        init(_ at: TimeInterval, _ lasts: TimeInterval, deep: Double = 0, sharp: Double = 0, ends: Double = 1) {
            self.at = at
            self.lasts = lasts
            self.deep = deep
            self.sharp = sharp
            self.ends = ends
        }

        func share(at time: TimeInterval) -> Double {
            guard time >= at, time < at + lasts, lasts > 0 else { return 0 }
            return 1 + (ends - 1) * (time - at) / lasts
        }
    }

    public var beats: [Beat] {
        switch self {
        case .tick: return [Beat(0, 0.012, sharp: 0.22)]
        case .press: return [Beat(0, 0.022, deep: 0.12, sharp: 0.42)]
        case .refuse: return [Beat(0, 0.035, deep: 0.3, sharp: 0.1), Beat(0.075, 0.035, deep: 0.3, sharp: 0.1)]
        case .settled: return [Beat(0, 0.05, deep: 0.35, sharp: 0.6, ends: 0.3)]
        case .blow: return [Beat(0, 0.09, deep: 0.45, sharp: 0.75, ends: 0.15)]
        case .heavy: return [Beat(0, 0.05, deep: 1, sharp: 0.9), Beat(0.05, 0.24, deep: 0.85, sharp: 0.2, ends: 0.05)]
        case .break:
            return [
                Beat(0, 0.06, deep: 1, sharp: 1), Beat(0.07, 0.05, sharp: 0.9, ends: 0.3), Beat(0.14, 0.05, sharp: 0.7, ends: 0.3),
                Beat(0.12, 0.5, deep: 0.8, sharp: 0.1, ends: 0),
            ]
        case .roar:
            return [
                Beat(0, 0.35, deep: 0.3, sharp: 0.1, ends: 3), Beat(0.35, 0.65, deep: 0.9, sharp: 0.35),
                Beat(1, 0.6, deep: 0.9, sharp: 0.3, ends: 0),
            ]
        case .heartbeat: return [Beat(0, 0.07, deep: 0.6, ends: 0.2), Beat(0.19, 0.1, deep: 0.42, ends: 0.1)]
        case .victory:
            return [
                Beat(0, 0.08, deep: 0.3, sharp: 0.6), Beat(0.16, 0.08, deep: 0.35, sharp: 0.7), Beat(0.32, 0.08, deep: 0.4, sharp: 0.8),
                Beat(0.48, 0.6, deep: 0.8, sharp: 0.7, ends: 0),
            ]
        }
    }

    public var lasts: TimeInterval { beats.map { $0.at + $0.lasts }.max() ?? 0 }

    /// How hard each motor turns this long after it began.
    public func force(at time: TimeInterval) -> (deep: Double, sharp: Double) {
        beats.reduce((0, 0)) { force, beat in
            let share = beat.share(at: time)
            return (max(force.0, min(1, beat.deep * share)), max(force.1, min(1, beat.sharp * share)))
        }
    }
}

/// The rumbles under way at once, for a pad whose motors are set by hand many times a second. The strongest
/// of them is what is felt.
public struct PadRumbleMix: Sendable {
    private var playing: [(pattern: PadRumble, since: TimeInterval, strength: Double)] = []

    public init() {}

    public var isPlaying: Bool { !playing.isEmpty }

    public mutating func play(_ pattern: PadRumble, strength: Double, at time: TimeInterval) {
        playing.removeAll { $0.pattern == pattern }
        playing.append((pattern, time, min(1, max(0, strength))))
    }

    public mutating func force(at time: TimeInterval) -> (deep: Double, sharp: Double) {
        playing.removeAll { time - $0.since >= $0.pattern.lasts }
        return playing.reduce((0, 0)) { force, each in
            let own = each.pattern.force(at: time - each.since)
            return (max(force.0, own.deep * each.strength), max(force.1, own.sharp * each.strength))
        }
    }

    public mutating func stop() { playing = [] }
}
