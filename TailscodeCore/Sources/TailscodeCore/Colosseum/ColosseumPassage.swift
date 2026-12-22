import Foundation

/// A number on its way somewhere, worked out from the clock alone: a spring that never overshoots,
/// which can be turned to a new goal at any moment and goes on at the speed it had.
struct ColosseumGlide: Sendable, Equatable {
    private var from = 0.0
    private var speed = 0.0
    private(set) var target = 0.0
    private(set) var since = -99.0
    private var rate = 1.0

    init(at value: Double = 0) {
        from = value
        target = value
    }

    func value(at time: Double) -> Double {
        let t = max(0, time - since)
        let first = from - target, second = speed + rate * first
        return target + (first + second * t) * exp(-rate * t)
    }

    func velocity(at time: Double) -> Double {
        let t = max(0, time - since)
        let first = from - target, second = speed + rate * first
        return (second - rate * (first + second * t)) * exp(-rate * t)
    }

    /// Heads for `goal` from where it is, at the speed it has or at `speed`.
    mutating func turn(to goal: Double, rate: Double, speed: Double? = nil, at time: Double) {
        let now = value(at: time)
        self.speed = speed ?? velocity(at: time)
        from = now
        target = goal
        since = time
        self.rate = rate
    }

    /// Simply is `value`, and stays there.
    mutating func rest(at value: Double) {
        from = value
        target = value
        speed = 0
    }
}

/// The way in and out. The whole world hangs in a glass globe that grows out of whatever was
/// pressed until its glass is behind the eye and the world is all there is, and draws back into it
/// on the way out. Where it is follows a spring worked out from the clock alone, so it can be
/// turned round, held by a finger or let go at any moment without a step.
public struct ColosseumPassage: Sendable, Equatable {
    /// Where the globe is, for a renderer: its middle and radius in points, how much of a globe it
    /// is still, and how much of it is there at all.
    public struct Iris: Sendable, Equatable {
        public var center: ColosseumPoint
        public var radius: Double
        public var glass: Double
        public var alpha: Double
        /// How far what is behind it is darkened.
        public var dusk: Double
        /// How bright the light it throws around itself is.
        public var halo = 0.0
    }

    /// What it grows out of, in the screen's own points; nil for a globe that comes out of nowhere.
    public private(set) var origin: ColosseumRect?
    /// Whether it only fades, for whoever asked for less motion.
    public var fades = false
    private var way = ColosseumGlide()
    /// How far a finger has carried the globe off its way.
    private var aside = (x: ColosseumGlide(), y: ColosseumGlide())
    private var isHeld = false

    /// How quick the spring is on the way in and on the way out.
    static let opening = 8.2
    static let closing = 12.5
    /// Where the way back heads: a little past home, so the globe lands in the button with some speed
    /// left instead of creeping up on it.
    static let home = -0.04
    /// How little of the way back is left when it is as good as gone.
    static let gone = 0.002

    public init() {}

    /// A world that is simply there.
    public static let open: ColosseumPassage = {
        var passage = ColosseumPassage()
        passage.way = ColosseumGlide(at: 1)
        return passage
    }()

    public static func == (a: ColosseumPassage, b: ColosseumPassage) -> Bool {
        a.origin == b.origin && a.fades == b.fades && a.way == b.way && a.aside == b.aside && a.isHeld == b.isHeld
    }

    public var opens: Bool { way.target == 1 && !isHeld }

    /// How far open it is, `0...1`.
    public func openness(at time: Double) -> Double { max(0, way.value(at: time)) }

    /// Whether it still has somewhere to go.
    public func moves(at time: Double) -> Bool { isHeld || abs(way.value(at: time) - way.target) > 0.0012 || abs(way.velocity(at: time)) > 0.01 }

    /// How much longer than `step` it has gone on unseen, when a frame shown at `time` follows one shown
    /// at `before`; nothing while it stands or a hand has it.
    func overdue(at time: Double, after before: Double, step: Double) -> Double {
        let seen = max(before, way.since)
        return isHeld || !moves(at: seen) ? 0 : max(0, time - seen - step)
    }

    /// Whether nothing of the world is to be seen any more.
    public func isClosed(at time: Double) -> Bool { !isHeld && way.target <= 0 && way.value(at: time) < Self.gone }
    public func isOpen(at time: Double) -> Bool { !isHeld && way.target == 1 && !moves(at: time) }

    public mutating func enter(from origin: ColosseumRect?, at time: Double) {
        turn(opening: true, at: time)
        self.origin = origin ?? self.origin
    }

    /// Back into `origin`, or into whatever it came out of.
    public mutating func leave(to origin: ColosseumRect?, at time: Double) {
        turn(opening: false, at: time)
        if let origin { self.origin = origin }
    }

    /// Back into nothing at all, the globe going out where it is.
    public mutating func forgetOrigin() { origin = nil }

    private mutating func turn(opening: Bool, speed: Double? = nil, flung: ColosseumPoint? = nil, at time: Double) {
        let rate = opening ? Self.opening : Self.closing
        isHeld = false
        way.turn(to: opening ? 1 : Self.home, rate: rate, speed: speed, at: time)
        aside.x.turn(to: 0, rate: rate, speed: flung?.x, at: time)
        aside.y.turn(to: 0, rate: rate, speed: flung?.y, at: time)
    }

    /// Follows a finger, which has it `openness` open and has carried it `aside` in points.
    public mutating func hold(_ openness: Double, aside: ColosseumPoint = ColosseumPoint(x: 0, y: 0), from origin: ColosseumRect? = nil, at time: Double) {
        if let origin { self.origin = origin }
        isHeld = true
        way.rest(at: ColosseumMath.unit(openness))
        self.aside.x.rest(at: aside.x)
        self.aside.y.rest(at: aside.y)
    }

    /// Lets go of it with the speed the finger had, in opennesses and in points a second.
    public mutating func release(opening: Bool, speed: Double, flung: ColosseumPoint = ColosseumPoint(x: 0, y: 0), at time: Double) {
        turn(opening: opening, speed: min(12, max(-12, speed)), flung: flung, at: time)
    }

    /// Where the globe is at `time`. `grown` is how much of it is out yet where a finger had already
    /// drawn it some way before there was anything to show.
    public func iris(at time: Double, on screen: ColosseumScreen, grown: Double = 1) -> Iris {
        let x = openness(at: time) * grown
        let middle = ColosseumPoint(x: screen.width / 2, y: screen.height / 2)
        let whole = hypot(screen.width, screen.height) / 2 + 2
        guard !fades else { return Iris(center: middle, radius: whole, glass: 0, alpha: ColosseumMath.unit(x), dusk: 0) }
        let start = origin ?? ColosseumRect(x: middle.x - 14, y: middle.y - 14, width: 28, height: 28)
        let small = max(6, max(start.width, start.height) / 2)
        let k = max(0, x)
        let radius = ColosseumMath.mix(ColosseumMath.mix(small, whole, k), small * pow(whole / small, k), 0.62)
        let drift = ColosseumMath.smooth(k * 1.08)
        let loose = 1 - ColosseumMath.smooth((k - 0.66) / 0.34)
        var center = ColosseumPoint.mix(start.center, middle, drift)
        let near = ColosseumMath.smooth(k / 0.22)
        center.x += aside.x.value(at: time) * loose * near
        center.y += aside.y.value(at: time) * loose * near
        let far = [(0.0, 0.0), (screen.width, 0), (0, screen.height), (screen.width, screen.height)]
            .map { hypot($0.0 - center.x, $0.1 - center.y) }.max() ?? whole
        let reach = ColosseumMath.mix(radius, max(radius, far + 2), ColosseumMath.smooth((k - 0.86) / 0.14))
        return Iris(
            center: center, radius: reach, glass: 1 - ColosseumMath.smooth((k - 0.40) / 0.56),
            alpha: origin == nil ? ColosseumMath.smooth(k / 0.10) : ColosseumMath.unit(k / 0.012), dusk: 0.46 * ColosseumMath.smooth(k / 0.5),
            halo: ColosseumMath.smooth(k / 0.14))
    }
}
