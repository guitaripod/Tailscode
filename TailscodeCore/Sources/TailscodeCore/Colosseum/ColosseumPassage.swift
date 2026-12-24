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
    /// What that is like where it is a window onto the world itself: the world is then a pane that grows out of it,
    /// and no globe.
    public private(set) var window: ColosseumPort?
    /// Whether it only fades, for whoever asked for less motion.
    public var fades = false
    private var way = ColosseumGlide()
    /// How far a finger has carried the globe off its way.
    private var aside = (x: ColosseumGlide(), y: ColosseumGlide())
    private var isHeld = false
    /// Whether it lies unseen on its window until it is told to set out.
    public private(set) var isWaiting = false
    /// When it was last told to set out.
    private(set) var setsOut = -Double.infinity
    /// When a pane on its way out is back over the window it came out of.
    private var lands: Double?

    /// How quick the spring is on the way in and on the way out.
    static let opening = 8.2
    static let closing = 12.5
    /// Where the way back heads: a little past home, so the globe lands in the button with some speed
    /// left instead of creeping up on it.
    static let home = -0.04
    /// How little of the way back is left when it is as good as gone.
    static let gone = 0.002
    /// The same for a pane, and how long it lies on the window once it is back, for the window to take over under it.
    static let widening = 9.6
    static let narrowing = 12.0
    static let rests = 0.10
    /// The speed a pane sets out with, in opennesses a second, so a press is answered by the very first frame.
    static let push = 1.6

    public init() {}

    /// A world that is simply there.
    public static let open: ColosseumPassage = {
        var passage = ColosseumPassage()
        passage.way = ColosseumGlide(at: 1)
        return passage
    }()

    public static func == (a: ColosseumPassage, b: ColosseumPassage) -> Bool {
        a.origin == b.origin && a.window == b.window && a.fades == b.fades && a.way == b.way && a.aside == b.aside && a.isHeld == b.isHeld && a.isWaiting == b.isWaiting
    }

    public var opens: Bool { way.target == 1 && !isHeld }

    /// How far open it is, `0...1`.
    public func openness(at time: Double) -> Double { max(0, way.value(at: time)) }

    /// Whether it still has somewhere to go.
    public func moves(at time: Double) -> Bool { isHeld || isWaiting || (lands != nil && !isClosed(at: time)) || abs(way.value(at: time) - way.target) > 0.0012 || abs(way.velocity(at: time)) > 0.01 }

    /// How much longer than `step` it has gone on unseen, when a frame shown at `time` follows one shown
    /// at `before`; nothing while it stands or a hand has it.
    func overdue(at time: Double, after before: Double, step: Double) -> Double {
        let seen = max(before, way.since)
        return isHeld || isWaiting || !moves(at: seen) ? 0 : max(0, time - seen - step)
    }

    /// Whether nothing of the world is to be seen any more.
    public func isClosed(at time: Double) -> Bool {
        guard !isHeld, !isWaiting, way.target <= 0 else { return false }
        return lands.map { time >= $0 + Self.rests } ?? (way.value(at: time) < Self.gone)
    }
    /// Whether a pane is back over the window it came out of, which can be seen again under it from then on.
    public func hasLanded(at time: Double) -> Bool { !isHeld && lands.map { time >= $0 } ?? false }
    public func isOpen(at time: Double) -> Bool { !isHeld && way.target == 1 && !moves(at: time) }

    public mutating func enter(from origin: ColosseumRect?, of window: ColosseumPort? = nil, at time: Double) {
        aim(at: origin, of: window)
        setsOut = time
        turn(opening: true, speed: isPane && way.value(at: time) <= 0 ? Self.push : nil, at: time)
    }

    /// Lies on the `window` it will come out of with nothing of it to be seen, for all of it to be painted first.
    public mutating func wait(on origin: ColosseumRect, of window: ColosseumPort) {
        aim(at: origin, of: window)
        isWaiting = true
    }

    /// What it goes back into is `origin` from now on, wherever it was before.
    private mutating func aim(at origin: ColosseumRect?, of window: ColosseumPort?) {
        guard let origin else { return }
        self.origin = origin
        self.window = window
    }

    /// Back into `origin`, or into whatever it came out of.
    public mutating func leave(to origin: ColosseumRect?, of window: ColosseumPort? = nil, at time: Double) {
        aim(at: origin, of: window)
        turn(opening: false, at: time)
    }

    /// Back into nothing at all, the globe going out where it is.
    public mutating func forgetOrigin() {
        origin = nil
        window = nil
    }

    private var isPane: Bool { window != nil && origin != nil && !fades }

    private mutating func turn(opening: Bool, speed: Double? = nil, flung: ColosseumPoint? = nil, at time: Double) {
        let rate = isPane ? (opening ? Self.widening : Self.narrowing) : (opening ? Self.opening : Self.closing)
        isHeld = false
        isWaiting = false
        way.turn(to: opening ? 1 : Self.home, rate: rate, speed: speed, at: time)
        aside.x.turn(to: 0, rate: rate, speed: flung?.x, at: time)
        aside.y.turn(to: 0, rate: rate, speed: flung?.y, at: time)
        lands = opening || !isPane ? nil : landing(after: time)
    }

    /// When the way back that begins at `time` comes to its end, which it passes once and with some speed left.
    private func landing(after time: Double) -> Double {
        var before = time, after = time + 3
        guard way.value(at: before) > 0 else { return before }
        for _ in 0..<32 {
            let middle = (before + after) / 2
            if way.value(at: middle) > 0 { before = middle } else { after = middle }
        }
        return after
    }

    /// Follows a finger, which has it `openness` open and has carried it `aside` in points.
    public mutating func hold(
        _ openness: Double, aside: ColosseumPoint = ColosseumPoint(x: 0, y: 0), from origin: ColosseumRect? = nil, of window: ColosseumPort? = nil, at time: Double
    ) {
        aim(at: origin, of: window)
        isHeld = true
        isWaiting = false
        lands = nil
        way.rest(at: ColosseumMath.unit(openness))
        self.aside.x.rest(at: aside.x)
        self.aside.y.rest(at: aside.y)
    }

    /// Lets go of it with the speed the finger had, in opennesses and in points a second.
    public mutating func release(opening: Bool, speed: Double, flung: ColosseumPoint = ColosseumPoint(x: 0, y: 0), at time: Double) {
        turn(opening: opening, speed: min(12, max(-12, speed)), flung: flung, at: time)
    }

    /// Where the pane is at `time`; nil where the world is in a globe or only fades. `grown` is as in `iris`.
    public func pane(at time: Double, on screen: ColosseumScreen, grown: Double = 1) -> ColosseumPane? {
        guard isPane, let origin, let window else { return nil }
        var pane = ColosseumPane(
            from: origin, of: window, to: screen, openness: way.value(at: time) * grown,
            aside: ColosseumPoint(x: aside.x.value(at: time), y: aside.y.value(at: time)))
        if isWaiting { pane.alpha = 0 }
        if let lands, time > lands { pane.alpha = 1 - ColosseumMath.smooth((time - lands - 0.03) / (Self.rests - 0.03)) }
        return pane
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
