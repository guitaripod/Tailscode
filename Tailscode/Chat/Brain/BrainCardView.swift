import MidgarCore
import TailscodeCore
import UIKit

/// A turn collapsed: one card whose picture is the head itself, lit where the turn worked, and
/// whose words are what the turn came to, in the reader's terms. The whole card is one button;
/// Replay and Rows, and the zone chips that open the brain already diving into a zone, are small
/// buttons on it that do not open it.
///
/// A running turn's card keeps the settled card's size and says what is happening now: the verdict
/// with its glyph, the counts ticking, the step in flight and the last line it printed, or the note
/// the agent has just written. When the turn ends the card settles in one 400 ms move, driven by
/// `NeuralCardSettle`, and a card that settles out of sight is simply settled when it arrives.
@MainActor
final class BrainCardView: UIView {
    var onOpen: (() -> Void)?
    var onReplay: (() -> Void)?
    var onRows: (() -> Void)?
    var onShare: (() -> Void)?
    var onGoToAnswer: (() -> Void)?
    var onGoToAsk: (() -> Void)?
    var onCopy: ((String) -> Void)?
    var onDive: ((NeuralZone) -> Void)?
    var onPrefetch: (() -> Void)?

    /// The press and the pointer, which lift the card's lights and take its hairline to its tone.
    private(set) var isHovered = false {
        didSet { applyEmphasis() }
    }
    private var isPressed = false {
        didSet { applyEmphasis() }
    }

    let surface = UIView()
    let edge = CAShapeLayer()
    let moveEdge = CAShapeLayer()
    let textGroup = BrainCardPassThrough()
    let press = UIControl()
    let picture = BrainCardPicture()
    let headline = UILabel()
    let clauses = UILabel()
    let liveHeadline = UILabel()
    let liveCounts = UILabel()
    /// The counts whole, kept beside the label so a cut to the room a long verdict leaves can be
    /// re-fit wider when the verdict shortens or the card grows.
    var liveCountSource: String?
    let nowLabel = UILabel()
    let nowTrailing = UILabel()
    let quoteLabel = UILabel()
    let third = UILabel()
    let wordmark = UILabel()
    var wordmarkShown: Bool { !wordmark.isHidden }
    let chipHost = BrainCardPassThrough()
    var chips: [BrainZoneChip] = []
    let replay = CardButton()
    let rows = CardButton()
    let open = CardButton()

    var model: NeuralBrainModel?
    var row: BrainRow?
    var card: NeuralBrainCard?
    var metrics: NeuralStageMetrics?
    var memory: BrainLiveMemory?
    var ink: BrainInk?
    var drawnSignature = ""
    var layoutMemo: (key: String, layout: Layout)?
    var settleLink: CADisplayLink?
    var quoteRelease: DispatchWorkItem?
    var lastLayout: Layout?
    var settle = NeuralCardSettle.settled

    /// What a card drew, for the debug log and the checks.
    var drawn = (headline: "", chips: [String](), third: "", live: false)

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self]) { (view: BrainCardView, _) in view.traitsChanged() }
        surface.layer.cornerRadius = 12
        surface.layer.cornerCurve = .continuous
        surface.layer.borderWidth = 1
        surface.layer.masksToBounds = true
        surface.isUserInteractionEnabled = false
        addSubview(surface)
        edge.lineWidth = 3
        edge.fillColor = nil
        surface.layer.addSublayer(edge)

        moveEdge.lineWidth = 3
        moveEdge.fillColor = nil
        moveEdge.isHidden = true
        layer.addSublayer(moveEdge)
        press.addTarget(self, action: #selector(pressed), for: .touchUpInside)
        press.addTarget(self, action: #selector(touchDown), for: .touchDown)
        press.addTarget(self, action: #selector(touchUp), for: [.touchUpOutside, .touchCancel, .touchUpInside])
        press.accessibilityTraits = .button
        addSubview(press)
        addSubview(picture)
        textGroup.isUserInteractionEnabled = true
        addSubview(textGroup)
        for label in [headline, clauses, liveHeadline, liveCounts, nowLabel, nowTrailing, quoteLabel, third] {
            label.isUserInteractionEnabled = false
            label.adjustsFontForContentSizeCategory = true
            label.lineBreakMode = .byTruncatingTail
            label.numberOfLines = 1
            textGroup.addSubview(label)
        }
        nowTrailing.textAlignment = .right
        wordmark.isUserInteractionEnabled = false
        wordmark.lineBreakMode = .byClipping
        textGroup.addSubview(wordmark)
        chipHost.clipsToBounds = true
        textGroup.addSubview(chipHost)
        for button in [replay, rows, open] { textGroup.addSubview(button) }
        replay.onTap = { [weak self] in
            Theme.Haptics.tap()
            self?.onReplay?()
        }
        rows.onTap = { [weak self] in
            Theme.Haptics.selection()
            self?.onRows?()
        }
        open.onTap = { [weak self] in
            Theme.Haptics.selection()
            self?.onOpen?()
        }
        isAccessibilityElement = false
        installPointer()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        MainActor.assumeIsolated {
            settleLink?.invalidate()
            BrainLiveClock.shared.unregister(self)
        }
    }

    private func installPointer() {
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
        press.addGestureRecognizer(hover)
        press.addInteraction(UIPointerInteraction(delegate: self))
        press.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    @objc func hovered(_ gesture: UIHoverGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            if !isHovered { onPrefetch?() }
            isHovered = true
        default: isHovered = false
        }
    }

    @objc private func touchDown() {
        isPressed = true
        onPrefetch?()
        settlePress(down: true)
    }

    @objc private func touchUp() {
        isPressed = false
        settlePress(down: false)
    }

    /// The card gives under the finger and springs back as it lifts, so the press is answered
    /// before the move has drawn a frame.
    private func settlePress(down: Bool) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let target = down ? CATransform3DMakeScale(Self.pressScale, Self.pressScale, 1) : CATransform3DIdentity
        let spring = CASpringAnimation(keyPath: "sublayerTransform")
        spring.preferredFrameRateRange = MidgarFrameRate.motion.range()
        spring.fromValue = NSValue(caTransform3D: layer.presentation()?.sublayerTransform ?? layer.sublayerTransform)
        spring.toValue = NSValue(caTransform3D: target)
        spring.mass = 1
        spring.stiffness = down ? 520 : 300
        spring.damping = down ? 46 : 17
        spring.duration = spring.settlingDuration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.sublayerTransform = target
        CATransaction.commit()
        layer.add(spring, forKey: "press")
    }

    /// How far the card gives under a finger.
    static let pressScale: CGFloat = 0.975

    #if DEBUG
        /// A finger on the card and off it again, for a walk that cannot touch the screen.
        func walkPress(down: Bool) {
            if down { touchDown() } else { touchUp() }
        }
    #endif

    @objc private func pressed() {
        Theme.Haptics.selection()
        onOpen?()
    }

    func applyEmphasis() {
        let lit = isHovered || isPressed
        picture.setHovered(lit)
        guard let card else { return }
        let tone = BrainCanvas.tone(card.edgeTone).resolvedColor(with: traitCollection)
        surface.layer.borderColor =
            (lit ? tone.wash(0.7) : Theme.Color.separator).resolvedColor(with: traitCollection).cgColor
    }

    var density: ChatDensity { metrics?.density ?? .comfortable }
    var isCompact: Bool { density == .compact }

    /// Whether this is a phone's narrow card, whose buttons are icons in the first line's end.
    var isTucked: Bool { metrics.map { $0.isPhone && $0.card.layout == .narrow } ?? false }

    /// Draws the card for a turn at a row width. Nothing is rebuilt when nothing the card says
    /// changed.
    func configure(
        model newModel: NeuralBrainModel, row newRow: BrainRow, memory newMemory: BrainLiveMemory,
        metrics newMetrics: NeuralStageMetrics, store: BrainStore? = nil, now: Date = BrainDebug.now
    ) {
        model = newModel
        row = newRow
        memory = newMemory
        let changedWidth = metrics?.width != newMetrics.width || metrics?.density != newMetrics.density
        metrics = newMetrics
        let made =
            store?.card(for: newModel.turn.id, now: now) { Self.inShort(newModel, now: now) }
            ?? Self.inShort(newModel, now: now)
        card = made
        let palette = BrainPalette.palette(for: traitCollection)
        if ink == nil || ink?.palette != palette || ink?.face != newModel.face {
            ink = BrainInk(palette: palette, face: newModel.face)
        }
        if changedWidth { lastLayout = nil }
        rebuild(now: now)
        requestPictures()
        registerClock()
        setNeedsLayout()
    }

    /// The time moved, or the model did: the words that depend on either are written again.
    func refresh(model newModel: NeuralBrainModel, now: Date = BrainDebug.now) {
        guard row != nil, metrics != nil else { return }
        let before = card?.edge
        model = newModel
        card = Self.inShort(newModel, now: now)
        if let before, before != .waiting, card?.edge == .waiting, window != nil { Theme.Haptics.needsYou() }
        rebuild(now: now)
        registerClock()
    }

    /// The card as the turn stands, saying it in short where the desk holds that.
    private static func inShort(_ model: NeuralBrainModel, now: Date) -> NeuralBrainCard {
        model.brainCard(now: now).telling(NeuralGistDesk.shared.line(for: model.turn.id))
    }

    var isLive: Bool { card?.live != nil }

    private func registerClock() {
        if isLive, window != nil {
            BrainLiveClock.shared.register(self) { [weak self] in self?.clockTick() }
        } else {
            BrainLiveClock.shared.unregister(self)
        }
    }

    func clockTick() {
        guard let model, isLive, isDrawn else { return }
        refresh(model: model, now: BrainDebug.now)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        registerClock()
        if window == nil {
            settleLink?.invalidate()
            settleLink = nil
        } else {
            requestPictures()
        }
    }

    private func traitsChanged() {
        drawnSignature = ""
        restPicture = nil
        livePictures = nil
        lastLayout = nil
        ink = nil
        if let model, let row, let memory, let metrics {
            configure(model: model, row: row, memory: memory, metrics: metrics)
        }
    }

    /// The settle move, from `NeuralCardSettle`, applied to the card's two sets of words, the
    /// picture and the edge.
    func apply(settle value: NeuralCardSettle) {
        settle = value
        liveHeadline.alpha = CGFloat(value.liveHeadlineAlpha)
        liveCounts.alpha = CGFloat(value.liveHeadlineAlpha)
        liveHeadline.transform = CGAffineTransform(translationX: 0, y: CGFloat(value.liveHeadlineOffsetY))
        liveCounts.transform = liveHeadline.transform
        headline.alpha = CGFloat(value.settledHeadlineAlpha)
        clauses.alpha = CGFloat(value.settledHeadlineAlpha)
        headline.transform = CGAffineTransform(translationX: 0, y: CGFloat(value.settledHeadlineOffsetY))
        clauses.transform = headline.transform
        for label in [nowLabel, nowTrailing, quoteLabel] { label.alpha = CGFloat(value.nowLineAlpha) }
        third.alpha = CGFloat(value.firstWordsAlpha)
        picture.setLiveShare(CGFloat(1 - value.lights))
        edge.removeAnimation(forKey: "pulse")
    }

    var wideHeadline = NSMutableAttributedString()
    var narrowMain = NSAttributedString()

    var quoteSource: (speaker: String, words: String, told: Bool?)?

    var restPicture: PictureKey?
    var livePictures: (floor: PictureKey, peak: PictureKey)?

    var hapticSettle: TimeInterval?

    var moveOffsetX: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutTexts(animated: false)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: requiredHeight(width: size.width))
    }
}

extension BrainCardView: UIPointerInteractionDelegate {
    func pointerInteraction(
        _ interaction: UIPointerInteraction, styleFor region: UIPointerRegion
    ) -> UIPointerStyle? {
        guard let view = interaction.view else { return nil }
        let preview = UITargetedPreview(view: view)
        return UIPointerStyle(effect: .hover(preview, preferredTintMode: .none, prefersShadow: false, prefersScaledContent: false))
    }
}

extension BrainCardView: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self, let model = self.model else { return nil }
            return UIMenu(children: self.menuSections(model))
        }
    }

    /// The card's menu, in its groups: the turn itself, where it can be read from, the turn's own
    /// words, and sharing it. Replay, Share and the answer are a settled turn's; a running one
    /// offers where it is waiting and what it is doing so far.
    private func menuSections(_ model: NeuralBrainModel) -> [UIMenuElement] {
        let settled = model.turn.outcome != .running
        var turn: [UIMenuElement] = [
            UIAction(title: Localized.text("Open Ironwit"), image: UIImage(systemName: "brain.head.profile")) {
                [weak self] _ in
                self?.onOpen?()
            }
        ]
        if settled {
            turn.append(
                UIAction(title: NeuralReading.replayLabel, image: UIImage(systemName: "play.circle")) {
                    [weak self] _ in
                    self?.onReplay?()
                })
        }
        turn.append(
            UIAction(
                title: NeuralReading.rowsLabel, image: UIImage(systemName: "list.bullet"),
                state: row?.showsRows == true ? .on : .off
            ) { [weak self] _ in
                self?.onRows?()
            })
        var sections = [UIMenu(title: "", options: .displayInline, children: turn)]
        var go: [UIMenuElement] = []
        if settled {
            go.append(
                UIAction(title: Localized.text("Go to the answer"), image: UIImage(systemName: "text.bubble")) {
                    [weak self] _ in
                    self?.onGoToAnswer?()
                })
        }
        if model.pendingAskID != nil {
            go.append(
                UIAction(
                    title: Localized.text("Go to what it is waiting for"),
                    image: UIImage(systemName: "hand.raised")
                ) { [weak self] _ in
                    self?.onGoToAsk?()
                })
        }
        if !go.isEmpty { sections.append(UIMenu(title: "", options: .displayInline, children: go)) }
        var copy: [UIMenuElement] = [
            UIAction(title: Localized.text("Copy the turn in short"), image: UIImage(systemName: "text.quote")) {
                [weak self] _ in
                self?.onCopy?(NeuralTurnCopy.inShort(of: self?.card ?? model.brainCard(now: BrainDebug.now)))
            }
        ]
        if !model.turn.steps.isEmpty {
            copy.append(
                UIAction(title: Localized.text("Copy the steps"), image: UIImage(systemName: "list.bullet.rectangle")) {
                    [weak self] _ in
                    self?.onCopy?(NeuralTurnCopy.steps(of: model.turn))
                })
        }
        sections.append(UIMenu(title: "", options: .displayInline, children: copy))
        if settled {
            sections.append(
                UIMenu(
                    title: "", options: .displayInline,
                    children: [
                        UIAction(
                            title: Localized.text("Share this turn"),
                            image: UIImage(systemName: "square.and.arrow.up")
                        ) { [weak self] _ in
                            self?.onShare?()
                        }
                    ]))
        }
        return sections
    }
}

/// A holder of the card's words, buttons and chips, laid over the whole card so they travel with the
/// head: a touch on a button or a chip is that control's, and anywhere else falls through to the
/// press under it, which opens the brain.
final class BrainCardPassThrough: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
