import TailscodeCore
import UIKit

/// The prompt box's echo of its chat's power: a band of polished metal turning round the box in
/// the form's colours (`ComposerAuraLook`), lit only while the form is above plain. One soft ring
/// underneath gives the glow and one crisp ring on top draws the line, both strokes of the same
/// rounded rect masked over one conic gradient, so the effect reads as light rather than paint;
/// at the second and third forms small bolts of lightning crackle a few points of the ring at a
/// time, and a transformation lands as a burst of them all the way round. Everything that moves is
/// handed to the compositor once, so a lit box costs the interface's thread nothing while it
/// burns.
@MainActor
final class ComposerAura: NSObject {
    private weak var host: UIView?
    private let cornerRadius: CGFloat
    private let container = CALayer()
    private let gradient = CAGradientLayer()
    private let ringMask = CAShapeLayer()
    private let glowMask = CAShapeLayer()
    private let maskParent = CALayer()
    private let crackle = CALayer()
    private var bolts: [(spark: ComposerSpark, layer: BoltLayer)] = []
    private(set) var form = AuraForm.plain

    init(around host: UIView, cornerRadius: CGFloat) {
        self.host = host
        self.cornerRadius = cornerRadius
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(retune),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        gradient.type = .conic
        gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        ringMask.fillColor = nil
        ringMask.strokeColor = UIColor.white.cgColor
        ringMask.lineWidth = 2.5
        glowMask.fillColor = nil
        glowMask.strokeColor = UIColor.white.withAlphaComponent(0.4).cgColor
        glowMask.lineWidth = 7
        maskParent.addSublayer(glowMask)
        maskParent.addSublayer(ringMask)
        container.addSublayer(gradient)
        container.mask = maskParent
        container.opacity = 0
        host.layer.addSublayer(container)
        host.layer.addSublayer(crackle)
        host.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIView, _) in
            self?.layout()
        }
        layout()
    }

    /// Whether the box is lit at all.
    var isActive: Bool { form != .plain }

    /// Wears `form`, fading between the old ring and the new one.
    func wear(_ form: AuraForm) {
        guard form != self.form else { return }
        self.form = form
        guard let host else { return }
        let look = ComposerAuraLook.of(form)
        if let look {
            gradient.colors = look.metal.map { Self.ui($0).cgColor }
            bolts.forEach { $0.layer.removeFromSuperlayer() }
            bolts = look.crackling.map { spark in
                let bolt = BoltLayer(look, dark: host.traitCollection.userInterfaceStyle == .dark)
                crackle.addSublayer(bolt)
                return (spark, bolt)
            }
            layout()
            retune()
            host.layer.shadowColor = Self.ui(look.metal[1]).cgColor
            host.layer.shadowOpacity = Float(0.25 * look.strength)
            host.layer.shadowRadius = 14
            host.layer.shadowOffset = .zero
        } else {
            gradient.removeAllAnimations()
            container.removeAnimation(forKey: "breathe")
            bolts.forEach { $0.layer.removeFromSuperlayer() }
            bolts = []
            host.layer.shadowOpacity = 0
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = container.presentation()?.opacity ?? container.opacity
        let lit: Float = look.map { UIAccessibility.isReduceMotionEnabled ? Float($0.strength) : 1 } ?? 0
        fade.toValue = lit
        fade.duration = 0.35
        container.opacity = lit
        container.add(fade, forKey: "fade")
    }

    /// The box answering the moment its power lands, `delay` seconds from now: bolts of the form's
    /// light crack all the way round the ring at once and the glow swells under them, then the box
    /// settles back to its quiet breath. Reduced motion keeps the swell and throws no bolts.
    func flare(after delay: Double) {
        guard let look = ComposerAuraLook.of(form), let host else { return }
        let pace = TransformationStage.pace
        let swell = CAKeyframeAnimation(keyPath: "shadowOpacity")
        swell.beginTime = CACurrentMediaTime() + delay / pace
        swell.speed = Float(pace)
        let rest = Float(0.25 * look.strength)
        swell.values = [rest, 0.85, rest]
        swell.keyTimes = [0, 0.12, 1]
        swell.duration = 0.55
        host.layer.add(swell, forKey: "flare")
        guard !UIAccessibility.isReduceMotionEnabled, host.bounds.width > 0 else { return }
        let burst = CALayer()
        burst.frame = host.bounds
        burst.speed = Float(pace)
        let loop = ringLoop(host.bounds)
        let period = look.burstSeconds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.layer.addSublayer(burst)
        let local = burst.convertTime(CACurrentMediaTime(), from: nil) + delay
        for spark in look.burst {
            let bolt = BoltLayer(look, dark: host.traitCollection.userInterfaceStyle == .dark)
            bolt.trace(spark, on: loop, inset: Self.ringInset, bounds: host.bounds)
            bolt.add(Self.flicker(spark, period: period, start: local), forKey: "burst")
            burst.addSublayer(bolt)
        }
        CATransaction.commit()
        let gone = (delay + period) / pace + 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + gone) { burst.removeFromSuperlayer() }
    }

    /// Runs `change`, which may move the box's level, and answers what it did in the form's own
    /// manner (`AuraShift`), `level` read before and after it. The agent's face is left as it is: it
    /// powers up only when a message goes out at the level.
    func shifting<Result>(box: UIView, level: () -> String?, _ change: () -> Result) -> Result {
        let old = form, was = level()
        let result = change()
        if let shift = AuraShift.between(old, form, moved: level() != was) {
            play(chargedFrom == nil ? shift : shift.gathering, from: old, box: box)
        }
        return result
    }

    private var chargedFrom: AuraForm?

    /// A hold on the level begins: until it lands, each rung it climbs moves the box alone.
    func charge() { chargedFrom = form }

    /// The finger lifts off a charge, and everything it held back lands at once in the form it
    /// climbed to.
    func land(box: UIView) {
        guard let from = chargedFrom else { return }
        chargedFrom = nil
        guard form > from, let shift = AuraShift.between(from, form, moved: true) else { return }
        play(shift, from: form, box: box)
    }

    private func play(_ shift: AuraShift, from old: AuraForm, box: UIView) {
        guard let host, host.bounds.width > 0 else { return }
        shiftStage?.removeFromSuperlayer()
        shiftStage = nil
        if shift.strikes, let window = host.window { TransformationStage.play(shift, in: window) }
        let pace = TransformationStage.pace
        guard !UIAccessibility.isReduceMotionEnabled else {
            if shift.bursts { flare(after: 0) }
            return
        }
        if shift.way == .up, old != form { hold(old, until: shift.meets) }
        if let run = shift.run {
            let place = EdgeRunStage.Place(
                loop: ringLoop(host.bounds), inset: Self.ringInset, bounds: host.bounds, origin: shift.origin)
            let stage = EdgeRunStage.run(run, on: place, into: host.layer, after: 0)
            shiftStage = stage
            DispatchQueue.main.asyncAfter(deadline: .now() + (shift.duration + 0.05) / pace) { [weak self] in
                stage.removeFromSuperlayer()
                if self?.shiftStage === stage { self?.shiftStage = nil }
            }
        }
        box.layer.add(Self.breath(shift, pace: pace), forKey: "shift-swell")
        if let quake = shift.quake {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = (0...Self.samples).map { quake.offset(at: quake.duration * Double($0) / Double(Self.samples)) }
            shake.duration = quake.duration
            shake.speed = Float(pace)
            shake.isAdditive = true
            box.layer.add(shake, forKey: "shift-quake")
        }
        if shift.bursts { flare(after: shift.swellAt) }
    }

    private var shiftStage: CALayer?
    private static let samples = 60

    /// The box's breath, sampled from Core's and laid over whatever else moves it.
    private static func breath(_ shift: AuraShift, pace: Double) -> CAKeyframeAnimation {
        let swell = shift.swell
        let breath = CAKeyframeAnimation(keyPath: "transform")
        breath.values = (0...samples).map { index in
            let scale = CGFloat(swell.scale(at: swell.duration * Double(index) / Double(samples)))
            return NSValue(caTransform3D: CATransform3DMakeScale(scale, scale, 1))
        }
        breath.beginTime = CACurrentMediaTime() + shift.swellAt / pace
        breath.duration = swell.duration
        breath.speed = Float(pace)
        breath.isAdditive = true
        return breath
    }

    /// Keeps the ring in `old`'s light until the climbing streaks meet, `delay` seconds from now,
    /// so the new form's metal lands on the ring rather than fading in under the run.
    private func hold(_ old: AuraForm, until delay: Double) {
        let pace = TransformationStage.pace
        let span = delay + 0.12
        let landing = NSNumber(value: delay / span)
        let was = container.presentation()?.opacity ?? (ComposerAuraLook.of(old) == nil ? 0 : 1)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [was, was, container.opacity]
        fade.keyTimes = [0, landing, 1]
        fade.duration = span
        fade.speed = Float(pace)
        container.add(fade, forKey: "fade")
        if let before = ComposerAuraLook.of(old), let colors = gradient.colors {
            let metal = CAKeyframeAnimation(keyPath: "colors")
            let previous = before.metal.map { Self.ui($0).cgColor }
            metal.values = [previous, previous, colors]
            metal.keyTimes = [0, landing, 1]
            metal.duration = span
            metal.speed = Float(pace)
            gradient.add(metal, forKey: "landing")
        }
        let dark = CAKeyframeAnimation(keyPath: "opacity")
        dark.values = [0, 0, 1]
        dark.keyTimes = [0, landing, 1]
        dark.duration = span
        dark.speed = Float(pace)
        crackle.add(dark, forKey: "landing")
    }

    /// How far in from the box's edge the ring is drawn, and the bolts with it.
    private static let ringInset: CGFloat = 1

    private func ringLoop(_ bounds: CGRect) -> EdgeLoop {
        EdgeLoop(
            width: bounds.width - 2 * Self.ringInset, height: bounds.height - 2 * Self.ringInset,
            radius: cornerRadius - Self.ringInset)
    }

    /// A bolt's flicker over `period` seconds from `start`, or repeating for ever with none.
    private static func flicker(_ spark: ComposerSpark, period: Double, start: CFTimeInterval?) -> CAKeyframeAnimation {
        let keys = spark.keys(period: period)
        let flicker = CAKeyframeAnimation(keyPath: "opacity")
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

    /// Re-fits the ring to the host; call whenever the host lays out. The gradient stays a centred
    /// square larger than the diagonal so its rotation never uncovers a corner.
    func layout() {
        guard let host, host.bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bounds = host.bounds
        container.frame = bounds
        maskParent.frame = bounds
        let side = sqrt(bounds.width * bounds.width + bounds.height * bounds.height) + 8
        gradient.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        gradient.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let inset = Self.ringInset
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerRadius: cornerRadius - inset).cgPath
        for ring in [ringMask, glowMask] {
            ring.frame = bounds
            ring.path = path
        }
        crackle.frame = bounds
        let loop = ringLoop(bounds)
        let ink = ComposerAuraLook.of(form)
        for bolt in bolts {
            bolt.layer.trace(bolt.spark, on: loop, inset: inset, bounds: bounds)
            if let ink { bolt.layer.paint(ink, dark: host.traitCollection.userInterfaceStyle == .dark) }
        }
        CATransaction.commit()
    }

    /// Reads the reader's mind again when they change it while a power is on. A power stays picked
    /// for as long as the conversation lasts, so a ring that asked only when it lit would go on
    /// turning under a preference already changed. Reduced motion keeps the ring lit and stops it
    /// moving: a power being on is a fact, not a flourish.
    @objc private func retune() {
        guard let look = ComposerAuraLook.of(form) else { return }
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        turn.fromValue = 0
        turn.toValue = 2 * Double.pi
        turn.duration = look.turn
        turn.repeatCount = .infinity
        gradient.setRepeatingMotion(turn, forKey: "spin", meaning: .turning)
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = look.strength
        pulse.toValue = look.strength * look.floor
        pulse.duration = look.breath
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        container.setRepeatingMotion(pulse, forKey: "breathe")
        if UIAccessibility.isReduceMotionEnabled { container.opacity = Float(look.strength) }
        for bolt in bolts {
            bolt.layer.setRepeatingMotion(
                Self.flicker(bolt.spark, period: ComposerAuraLook.crackleSeconds, start: nil), forKey: "crackle",
                meaning: .turning)
        }
    }

    static func ui(_ rgb: FaceRGB, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue), alpha: alpha)
    }
}

/// One bolt of a form's lightning: a thin white-hot line over the light it throws and a faint halo,
/// dark until its flicker lights it.
@MainActor
private final class BoltLayer: CALayer {
    private let halo = CAShapeLayer()
    private let glow = CAShapeLayer()
    private let core = CAShapeLayer()

    init(_ look: ComposerAuraLook, dark: Bool) {
        super.init()
        opacity = 0
        paint(look, dark: dark)
        halo.lineWidth = 8
        glow.lineWidth = 3.5
        core.lineWidth = 1.5
        for line in [halo, glow, core] {
            line.fillColor = nil
            line.lineCap = .round
            line.lineJoin = .miter
            addSublayer(line)
        }
    }

    override init(layer: Any) { super.init(layer: layer) }

    /// Colours the bolt for the canvas under it (`ComposerAuraLook.boltInk`).
    func paint(_ look: ComposerAuraLook, dark: Bool) {
        let ink = look.boltInk(dark: dark)
        halo.strokeColor = ComposerAura.ui(ink.light, alpha: 0.2).cgColor
        glow.strokeColor = ComposerAura.ui(ink.light, alpha: dark ? 0.65 : 0.5).cgColor
        core.strokeColor = ComposerAura.ui(ink.line).cgColor
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lays the bolt's lines on the ring as `loop` walks it, `inset` points in from the box's edge.
    func trace(_ spark: ComposerSpark, on loop: EdgeLoop, inset: CGFloat, bounds: CGRect) {
        frame = bounds
        let path = CGMutablePath()
        for stroke in spark.strokes(on: loop) {
            path.addLines(between: stroke.map { CGPoint(x: CGFloat($0.x) + inset, y: CGFloat($0.y) + inset) })
        }
        for line in [halo, glow, core] {
            line.frame = bounds
            line.path = path
        }
    }
}
