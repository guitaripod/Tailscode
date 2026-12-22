import AppKit
import TailscodeCore

/// The prompt box's echo of its chat's power: a band of polished metal turning round the field in
/// the form's colours (`ComposerAuraLook`), lit only while the form is above plain. A soft ring
/// underneath gives the glow, a crisp ring on top draws the line; both are strokes of the same
/// rounded rect masked over one conic gradient, so the effect reads as light, not paint. At the
/// second and third forms small bolts of lightning crackle a few points of the ring at a time, and
/// a transformation lands as a burst of them all the way round. The host's own border is dimmed
/// while the aura owns the edge and restored when it lets go. Everything that moves is handed to
/// the render server once, so a lit box costs the app nothing while it burns.
@MainActor
final class ComposerAura: NSObject {
    private weak var host: NSView?
    private let cornerRadius: CGFloat
    private let container = CALayer()
    private let gradient = CAGradientLayer()
    private let ringMask = CAShapeLayer()
    private let glowMask = CAShapeLayer()
    private let maskParent = CALayer()
    private let crackle = CALayer()
    private var bolts: [(spark: ComposerSpark, layer: BoltLayer)] = []
    private var restoredBorderColor: CGColor?
    private(set) var form = AuraForm.plain
    /// A pane nobody can see keeps its ring lit and still: the laps go, the fact stays.
    private var isParked = false

    /// Whether the box is lit at all.
    var isActive: Bool { form != .plain }

    /// The laps this ring keeps while a power is on, for a harness that has to prove they run at
    /// the vocabulary's tempo rather than look at them. None ends on its own, and a repeating
    /// animation handed to the render server without a rate is the one kind of motion no picture of
    /// the window can catch running too fast.
    var laps: [CAAnimation] {
        ([gradient.animation(forKey: "spin"), container.animation(forKey: "breathe")]
            + bolts.map { $0.layer.animation(forKey: "crackle") })
            .compactMap { $0 }
    }

    init(around host: NSView, cornerRadius: CGFloat) {
        self.host = host
        self.cornerRadius = cornerRadius
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        host.wantsLayer = true
        gradient.type = .conic
        gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
        ringMask.fillColor = nil
        ringMask.strokeColor = NSColor.white.cgColor
        ringMask.lineWidth = 2
        glowMask.fillColor = nil
        glowMask.strokeColor = NSColor.white.withAlphaComponent(0.4).cgColor
        glowMask.lineWidth = 6
        maskParent.addSublayer(glowMask)
        maskParent.addSublayer(ringMask)
        container.addSublayer(gradient)
        container.mask = maskParent
        container.opacity = 0
        host.layer?.addSublayer(container)
        host.layer?.addSublayer(crackle)
        layout()
    }

    /// Wears `form`, fading between the old ring and the new one.
    func wear(_ form: AuraForm) {
        guard form != self.form else { return }
        self.form = form
        guard let host, let hostLayer = host.layer else { return }
        let look = ComposerAuraLook.of(form)
        if let look {
            gradient.colors = look.metal.map { Self.color($0).cgColor }
            bolts.forEach { $0.layer.removeFromSuperlayer() }
            bolts = look.crackling.map { spark in
                let bolt = BoltLayer(look, dark: host.effectiveAppearance.isDark)
                crackle.addSublayer(bolt)
                return (spark, bolt)
            }
            layout()
            if !isParked { retune() }
            if restoredBorderColor == nil { restoredBorderColor = hostLayer.borderColor }
            hostLayer.borderColor = NSColor.clear.cgColor
            hostLayer.shadowColor = Self.color(look.metal[1]).cgColor
            hostLayer.shadowOpacity = Float(0.3 * look.strength)
            hostLayer.shadowRadius = 12
            hostLayer.shadowOffset = .zero
        } else {
            stripLaps()
            bolts.forEach { $0.layer.removeFromSuperlayer() }
            bolts = []
            if let restoredBorderColor { hostLayer.borderColor = restoredBorderColor }
            restoredBorderColor = nil
            hostLayer.shadowOpacity = 0
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = container.presentation()?.opacity ?? container.opacity
        let lit = Float(look?.strength ?? 0)
        fade.toValue = lit
        fade.duration = 0.35
        container.opacity = lit
        container.add(fade, forKey: "fade")
    }

    /// The box answering the moment its power lands, `delay` seconds from now: bolts of the form's
    /// light crack all the way round the ring at once and the glow swells under them, then the box
    /// settles back to its quiet breath. Reduced motion keeps the swell and throws no bolts.
    func flare(after delay: Double) {
        guard let look = ComposerAuraLook.of(form), let host, let hostLayer = host.layer else { return }
        let start = CACurrentMediaTime() + delay
        let swell = CAKeyframeAnimation(keyPath: "shadowOpacity")
        swell.beginTime = start
        let rest = Float(0.3 * look.strength)
        swell.values = [rest, 0.85, rest]
        swell.keyTimes = [0, 0.12, 1]
        swell.duration = 0.55
        hostLayer.add(swell, forKey: "flare")
        guard ActivityPulse.motionAllowed, host.bounds.width > 0 else { return }
        let burst = CALayer()
        burst.frame = host.bounds
        let loop = ringLoop(host.bounds)
        let period = look.burstSeconds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for spark in look.burst {
            let bolt = BoltLayer(look, dark: host.effectiveAppearance.isDark)
            bolt.trace(spark, on: loop, inset: Self.ringInset, bounds: host.bounds)
            bolt.add(Self.flicker(spark, period: period, start: start), forKey: "burst")
            burst.addSublayer(bolt)
        }
        hostLayer.addSublayer(burst)
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + period + 0.05) { burst.removeFromSuperlayer() }
    }

    /// The bolts a transformation is throwing round the ring this instant, for a harness that has
    /// to prove the impact lands as lightning rather than a flash of the whole ring.
    var burstBolts: Int {
        host?.layer?.sublayers?.reduce(0) { count, layer in
            count + (layer.sublayers?.filter { $0.animation(forKey: "burst") != nil }.count ?? 0)
        } ?? 0
    }

    /// Runs `change`, which may move the box's level, and answers what it did in the form's own
    /// manner (`AuraShift`), `level` read before and after it. The agent's face is left as it is: it
    /// powers up only when a message goes out at the level.
    func shifting<Result>(level: () -> String?, _ change: () -> Result) -> Result {
        let old = form, was = level()
        let result = change()
        if let shift = AuraShift.between(old, form, moved: level() != was) { play(shift, from: old) }
        return result
    }

    /// The last pick this box answered, for a harness that has to prove a pick is felt.
    private(set) var lastShift: AuraShift?

    private func play(_ shift: AuraShift, from old: AuraForm) {
        guard let host, let hostLayer = host.layer, host.bounds.width > 0 else { return }
        lastShift = shift
        shiftStage?.removeFromSuperlayer()
        shiftStage = nil
        if shift.strikes, !isParked, let window = host.window { TransformationStage.play(shift, in: window) }
        guard ActivityPulse.motionAllowed, !isParked else {
            if shift.bursts { flare(after: 0) }
            return
        }
        if shift.way == .up { hold(old, until: shift.meets) }
        if let run = shift.run {
            let place = EdgeRunStage.Place(
                loop: ringLoop(host.bounds), inset: Self.ringInset, bounds: host.bounds, origin: shift.origin,
                height: hostLayer.contentsAreFlipped() ? nil : host.bounds.height)
            let stage = EdgeRunStage.run(run, on: place, into: hostLayer, after: 0)
            shiftStage = stage
            DispatchQueue.main.asyncAfter(deadline: .now() + shift.duration + 0.05) { [weak self] in
                stage.removeFromSuperlayer()
                if self?.shiftStage === stage { self?.shiftStage = nil }
            }
        }
        hostLayer.add(Self.breath(shift, of: hostLayer), forKey: "shift-swell")
        if let quake = shift.quake {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = (0...Self.samples).map { quake.offset(at: quake.duration * Double($0) / Double(Self.samples)) }
            shake.duration = quake.duration
            shake.isAdditive = true
            hostLayer.add(shake, forKey: "shift-quake")
        }
        if shift.bursts { flare(after: shift.swellAt) }
    }

    private var shiftStage: CALayer?
    private static let samples = 60

    /// The box's breath, sampled from Core's and laid over whatever else moves it. A view's layer
    /// is anchored at its corner on the Mac, so each size is taken about the box's middle.
    private static func breath(_ shift: AuraShift, of layer: CALayer) -> CAKeyframeAnimation {
        let swell = shift.swell
        let dx = (0.5 - layer.anchorPoint.x) * layer.bounds.width
        let dy = (0.5 - layer.anchorPoint.y) * layer.bounds.height
        let breath = CAKeyframeAnimation(keyPath: "transform")
        breath.values = (0...samples).map { index in
            let scale = CGFloat(swell.scale(at: swell.duration * Double(index) / Double(samples)))
            let about = CATransform3DConcat(
                CATransform3DConcat(CATransform3DMakeTranslation(-dx, -dy, 0), CATransform3DMakeScale(scale, scale, 1)),
                CATransform3DMakeTranslation(dx, dy, 0))
            return NSValue(caTransform3D: about)
        }
        breath.beginTime = CACurrentMediaTime() + shift.swellAt
        breath.duration = swell.duration
        breath.isAdditive = true
        return breath
    }

    /// Keeps the ring in `old`'s light until the climbing streaks meet, `delay` seconds from now,
    /// so the new form's metal lands on the ring rather than fading in under the run.
    private func hold(_ old: AuraForm, until delay: Double) {
        let span = delay + 0.12
        let landing = NSNumber(value: delay / span)
        let was = container.presentation()?.opacity ?? Float(ComposerAuraLook.of(old)?.strength ?? 0)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [was, was, container.opacity]
        fade.keyTimes = [0, landing, 1]
        fade.duration = span
        container.add(fade, forKey: "fade")
        if let before = ComposerAuraLook.of(old), let colors = gradient.colors {
            let metal = CAKeyframeAnimation(keyPath: "colors")
            let previous = before.metal.map { Self.color($0).cgColor }
            metal.values = [previous, previous, colors]
            metal.keyTimes = [0, landing, 1]
            metal.duration = span
            gradient.add(metal, forKey: "landing")
        }
        let dark = CAKeyframeAnimation(keyPath: "opacity")
        dark.values = [0, 0, 1]
        dark.keyTimes = [0, landing, 1]
        dark.duration = span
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

    /// Re-fits the ring to the host; call from the host's `layout()`. The gradient stays a centred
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
        let path = CGPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerWidth: cornerRadius - inset,
            cornerHeight: cornerRadius - inset, transform: nil)
        for ring in [ringMask, glowMask] {
            ring.frame = bounds
            ring.path = path
        }
        crackle.frame = bounds
        let loop = ringLoop(bounds)
        let ink = ComposerAuraLook.of(form)
        for bolt in bolts {
            bolt.layer.trace(bolt.spark, on: loop, inset: inset, bounds: bounds)
            if let ink { bolt.layer.paint(ink, dark: host.effectiveAppearance.isDark) }
        }
        CATransaction.commit()
    }

    /// Reads the desk's mind again when it changes while a power is on.
    ///
    /// A power stays picked for as long as the conversation lasts, so a ring that asked only at
    /// the moment it lit would keep turning under a preference already changed, and would never
    /// start again for a desk that allowed movement back. Reduced motion keeps the ring lit and
    /// stops it moving: a power being on is a fact, and the fact is the edge rather than the travel
    /// around it. A ring whose power is off has no fact to draw, so it stays dark through the change.
    @objc private func motionPreferenceChanged() {
        guard isActive, !isParked else { return }
        retune()
    }

    /// Takes the laps off while the pane is hidden and lays them on again when it is shown.
    func setParked(_ parked: Bool) {
        guard parked != isParked else { return }
        isParked = parked
        guard isActive else { return }
        if parked { stripLaps() } else { retune() }
    }

    private func stripLaps() {
        gradient.removeAnimation(forKey: "spin")
        container.removeAnimation(forKey: "breathe")
        bolts.forEach { $0.layer.removeAnimation(forKey: "crackle") }
    }

    /// The turn says a power is on, the breath says it is still on, and the lightning says how
    /// hard. Each runs on its form's periods, which are deliberately not multiples of each other,
    /// and each is laid on through `setRepeatingMotion`, the one road in this client where a
    /// never-ending lap is pinned to the vocabulary's tempo and the desk is asked, every time,
    /// whether it wants the movement at all.
    private func retune() {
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
        for bolt in bolts {
            bolt.layer.setRepeatingMotion(
                Self.flicker(bolt.spark, period: ComposerAuraLook.crackleSeconds, start: nil), forKey: "crackle",
                meaning: .turning)
        }
    }

    static func color(_ rgb: FaceRGB, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue),
            alpha: alpha)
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
        glow.lineWidth = 3
        core.lineWidth = 1.25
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
        halo.strokeColor = ComposerAura.color(ink.light, alpha: 0.2).cgColor
        glow.strokeColor = ComposerAura.color(ink.light, alpha: dark ? 0.65 : 0.5).cgColor
        core.strokeColor = ComposerAura.color(ink.line).cgColor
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
