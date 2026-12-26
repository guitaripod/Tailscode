import AppKit
import MidgarCore
import TailscodeCore

/// The prompt box's echo of its chat's power: a band of metal turning round the field in the level's
/// colours (`PowerRing`), lit only above rest and as the person has the box's area set. A soft ring
/// underneath gives the glow, a crisp ring on top draws the line; both are strokes of the same
/// rounded rect masked over one conic gradient, so the effect reads as light, not paint. Where the
/// design has marks of its own a few of them are lit along the ring at a time, and a transformation
/// lands as a burst of them all the way round. The host's own border is dimmed while the aura owns
/// the edge and restored when it lets go. Everything that moves is handed to the render server once,
/// so a lit box costs the app nothing while it burns.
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
    private var marks: [(mark: RingMark, layer: RingMarkLayer)] = []
    private var restoredBorderColor: CGColor?
    private(set) var tier = PowerTier.rest
    private var look: PowerRing?
    private var watch: PowerWatch?
    /// What takes the rest of a pick, the window the box stands in unless it stands on a stage of
    /// its own (`PowerStageView`).
    var surface: TransformationStage.Surface?
    /// A pane nobody can see keeps its ring lit and still: the laps go, the fact stays.
    private var isParked = false

    /// Whether the box is lit at all.
    var isActive: Bool { look != nil }

    /// The laps this ring keeps while a power is on, for a harness that has to prove they run at
    /// the vocabulary's tempo rather than look at them. None ends on its own, and a repeating
    /// animation handed to the render server without a rate is the one kind of motion no picture of
    /// the window can catch running too fast.
    var laps: [CAAnimation] {
        ([gradient.animation(forKey: "spin"), container.animation(forKey: "breathe")]
            + marks.map { $0.layer.animation(forKey: "crackle") })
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
        glowMask.fillColor = nil
        glowMask.strokeColor = NSColor.white.withAlphaComponent(0.4).cgColor
        maskParent.addSublayer(glowMask)
        maskParent.addSublayer(ringMask)
        container.addSublayer(gradient)
        container.mask = maskParent
        container.opacity = 0
        host.layer?.addSublayer(container)
        host.layer?.addSublayer(crackle)
        layout()
        watch = PowerWatch { [weak self] in self?.dress() }
    }

    /// Wears `tier`, fading between the old ring and the new one.
    func wear(_ tier: PowerTier) {
        guard tier != self.tier else { return }
        self.tier = tier
        dress()
    }

    /// Reads what the tier worn looks like as power is set now, and fades to it when that is anything
    /// else than what is lit.
    func dress() {
        let wanted = Power.current.ring(tier)
        guard wanted != look, let host, let hostLayer = host.layer else { return }
        look = wanted
        marks.forEach { $0.layer.removeFromSuperlayer() }
        marks = []
        if let look = wanted {
            let dark = host.effectiveAppearance.isDark
            gradient.colors = look.metal.map { $0.lit() }
            ringMask.lineWidth = CGFloat(2 * look.weight)
            glowMask.lineWidth = CGFloat(6 * look.weight)
            marks = look.crackling.map { mark in
                let layer = RingMarkLayer(look.boltInk(dark: dark), dark: dark, weight: look.weight)
                crackle.addSublayer(layer)
                return (mark, layer)
            }
            layout()
            if !isParked { retune() }
            if restoredBorderColor == nil { restoredBorderColor = hostLayer.borderColor }
            hostLayer.borderColor = NSColor.clear.cgColor
            hostLayer.shadowColor = look.glow.lit()
            hostLayer.shadowOpacity = Self.glow(look)
            hostLayer.shadowRadius = 12
            hostLayer.shadowOffset = .zero
        } else {
            stripLaps()
            if let restoredBorderColor { hostLayer.borderColor = restoredBorderColor }
            restoredBorderColor = nil
            hostLayer.shadowOpacity = 0
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.fromValue = container.presentation()?.opacity ?? container.opacity
        let lit = Float(wanted?.strength ?? 0)
        fade.toValue = lit
        fade.duration = 0.35
        container.opacity = lit
        container.add(fade, forKey: "fade")
    }

    /// How strongly the glow under the box is lit at rest.
    private static func glow(_ look: PowerRing) -> Float { Float(0.3 * look.strength) }

    /// The box answering the moment its power lands, `delay` seconds from now: the ring's marks are
    /// struck all the way round it at once and the glow swells under them, then the box settles back
    /// to its quiet breath. Reduced motion keeps the swell and strikes no marks.
    func flare(after delay: Double) {
        guard let look, let host, let hostLayer = host.layer else { return }
        let pace = TransformationStage.pace
        let swell = CAKeyframeAnimation(keyPath: "shadowOpacity")
        swell.preferredFrameRateRange = MidgarFrameRate.motion.range()
        swell.beginTime = CACurrentMediaTime() + delay / pace
        swell.speed = Float(pace)
        let rest = Self.glow(look)
        swell.values = [rest, Float(min(1, 0.85 * look.weight)), rest]
        swell.keyTimes = [0, 0.12, 1]
        swell.duration = 0.55
        hostLayer.add(swell, forKey: "flare")
        guard ActivityPulse.motionAllowed, host.bounds.width > 0 else { return }
        let burst = CALayer()
        burst.frame = host.bounds
        burst.speed = Float(pace)
        let loop = ringLoop(host.bounds), dark = host.effectiveAppearance.isDark
        let period = look.burstSeconds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hostLayer.addSublayer(burst)
        let start = burst.convertTime(CACurrentMediaTime(), from: nil) + delay
        for mark in look.burst {
            let layer = RingMarkLayer(look.boltInk(dark: dark), dark: dark, weight: look.weight)
            layer.trace(mark, on: loop, inset: Self.ringInset, bounds: host.bounds, height: turned(host.bounds))
            layer.add(RingMarkLayer.flicker(mark, period: period, start: start), forKey: "burst")
            burst.addSublayer(layer)
        }
        CATransaction.commit()
        let gone = (delay + period) / pace + 0.05
        DispatchQueue.main.asyncAfter(deadline: .now() + gone) { burst.removeFromSuperlayer() }
    }

    /// The height a point on the ring is turned over by, or nil when the host's layer already grows
    /// downward as Core does.
    private func turned(_ bounds: CGRect) -> CGFloat? {
        host?.layer?.contentsAreFlipped() == true ? nil : bounds.height
    }

    /// The marks a transformation is throwing round the ring this instant, for a harness that has
    /// to prove the impact lands as those rather than a flash of the whole ring.
    var burstMarks: Int {
        host?.layer?.sublayers?.reduce(0) { count, layer in
            count + (layer.sublayers?.filter { $0.animation(forKey: "burst") != nil }.count ?? 0)
        } ?? 0
    }

    /// Runs `change`, which may move the box's level, and answers what it did as the person has a pick
    /// set (`PowerShift`), `level` read before and after it. The agent's face is left as it is: it
    /// powers up only when a message goes out at the level.
    func shifting<Result>(level: () -> String?, _ change: () -> Result) -> Result {
        let old = tier, was = level()
        let result = change()
        answer(from: old, moved: level() != was)
        return result
    }

    /// Answers a pick that brought the box from `old` to the tier it wears.
    func answer(from old: PowerTier, moved: Bool) {
        guard let shift = Power.current.shift(from: old, to: tier, moved: moved) else { return }
        play(shift, from: old)
    }

    /// The last pick this box answered, for a harness that has to prove a pick is felt.
    private(set) var lastShift: PowerShift?

    private func play(_ shift: PowerShift, from old: PowerTier) {
        guard let host, let hostLayer = host.layer, host.bounds.width > 0 else { return }
        lastShift = shift
        shiftStage?.removeFromSuperlayer()
        shiftStage = nil
        if shift.strikes, !isParked, let surface = surface ?? host.window.flatMap(TransformationStage.Surface.init(window:)) {
            TransformationStage.play(shift, on: surface)
        }
        guard ActivityPulse.motionAllowed, !isParked else {
            if shift.bursts { flare(after: 0) }
            return
        }
        let pace = TransformationStage.pace
        if let run = shift.run {
            if shift.way == .up, old != tier, isActive { hold(old, until: shift.meets) }
            let place = EdgeRunStage.Place(
                loop: ringLoop(host.bounds), inset: Self.ringInset, bounds: host.bounds, origin: shift.origin,
                height: turned(host.bounds), dark: host.effectiveAppearance.isDark)
            let stage = EdgeRunStage.run(run, on: place, into: hostLayer, after: 0)
            shiftStage = stage
            DispatchQueue.main.asyncAfter(deadline: .now() + (shift.duration + 0.05) / pace) { [weak self] in
                stage.removeFromSuperlayer()
                if self?.shiftStage === stage { self?.shiftStage = nil }
            }
        }
        hostLayer.add(Self.breath(shift, of: hostLayer, pace: pace), forKey: "shift-swell")
        if let quake = shift.quake {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.preferredFrameRateRange = MidgarFrameRate.motion.range()
            shake.values = (0...Self.samples).map { quake.offset(at: quake.duration * Double($0) / Double(Self.samples)) }
            shake.duration = quake.duration
            shake.speed = Float(pace)
            shake.isAdditive = true
            hostLayer.add(shake, forKey: "shift-quake")
        }
        if shift.bursts { flare(after: shift.swellAt) }
    }

    private var shiftStage: CALayer?
    private static let samples = 60

    /// The box's breath, sampled from Core's and laid over whatever else moves it. A view's layer
    /// is anchored at its corner on the Mac, so each size is taken about the box's middle.
    private static func breath(_ shift: PowerShift, of layer: CALayer, pace: Double) -> CAKeyframeAnimation {
        let swell = shift.swell
        let dx = (0.5 - layer.anchorPoint.x) * layer.bounds.width
        let dy = (0.5 - layer.anchorPoint.y) * layer.bounds.height
        let breath = CAKeyframeAnimation(keyPath: "transform")
        breath.preferredFrameRateRange = MidgarFrameRate.motion.range()
        breath.values = (0...samples).map { index in
            let scale = CGFloat(swell.scale(at: swell.duration * Double(index) / Double(samples)))
            let about = CATransform3DConcat(
                CATransform3DConcat(CATransform3DMakeTranslation(-dx, -dy, 0), CATransform3DMakeScale(scale, scale, 1)),
                CATransform3DMakeTranslation(dx, dy, 0))
            return NSValue(caTransform3D: about)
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
        let was = container.presentation()?.opacity ?? Float(before?.strength ?? 0)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [was, was, container.opacity]
        let dark = CAKeyframeAnimation(keyPath: "opacity")
        dark.values = [0, 0, 1]
        let metal = CAKeyframeAnimation(keyPath: "colors")
        let previous = before?.metal.map { $0.lit() }
        metal.values = [previous, previous, gradient.colors].compactMap { $0 }
        for held in [fade, dark, metal] {
            held.keyTimes = [0, landing, 1]
            held.duration = span
            held.speed = Float(pace)
        }
        container.add(fade, forKey: "fade")
        if previous != nil { gradient.add(metal, forKey: "landing") }
        crackle.add(dark, forKey: "landing")
    }

    /// How far in from the box's edge the ring is drawn, and its marks with it.
    private static let ringInset: CGFloat = 1

    private func ringLoop(_ bounds: CGRect) -> EdgeLoop {
        EdgeLoop(
            width: bounds.width - 2 * Self.ringInset, height: bounds.height - 2 * Self.ringInset,
            radius: cornerRadius - Self.ringInset)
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
        let dark = host.effectiveAppearance.isDark, ink = look?.boltInk(dark: dark)
        for entry in marks {
            entry.layer.trace(entry.mark, on: loop, inset: inset, bounds: bounds, height: turned(bounds))
            if let ink { entry.layer.paint(ink, dark: dark) }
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
        marks.forEach { $0.layer.removeAnimation(forKey: "crackle") }
    }

    /// The turn says a power is on, the breath says it is still on, and the marks say how hard. Each
    /// runs on its level's periods, which are deliberately not multiples of each other,
    /// and each is laid on through `setRepeatingMotion`, the one road in this client where a
    /// never-ending lap is pinned to the vocabulary's tempo and the desk is asked, every time,
    /// whether it wants the movement at all.
    private func retune() {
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
        for entry in marks {
            entry.layer.setRepeatingMotion(
                RingMarkLayer.flicker(entry.mark, period: look.period, start: nil), forKey: "crackle", meaning: .turning)
        }
    }

    static func color(_ rgb: FaceRGB, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue),
            alpha: alpha)
    }
}
