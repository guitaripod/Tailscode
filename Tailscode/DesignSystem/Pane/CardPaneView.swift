import UIKit

/// A list whose cards are panes over a sky.
@MainActor
protocol SkyHolding: UIView {
    var sky: SkyView? { get }
}

/// The glass a card in a conversation is made of, drawn instead of sampled.
///
/// Live glass costs its blur on every frame for every pane in sight, and twenty agents on a page
/// were twenty blurs under a page that was also trying to move. Behind a conversation nothing moves
/// but the page, so a pane shows its part of the sky already frosted (`SkyFrost`), or one colour
/// where there is no sky, under a dress it shares with every card of its shape (`CardDress`). All of
/// it is pictures laid one over the other: nothing is blurred, masked or drawn as a card comes on
/// screen, and a page that scrolls only changes which part of the sky each pane is over.
@MainActor
final class CardPaneView: UIView {
    /// The colour of the card's edge and of what is laid over it.
    var tone: UIColor = Theme.Color.accent {
        didSet { if tone != oldValue { changeDress() } }
    }

    private let rail: CGFloat
    private let isDelegated: Bool
    private let ground = UIView()
    private let overlay = UIView()
    private let lamp = UIView()
    private let cap = UIView()
    private let runs = PaneRunsView()
    private let foot = UIView()
    private weak var sky: SkyView?
    private var frost: CGImage?
    private var place: CGRect = .null
    private var dress: CardDress?
    private var dressed: CGSize = .zero

    /// - Parameters:
    ///   - rail: How wide the blade down the leading side is, or zero for a card with none.
    ///   - isDelegated: Whether the card is work happening somewhere else, which some themes lay a
    ///     pattern over.
    init(rail: CGFloat = 0, isDelegated: Bool = false) {
        self.rail = rail
        self.isDelegated = isDelegated
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        for view in [ground, lamp] {
            view.layer.cornerRadius = Theme.Radius.card
            view.layer.cornerCurve = .continuous
            view.layer.masksToBounds = true
        }
        [lamp, cap, runs, foot].forEach(overlay.addSubview)
        [ground, overlay].forEach(addSubview)
        #if DEBUG
            if Self.wearsLiveGlass { wearLiveGlass() }
        #endif
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitAccessibilityContrast.self,
            UITraitDisplayScale.self, UITraitLayoutDirection.self,
        ]) { (pane: CardPaneView, _) in
            pane.changeDress()
            pane.wearGround()
            pane.settle()
        }
        wearGround()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A pane that is hidden, as a folded row's is, has nothing drawn for it until it shows.
    override var isHidden: Bool {
        didSet { if oldValue, !isHidden { setNeedsLayout() } }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        var ancestor = superview
        while let view = ancestor, !(view is SkyHolding) { ancestor = view.superview }
        sky = (ancestor as? SkyHolding)?.sky
        settle()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ground.frame = bounds
        overlay.bounds = bounds
        overlay.center = CGPoint(x: bounds.midX, y: bounds.midY)
        wearDress()
        settle()
    }

    /// Shows the part of the frosted sky the pane is over now. It is told for every pane on screen
    /// each time the page moves, so all it changes is one rectangle.
    func settle() {
        guard !isHidden else { return }
        if frost !== sky?.frost {
            frost = sky?.frost
            place = .null
            ground.layer.contents = frost
            wearGround()
        }
        guard frost != nil, let sky, sky.bounds.width > 0, sky.bounds.height > 0 else { return }
        let stands = convert(bounds, to: sky)
        guard stands != place else { return }
        place = stands
        ground.layer.contentsRect = CGRect(
            x: stands.minX / sky.bounds.width, y: stands.minY / sky.bounds.height,
            width: stands.width / sky.bounds.width, height: stands.height / sky.bounds.height)
    }

    /// What the pane is where it has no sky to show: the canvas as glass shows it. Never both, since
    /// a colour under a picture in one rounded layer costs the display a pass of its own per card.
    private func wearGround() {
        guard frost == nil else { return ground.backgroundColor = nil }
        ground.backgroundColor = GlassTone.regular(dark: traitCollection.userInterfaceStyle == .dark)
            .color(over: Theme.Color.background.resolvedColor(with: traitCollection))
    }

    private func changeDress() {
        dress = nil
        setNeedsLayout()
    }

    private func wearDress() {
        guard !isHidden, bounds.width > 0, bounds.height > 0, dress == nil || dressed != bounds.size
        else { return }
        let dress = dress
            ?? CardDress(tone: tone, rail: rail, isDelegated: isDelegated, traits: traitCollection)
        self.dress = dress
        dressed = bounds.size
        overlay.transform =
            effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        light(dress)
        if let cut = dress.cut(for: bounds.size) {
            show(cut, of: dress, on: cap, at: bounds)
            runs.isHidden = true
            foot.isHidden = true
        } else {
            layTall(dress)
        }
    }

    /// The light in the corner the blade starts from, as far as it falls and no farther.
    private func light(_ dress: CardDress) {
        lamp.isHidden = dress.projection == nil
        guard let projection = dress.projection else { return }
        let reach = hypot(bounds.width, bounds.height) * SceneryPainter.lampReach
        let lit = CGSize(width: min(bounds.width, reach), height: min(bounds.height, reach))
        lamp.frame = CGRect(origin: .zero, size: lit)
        lamp.alpha = CGFloat(projection.lamp)
        lamp.layer.contents = CardDressing.lamp(dress.tone)
        lamp.layer.contentsRect = CGRect(x: 0, y: 0, width: lit.width / reach, height: lit.height / reach)
    }

    /// A card opened onto an agent's whole run can be thousands of points tall, so its middle is one
    /// short picture as many times over as it takes.
    private func layTall(_ dress: CardDress) {
        let width = bounds.width
        let run = CardDress.Cut.runHeight
        let made = CardDress.runs(in: bounds.height)
        show(.head(width: width), of: dress, on: cap, at: CGRect(x: 0, y: 0, width: width, height: run))
        show(
            .foot(CGSize(width: width, height: made.foot)), of: dress, on: foot,
            at: CGRect(x: 0, y: bounds.height - made.foot, width: width, height: made.foot))
        foot.isHidden = false
        UIView.performWithoutAnimation {
            runs.isHidden = made.count == 0
            runs.frame = CGRect(x: 0, y: run, width: width, height: run * CGFloat(made.count))
            runs.show(
                CardDressing.picture(of: dress, cut: .run(width: width), scale: scale),
                count: made.count, size: CGSize(width: width, height: run))
        }
    }

    private func show(_ cut: CardDress.Cut, of dress: CardDress, on view: UIView, at frame: CGRect) {
        view.frame = frame
        view.layer.contents = CardDressing.picture(of: dress, cut: cut, scale: scale)
        view.layer.contentsScale = scale
        let still = CardDress.Cut.edge / CardDress.Cut.stretchedSide
        view.layer.contentsCenter =
            cut == .stretched
            ? CGRect(x: still, y: still, width: 1 - still * 2, height: 1 - still * 2)
            : CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    private var scale: CGFloat { max(1, traitCollection.displayScale) }

    #if DEBUG
        /// `TAILSCODE_LIVE_PANES=1` stands the system's own glass in the drawn glass's place, so one
        /// page photographed on a device with it and without says whether the two still match after an
        /// update of iOS.
        nonisolated static let wearsLiveGlass =
            ProcessInfo.processInfo.environment["TAILSCODE_LIVE_PANES"] != nil

        private func wearLiveGlass() {
            let glass = Theme.Glass.view()
            glass.frame = bounds
            glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            glass.layer.cornerRadius = Theme.Radius.card
            glass.layer.cornerCurve = .continuous
            glass.clipsToBounds = true
            insertSubview(glass, aboveSubview: ground)
            ground.isHidden = true
        }
    #endif
}

/// One picture laid under itself as many times as a card is tall, which the display repeats by
/// itself however tall that is.
private final class PaneRunsView: UIView {
    override class var layerClass: AnyClass { CAReplicatorLayer.self }
    private let tile = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(tile)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ picture: CGImage?, count: Int, size: CGSize) {
        guard let layer = layer as? CAReplicatorLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tile.contents = picture
        tile.frame = CGRect(origin: .zero, size: size)
        layer.instanceCount = count
        layer.instanceTransform = CATransform3DMakeTranslation(0, size.height, 0)
        CATransaction.commit()
    }
}
