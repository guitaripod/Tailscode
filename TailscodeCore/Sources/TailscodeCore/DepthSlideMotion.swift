import Foundation

/// How a screen that slides in over another from the trailing edge follows a finger and where it goes
/// when the finger lets go. Its place is one number, 0 resting off the edge and 1 covering the window,
/// and the page moves point for point with the finger across the window's whole width. A release that
/// would carry it past `commitShare`, or one thrown faster than `flick`, lands it; the spring it lands
/// on starts at the finger's own speed, and it lands as hard as it was thrown.
public struct DepthSlideMotion: Sendable, Equatable {
    /// How far the page travels between off the edge and covering the window, in points.
    public let travel: Double

    /// The share a slow release has to reach (with what it was still carrying) to land.
    public static let commitShare = 0.4
    /// A release faster than this, in points a second, goes the way it was moving however far it had come.
    public static let flick = 420.0
    /// How much further a slower release is taken to have meant to go: the distance it covers in this many seconds.
    public static let carry = 0.16
    /// The most the spring may start with, as a multiple of the distance left per second, so a hard flick near
    /// the end lands firmly instead of flying past.
    public static let fastestStart = 28.0
    /// How hard a page set down lands, and how much a throw adds to it, all of it at `fullSpeed` points a second.
    public static let landBase = 0.55
    public static let landExtra = 0.45
    public static let fullSpeed = 2400.0

    public init(width: Double) {
        travel = max(width, 1)
    }

    /// The place for a finger that has moved `translation` points toward landing, never past either end.
    public func progress(translation: Double) -> Double {
        min(max(translation / travel, 0), 1)
    }

    /// Whether a finger that lets go at `progress`, moving `velocity` points a second toward landing, lands
    /// the slide. A flick wins over where the finger stood; otherwise the carry counts for the distance the
    /// finger was still going.
    public func lands(progress: Double, velocity: Double) -> Bool {
        if velocity >= Self.flick { return true }
        if velocity <= -Self.flick { return false }
        return progress + velocity * Self.carry / travel >= Self.commitShare
    }

    /// The speed the spring from `progress` to `target` starts at, as a multiple of the distance left per
    /// second, so the page leaves the finger at the finger's speed. A finger moving away from the target
    /// gives the spring nothing to start with.
    public func springStart(from progress: Double, to target: Double, velocity: Double) -> Double {
        let left = abs(target - progress) * travel
        guard left >= 0.5 else { return 0 }
        let toward = target >= progress ? velocity : -velocity
        return min(max(toward / left, 0), Self.fastestStart)
    }

    /// How long until a page let go at `progress` first reaches `target`, which is when its landing is felt.
    public func arrival(from progress: Double, to target: Double, velocity: Double) -> Double {
        let left = abs(target - progress) * travel
        let toward = (target - progress) * velocity > 0 ? abs(velocity) : 0
        return min(max(left / max(toward, 1), 0.02), 0.2)
    }

    /// How hard a page arriving at `velocity` points a second lands, from 0 to 1.
    public static func landing(velocity: Double) -> Double {
        landBase + min(abs(velocity) / fullSpeed, 1) * landExtra
    }
}
