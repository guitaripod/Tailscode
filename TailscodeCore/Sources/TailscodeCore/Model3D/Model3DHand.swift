import Foundation

/// A hand on a 3D model, and what the model does after it: it follows a finger exactly, glides to a
/// stop when it is let go, and eases to wherever a key, a wheel or the way home sends it.
///
/// One reading for every client. A client says what moved and when, calls `step` once a frame while
/// it answers yes, and draws `orbit`.
public struct Model3DHand: Sendable, Equatable {
    /// Where the person stands now, which is what is drawn.
    public private(set) var orbit: Model3DOrbit
    /// Where they are on their way to.
    public private(set) var goal: Model3DOrbit
    private var pace = SIMD2<Double>(0, 0)
    private var lastMove: Double?
    private var isHeld = false
    /// Whether the person asked their device for less movement: then nothing glides or eases.
    public var isCalm = false

    static let friction = 5.0
    static let haste = 15.0
    /// A hand that stood still for this long before it let go meant the model to stay.
    static let stillness = 0.06

    /// Opens where the picture was taken, and goes from there to where the model was last left.
    public init(_ orbit: Model3DOrbit, towards goal: Model3DOrbit? = nil) {
        self.orbit = orbit
        self.goal = goal ?? orbit
    }

    public var isMoving: Bool { orbit != goal || (!isHeld && pace != .zero) }

    /// A drag, as shares of the view's shorter side, at a time in seconds.
    public mutating func turn(across: Double, down: Double, at time: Double) {
        guard across.isFinite, down.isFinite else { return }
        let step = SIMD2(across, down)
        if isHeld, let lastMove, time > lastMove {
            pace = pace * 0.4 + step / max(time - lastMove, 1.0 / 240) * 0.6
        } else {
            pace = .zero
        }
        lastMove = time
        hold { $0.drag(across: across, down: down) }
    }

    /// Two fingers, or a hand with shift held, as shares of the view's height.
    public mutating func slide(across: Double, down: Double) {
        pace = .zero
        hold { $0.slide(across: across, down: down) }
    }

    /// Two fingers coming together or going apart, which the model follows as it follows one.
    public mutating func pinch(by factor: Double) {
        pace = .zero
        hold { $0.zoom(by: factor) }
    }

    private mutating func hold(_ move: (inout Model3DOrbit) -> Void) {
        isHeld = true
        goal = orbit
        move(&goal)
        orbit = goal
    }

    public mutating func letGo(at time: Double) {
        isHeld = false
        if isCalm || time - (lastMove ?? 0) > Self.stillness { pace = .zero }
        lastMove = nil
    }

    /// A notch of a wheel.
    public mutating func zoom(by factor: Double) { send { $0.zoom(by: factor) } }

    /// A press of an arrow key.
    public mutating func nudge(across: Double, down: Double) { send { $0.drag(across: across, down: down) } }

    public mutating func goHome() { send { $0.goHome() } }

    private mutating func send(_ move: (inout Model3DOrbit) -> Void) {
        pace = .zero
        move(&goal)
        if isCalm { orbit = goal }
    }

    /// The next version of the model is seen from the same side, at once.
    public mutating func take(_ home: Model3DOrbit) {
        goal = home.carrying(goal)
        orbit = goal
        pace = .zero
        isHeld = false
    }

    /// One frame's worth of moving. Answers whether there is more to come.
    public mutating func step(_ seconds: Double) -> Bool {
        guard seconds.isFinite, seconds > 0 else { return isMoving }
        if !isHeld, pace != .zero {
            let passed = min(seconds, 0.1)
            let left = exp(-passed * Self.friction)
            let way = pace * ((1 - left) / Self.friction)
            goal.drag(across: way.x, down: way.y)
            orbit = goal
            pace *= left
            if (pace * pace).sum() < 1e-5 { pace = .zero }
        } else if orbit != goal {
            orbit = orbit.towards(goal, by: 1 - exp(-min(seconds, 0.1) * Self.haste))
            if orbit.isBeside(goal) { orbit = goal }
        }
        return isMoving
    }
}
