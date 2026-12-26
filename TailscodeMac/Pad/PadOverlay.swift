import AppKit
import MidgarCore
import TailscodeCore

/// The ring and the line of hints of one window, drawn over everything in it, its toolbar included, and in
/// nobody's way: nothing moves to make room for them and no click ever lands on them.
@MainActor
final class PadOverlay: NSView {
    let ring = PadRingView()
    let hints = PadHintBar()
    private var help: PadHelpCard?

    /// The window's own, made the first time it is asked for and always on top of what came later.
    static func over(_ window: NSWindow) -> PadOverlay? {
        guard let root = PadFinder.root(of: window) else { return nil }
        if let known = root.subviews.last(where: { $0 is PadOverlay }) as? PadOverlay {
            if root.subviews.last !== known { root.addSubview(known, positioned: .above, relativeTo: nil) }
            return known
        }
        let made = PadOverlay(frame: root.bounds)
        root.addSubview(made, positioned: .above, relativeTo: nil)
        return made
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        setAccessibilityElement(false)
        ring.frame = bounds
        ring.autoresizingMask = [.width, .height]
        addSubview(ring)
        addSubview(hints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Puts the hints at the foot of this part of the window.
    func placeHints(in part: NSRect) {
        let size = hints.frame.size
        let place = NSPoint(x: (part.midX - size.width / 2).rounded(), y: part.maxY - size.height - PadHintBar.air)
        if hints.frame.origin != place { hints.setFrameOrigin(place) }
    }

    var isHelping: Bool { help != nil }

    func explain(_ rows: [(title: String, presses: [PadPress])]?, on kind: PadKind) {
        help?.removeFromSuperview()
        help = nil
        guard let rows, !rows.isEmpty else { return }
        let card = PadHelpCard(rows, on: kind, within: bounds.size)
        card.setFrameOrigin(NSPoint(x: ((bounds.width - card.frame.width) / 2).rounded(), y: ((bounds.height - card.frame.height) / 2).rounded()))
        addSubview(card, positioned: .below, relativeTo: hints)
        help = card
    }
}

/// The ring that says where a pad is, drawn over whatever it stands on. It fills up while something is held that
/// counts only once it has been.
@MainActor
final class PadRingView: NSView {
    private let line = CALayer()
    private let halo = CALayer()
    private let filling = CAShapeLayer()
    private(set) var motion: PadRingMotion?
    private var isPressed = false
    private(set) var isShown = false
    private var drawn: (frame: SplitRect, radius: Double, press: Bool)?
    /// How far the light round the line reaches past it, on either side.
    private static let light = 2.5

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(false)
        let still: [String: any CAAction] = [
            "path": NSNull(), "strokeEnd": NSNull(), "bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull(), "borderColor": NSNull(),
        ]
        for shape in [halo, line, filling] {
            shape.actions = still
            layer?.addSublayer(shape)
        }
        line.borderWidth = PadRingLook.line
        halo.borderWidth = PadRingLook.line + Self.light * 2
        halo.opacity = 0.28
        filling.fillColor = nil
        filling.lineWidth = PadRingLook.line + 2.5
        filling.lineCap = .round
        filling.strokeEnd = 0
        layer?.opacity = 0
        wearTheme()
        NotificationCenter.default.addObserver(self, selector: #selector(wearTheme), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        wearTheme()
    }

    @objc private func wearTheme() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = MacTheme.Color.accent.cgColor
            line.borderColor = accent
            halo.borderColor = accent
            filling.strokeColor = MacTheme.Color.label.cgColor
        }
    }

    var isMoving: Bool { motion?.isMoving ?? false }
    private static var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func aim(at frame: SplitRect, radius: Double) {
        let surface = SplitRect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        let around = PadRingLook.around(frame, radius: radius, in: surface)
        if motion == nil || Self.isStill {
            motion = PadRingMotion(at: around.frame, radius: around.radius)
        } else {
            motion?.aim(at: around.frame, radius: around.radius)
        }
    }

    /// Has the next place taken at once, where a glide would cross a page that has just changed.
    func jump() {
        motion = nil
        drawn = nil
    }

    func carry(by shift: (Double, Double)) { motion?.carry(by: shift) }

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
        guard !Self.isStill else { return }
        let lean = CAKeyframeAnimation(keyPath: way.isVertical ? "sublayerTransform.translation.y" : "sublayerTransform.translation.x")
        lean.preferredFrameRateRange = MidgarFrameRate.motion.range()
        let far = way.isForward ? 7.0 : -7.0
        lean.values = [0, far, -far * 0.25, 0]
        lean.keyTimes = [0, 0.35, 0.7, 1]
        lean.duration = 0.22
        layer?.add(lean, forKey: "refuse")
    }

    func show(_ shows: Bool) {
        guard isShown != shows else { return }
        isShown = shows
        CATransaction.begin()
        CATransaction.setAnimationDuration(shows ? 0.12 : 0.18)
        layer?.opacity = shows ? 1 : 0
        CATransaction.commit()
        if !shows {
            jump()
            fill(0)
        }
    }

    private func draw() {
        guard let motion else { return }
        if let drawn, drawn.frame == motion.frame, drawn.radius == motion.radius, drawn.press == isPressed { return }
        drawn = (motion.frame, motion.radius, isPressed)
        let inset = isPressed ? PadRingLook.press : 0
        let middle = CGRect(x: motion.frame.x, y: motion.frame.y, width: motion.frame.width, height: motion.frame.height).insetBy(dx: inset, dy: inset)
        let radius = max(0, motion.radius - inset), half = PadRingLook.line / 2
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
