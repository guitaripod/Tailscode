import TailscodeCore
import UIKit

/// One key of the row: a cap like the keyboard's own with its level's word on it. The one in force is
/// glass over its form's light, rimmed in the form's metal, and its word stands small at the foot to
/// make room for the agent; at rest it is only a cap of another grey, as a shift key held down is.
@MainActor
final class PowerDeckCap: UIView {
    private let shade = CAShapeLayer()
    private let shape = CAShapeLayer()
    private let glass = CAGradientLayer()
    private let glassMask = CAShapeLayer()
    private let metal = CAGradientLayer()
    private let metalMask = CAShapeLayer()
    private let flash = CAShapeLayer()
    private let word = UILabel()
    private let mark = UILabel()
    private var light: PowerBacklight?
    private var isLit = false
    private var finish: KeyboardFinish?
    /// Picks the level for a screen reader.
    var onActivate: (() -> Void)?

    private static let rim: CGFloat = 1.5, markSize: CGFloat = 9.5, markFoot: CGFloat = 2.2

    init(_ key: PowerDeck.Key) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        glass.type = .radial
        glass.startPoint = CGPoint(x: 0.5, y: 0.4)
        glass.endPoint = CGPoint(x: 1.05, y: 1.35)
        glass.mask = glassMask
        metal.type = .conic
        metal.startPoint = CGPoint(x: 0.5, y: 0.5)
        metal.endPoint = CGPoint(x: 0.35, y: 0)
        metalMask.fillColor = nil
        metalMask.strokeColor = UIColor.white.cgColor
        metalMask.lineWidth = Self.rim
        metal.mask = metalMask
        for lit in [glass, metal, flash] { lit.opacity = 0 }
        for part in [shade, shape, glass, metal, flash] { layer.addSublayer(part) }
        word.text = key.word
        mark.text = key.word
        mark.font = .systemFont(ofSize: Self.markSize, weight: .bold)
        mark.layer.opacity = 0
        for label in [word, mark] {
            label.textAlignment = .center
            label.isAccessibilityElement = false
            addSubview(label)
        }
        isAccessibilityElement = true
        accessibilityLabel = key.level
        accessibilityValue = key.meaning
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func accessibilityActivate() -> Bool {
        guard let onActivate else { return false }
        onActivate()
        return true
    }

    /// Cuts the cap to its place, rounded by `corners` clockwise from its upper left, its word set in
    /// `font`.
    func lay(corners: (Double, Double, Double, Double), word font: UIFont, finish: KeyboardFinish) {
        self.finish = finish
        let whole = Self.outline(bounds, corners)
        let inset = Self.rim / 2, line = bounds.insetBy(dx: inset, dy: inset), less = Double(inset)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for part in [shade, shape, glass, glassMask, metal, metalMask, flash] { part.frame = bounds }
        for part in [shape, glassMask, flash] { part.path = whole }
        metalMask.path = Self.outline(line, (corners.0 - less, corners.1 - less, corners.2 - less, corners.3 - less))
        shade.path = finish.isGlass ? nil : KeyboardFinish.shade(under: whole)
        CATransaction.commit()
        word.font = font
        for label in [word, mark] { label.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: ceil(label.font.lineHeight)) }
        paint()
        seat(by: nil)
    }

    /// Dresses the key in the light its level burns with, or in none.
    func dress(_ light: PowerBacklight?) {
        self.light = light
        paint()
        stand(lit: isLit, by: nil)
    }

    private func paint() {
        guard let finish else { return }
        let dark = traitCollection.userInterfaceStyle == .dark
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.fillColor = finish.cap(dark: dark, chosen: isLit && light == nil).cgColor
        shade.fillColor = finish.shade(dark: dark)?.cgColor
        if let light {
            glass.colors = [light.glow.lit(dark ? 0.5 : 0.42), light.glow.lit(dark ? 0.12 : 0.1)]
            metal.colors = light.metal.map { $0.lit() }
            flash.fillColor = light.struck.lit()
        }
        CATransaction.commit()
        let ink = KeyboardFinish.ink(dark: dark)
        for label in [word, mark] { label.textColor = ink }
    }

    /// Puts the key in force or takes it out of it, `delay` seconds from now. A key that is already as it
    /// is asked to be is left to whatever it is doing.
    func stand(lit isLit: Bool, by move: (() -> CABasicAnimation)?, after delay: Double? = nil) {
        guard isLit != self.isLit || move == nil else { return }
        self.isLit = isLit
        accessibilityTraits = isLit ? [.button, .selected] : .button
        let burns: Float = isLit && light != nil ? 1 : 0
        for part in [glass, metal] { part.bring("opacity", to: burns, by: move?(), after: delay) }
        let dark = traitCollection.userInterfaceStyle == .dark
        if let finish {
            shape.bring("fillColor", to: finish.cap(dark: dark, chosen: isLit && light == nil).cgColor, by: move?(), after: delay)
        }
        word.layer.bring("opacity", to: Float(isLit ? 0 : 1), by: move?(), after: delay)
        mark.layer.bring("opacity", to: Float(isLit ? 1 : 0), by: move?(), after: delay)
        seat(by: move, after: delay)
    }

    /// Stands the word in the middle of the key, or small at its foot under the agent. It is set twice, to
    /// be sharp and of its own weight at both sizes, and the two travel as one and change over on the way.
    private func seat(by move: (() -> CABasicAnimation)?, after delay: Double? = nil) {
        guard bounds.height > 0, word.font.pointSize > 0 else { return }
        let small = Self.markSize / word.font.pointSize
        let foot = bounds.height - Self.markFoot - mark.bounds.height / 2 + 0.5
        let place = NSValue(cgPoint: CGPoint(x: bounds.midX, y: isLit ? foot : bounds.midY))
        for (label, scale) in [(word, isLit ? small : 1), (mark, isLit ? 1 : 1 / small)] {
            label.layer.bring("position", to: place, by: move?(), after: delay)
            label.layer.bring("transform.scale", to: scale, by: move?(), after: delay)
        }
    }

    /// The agent coming down on the key as hard as `force`, `delay` seconds from now: it gives under the
    /// weight and springs back, white hot for an instant where its form has a light.
    func take(_ force: Double, after delay: Double) {
        let give = 0.085 * force
        layer.shake(
            "transform.scale", [0, -give, give * 0.55, -give * 0.15, 0], at: [0, 0.2, 0.5, 0.78, 1], over: 0.36, after: delay,
            named: "take")
        guard light != nil, force > 0.5 else { return }
        flash.shake("opacity", [0.85, 0.3, 0], at: [0, 0.35, 1], over: 0.42, after: delay, named: "flash")
    }

    /// The key pushed `points` aside by a blow beside it, `delay` seconds from now, and back.
    func shove(_ points: Double, after delay: Double) {
        layer.shake(
            "transform.translation.x", [0, points, -points * 0.32, points * 0.08, 0], at: [0, 0.22, 0.52, 0.78, 1], over: 0.4,
            after: delay, named: "shove")
    }

    /// Drops a blow that has yet to reach the key.
    func callOff() {
        for name in ["take", "shove"] { layer.removeAnimation(forKey: name) }
        flash.removeAnimation(forKey: "flash")
    }

    static func outline(_ box: CGRect, _ corners: (Double, Double, Double, Double)) -> CGPath {
        let most = Double(min(box.width, box.height)) / 2
        let (a, b, c, d) = (
            CGFloat(min(most, max(0, corners.0))), CGFloat(min(most, max(0, corners.1))), CGFloat(min(most, max(0, corners.2))),
            CGFloat(min(most, max(0, corners.3)))
        )
        let path = CGMutablePath()
        path.move(to: CGPoint(x: box.minX + a, y: box.minY))
        path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.minY), tangent2End: CGPoint(x: box.maxX, y: box.maxY), radius: b)
        path.addArc(tangent1End: CGPoint(x: box.maxX, y: box.maxY), tangent2End: CGPoint(x: box.minX, y: box.maxY), radius: c)
        path.addArc(tangent1End: CGPoint(x: box.minX, y: box.maxY), tangent2End: CGPoint(x: box.minX, y: box.minY), radius: d)
        path.addArc(tangent1End: CGPoint(x: box.minX, y: box.minY), tangent2End: CGPoint(x: box.maxX, y: box.minY), radius: a)
        path.closeSubpath()
        return path
    }
}
