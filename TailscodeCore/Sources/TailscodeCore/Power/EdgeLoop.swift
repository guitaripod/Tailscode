import Foundation

/// The edge of a window or a screen, a rectangle with rounded corners, walked from the middle of
/// its bottom side: the path every streak of an edge run follows on a client that strokes its own
/// lines.
public struct EdgeLoop: Sendable, Equatable {
    public let width: Double
    public let height: Double
    public let radius: Double

    public init(width: Double, height: Double, radius: Double) {
        self.width = width
        self.height = height
        self.radius = max(0, min(radius, min(width, height) / 2))
    }

    /// The whole way round.
    public var perimeter: Double {
        2 * (width - 2 * radius) + 2 * (height - 2 * radius) + 2 * .pi * radius
    }

    /// The point `share` of the way round, clockwise on a screen whose y grows downward, or the
    /// other way when `clockwise` is false. A run of the edge asks for thousands of these in one
    /// frame, so the sides are walked in place and nothing is allocated for one.
    public func point(at share: Double, clockwise: Bool = true) -> (x: Double, y: Double) {
        let total = perimeter
        guard total > 0 else { return (width / 2, height) }
        var left = (share - floor(share)) * total
        if !clockwise { left = total - left }
        func ends(within length: Double) -> Bool {
            if left <= length { return true }
            left -= length
            return false
        }
        let r = radius, turn = max(r, 1e-9)
        let straightW = width - 2 * r, straightH = height - 2 * r
        let arc = .pi * r / 2
        if ends(within: straightW / 2) { return (width / 2 - left, height) }
        if ends(within: arc) { return corner(cx: r, cy: height - r, from: .pi / 2, by: left / turn) }
        if ends(within: straightH) { return (0, height - r - left) }
        if ends(within: arc) { return corner(cx: r, cy: r, from: .pi, by: left / turn) }
        if ends(within: straightW) { return (r + left, 0) }
        if ends(within: arc) { return corner(cx: width - r, cy: r, from: 1.5 * .pi, by: left / turn) }
        if ends(within: straightH) { return (width, r + left) }
        if ends(within: arc) { return corner(cx: width - r, cy: height - r, from: 0, by: left / turn) }
        if ends(within: straightW / 2) { return (width - r - left, height) }
        return (width / 2, height)
    }

    /// How far round the walk stands at `x` on the bottom side, as a share of the way, kept off its
    /// rounded corners.
    public func share(atBottom x: Double) -> Double {
        guard perimeter > 0, x.isFinite else { return 0 }
        let along = min(max(radius, width - radius), max(radius, x))
        let walked = (width / 2 - along) / perimeter
        return walked < 0 ? walked + 1 : walked
    }

    /// The points along the stretch from `from` to `to` (shares of the way round), one every
    /// `step` points of edge, for stroking it as a line.
    public func points(from: Double, to: Double, clockwise: Bool, step: Double = 6) -> [(x: Double, y: Double)] {
        guard to > from else { return [] }
        let count = max(2, Int(((to - from) * perimeter / step).rounded(.up)) + 1)
        return (0..<count).map { index in
            point(at: from + (to - from) * Double(index) / Double(count - 1), clockwise: clockwise)
        }
    }

    /// One leg of a stretch of the edge: a piece of a straight side, or a corner turned. A renderer
    /// that lays a side as one gradient and keeps a corner as one picture asks for these where one
    /// that strokes asks for points.
    public struct Leg: Sendable, Equatable {
        /// Which side it is on or which corner it turns, clockwise from the bottom: 0 the bottom,
        /// 1 the left, 2 the top, 3 the right, and a corner is numbered as the side it leads from.
        public let place: Int
        public let turns: Bool
        public let from: (x: Double, y: Double)
        public let to: (x: Double, y: Double)

        public static func == (a: Leg, b: Leg) -> Bool {
            a.place == b.place && a.turns == b.turns && a.from == b.from && a.to == b.to
        }
    }

    /// The legs of the stretch from `from` to `to` (shares of the way round), each in the walk's own
    /// clockwise order whichever way the stretch goes. A corner is given whole once the stretch
    /// reaches its middle, since a streak is past one long before the next frame, and a square corner
    /// is given too, with no length, for whoever has to close the line round it.
    public func legs(from: Double, to: Double, clockwise: Bool) -> [Leg] {
        let total = perimeter
        guard to > from, total > 0, to.isFinite, from.isFinite else { return [] }
        guard to - from < 1 else { return legs(within: 0, total) }
        var start = (clockwise ? from : -to).truncatingRemainder(dividingBy: 1)
        if start < 0 { start += 1 }
        let begins = start * total, ends = begins + (to - from) * total
        guard ends > total else { return legs(within: begins, ends) }
        return legs(within: begins, total) + legs(within: 0, ends - total)
    }

    private func legs(within begins: Double, _ ends: Double) -> [Leg] {
        let r = radius, arc = .pi * r / 2
        let across = width - 2 * r, down = height - 2 * r
        var found: [Leg] = []
        found.reserveCapacity(9)
        var walked = 0.0
        func side(_ place: Int, _ x: Double, _ y: Double, _ dx: Double, _ dy: Double, _ length: Double) {
            let low = max(begins, walked) - walked, high = min(ends, walked + length) - walked
            walked += length
            guard high > low else { return }
            found.append(
                Leg(place: place, turns: false, from: (x + dx * low, y + dy * low), to: (x + dx * high, y + dy * high)))
        }
        func corner(_ place: Int, _ x: Double, _ y: Double, _ toX: Double, _ toY: Double) {
            let middle = walked + arc / 2
            walked += arc
            guard middle > begins, middle < ends else { return }
            found.append(Leg(place: place, turns: true, from: (x, y), to: (toX, toY)))
        }
        side(0, width / 2, height, -1, 0, across / 2)
        corner(0, r, height, 0, height - r)
        side(1, 0, height - r, 0, -1, down)
        corner(1, 0, r, r, 0)
        side(2, r, 0, 1, 0, across)
        corner(2, width - r, 0, width, r)
        side(3, width, r, 0, 1, down)
        corner(3, width, height - r, width - r, height)
        side(0, width - r, height, -1, 0, across / 2)
        return found
    }

    /// The way out of the edge `share` of the way round, one point long: down at the middle of the
    /// bottom, left up the left side, whichever way the walk goes.
    public func outward(at share: Double) -> (x: Double, y: Double) {
        let total = perimeter
        guard total > 0 else { return (0, 1) }
        let step = 0.5 / total
        let before = point(at: share - step), after = point(at: share + step)
        let dx = after.x - before.x, dy = after.y - before.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1e-9 else { return (0, 1) }
        return (dy / length, -dx / length)
    }

    private func corner(cx: Double, cy: Double, from angle: Double, by turn: Double) -> (Double, Double) {
        let a = angle + turn
        return (cx + radius * cos(a), cy + radius * sin(a))
    }
}
