import MidgarCore
import TailscodeCore
import UIKit

/// The prompt box's echo of its chat's power: a band of metal turning round the box in the level's
/// colours (`PowerRing`), lit only above rest and as the person has the box's area set. One soft ring
/// underneath gives the glow and one crisp ring on top draws the line, both strokes of the same
/// rounded rect masked over one conic gradient, so the effect reads as light rather than paint;
/// where the design has marks of its own a few of them are lit along the ring at a time, and a
/// transformation lands as a burst of them all the way round. Everything that moves is handed to
/// the compositor once, so a lit box costs the interface's thread nothing while it burns.
@MainActor
final class ComposerAura: NSObject {
    private weak var host: UIView?
    private let cornerRadius: CGFloat
    /// Everything that breathes with the ring: its metal and the light it throws.
    private let container = CALayer()
    private let metal = CALayer()
    private let halo = CALayer()
    private let gradient = CAGradientLayer()
    private let ringMask = CAShapeLayer()
    private let glowMask = CAShapeLayer()
    private let maskParent = CALayer()
    private let crackle = CALayer()
    private var marks: [(mark: RingMark, layer: RingMarkLayer)] = []
    private(set) var tier = PowerTier.rest
    private var look: PowerRing?
    private var watch: PowerWatch?
    /// The keyboard the box is written on, which has the levels on it and answers a pick as the box does.
    weak var keyboard: (any PowerKeys)?
    /// What takes the rest of a pick, the window the box stands in unless it stands on a stage of
    /// its own (`PowerStageView`).
    var surface: TransformationStage.Surface?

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
        glowMask.fillColor = nil
        glowMask.strokeColor = UIColor.white.withAlphaComponent(0.4).cgColor
        maskParent.addSublayer(glowMask)
        maskParent.addSublayer(ringMask)
        metal.addSublayer(gradient)
        metal.mask = maskParent
        metal.masksToBounds = true
        halo.shadowRadius = 14
        halo.shadowOffset = .zero
        container.addSublayer(halo)
        container.addSublayer(metal)
        container.allowsGroupOpacity = false
        container.opacity = 0
        host.layer.addSublayer(container)
        host.layer.addSublayer(crackle)
        host.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIView, _) in
            self?.layout()
        }
        layout()
        watch = PowerWatch { [weak self] in self?.dress() }
    }

    /// Whether the box is lit at all.
    var isActive: Bool { look != nil }

    /// Wears `tier`, fading between the old ring and the new one.
    func wear(_ tier: PowerTier) {
        guard tier != self.tier else { return }
        self.tier = tier
        dress()
    }

    /// Reads what the tier worn looks like as power is set now, and fades to it when that is anything
    /// else than what is lit.
    func dress() {
        var wanted = Power.current.ring(tier)
        #if DEBUG
            if HeatBench.isWithout(.ring) { wanted = nil }
        #endif
        guard wanted != look else { return }
        look = wanted
        marks.forEach { $0.layer.removeFromSuperlayer() }
        marks = []
        if let look = wanted {
            gradient.colors = look.metal.map { Self.ui($0).cgColor }
            ringMask.lineWidth = CGFloat(2.5 * look.weight)
            glowMask.lineWidth = CGFloat(7 * look.weight)
            marks = look.crackling.map { mark in
                let layer = RingMarkLayer(look.boltInk(dark: isDark), dark: isDark, weight: look.weight)
                crackle.addSublayer(layer)
                return (mark, layer)
            }
            layout()
            retune()
            halo.shadowColor = Self.ui(look.glow).cgColor
            halo.shadowOpacity = Self.glow(look)
        } else {
            gradient.removeAllAnimations()
            container.removeAnimation(forKey: "breathe")
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.fromValue = container.presentation()?.opacity ?? container.opacity
        let lit: Float = wanted.map { UIAccessibility.isReduceMotionEnabled ? Float($0.strength) : 1 } ?? 0
        fade.toValue = lit
        fade.duration = 0.35
        container.opacity = lit
        container.add(fade, forKey: "fade")
    }

    private var isDark: Bool { host?.traitCollection.userInterfaceStyle == .dark }

    /// How strongly the glow under the box is lit at rest.
    private static func glow(_ look: PowerRing) -> Float { Float(0.25 * look.strength) }

    /// The box answering the moment its power lands, `delay` seconds from now: the ring's marks are
    /// struck all the way round it at once and the glow swells under them, then the box settles back
    /// to its quiet breath. Reduced motion keeps the swell and strikes no marks.
    func flare(after delay: Double) {
        guard let look, let host else { return }
        let pace = TransformationStage.pace
        let swell = CAKeyframeAnimation(keyPath: "shadowOpacity")
        swell.preferredFrameRateRange = MidgarFrameRate.motion.range()
        swell.beginTime = CACurrentMediaTime() + delay / pace
        swell.speed = Float(pace)
        let rest = Self.glow(look)
        swell.values = [rest, Float(min(1, 0.85 * look.weight)), rest]
        swell.keyTimes = [0, 0.12, 1]
        swell.duration = 0.55
        halo.add(swell, forKey: "flare")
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
        for mark in look.burst {
            let layer = RingMarkLayer(look.boltInk(dark: isDark), dark: isDark, weight: look.weight)
            layer.trace(mark, on: loop, inset: Self.ringInset, bounds: host.bounds)
            layer.add(RingMarkLayer.flicker(mark, period: period, start: local), forKey: "burst")
            burst.addSublayer(layer)
        }
        CATransaction.commit()
        let gone = (delay + period) / pace + 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + gone) { burst.removeFromSuperlayer() }
    }

    /// Runs `change`, which may move the box's level, and answers what it did as the person has a pick
    /// set (`PowerShift`), `level` read before and after it. The agent's face is left as it is: it
    /// powers up only when a message goes out at the level.
    func shifting<Result>(box: UIView, level: () -> String?, _ change: () -> Result) -> Result {
        let old = tier, was = level()
        let result = change()
        answer(from: old, moved: level() != was, box: box)
        return result
    }

    /// Answers a pick that brought the box from `old` to the tier it wears, from over the key it was
    /// pressed on where that was the keyboard's.
    func answer(from old: PowerTier, moved: Bool, box: UIView) {
        let key = keyboard?.answer()
        guard var shift = Power.current.shift(from: old, to: tier, moved: moved) else { return }
        if let key, let host, let screen = host.window?.windowScene?.screen {
            let x = host.convert(key, from: screen.coordinateSpace).x
            shift = shift.picked(at: ringLoop(host.bounds).share(atBottom: Double(x - Self.ringInset)))
        }
        play(shift, from: old, box: box)
    }

    private func play(_ shift: PowerShift, from old: PowerTier, box: UIView) {
        guard let host, host.bounds.width > 0 else { return }
        shiftStage?.removeFromSuperlayer()
        shiftStage = nil
        if shift.strikes, let surface = surface ?? host.window.map(TransformationStage.Surface.init(window:)) {
            TransformationStage.play(shift, on: surface)
        }
        let pace = TransformationStage.pace
        guard !UIAccessibility.isReduceMotionEnabled else {
            if shift.bursts { flare(after: 0) }
            return
        }
        if let run = shift.run {
            if shift.way == .up, old != tier, isActive { hold(old, until: shift.meets) }
            let place = EdgeRunStage.Place(
                loop: ringLoop(host.bounds), inset: Self.ringInset, bounds: host.bounds, origin: shift.origin, dark: isDark)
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
            shake.preferredFrameRateRange = MidgarFrameRate.motion.range()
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
    private static func breath(_ shift: PowerShift, pace: Double) -> CAKeyframeAnimation {
        let swell = shift.swell
        let breath = CAKeyframeAnimation(keyPath: "transform")
        breath.preferredFrameRateRange = MidgarFrameRate.motion.range()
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
    /// so the new tier's metal lands on the ring rather than fading in under the run.
    private func hold(_ old: PowerTier, until delay: Double) {
        let pace = TransformationStage.pace
        let span = delay + 0.12
        let landing = NSNumber(value: delay / span)
        let before = Power.current.ring(old)
        let was = container.presentation()?.opacity ?? (before == nil ? 0 : 1)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.values = [was, was, container.opacity]
        fade.keyTimes = [0, landing, 1]
        fade.duration = span
        fade.speed = Float(pace)
        container.add(fade, forKey: "fade")
        if let before, let colors = gradient.colors {
            let metal = CAKeyframeAnimation(keyPath: "colors")
            metal.preferredFrameRateRange = MidgarFrameRate.motion.range()
            let previous = before.metal.map { Self.ui($0).cgColor }
            metal.values = [previous, previous, colors]
            metal.keyTimes = [0, landing, 1]
            metal.duration = span
            metal.speed = Float(pace)
            gradient.add(metal, forKey: "landing")
        }
        let dark = CAKeyframeAnimation(keyPath: "opacity")
        dark.preferredFrameRateRange = MidgarFrameRate.motion.range()
        dark.values = [0, 0, 1]
        dark.keyTimes = [0, landing, 1]
        dark.duration = span
        dark.speed = Float(pace)
        crackle.add(dark, forKey: "landing")
    }

    /// How wide a ring of full light throws as much of it as the soft ring and the crisp one do together. The light is
    /// thrown by this outline and not by the rings themselves: what turns inside them would have the whole glow blurred
    /// anew with every frame.
    private static let thrown: CGFloat = 4.3

    /// How far in from the box's edge the ring is drawn, and its marks with it.
    private static let ringInset: CGFloat = 1

    private func ringLoop(_ bounds: CGRect) -> EdgeLoop {
        EdgeLoop(
            width: bounds.width - 2 * Self.ringInset, height: bounds.height - 2 * Self.ringInset,
            radius: cornerRadius - Self.ringInset)
    }

    /// Re-fits the ring to the host; call whenever the host lays out. The gradient stays a centred
    /// square larger than the diagonal so its rotation never uncovers a corner.
    func layout() {
        guard let host, host.bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bounds = host.bounds
        for layer in [container, metal, halo, maskParent] { layer.frame = bounds }
        let side = sqrt(bounds.width * bounds.width + bounds.height * bounds.height) + 8
        gradient.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        gradient.position = CGPoint(x: bounds.midX, y: bounds.midY)
        let inset = Self.ringInset
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), cornerRadius: cornerRadius - inset).cgPath
        for ring in [ringMask, glowMask] {
            carry(ring, to: bounds, along: host)
            ring.frame = bounds
            ring.path = path
        }
        halo.shadowPath = look.map { path.copy(strokingWithWidth: Self.thrown * $0.weight, lineCap: .butt, lineJoin: .round, miterLimit: 1) }
        crackle.frame = bounds
        let loop = ringLoop(bounds)
        let ink = look?.boltInk(dark: isDark)
        for entry in marks {
            entry.layer.trace(entry.mark, on: loop, inset: inset, bounds: bounds)
            if let ink { entry.layer.paint(ink, dark: isDark) }
        }
        CATransaction.commit()
    }

    /// Sends a ring from the shape it has to the one its box is taking, in the box's own time and on
    /// its curve, read off the motion the box was given in this very pass: a layer of nobody's is
    /// set where it ends at once, and the light stood round a page while the glass was still a line.
    private func carry(_ ring: CAShapeLayer, to bounds: CGRect, along host: UIView) {
        let key = "carry", was = ring.bounds
        guard container.opacity > 0 || look != nil, was.width > 0, was.size != bounds.size else { return }
        let running = ring.animation(forKey: key) != nil
        ring.removeAnimation(forKey: key)
        guard let motion = host.outlineMotion else { return }
        motion.fromValue = running ? ring.presentation()?.path ?? plainRing(in: was) : plainRing(in: was)
        motion.toValue = plainRing(in: bounds)
        ring.add(motion, forKey: key)
    }

    /// A ring of one make whatever its size, so one becomes another corner by corner.
    private func plainRing(in bounds: CGRect) -> CGPath {
        let room = bounds.insetBy(dx: Self.ringInset, dy: Self.ringInset)
        let radius = min(cornerRadius - Self.ringInset, room.width / 2, room.height / 2)
        return CGPath(roundedRect: room, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// Reads the reader's mind again when they change it while a power is on. A power stays picked
    /// for as long as the conversation lasts, so a ring that asked only when it lit would go on
    /// turning under a preference already changed. Reduced motion keeps the ring lit and stops it
    /// moving: a power being on is a fact, not a flourish.
    @objc private func retune() {
        guard let look else { return }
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
        for entry in marks {
            entry.layer.setRepeatingMotion(
                RingMarkLayer.flicker(entry.mark, period: look.period, start: nil), forKey: "crackle", meaning: .turning)
        }
    }

    static func ui(_ rgb: FaceRGB, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue), alpha: alpha)
    }
}
