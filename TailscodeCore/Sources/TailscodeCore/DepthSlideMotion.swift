import Foundation

/// How a screen that slides in over another from the trailing edge follows a finger and where it goes
/// when the finger lets go. Its place is one number, 0 resting off the edge and 1 covering the window,
/// and the page moves point for point with the finger across the window's whole width. A release that
/// would carry it past `commitShare`, or one thrown faster than `flick`, lands it; the spring it lands
/// on starts at the finger's own speed, and it can be caught again anywhere on its way.
public struct DepthSlideMotion: Sendable, Equatable {
    /// How far the page travels between off the edge and covering the window, in points.
    public let travel: Double

    /// The share a slow release has to reach (with what it was still carrying) to land.
    public static let commitShare = 0.36
    /// A release faster than this, in points a second, goes the way it was moving however far it had come.
    public static let flick = 340.0
    /// How much further a slower release is taken to have meant to go: the distance it covers in this many seconds.
    public static let carry = 0.18
    /// The most the spring may start with, as a multiple of the distance left per second, so a hard flick near
    /// the end lands firmly instead of flying past.
    public static let fastestStart = 28.0
    /// How hard the one thud is felt, as a share of the person's haptic strength: a page snapping into place,
    /// and a lighter one for a page leaving. Neither depends on the throw, so every slide feels the same.
    public static let coverFeel = 1.0
    public static let uncoverFeel = 0.5
    /// How close to its place, in points, a page has to be to be taken as there.
    public static let reach = 0.5

    /// The spring a page snaps into place on, which gives a little as it lands, and the quicker one it
    /// leaves or goes back on, which does not.
    public static let arriving = Spring(response: 0.33, damping: 0.82)
    public static let leaving = Spring(response: 0.3, damping: 0.94)

    public struct Spring: Sendable, Equatable {
        public let response: Double
        public let damping: Double

        public init(response: Double, damping: Double) {
            self.response = response
            self.damping = damping
        }

        /// The same spring as a mass of one on a coil, which is how Core Animation is told of it.
        public var stiffness: Double { pow(2 * Double.pi / response, 2) }
        public var friction: Double { 4 * Double.pi * damping / response }
    }

    public init(width: Double) {
        travel = max(width, 1)
    }

    /// The place for a finger that has moved `translation` points toward landing from where it took hold,
    /// never past either end.
    public func progress(translation: Double, from start: Double = 0) -> Double {
        min(max(start + translation / travel, 0), 1)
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
    /// second, so the page leaves the finger at the finger's speed. A finger still moving away from the
    /// target when it lets go is carried on that way for a moment before the spring brings the page back.
    public func springStart(from progress: Double, to target: Double, velocity: Double) -> Double {
        let left = abs(target - progress) * travel
        guard left >= Self.reach else { return 0 }
        let toward = target >= progress ? velocity : -velocity
        return min(max(toward / left, -Self.fastestStart), Self.fastestStart)
    }

    /// How a page let go of at `progress` travels to `target`: when it first reaches it, which is when it
    /// is felt, and when it is still there for good, which is when the screen under the finger is its own.
    public func flight(
        from progress: Double, to target: Double, velocity: Double, on spring: Spring
    ) -> (arrival: Double, rest: Double) {
        let left = abs(target - progress) * travel
        guard left >= Self.reach else { return (0, 0) }
        var place = StudioSpring(
            from: -left, to: 0, velocity: springStart(from: progress, to: target, velocity: velocity) * left,
            response: spring.response, damping: spring.damping)
        let step = 1.0 / 240
        var (time, arrival) = (0.0, Double?.none)
        while time < 1 {
            place.advance(by: step)
            time += step
            if arrival == nil, place.value >= -4 { arrival = time }
            if place.isSettled(within: Self.reach) { break }
        }
        return (arrival ?? time, time)
    }
}
