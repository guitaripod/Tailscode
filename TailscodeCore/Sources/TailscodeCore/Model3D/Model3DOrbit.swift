import CodingAgentKit
import Foundation

/// Where a person stands as they look at a 3D model, and what their hand does to it.
///
/// It opens on the picture Blender took, the same place, angle and width of view, so the still a card
/// shows turns into the live model without anything jumping. From there a drag walks round the model
/// on level ground, never over its head, a pinch steps nearer and a second hand slides it aside. One
/// reading for every client: a client says how far a hand moved and draws from `eye`.
public struct Model3DOrbit: Sendable, Equatable {
    /// The point looked at, and how far from it the person stands.
    public private(set) var target: SIMD3<Double>
    public private(set) var distance: Double
    /// How far round and how far up, in radians.
    public private(set) var turn: Double
    public private(set) var lift: Double
    /// How much is seen from the bottom edge to the top of a frame of `Model3DOrbit.frame`'s shape, in
    /// radians.
    public let angle: Double
    /// Half the size of the model's box, corner to corner.
    public let reach: Double
    private let home: Home

    private struct Home: Sendable, Equatable {
        let target: SIMD3<Double>
        let distance: Double
        let turn: Double
        let lift: Double
    }

    /// The shape of the still, wide over high.
    public static let frame = 4.0 / 3.0
    static let steepest = 88 * Double.pi / 180
    /// How far a drag across the shorter side of the view walks round.
    static let sweep = Double.pi

    public init(camera: ModelView.Camera?, size: SIMD3<Double>?, middle: SIMD3<Double>?) {
        let size = size ?? SIMD3(1, 1, 1)
        let middle = middle ?? .zero
        reach = max(Self.length(size) / 2, 1e-6)
        let back = camera.map { $0.from - $0.at }
        if let camera, let back, Self.length(back) > reach * 1e-3 {
            angle = camera.angle * .pi / 180
            target = camera.at
            distance = Self.length(back)
            lift = min(max(asin(back.y / distance), -Self.steepest), Self.steepest)
            turn = atan2(back.x, back.z)
        } else {
            angle = 30 * .pi / 180
            target = middle
            distance = reach / sin(angle / 2) * 1.05
            lift = 0.42
            turn = 0.55
        }
        home = Home(target: target, distance: distance, turn: turn, lift: lift)
    }

    /// Where the person stands.
    public var eye: SIMD3<Double> { target + away * distance }

    private var away: SIMD3<Double> {
        SIMD3(cos(lift) * sin(turn), sin(lift), cos(lift) * cos(turn))
    }

    /// The directions to the right of the view and to its top.
    public var right: SIMD3<Double> { SIMD3(cos(turn), 0, -sin(turn)) }
    public var up: SIMD3<Double> { SIMD3(-sin(lift) * sin(turn), cos(lift), -sin(lift) * cos(turn)) }

    /// What a frame of another shape sees from its bottom edge to its top so that nothing the still
    /// showed is lost: a taller one keeps the still's width, a wider one its height.
    public func angle(inFrame shape: Double) -> Double {
        guard shape.isFinite, shape > 0, shape < Self.frame else { return angle }
        return 2 * atan(tan(angle / 2) * Self.frame / shape)
    }

    /// How near and how far anything is drawn.
    public var depth: ClosedRange<Double> {
        let far = Self.length(eye - home.target) + reach * 40
        return max(far / 50_000, min(distance, reach) / 200)...far
    }

    /// A drag, as parts of the view's shorter side: across walks round, down looks from higher up.
    public mutating func drag(across: Double, down: Double) {
        guard across.isFinite, down.isFinite else { return }
        turn = (turn - across * Self.sweep).remainder(dividingBy: 2 * .pi)
        lift = min(max(lift + down * Self.sweep, -Self.steepest), Self.steepest)
    }

    /// A pinch or a wheel: above one steps nearer, below one steps back.
    public mutating func zoom(by factor: Double) {
        guard factor.isFinite, factor > 0 else { return }
        distance = min(max(distance / factor, reach * 0.02), max(reach * 30, home.distance * 3))
    }

    /// Slides the model with the hand, as parts of the view's height, never out of sight.
    public mutating func slide(across: Double, down: Double) {
        guard across.isFinite, down.isFinite else { return }
        let seen = 2 * distance * tan(angle / 2)
        let moved = target - right * (across * seen) + up * (down * seen)
        let off = moved - home.target
        let most = reach * 2.5
        target = Self.length(off) > most ? home.target + off * (most / Self.length(off)) : moved
    }

    public mutating func goHome() {
        (target, distance, turn, lift) = (home.target, home.distance, home.turn, home.lift)
    }

    public var isHome: Bool {
        target == home.target && distance == home.distance && turn == home.turn && lift == home.lift
    }

    /// A step of the way to another place, for a view that eases rather than jumps: the short way
    /// round.
    public func towards(_ other: Model3DOrbit, by share: Double) -> Model3DOrbit {
        let share = min(max(share, 0), 1)
        var between = other
        between.target = target + (other.target - target) * share
        between.distance = distance * pow(other.distance / distance, share)
        between.turn = turn + (other.turn - turn).remainder(dividingBy: 2 * .pi) * share
        between.lift = lift + (other.lift - lift) * share
        return between
    }

    /// Whether an eye could not tell this place from another.
    func isBeside(_ other: Model3DOrbit) -> Bool {
        abs((turn - other.turn).remainder(dividingBy: 2 * .pi)) < 2e-4 && abs(lift - other.lift) < 2e-4
            && abs(distance / other.distance - 1) < 2e-4 && Self.length(target - other.target) < distance * 1e-4
    }

    /// The place a hand left an earlier version of the same model in, for the version after it: the
    /// same side, seen from as far away for its size.
    public func carrying(_ earlier: Model3DOrbit) -> Model3DOrbit {
        guard !earlier.isHome else { return self }
        var next = self
        next.turn = earlier.turn
        next.lift = earlier.lift
        next.distance = home.distance * (earlier.distance / earlier.home.distance)
        next.target = home.target + (earlier.target - earlier.home.target) * (reach / earlier.reach)
        return next
    }

    /// The line from the eye through a point of the view, from the top left corner (0, 0) to the
    /// bottom right (1, 1), in a frame of `shape`.
    public func ray(across: Double, down: Double, shape: Double) -> Model3DRay {
        let tall = tan(angle(inFrame: shape) / 2)
        let direction = right * ((across * 2 - 1) * tall * shape) + up * ((1 - down * 2) * tall) - away
        return Model3DRay(from: eye, along: direction / Self.length(direction))
    }

    static func length(_ vector: SIMD3<Double>) -> Double { (vector * vector).sum().squareRoot() }
}

/// A line that starts somewhere and goes one way.
public struct Model3DRay: Sendable, Equatable {
    public let from: SIMD3<Double>
    public let along: SIMD3<Double>

    public init(from: SIMD3<Double>, along: SIMD3<Double>) {
        self.from = from
        self.along = along
    }
}
