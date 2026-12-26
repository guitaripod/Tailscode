import MidgarCore
import TailscodeCore
import UIKit

/// The ring that says where a pad is, drawn over whatever it stands on. It fills up while something is held
/// that counts only once it has been.
final class PadRingView: UIView {
    private let line = CALayer()
    private let halo = CALayer()
    private let filling = CAShapeLayer()
    private(set) var motion: PadRingMotion?
    private var isPressed = false
    private var drawn: (frame: SplitRect, radius: Double, press: Bool)?
    /// How far the light round the line reaches past it, on either side.
    private static let light = 2.5

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        tag = PadFinder.overlay
        layer.zPosition = 1_000_000
        let still: [String: any CAAction] = [
            "path": NSNull(), "strokeEnd": NSNull(), "bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull(), "borderColor": NSNull(),
        ]
        for shape in [halo, line, filling] {
            shape.actions = still
            layer.addSublayer(shape)
        }
        line.borderWidth = PadRingLook.line
        halo.borderWidth = PadRingLook.line + Self.light * 2
        halo.opacity = 0.28
        filling.fillColor = nil
        filling.lineWidth = PadRingLook.line + 2.5
        filling.lineCap = .round
        filling.strokeEnd = 0
        wearTheme()
        registerForTraitChanges([ThemeIdentityTrait.self, UITraitUserInterfaceStyle.self]) { (ring: PadRingView, _: UITraitCollection) in
            ring.wearTheme()
        }
        alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func wearTheme() {
        let accent = Theme.Color.accent.resolvedColor(with: traitCollection).cgColor
        line.borderColor = accent
        halo.borderColor = accent
        filling.strokeColor = Theme.Color.label.resolvedColor(with: traitCollection).cgColor
    }

    var isMoving: Bool { motion?.isMoving ?? false }

    func aim(at frame: CGRect, radius: CGFloat, jumps: Bool) {
        let around = PadRingLook.around(SplitRect(frame), radius: Double(radius), in: SplitRect(bounds))
        if motion == nil || jumps || UIAccessibility.isReduceMotionEnabled {
            motion = PadRingMotion(at: around.frame, radius: around.radius)
        } else {
            motion?.aim(at: around.frame, radius: around.radius)
        }
    }

    /// Has the next place taken at once, where a glide would cross a screen that has just changed.
    func jump() {
        motion = nil
        drawn = nil
    }

    func carry(by shift: CGPoint) { motion?.carry(by: (Double(shift.x), Double(shift.y))) }

    func step(over seconds: Double) {
        motion?.step(over: seconds)
        draw()
    }

    func press(_ isDown: Bool) {
        isPressed = isDown
        draw()
    }

    /// How much of what has to be held has been, from 0 to 1.
    func fill(_ share: Double) { filling.strokeEnd = share }

    /// Leans that way and comes back, for a push that leads nowhere.
    func refuse(_ way: PadDirection) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let lean = CAKeyframeAnimation(keyPath: way.isVertical ? "transform.translation.y" : "transform.translation.x")
        lean.preferredFrameRateRange = MidgarFrameRate.motion.range()
        let far = way.isForward ? 7.0 : -7.0
        lean.values = [0, far, -far * 0.25, 0]
        lean.keyTimes = [0, 0.35, 0.7, 1]
        lean.duration = 0.22
        layer.add(lean, forKey: "refuse")
    }

    func show(_ isShown: Bool) {
        guard (alpha > 0.5) != isShown else { return }
        UIView.animate(withDuration: isShown ? 0.12 : 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.alpha = isShown ? 1 : 0
        }
        if !isShown {
            motion = nil
            drawn = nil
            fill(0)
        }
    }

    private func draw() {
        guard let motion else { return }
        if let drawn, drawn.frame == motion.frame, drawn.radius == motion.radius, drawn.press == isPressed { return }
        drawn = (motion.frame, motion.radius, isPressed)
        let inset = isPressed ? PadRingLook.press : 0
        let middle = motion.frame.cgRect.insetBy(dx: inset, dy: inset), radius = max(0, motion.radius - inset)
        let half = PadRingLook.line / 2
        lay(line, middle.insetBy(dx: -half, dy: -half), radius + half)
        lay(halo, middle.insetBy(dx: -half - Self.light, dy: -half - Self.light), radius + half + Self.light)
        filling.path = CGPath(
            roundedRect: middle, cornerWidth: min(radius, middle.width / 2), cornerHeight: min(radius, middle.height / 2), transform: nil)
    }

    private func lay(_ shape: CALayer, _ frame: CGRect, _ radius: Double) {
        shape.frame = frame
        shape.cornerRadius = min(radius, frame.width / 2, frame.height / 2)
        shape.cornerCurve = shape.cornerRadius < min(frame.width, frame.height) / 2 - 1 ? .continuous : .circular
    }
}

extension UIView {
    /// What is drawn of this, and how round its corners are. A cell is seldom what a person sees of it: the
    /// card inside it is.
    var padOutline: (frame: CGRect, radius: CGFloat) {
        if self is UICollectionViewCell || self is UITableViewCell, let card = padCard(deep: 4) {
            return (convert(card.bounds, from: card), card.layer.cornerRadius)
        }
        return (bounds, padRadius)
    }

    /// The largest rounded thing in here that takes up nearly all of it.
    private func padCard(deep: Int) -> UIView? {
        for child in subviews where !child.isHidden && child.bounds.width > bounds.width * 0.8 && child.bounds.height > bounds.height * 0.7
            && abs(child.frame.midX - bounds.midX) < 4 {
            if child.layer.cornerRadius > 2 { return child }
            if deep > 0, let card = child.padCard(deep: deep - 1) { return card }
        }
        return nil
    }

    private var padRadius: CGFloat {
        if layer.cornerRadius > 0 { return min(layer.cornerRadius, bounds.height / 2) }
        if let cell = self as? UICollectionViewCell {
            return cell.backgroundConfiguration.map(\.cornerRadius).flatMap { $0 > 0 ? $0 : nil } ?? CGFloat(PadRingLook.radius(of: SplitRect(bounds)))
        }
        if #available(iOS 26.0, *), !(self is UITableViewCell) {
            let effective = effectiveRadius(corner: .topLeft)
            if effective > 0 { return effective }
        }
        if let button = self as? UIButton, let made = button.configuration {
            switch made.cornerStyle {
            case .capsule: return bounds.height / 2
            case .fixed, .dynamic: return max(made.background.cornerRadius, 6)
            case .small: return 6
            case .medium: return 9
            case .large: return 14
            @unknown default: return 9
            }
        }
        if self is UISwitch || padIsInBar { return min(bounds.width, bounds.height) / 2 }
        return CGFloat(PadRingLook.radius(of: SplitRect(bounds)))
    }

    private var padIsInBar: Bool {
        var view = superview
        while let here = view {
            if here is UINavigationBar || here is UIToolbar { return true }
            view = here.superview
        }
        return false
    }
}
