import CodingAgentKit
import TailscodeCore
import UIKit

/// A 3D model under a finger, a pencil or a pointer: what each of them does to it, the name of the
/// part they are on, and the words it says at its foot.
///
/// In a card a sideways drag is the model's and an upright one is the page's, so a chat scrolls past
/// its models as past its pictures. Open at full size every drag is the model's.
final class Model3DFrameView: UIView {
    let surface = Model3DSurface(frame: .zero)
    let isLarge: Bool
    /// A part was pressed.
    var onPart: ((String) -> Void)?
    var onOpen: (() -> Void)?
    var onMenu: (() -> UIContextMenuConfiguration?)?
    /// Something its buttons show has changed.
    var onChange: (() -> Void)?

    private let chip = PaddedLabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var saying: Task<Void, Never>?
    private var lastEmptyTap: TimeInterval = 0
    private var pans: [UIGestureRecognizer] = []
    private var foot: NSLayoutConstraint!
    private static var hasShownHint = false
    /// How far over the foot of the frame it speaks, for whoever lays buttons there.
    var chipLift: CGFloat {
        get { -foot.constant }
        set { foot.constant = -newValue }
    }

    init(isLarge: Bool) {
        self.isLarge = isLarge
        super.init(frame: .zero)
        backgroundColor = isLarge ? Theme.Color.groupedBackground : Theme.Color.assistantBubble
        clipsToBounds = true
        chip.numberOfLines = 2
        chip.layer.cornerRadius = 9
        chip.layer.cornerCurve = .continuous
        chip.clipsToBounds = true
        chip.alpha = 0
        chip.isAccessibilityElement = false
        spinner.hidesWhenStopped = true
        for view in [surface, chip, spinner] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let edge = isLarge ? Theme.Spacing.l : Theme.Spacing.s
        foot = chip.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -edge)
        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            isLarge
                ? chip.centerXAnchor.constraint(equalTo: centerXAnchor)
                : chip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: edge),
            chip.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: edge),
            chip.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: isLarge ? -edge : -52),
            foot,
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        wearTheme()
        listen()
        surface.onLit = { [weak self] in self?.light($0) }
        surface.onTrouble = { [weak self] in self?.say($0, isDone: false) }
        surface.onPlaying = { [weak self] in self?.onChange?() }
        surface.onMoved = { [weak self] in self?.onChange?() }
        surface.onSleep = { [weak self] in
            self?.hush()
            self?.onChange?()
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (view: Model3DFrameView, _) in view.wearTheme()
        }
        isAccessibilityElement = true
        accessibilityTraits = [.image, .adjustable]
        accessibilityHint = Model3DReading.turnHint
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func wearTheme() {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        Theme.Color.accent.resolvedColor(with: traitCollection).getRed(&red, green: &green, blue: &blue, alpha: nil)
        surface.accent = SIMD3(Float(red), Float(green), Float(blue))
    }

    /// Says what it shows, for whoever cannot see it.
    func relabel() {
        guard let file = surface.file else { return }
        accessibilityLabel = Model3DReading.spoken(name: MediaTileReading.name(of: file), facts: surface.held?.facts)
    }

    /// The live model stands: the first one of a run says what it answers to.
    func cameToLife() {
        onChange?()
        guard !Self.hasShownHint else { return }
        Self.hasShownHint = true
        say(Model3DReading.turnHint, for: 3.5)
    }

    func say(_ words: String, isDone: Bool) {
        if isDone { Theme.Haptics.selection() } else { Theme.Haptics.warning() }
        say(words, for: isDone ? 1.6 : 4)
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    /// Words over the foot of the frame for a while.
    private func say(_ words: String, for seconds: Double) {
        show(words, isPart: false)
        saying?.cancel()
        saying = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.hush()
        }
    }

    private func show(_ words: String, isPart: Bool) {
        chip.text = words
        chip.font = isPart ? .monospacedSystemFont(ofSize: Theme.Ramp.font(.panelFootnote).pointSize, weight: .medium) : Theme.Ramp.font(.panelFootnote)
        chip.textColor = isPart ? Theme.Color.onAccent : Theme.Color.label
        chip.backgroundColor = isPart ? Theme.Color.accent : Theme.Color.background.withAlphaComponent(0.86)
        chip.alpha = 1
    }

    private func hush() {
        saying?.cancel()
        saying = nil
        UIView.animate(withDuration: 0.2) { self.chip.alpha = 0 }
    }

    private func light(_ part: String?) {
        guard let part else {
            if saying == nil { hush() }
            return
        }
        saying?.cancel()
        saying = nil
        show(part, isPart: true)
    }

    /// Work somebody asked for that takes a moment.
    func isBusy(_ isBusy: Bool) { isBusy ? spinner.startAnimating() : spinner.stopAnimating() }

    override func accessibilityIncrement() { surface.nudge(across: -0.2, down: 0) }
    override func accessibilityDecrement() { surface.nudge(across: 0.2, down: 0) }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            var actions: [UIAccessibilityCustomAction] = []
            if onOpen != nil, !isLarge {
                actions.append(UIAccessibilityCustomAction(name: Model3DReading.openTitle) { [weak self] _ in
                    self?.onOpen?()
                    return true
                })
            }
            if surface.canPlay {
                let title = surface.isPlaying ? Model3DReading.pauseTitle : Model3DReading.playTitle
                actions.append(UIAccessibilityCustomAction(name: title) { [weak self] _ in
                    self.map { $0.surface.play(!$0.surface.isPlaying) }
                    return true
                })
            }
            return actions + surface.partNames.prefix(Self.mostSpokenParts).map { part in
                UIAccessibilityCustomAction(name: part) { [weak self] _ in
                    self?.onPart?(part)
                    return true
                }
            }
        }
        set {}
    }

    /// The parts a screen reader is offered by name: more than this is a list nobody listens to.
    private static let mostSpokenParts = 24
}

extension Model3DFrameView: UIGestureRecognizerDelegate, UIContextMenuInteractionDelegate {
    private func listen() {
        let turn = UIPanGestureRecognizer(target: self, action: #selector(turned(_:)))
        turn.maximumNumberOfTouches = 1
        let slide = UIPanGestureRecognizer(target: self, action: #selector(slid(_:)))
        slide.minimumNumberOfTouches = 2
        slide.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        pans = [turn, slide, pinch]
        if isLarge {
            turn.allowedScrollTypesMask = .continuous
            let wheel = UIPanGestureRecognizer(target: self, action: #selector(wheeled(_:)))
            wheel.allowedScrollTypesMask = .discrete
            wheel.allowedTouchTypes = []
            pans.append(wheel)
        }
        for pan in pans {
            pan.delegate = self
            addGestureRecognizer(pan)
        }
        addGestureRecognizer(PressGesture(target: self, action: #selector(pressed(_:))))
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
        addInteraction(UIContextMenuInteraction(delegate: self))
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard !isLarge, let pan = gesture as? UIPanGestureRecognizer, pan.maximumNumberOfTouches == 1 else { return true }
        let moved = pan.translation(in: self)
        let way = moved == .zero ? pan.velocity(in: self) : moved
        return abs(way.x) > abs(way.y)
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        pans.contains(gesture) && pans.contains(other)
    }

    /// The page's own drags and pinches wait until this one has said no.
    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard pans.contains(gesture), !pans.contains(other), other.view !== self else { return false }
        return other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer
    }

    private func isOver(_ gesture: UIGestureRecognizer) -> Bool {
        gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed
    }

    @objc private func turned(_ pan: UIPanGestureRecognizer) {
        if isOver(pan) { return surface.letGo() }
        let step = pan.translation(in: self)
        pan.setTranslation(.zero, in: self)
        let size = CGSize(width: step.x, height: step.y)
        if pan.modifierFlags.contains(.shift) { surface.slide(by: size) } else { surface.drag(by: size) }
    }

    @objc private func slid(_ pan: UIPanGestureRecognizer) {
        if isOver(pan) { return surface.letGo() }
        let step = pan.translation(in: self)
        pan.setTranslation(.zero, in: self)
        surface.slide(by: CGSize(width: step.x, height: step.y))
    }

    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        if isOver(pinch) { return surface.letGo() }
        surface.pinch(by: pinch.scale)
        pinch.scale = 1
    }

    @objc private func wheeled(_ pan: UIPanGestureRecognizer) {
        let step = pan.translation(in: self).y
        pan.setTranslation(.zero, in: self)
        guard step != 0 else { return }
        surface.zoom(by: exp(Double(step) / 160))
    }

    @objc private func hovered(_ hover: UIHoverGestureRecognizer) {
        switch hover.state {
        case .began, .changed: surface.hover(at: hover.location(in: surface))
        default: surface.hover(at: nil)
        }
    }

    /// A press on the picture brings the model to life, one on a part names it, and two beside the
    /// model turn it back to how it opened.
    @objc private func pressed(_ press: UITapGestureRecognizer) {
        guard surface.isLive else {
            Theme.Haptics.tap()
            return surface.wake()
        }
        if let part = surface.part(at: press.location(in: surface)) {
            onPart?(part)
            return
        }
        let now = CACurrentMediaTime()
        if now - lastEmptyTap < 0.4, surface.isMoved {
            Theme.Haptics.tap()
            surface.goHome()
        }
        lastEmptyTap = now
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? { onMenu?() }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        let shape = UIPreviewParameters()
        shape.visiblePath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius)
        shape.backgroundColor = backgroundColor
        return UITargetedPreview(view: self, parameters: shape)
    }
}
