import Foundation

/// The mark of a chat that waits for memory: an hourglass whose sand runs out and which then turns
/// over, drawn by every client from this one geometry.
///
/// Everything is said in a unit square with its origin at the top left. The sand on top at the
/// start is the sand below at the end, exactly, so the turn that follows ends on the picture the
/// next round begins with and the loop has no seam. Each part keeps its number of points at every
/// instant, which is what lets a layer's path be animated between two of them.
public enum Hourglass {
    public struct Point: Equatable, Sendable {
        public let x: Double
        public let y: Double

        public init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// The symbol a client with no drawing of its own shows, and what tells this mark from others.
    public static let symbol = "hourglass"

    /// One round: the sand running, then the turn.
    public static let period: TimeInterval = 4.8
    /// How much of a round the sand takes.
    public static let running = 0.8
    /// The width of the outline, for a mark one unit across.
    public static let stroke = 0.075

    /// What the mark looks like at one instant.
    public struct Pose: Equatable, Sendable {
        /// How much of the sand is still above, `1` at the start of a round and `0` before the turn.
        public let above: Double
        /// Radians, clockwise where y points down.
        public let rotation: Double

        public init(above: Double, rotation: Double) {
            self.above = above
            self.rotation = rotation
        }
    }

    /// The mark held still: some sand run, some left, which reads as an hourglass and not as a
    /// full bulb.
    public static let still = Pose(above: 0.6, rotation: 0)

    /// The pose at `phase` of a round, `0..<1`.
    public static func pose(phase: Double) -> Pose {
        guard phase >= running else { return Pose(above: 1 - max(0, phase) / running, rotation: 0) }
        let turn = min(1, (phase - running) / (1 - running))
        let eased = turn * turn * (3 - 2 * turn)
        return Pose(above: 0, rotation: Double.pi * eased)
    }

    public static func pose(at time: TimeInterval, period: TimeInterval = period) -> Pose {
        let turns = time / max(0.05, period)
        return pose(phase: turns - turns.rounded(.down))
    }

    /// How often a client that paints the mark itself draws it at `time`: the turn at the tempo of
    /// everything that moves, the creeping sand a third as often.
    public static func frameRate(at time: TimeInterval) -> Double {
        let turns = time / period
        return turns - turns.rounded(.down) < running ? ActivityTuning.frameRate / 3 : ActivityTuning.frameRate
    }

    private static let centre = 0.5
    private static let rim = 0.13
    private static let shoulder = 0.27
    private static let halfWidth = 0.25
    private static let halfNeck = 0.04
    /// Room between the glass and the sand in it, so the outline stays a line at a small size.
    private static let gap = 0.055

    /// The glass, as one closed outline.
    public static let glass: [Point] = {
        let right = [
            Point(centre + halfWidth, rim), Point(centre + halfWidth, shoulder), Point(centre + halfNeck, 0.5),
            Point(centre + halfWidth, 1 - shoulder), Point(centre + halfWidth, 1 - rim),
        ]
        return right + right.reversed().map { Point(1 - $0.x, $0.y) }
    }()

    /// The two plates the glass stands between, as lines.
    public static let plates: [(Point, Point)] = [
        (Point(centre - halfWidth - 0.08, rim), Point(centre + halfWidth + 0.08, rim)),
        (Point(centre - halfWidth - 0.08, 1 - rim), Point(centre + halfWidth + 0.08, 1 - rim)),
    ]

    /// The width of the falling sand, for a mark one unit across.
    public static let thread = 0.045

    /// The sand on its way down, from the neck to the heap: it falls in the first moments of a
    /// round and is gone once the heap has reached the neck.
    public static func falling(_ above: Double) -> (Point, Point) {
        let heap = min(1 - surface(above: above), 1 - sandTop)
        let fallen = min(1, max(0, 1 - above) * 14)
        return (Point(centre, 0.5), Point(centre, 0.5 + (heap - 0.5) * fallen))
    }

    private static let sandTop = rim + gap
    private static let sandWidth = halfWidth - gap

    /// Half the width of the sand at `y` in the bulb above.
    private static func half(at y: Double) -> Double {
        guard y > shoulder else { return sandWidth }
        return sandWidth * (0.5 - y) / (0.5 - shoulder)
    }

    /// Where the surface of the sand above stands while `above` of it is left, by how much room
    /// there is under it: a bulb that narrows sinks faster the emptier it is.
    static func surface(above: Double) -> Double {
        let left = min(max(0, above), 1)
        let cone = sandWidth * (0.5 - shoulder)
        let column = 2 * sandWidth * (shoulder - sandTop)
        let area = left * (cone + column)
        guard area < cone else { return shoulder - (area - cone) / (2 * sandWidth) }
        return 0.5 - (0.5 - shoulder) * (area / cone).squareRoot()
    }

    /// The sand still in the bulb above, five points at every instant.
    public static func sandAbove(_ above: Double) -> [Point] {
        let top = surface(above: above)
        let bend = max(top, shoulder)
        return [
            Point(centre - half(at: top), top), Point(centre + half(at: top), top),
            Point(centre + half(at: bend), bend), Point(centre, 0.5), Point(centre - half(at: bend), bend),
        ]
    }

    /// The sand that has run through: what is missing above, the other way up. Six points at every
    /// instant.
    public static func sandBelow(_ above: Double) -> [Point] {
        let bottom = 1 - sandTop
        let empty = 1 - surface(above: above)
        let bend = max(empty, 1 - shoulder)
        let top = min(empty, bottom)
        return [
            Point(centre - half(at: 1 - top), top), Point(centre + half(at: 1 - top), top),
            Point(centre + half(at: 1 - bend), bend), Point(centre + sandWidth, bottom),
            Point(centre - sandWidth, bottom), Point(centre - half(at: 1 - bend), bend),
        ]
    }
}
