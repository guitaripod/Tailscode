import TailscodeCore
import UIKit

/// What pops up out of a pressed key, as a letter's does, only as big as the agent it holds up: the
/// form the level would put it in, what the form is called and the level's own word. It grows out of the
/// key, flows from one to the next with the finger and goes back into the key it is let go over.
@MainActor
final class PowerDeckBalloon: UIView {
    private let shape = CAShapeLayer()
    private let inside = CALayer()
    private let insideMask = CAShapeLayer()
    private let glow = CAGradientLayer()
    private let beam = CAGradientLayer()
    private let sheen = CAGradientLayer()
    private let edge = CALayer()
    private let edgeMask = CAShapeLayer()
    private let metal = CAGradientLayer()
    private let words = UIView()
    private let title = UILabel()
    private let level = UILabel()
    private(set) var isOpen = false
    /// The key it was last opened over, and its body there.
    private var stand: (key: CGRect, body: CGRect) = (.zero, .zero)

    private static let round: CGFloat = 23, glowReach: CGFloat = 92, beamReach = CGSize(width: 62, height: 86)
    /// How far down the balloon the agent's middle stands, and its two lines of words.
    static let agentAt: CGFloat = 41
    private static let titleAt: CGFloat = 79.5, levelAt: CGFloat = 94.5, aloneAt: CGFloat = 85

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        for light in [glow, beam] {
            light.type = .radial
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            light.locations = PowerBacklight.falloff.map { NSNumber(value: $0.at) }
        }
        glow.bounds = CGRect(x: 0, y: 0, width: 2 * Self.glowReach, height: 2 * Self.glowReach)
        beam.bounds = CGRect(x: 0, y: 0, width: 2 * Self.beamReach.width, height: 2 * Self.beamReach.height)
        sheen.endPoint = CGPoint(x: 0.5, y: 1)
        sheen.anchorPoint = CGPoint(x: 0.5, y: 0)
        for part in [glow, beam, sheen] { inside.addSublayer(part) }
        inside.mask = insideMask
        metal.type = .conic
        metal.startPoint = CGPoint(x: 0.5, y: 0.5)
        metal.endPoint = CGPoint(x: 0.35, y: 0)
        edgeMask.fillColor = nil
        edgeMask.strokeColor = UIColor.white.cgColor
        edgeMask.lineWidth = 2
        edge.addSublayer(metal)
        edge.mask = edgeMask
        for part in [shape, inside, edge] as [CALayer] { layer.addSublayer(part) }
        title.textAlignment = .center
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.7
        level.textAlignment = .center
        level.font = .systemFont(ofSize: 11.5, weight: .semibold)
        for label in [title, level] { words.addSubview(label) }
        addSubview(words)
        layer.opacity = 0
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Opens over `key` with its body at `body`, or flows there from the key it stands over.
    func open(over key: CGRect, body: CGRect, says pressed: PowerDeck.Key, light: PowerBacklight?, round corner: CGFloat) {
        let dark = traitCollection.userInterfaceStyle == .dark, shut = isOpen ? nil : key.insetBy(dx: -8, dy: 0)
        if !isOpen { still() }
        paint(light, dark: dark)
        say(pressed, dark: dark, wide: body.width)
        trace(
            Self.outline(key, body: body, corner: corner), from: isOpen ? nil : Self.outline(key, body: nil, corner: corner),
            by: { DeckMotion.pop })
        place(body, over: key, from: shut, by: { DeckMotion.pop })
        if !isOpen {
            layer.bring("opacity", to: Float(1), from: Float(0), by: DeckMotion.ease(0.05))
            words.layer.bring("opacity", to: Float(1), from: Float(0), by: DeckMotion.ease(0.14), after: 0.04)
        }
        isOpen = true
        stand = (key, body)
    }

    /// Goes back into `key` over `duration` seconds, `delay` seconds from now. Until then it goes on to where it
    /// was opened, as the agent in it does, for a finger let go before either was there.
    func close(into key: CGRect, corner: CGFloat, over duration: Double, after delay: Double) {
        guard isOpen else { return }
        isOpen = false
        words.layer.bring("opacity", to: Float(0), by: DeckMotion.ease(min(0.06, duration)), after: delay)
        let open = Self.outline(stand.key, body: stand.body, corner: corner), shut = Self.outline(key, body: nil, corner: corner)
        for part in [shape, insideMask, edgeMask] { part.drop("path", from: open, to: shut, over: duration, after: delay) }
        shape.drop("shadowPath", from: open, to: shut, over: duration, after: delay)
        for (part, at) in places {
            part.drop(
                "position", from: NSValue(cgPoint: at(stand.body, stand.key)), to: NSValue(cgPoint: at(key.insetBy(dx: -8, dy: 0), key)),
                over: duration, after: delay)
        }
        layer.bring("opacity", to: Float(0), by: DeckMotion.ease(duration * 0.5, DeckMotion.falling), after: delay + duration * 0.6)
    }

    /// The light in it thrown wide as hard as `force`, `delay` seconds from now, by a level taken under it.
    func take(_ force: Double, after delay: Double) {
        for (light, reach) in [(glow, 0.42), (beam, 0.6)] {
            light.shake(
                "transform.scale", [0, reach * force, reach * force * 0.2, 0], at: [0, 0.18, 0.55, 1], over: 0.5, after: delay, named: "take")
        }
    }

    func callOff() {
        for light in [glow, beam] { light.removeAnimation(forKey: "take") }
    }

    /// Takes it off the screen at once.
    func vanish() {
        isOpen = false
        still()
        layer.bring("opacity", to: Float(0), by: nil)
    }

    private func still() {
        for part in [layer, shape, insideMask, edgeMask, glow, beam, sheen, metal, words.layer] { part.removeAllAnimations() }
    }

    /// Runs its outline, the light inside it, its edge and its shadow to `path`, from `start` or else from
    /// where they are seen.
    private func trace(_ path: CGPath, from start: CGPath?, by move: () -> CABasicAnimation) {
        for part in [shape, insideMask, edgeMask] { part.bring("path", to: path, from: start, by: move()) }
        shape.bring("shadowPath", to: path, from: start, by: move())
    }

    /// What stands in its body, and the light that rises into it out of its key, each with where it stands
    /// for a body and a key.
    private var places: [(part: CALayer, at: (CGRect, CGRect) -> CGPoint)] {
        let half = words.bounds.height / 2
        return [
            (metal, { body, _ in CGPoint(x: body.midX, y: body.midY) }),
            (glow, { body, _ in CGPoint(x: body.midX, y: body.minY + Self.agentAt) }),
            (sheen, { body, _ in CGPoint(x: body.midX, y: body.minY) }),
            (words.layer, { body, _ in CGPoint(x: body.midX, y: body.minY + half) }),
            (beam, { _, key in CGPoint(x: key.midX, y: key.maxY) }),
        ]
    }

    /// Moves what stands in its body with it, from where all of it stood in a body at `start` or else from where
    /// it is seen.
    private func place(_ body: CGRect, over key: CGRect, from start: CGRect?, by move: () -> CABasicAnimation) {
        let side = max(PowerDeckLayout.balloon.width, body.width) * 1.7
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metal.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        sheen.bounds = CGRect(x: 0, y: 0, width: side, height: 46)
        words.bounds = CGRect(x: 0, y: 0, width: max(PowerDeckLayout.balloon.width, body.width), height: PowerDeckLayout.balloon.height)
        CATransaction.commit()
        for (part, at) in places {
            let from = start.map { NSValue(cgPoint: at($0, key)) }
            part.bring("position", to: NSValue(cgPoint: at(body, key)), from: from, by: move())
        }
    }

    private func paint(_ light: PowerBacklight?, dark: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(isOpen ? 0.16 : 0)
        CATransaction.setDisableActions(!isOpen)
        shape.fillColor = (dark ? UIColor(white: 0.27, alpha: 1) : .white).cgColor
        shape.shadowColor = UIColor.black.cgColor
        shape.shadowOpacity = dark ? 0.55 : 0.2
        shape.shadowRadius = 13
        shape.shadowOffset = CGSize(width: 0, height: 5)
        let plain = FaceRGB(0.75, 0.86, 1), burn = light.map { min(1, $0.strength) } ?? 0
        let share = light == nil ? (dark ? 0.1 : 0) : (dark ? 0.34 : 0.24) + 0.2 * burn
        glow.colors = PowerBacklight.falloff.map { (light?.glow ?? plain).lit(share * $0.light) }
        beam.colors = PowerBacklight.falloff.map { (light?.glow ?? plain).lit(light == nil ? 0 : (dark ? 0.62 : 0.5) * $0.light) }
        sheen.colors = [UIColor(white: 1, alpha: dark ? 0.1 : 0.5).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        let bare = [0.3, 0.1, 0.3].map { UIColor(white: dark ? 1 : 0, alpha: dark ? $0 : $0 * 0.4).cgColor }
        metal.colors = light.map { $0.metal.map { $0.lit() } } ?? bare
        CATransaction.commit()
    }

    private func say(_ key: PowerDeck.Key, dark: Bool, wide: CGFloat) {
        let ink = KeyboardFinish.ink(dark: dark), called = Power.current.callout(key.tier, dark: dark)
        if let called {
            title.attributedText = called.lettered(.systemFont(ofSize: 16.5, weight: .heavy))
            title.layer.shadowColor = ComposerAura.ui(called.glow).cgColor
        } else {
            title.attributedText = NSAttributedString(
                string: key.level, attributes: [.font: UIFont.systemFont(ofSize: 17, weight: .semibold), .foregroundColor: ink])
        }
        title.layer.shadowOpacity = called == nil ? 0 : dark ? 0.75 : 0.3
        title.layer.shadowRadius = dark ? 7 : 3
        title.layer.shadowOffset = .zero
        level.text = called == nil ? nil : key.level
        level.textColor = ink.withAlphaComponent(0.62)
        let room = max(PowerDeckLayout.balloon.width, wide)
        title.bounds = CGRect(x: 0, y: 0, width: room - 14, height: 24)
        title.center = CGPoint(x: room / 2, y: called == nil ? Self.aloneAt : Self.titleAt)
        level.bounds = CGRect(x: 0, y: 0, width: room - 14, height: 15)
        level.center = CGPoint(x: room / 2, y: Self.levelAt)
    }

    /// The outline of a balloon with `body` standing on `key`, or of the key alone before it has grown
    /// and after it has gone back. Both are drawn by the same points, so one flows into the other.
    private static func outline(_ key: CGRect, body: CGRect?, corner: CGFloat) -> CGPath {
        let round = body == nil ? corner : Self.round
        let top = body ?? CGRect(x: key.minX, y: key.minY, width: key.width, height: 2 * corner + 1)
        let neck = body == nil ? key.minY + corner + 3 : key.minY + 5
        let (l, r, t, b) = (top.minX, top.maxX, top.minY, top.maxY)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: l + round, y: t))
        path.addLine(to: CGPoint(x: r - round, y: t))
        path.addQuadCurve(to: CGPoint(x: r, y: t + round), control: CGPoint(x: r, y: t))
        path.addLine(to: CGPoint(x: r, y: b - round))
        path.addCurve(
            to: CGPoint(x: key.maxX, y: neck), control1: CGPoint(x: r, y: b - 3), control2: CGPoint(x: key.maxX, y: b - 6))
        path.addLine(to: CGPoint(x: key.maxX, y: key.maxY - corner))
        path.addQuadCurve(to: CGPoint(x: key.maxX - corner, y: key.maxY), control: CGPoint(x: key.maxX, y: key.maxY))
        path.addLine(to: CGPoint(x: key.minX + corner, y: key.maxY))
        path.addQuadCurve(to: CGPoint(x: key.minX, y: key.maxY - corner), control: CGPoint(x: key.minX, y: key.maxY))
        path.addLine(to: CGPoint(x: key.minX, y: neck))
        path.addCurve(
            to: CGPoint(x: l, y: b - round), control1: CGPoint(x: key.minX, y: b - 6), control2: CGPoint(x: l, y: b - 3))
        path.addLine(to: CGPoint(x: l, y: t + round))
        path.addQuadCurve(to: CGPoint(x: l + round, y: t), control: CGPoint(x: l, y: t))
        path.closeSubpath()
        return path
    }
}
