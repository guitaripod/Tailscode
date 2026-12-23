import Foundation

/// The right stick as a hand on a page: it takes hold softly, runs as fast as it is pushed and comes to
/// rest softly, told in points for each frame of whatever display shows it.
public struct PadScroll: Sendable {
    /// Points a second with the stick pushed all the way.
    public var fastest: Double
    /// How long the page takes to be up to speed, and to come to rest once the stick is let go.
    public var takesHold = 0.07
    public var letsGo = 0.08

    private var pace = PadStick.rest

    public init(fastest: Double = 2600) { self.fastest = fastest }

    public var isMoving: Bool { !pace.isResting }

    /// How far the page goes in this frame, `y` growing downwards as pages do.
    public mutating func step(_ stick: PadStick, over seconds: Double) -> (x: Double, y: Double) {
        guard seconds > 0 else { return (0, 0) }
        let seconds = min(seconds, 1.0 / 20)
        let share = 1 - exp(-seconds / (stick.isResting ? letsGo : takesHold))
        let before = pace
        pace.x += (stick.x - pace.x) * share
        pace.y += (stick.y - pace.y) * share
        if stick.isResting, pace.length < 0.004 { pace = .rest }
        let across = (before.x + pace.x) / 2 * fastest * seconds
        let down = (before.y + pace.y) / 2 * fastest * seconds
        return (across, -down)
    }

    public mutating func stop() { pace = .rest }
}

/// How the ring glides: a spring that is drawn on its own frame, for a toolkit whose animations are not run
/// by the system. It arrives without swinging past what it goes to.
public struct PadRingMotion: Sendable {
    public private(set) var frame: SplitRect
    public private(set) var radius: Double
    private var goal: SplitRect
    private var goalRadius: Double
    private var pace = [0.0, 0.0, 0.0, 0.0, 0.0]

    /// How stiff it is. At 30 the ring is all but there in an eighth of a second.
    public var stiffness = 30.0

    public init(at frame: SplitRect, radius: Double) {
        self.frame = frame
        self.radius = radius
        goal = frame
        goalRadius = radius
    }

    public var isMoving: Bool {
        pace.contains { abs($0) > 2 } || zip(values, goals).contains { abs($0 - $1) > 0.1 }
    }

    public mutating func aim(at frame: SplitRect, radius: Double) {
        goal = frame
        goalRadius = radius
    }

    /// Goes with something that moves by itself, such as a row under a scrolling hand, without lagging.
    public mutating func carry(by shift: (x: Double, y: Double)) {
        frame.x += shift.x
        frame.y += shift.y
        goal.x += shift.x
        goal.y += shift.y
    }

    public mutating func jump() {
        frame = goal
        radius = goalRadius
        pace = [0, 0, 0, 0, 0]
    }

    public mutating func step(over seconds: Double) {
        let seconds = min(max(0, seconds), 1.0 / 15)
        let decay = exp(-stiffness * seconds)
        var next = values
        for index in next.indices {
            let away = next[index] - goals[index]
            let push = pace[index] + stiffness * away
            next[index] = goals[index] + (away + push * seconds) * decay
            pace[index] = (pace[index] - stiffness * push * seconds) * decay
        }
        frame = SplitRect(x: next[0], y: next[1], width: next[2], height: next[3])
        radius = next[4]
        if !isMoving { jump() }
    }

    private var values: [Double] { [frame.x, frame.y, frame.width, frame.height, radius] }
    private var goals: [Double] { [goal.x, goal.y, goal.width, goal.height, goalRadius] }
}

/// What the ring looks like, in points, the same on every client.
public enum PadRingLook {
    public static let line = 2.5
    /// How far outside what it stands on it goes.
    public static let gap = 3.0
    /// How much it draws together while its button is down.
    public static let press = 2.0
    public static let glow = 9.0

    /// Where the ring goes round something, kept inside the surface, and how round its corners are. What is
    /// round itself keeps being so.
    public static func around(_ frame: SplitRect, radius: Double, in surface: SplitRect) -> (frame: SplitRect, radius: Double) {
        let edge = line / 2 + 1
        let left = max(frame.x - gap, surface.x + edge), top = max(frame.y - gap, surface.y + edge)
        let right = min(frame.maxX + gap, surface.maxX - edge), bottom = min(frame.maxY + gap, surface.maxY - edge)
        let ring = SplitRect(x: left, y: top, width: max(8, right - left), height: max(8, bottom - top))
        return (ring, min(radius + gap, min(ring.width, ring.height) / 2))
    }

    /// The corners of something that does not say what its own are.
    public static func radius(of frame: SplitRect) -> Double { min(12, min(frame.width, frame.height) / 2) }
}
