import TailscodeCore
import UIKit

/// The prompt box's echo of its chat's power: a band of polished metal turning round the box in
/// the form's colours (`ComposerAuraLook`), lit only while the form is above plain. One soft ring
/// underneath gives the glow and one crisp ring on top draws the line, both strokes of the same
/// rounded rect masked over one conic gradient, so the effect reads as light rather than paint;
/// the second and third forms flicker with lightning on a third ring. Everything that moves is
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
    private let strike = CAShapeLayer()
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
        strike.fillColor = nil
        strike.lineWidth = 2
        strike.opacity = 0
        host.layer.addSublayer(container)
        host.layer.addSublayer(strike)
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
            strike.strokeColor = Self.ui(look.metal[2].lifted).cgColor
            layout()
            retune()
            host.layer.shadowColor = Self.ui(look.metal[1]).cgColor
            host.layer.shadowOpacity = Float(0.25 * look.strength)
            host.layer.shadowRadius = 14
            host.layer.shadowOffset = .zero
        } else {
            gradient.removeAllAnimations()
            container.removeAnimation(forKey: "breathe")
            strike.removeAllAnimations()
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

    /// The box answering the moment its power lands, `delay` seconds from now: the ring burns at
    /// full and the glow swells, then both settle back to the form's quiet breath.
    func flare(after delay: Double) {
        guard let look = ComposerAuraLook.of(form) else { return }
        let start = CACurrentMediaTime() + delay
        let burn = CAKeyframeAnimation(keyPath: "opacity")
        burn.beginTime = start
        burn.values = [1, 1, 0]
        burn.keyTimes = [0, 0.25, 1]
        burn.duration = 0.6
        strike.add(burn, forKey: "flare")
        let swell = CAKeyframeAnimation(keyPath: "shadowOpacity")
        swell.beginTime = start
        let rest = Float(0.25 * look.strength)
        swell.values = [rest, 0.9, rest]
        swell.keyTimes = [0, 0.15, 1]
        swell.duration = 0.7
        host?.layer.add(swell, forKey: "flare")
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
        let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: cornerRadius - 1).cgPath
        for ring in [ringMask, glowMask, strike] {
            ring.frame = bounds
            ring.path = path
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
        strike.removeAnimation(forKey: "lightning")
        let keys = look.strikeKeys(period: 4)
        guard !keys.isEmpty, !UIAccessibility.isReduceMotionEnabled else { return }
        let lightning = CAKeyframeAnimation(keyPath: "opacity")
        lightning.values = keys.map(\.flash)
        lightning.keyTimes = keys.map { NSNumber(value: $0.time) }
        lightning.duration = 4
        lightning.repeatCount = .infinity
        strike.add(lightning, forKey: "lightning")
    }

    static func ui(_ rgb: FaceRGB, alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(rgb.red), green: CGFloat(rgb.green), blue: CGFloat(rgb.blue), alpha: alpha)
    }
}

extension FaceRGB {
    /// The colour halfway to white: a strike or a highlight of this metal.
    fileprivate var lifted: FaceRGB { FaceRGB(red + (1 - red) * 0.5, green + (1 - green) * 0.5, blue + (1 - blue) * 0.5) }
}
