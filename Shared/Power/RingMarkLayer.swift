import MidgarCore
import QuartzCore
import TailscodeCore

/// One mark of a ring's or an edge's own (`RingMark`), drawn: a thin white-hot line over the light it
/// throws and a faint halo, dark until its flicker lights it.
@MainActor
final class RingMarkLayer: CALayer {
    typealias Ink = (line: FaceRGB, light: FaceRGB)

    private let halo = CAShapeLayer()
    private let glow = CAShapeLayer()
    private let core = CAShapeLayer()

    /// How wide the halo, the light and the line are at their designed weight, finer on a Mac, whose
    /// box is smaller and looked at from further off.
    #if os(macOS)
        private static let widths = [8.0, 3, 1.25]
    #else
        private static let widths = [8.0, 3.5, 1.5]
    #endif

    init(_ ink: Ink, dark: Bool, weight: Double = 1) {
        super.init()
        opacity = 0
        paint(ink, dark: dark)
        for (line, width) in zip([halo, glow, core], Self.widths) {
            line.lineWidth = CGFloat(width * weight)
            line.fillColor = nil
            line.lineCap = .round
            line.lineJoin = .miter
            addSublayer(line)
        }
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Colours the mark for the canvas under it (`PowerRing.boltInk`).
    func paint(_ ink: Ink, dark: Bool) {
        halo.strokeColor = ink.light.lit(0.2)
        glow.strokeColor = ink.light.lit(dark ? 0.65 : 0.5)
        core.strokeColor = ink.line.lit()
    }

    /// Lays the mark's lines on `loop`, `inset` points in from the bounds' corner, its place counted
    /// from `origin`. What leaps out of the edge leaps `leaping` times as far, inward when negative.
    /// Core walks an edge with y growing downward, so a layer that grows it upward is given its
    /// `height` to turn each point over.
    func trace(
        _ mark: RingMark, on loop: EdgeLoop, from origin: Double = 0, leaping: Double = 1, inset: CGFloat, bounds: CGRect,
        height: CGFloat? = nil
    ) {
        lay(
            mark.strokes(on: loop, from: origin, leaping: leaping).map { stroke in
                stroke.map { point in
                    let down = CGFloat(point.y) + inset
                    return CGPoint(x: CGFloat(point.x) + inset, y: height.map { $0 - down } ?? down)
                }
            }, in: bounds)
    }

    /// Lays the mark's lines where they are given in `bounds`; a line of one point is a point of light.
    func lay(_ lines: [[CGPoint]], in bounds: CGRect) {
        frame = bounds
        let path = CGMutablePath()
        for line in lines { path.addLines(between: line.count == 1 ? line + line : line) }
        for line in [halo, glow, core] {
            line.frame = bounds
            line.path = path
        }
    }

    /// A mark's flicker over `period` seconds from `start`, or repeating for ever with none.
    static func flicker(_ mark: RingMark, period: Double, start: CFTimeInterval?) -> CAKeyframeAnimation {
        flicker(mark.keys(period: period), over: period, start: start)
    }

    /// Light coming and going as `keys` say over `period` seconds from `start`, or for ever with none.
    static func flicker(_ keys: [(time: Double, light: Double)], over period: Double, start: CFTimeInterval?) -> CAKeyframeAnimation {
        let flicker = CAKeyframeAnimation(keyPath: "opacity")
        flicker.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        flicker.values = keys.map(\.light)
        flicker.keyTimes = keys.map { NSNumber(value: $0.time) }
        flicker.duration = period
        if let start {
            flicker.beginTime = start
        } else {
            flicker.repeatCount = .infinity
        }
        return flicker
    }
}

extension FaceRGB {
    /// The colour as Core Animation takes one, let through `alpha`.
    func lit(_ alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
}
