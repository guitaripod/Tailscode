import UIKit

/// A view that is one shape, for the panel the keys stand on and for what is cut to it.
@MainActor
final class DeckShape: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }

    var cut: CAShapeLayer { layer as! CAShapeLayer }

    init(filled: UIColor = .white) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        cut.fillColor = filled.cgColor
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// The edge the system gives its keyboard's glass (`KeyboardFinish.Edge`): light caught along the top of it,
/// dying away down the corners, over a hair of shadow outside it that deepens on the way down, or the line it
/// runs round the glass instead.
@MainActor
final class DeckRim: UIView {
    private let light = CAGradientLayer()
    private let shade = CAGradientLayer()

    /// How far out of its box the edge is drawn.
    private static let out: CGFloat = 1

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for ink in [shade, light] {
            ink.mask = CALayer()
            layer.addSublayer(ink)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Runs it round upper corners of `round` as `edge` has it, and out onto the keyboard's own edge at the `foot`
    /// where that goes on past an end by `spill`.
    func lay(round: CGFloat, edge: KeyboardFinish.Edge, foot: CGFloat = 0, spill: UIEdgeInsets = .zero) {
        func draw(_ ink: CAGradientLayer, in color: UIColor, _ shares: [Double], falls: KeyboardFinish.Edge.Fall, bands: CGFloat) {
            self.draw(ink, in: color, shares, falls: falls, bands: bands, spill: spill) { box, inset in
                KeyboardFinish.outline(box.insetBy(dx: inset, dy: inset), round: round - inset, foot: foot, spill: spill, inset: inset)
            }
        }
        long = 4 * round
        draw(light, in: .white, edge.light, falls: edge.falls, bands: edge.band)
        let outside = edge.shade.isEmpty ? [] : edge.outside
        draw(shade, in: edge.isLit ? .white : .black, outside, falls: edge.shade, bands: -edge.band)
    }

    /// How far on past its box the edge runs down, out of sight.
    private var long: CGFloat = 0

    /// Draws one ink of the edge as `bands` so many points wide, each with its share of it from the rim away,
    /// inward or, for fewer than none, out. A band lies over all the bands past it, so none shows between two
    /// of them.
    private func draw(
        _ ink: CAGradientLayer, in color: UIColor, _ shares: [Double], falls: KeyboardFinish.Edge.Fall, bands: CGFloat, spill: UIEdgeInsets,
        path: (_ box: CGRect, _ inset: CGFloat) -> CGPath
    ) {
        let field = bounds.insetBy(dx: -Self.out, dy: -Self.out).spread(by: spill)
        let box = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height + long)
        ink.frame = field
        ink.colors = falls.map { color.withAlphaComponent(CGFloat($0.share)).cgColor }
        ink.locations = falls.map { NSNumber(value: ($0.down + Double(Self.out)) / Double(max(1, field.height))) }
        ink.mask?.frame = ink.bounds
        ink.mask?.bounds = field
        ink.mask?.sublayers = shares.indices.reversed().map { index in
            let past = index + 1 < shares.count ? shares[index + 1] : 0
            let band = CAShapeLayer(), reach = bands * CGFloat(index + 1), inset = reach / 2
            band.fillColor = nil
            band.lineWidth = abs(reach)
            band.strokeColor = UIColor(white: 0, alpha: CGFloat(1 - (1 - shares[index]) / (1 - past))).cgColor
            band.path = path(box, inset)
            return band
        }
    }
}

/// The keyboard drawn under a row that stands on none, on the Power page's stage: one row of keys with
/// nothing on them, cut and painted as this iOS paints its own, on the ground the row has laid for both.
@MainActor
final class DeckBoard: UIView {
    private let rim = DeckRim()
    private let shade = DeckShape()
    private let keys = DeckShape()

    private static let count = 10, high: CGFloat = 42, top: CGFloat = 9

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for part in [rim, shade, keys] { addSubview(part) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Draws it across its bounds, as `finish` has the keyboard of this device.
    func lay(_ finish: KeyboardFinish, dark: Bool) {
        let build = finish.build
        let margin = CGFloat(build.margin), gap = CGFloat(build.gap), round = CGFloat(build.corner)
        for part in [rim, shade, keys] { part.frame = bounds }
        rim.isHidden = !finish.isGlass
        rim.lay(round: round, edge: finish.edge(dark: dark, long: bounds.height))
        let wide = max(0, (bounds.width - 2 * margin - gap * CGFloat(Self.count - 1)) / CGFloat(Self.count))
        let caps = CGMutablePath(), corner = CGFloat(build.keyCorner)
        for index in 0..<Self.count where wide > 2 * corner {
            let x = margin + CGFloat(index) * (wide + gap)
            caps.addPath(KeyboardFinish.outline(CGRect(x: x, y: Self.top, width: wide, height: Self.high), round: corner))
        }
        keys.cut.path = caps
        keys.cut.fillColor = finish.cap(dark: dark, chosen: false).cgColor
        shade.cut.path = finish.isGlass ? nil : KeyboardFinish.shade(under: caps)
        shade.cut.fillColor = finish.shade(dark: dark)?.cgColor
    }
}
