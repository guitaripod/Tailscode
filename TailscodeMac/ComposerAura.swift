import AppKit
import TailscodeCore

/// The prompt box's echo of its chat's power: a band of polished metal turning round the field in
/// the form's colours (`ComposerAuraLook`), lit only while the form is above plain. A soft ring
/// underneath gives the glow, a crisp ring on top draws the line; both are strokes of the same
/// rounded rect masked over one conic gradient, so the effect reads as light, not paint, and the
/// second and third forms flicker with lightning on a third ring. The host's own border is dimmed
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
    private let strike = CAShapeLayer()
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
        [
            gradient.animation(forKey: "spin"), container.animation(forKey: "breathe"),
            strike.animation(forKey: "lightning"),
        ]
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
        strike.fillColor = nil
        strike.lineWidth = 1.5
        strike.opacity = 0
        host.layer?.addSublayer(container)
        host.layer?.addSublayer(strike)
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
            strike.strokeColor = Self.color(look.metal[2].lifted).cgColor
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

    /// The box answering the moment its power lands, `delay` seconds from now: the ring burns at
    /// full and the glow swells, then both settle back to the form's quiet breath.
    func flare(after delay: Double) {
        guard let look = ComposerAuraLook.of(form), let hostLayer = host?.layer else { return }
        let start = CACurrentMediaTime() + delay
        let burn = CAKeyframeAnimation(keyPath: "opacity")
        burn.beginTime = start
        burn.values = [1, 1, 0]
        burn.keyTimes = [0, 0.25, 1]
        burn.duration = 0.6
        strike.add(burn, forKey: "flare")
        let swell = CAKeyframeAnimation(keyPath: "shadowOpacity")
        swell.beginTime = start
        let rest = Float(0.3 * look.strength)
        swell.values = [rest, 0.9, rest]
        swell.keyTimes = [0, 0.15, 1]
        swell.duration = 0.7
        hostLayer.add(swell, forKey: "flare")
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
        let path = CGPath(
            roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerWidth: cornerRadius - 1,
            cornerHeight: cornerRadius - 1, transform: nil)
        for ring in [ringMask, glowMask, strike] {
            ring.frame = bounds
            ring.path = path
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
        strike.removeAnimation(forKey: "lightning")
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
        let keys = look.strikeKeys(period: Self.strikePeriod)
        guard !keys.isEmpty else {
            strike.removeAnimation(forKey: "lightning")
            return
        }
        let lightning = CAKeyframeAnimation(keyPath: "opacity")
        lightning.values = keys.map(\.flash)
        lightning.keyTimes = keys.map { NSNumber(value: $0.time) }
        lightning.duration = Self.strikePeriod
        lightning.repeatCount = .infinity
        strike.setRepeatingMotion(lightning, forKey: "lightning")
    }

    private static let strikePeriod = 4.0

    static func color(_ rgb: FaceRGB, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue),
            alpha: alpha)
    }
}

extension FaceRGB {
    /// The colour halfway to white: a strike or a highlight of this metal.
    fileprivate var lifted: FaceRGB {
        FaceRGB(red + (1 - red) * 0.5, green + (1 - green) * 0.5, blue + (1 - blue) * 0.5)
    }
}
