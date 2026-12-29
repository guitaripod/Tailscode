import MidgarCore
import QuartzCore
import TailscodeCore

/// The hourglass (``Hourglass``) as layers the render server moves, for the phone and the Mac
/// alike: the glass and its plates, the sand above and below as two shapes whose paths are
/// animated between the poses of one round, the thread of sand falling between them, and the whole
/// of it turning over at the end. The app writes nothing per frame.
///
/// The layers are laid in a space whose y runs down, so a host whose y runs up flips `layer`.
@MainActor
final class HourglassLayers {
    let layer = CALayer()
    private let turner = CALayer()
    private let sandAbove = CAShapeLayer()
    private let sandBelow = CAShapeLayer()
    private let falling = CAShapeLayer()
    private let glass = CAShapeLayer()
    private let plates = CAShapeLayer()
    private var side: CGFloat = 0

    private static let key = "hourglass"
    /// How many poses the sand's running is drawn through; between two of them a path moves in a
    /// straight line, which over a tenth of a second nobody can tell from the curve.
    private static let samples = 32

    init() {
        layer.addSublayer(turner)
        for shape in [sandBelow, sandAbove, falling, glass, plates] {
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
            turner.addSublayer(shape)
        }
    }

    /// Lays the mark out `side` across, its corner at the layer's own.
    func stand(side: CGFloat) {
        guard side != self.side, side > 0 else { return }
        self.side = side
        unanimated {
            let square = CGRect(x: 0, y: 0, width: side, height: side)
            layer.bounds = square
            turner.bounds = square
            turner.position = CGPoint(x: side / 2, y: side / 2)
            for shape in [sandAbove, sandBelow, falling, glass, plates] { shape.frame = square }
            glass.path = outline(Hourglass.glass)
            let lines = CGMutablePath()
            for plate in Hourglass.plates {
                lines.move(to: place(plate.0))
                lines.addLine(to: place(plate.1))
            }
            plates.path = lines
            glass.lineWidth = side * Hourglass.stroke
            plates.lineWidth = side * Hourglass.stroke * 1.15
            falling.lineWidth = side * Hourglass.thread
            pose(Hourglass.still)
        }
    }

    func tint(_ color: CGColor) {
        unanimated {
            glass.strokeColor = color
            plates.strokeColor = color
            falling.strokeColor = color
            sandAbove.fillColor = color
            sandBelow.fillColor = color
        }
    }

    /// Lays one round on the layers, repeating and begun at media time zero, so every hourglass on
    /// screen turns over together. Where less movement is asked for, `setRepeatingMotion` lays
    /// nothing and the mark holds the pose it stands in.
    func run() {
        let motion = ActivityMotion.waiting
        let steps = (0...Self.samples).map { Double($0) / Double(Self.samples) }
        let times = steps.map { NSNumber(value: $0 * Hourglass.running) } + [1]
        let poses = steps.map { 1 - $0 } + [0]
        let start = layer.convertTime(0, from: nil)
        func paths(_ path: (Double) -> CGPath) -> CAKeyframeAnimation {
            let animation = CAKeyframeAnimation(keyPath: "path")
            animation.values = poses.map(path)
            animation.keyTimes = times
            animation.preferredFrameRateRange = MidgarFrameRate.ambient.range()
            return animation
        }
        let turn = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        let turning = (0...16).map { Hourglass.running + (1 - Hourglass.running) * Double($0) / 16 }
        turn.values = [0] + turning.map { $0 >= 1 ? Double.pi : Hourglass.pose(phase: $0).rotation }
        turn.keyTimes = [0] + turning.map { NSNumber(value: $0) }
        turn.preferredFrameRateRange = MidgarFrameRate.drift.range()
        let rounds: [(CALayer, CAKeyframeAnimation)] = [
            (sandAbove, paths { self.outline(Hourglass.sandAbove($0)) }),
            (sandBelow, paths { self.outline(Hourglass.sandBelow($0)) }),
            (falling, paths { self.thread(Hourglass.falling($0)) }),
            (turner, turn),
        ]
        for (target, animation) in rounds {
            animation.calculationMode = .linear
            animation.duration = Hourglass.period
            animation.repeatCount = .infinity
            animation.beginTime = start
            target.setRepeatingMotion(animation, forKey: Self.key, meaning: motion)
        }
    }

    func hold() {
        for moved in [turner, sandAbove, sandBelow, falling] { moved.removeAnimation(forKey: Self.key) }
    }

    /// Whether the sand is running, for a harness that proves a mark at rest holds still.
    var isRunning: Bool { turner.animation(forKey: Self.key) != nil }

    /// Stands the mark in one pose without moving there, for a picture taken of a given instant.
    func pose(_ pose: Hourglass.Pose) {
        unanimated {
            sandAbove.path = outline(Hourglass.sandAbove(pose.above))
            sandBelow.path = outline(Hourglass.sandBelow(pose.above))
            falling.path = thread(Hourglass.falling(pose.above))
            turner.transform = CATransform3DMakeRotation(pose.rotation, 0, 0, 1)
        }
    }

    private func place(_ point: Hourglass.Point) -> CGPoint {
        CGPoint(x: point.x * side, y: point.y * side)
    }

    private func outline(_ points: [Hourglass.Point]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map(place))
        path.closeSubpath()
        return path
    }

    private func thread(_ ends: (Hourglass.Point, Hourglass.Point)) -> CGPath {
        let path = CGMutablePath()
        path.move(to: place(ends.0))
        path.addLine(to: place(ends.1))
        return path
    }

    private func unanimated(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
