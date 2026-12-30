import MidgarCore
import TailscodeCore
import UIKit

/// Everything a chat can do, hung from the face of whoever is doing it.
///
/// The panes are Liquid Glass that blooms out of the face (`FacePanelMotion`) and parts as it lands, and no two
/// kinds of verb weigh the same: the turn is a filled capsule, who answers and what it did is one large card, the three
/// things wanted most often are small panes of their own, and everything else is filed in four quiet places that each
/// say one fact. A press outside closes it, and so does anything it was opened for.
@MainActor
final class FacePanelView: UIView {
    struct Verbs {
        var turn: @MainActor (FacePanelReading.Turn) -> Void
        /// Goes to a step of the turn, or to the turn where none was picked out.
        var step: @MainActor (TurnPulse.Beat?) -> Void
        var gauge: @MainActor (FacePanelReading.Gauge.Kind) -> Void
        var find: @MainActor () -> Void
        var copy: @MainActor () -> Void
        var share: @MainActor () -> Void
        var models: @MainActor () -> [UIMenuElement]
        var catalog: @MainActor () -> Void
        var place: @MainActor (FacePanelReading.Place) -> [UIMenuElement]
    }

    /// The turn as it was last shown.
    var pulse: TurnPulse? { reading.mind.pulse }

    /// Said once the panel has begun to leave, so whoever holds it lets go.
    var onClose: (() -> Void)?

    /// The controller the panel hangs under in the window: a menu opens only from under some controller's own view. The
    /// panel rides a fresh view of the owner's each hang, for iOS 27 raises when a view one controller let go of becomes
    /// another's again.
    var owner: Owner?

    final class Owner: UIViewController {
        init(_ carrier: UIView) {
            super.init(nibName: nil, bundle: nil)
            view = carrier
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    }

    /// The face it hangs from, once a chat has taken it.
    private weak var anchor: HeaderFaceButton?
    private var verbs: Verbs?
    private var reading = FacePanelReading()
    let shade = CAGradientLayer()
    private let scroll = UIScrollView()
    let container = FaceGlass.container()
    private let shut = UIView()

    private(set) var turnPanes: [[Pane]] = []
    let mind = FaceMindCard()
    private let quick: [Pane]
    private let find: FaceQuickKey
    private let copyKey: FaceQuickKey
    private let share: FaceQuickKey
    private let places: [FacePanelReading.Place: FacePlaceKey]
    private lazy var mindPane = Pane(mind, .card(FaceMindCard.corner), interactive: false)
    private let placesPane: Pane
    private weak var under: UIControl?
    var isLeaving = false
    /// Out of its window as soon as it rests, because the chat it hung in has gone.
    var leavesForGood = false
    /// Counts the closings, so one that was turned back by a press does not hide what the press opened.
    var closings = 0
    /// Standing ready and out of sight.
    var isAway = false
    private var laidOut: (size: CGSize, insets: UIEdgeInsets) = (.zero, .zero)
    private var hungFrom = CGRect.zero
    /// The model whose own colour is in the card.
    private var washed: ModelChip?

    /// One pane of glass and what is drawn on it.
    @MainActor
    final class Pane {
        let glass: UIVisualEffectView
        let content: UIView
        let shape: FaceGlass.Shape
        private(set) var effect: UIVisualEffect?
        var rest = CGRect.zero

        init(_ content: UIView, _ shape: FaceGlass.Shape, tint: UIColor? = nil, interactive: Bool = true) {
            glass = FaceGlass.pane(shape, tint: tint, interactive: interactive)
            effect = glass.effect
            self.content = content
            self.shape = shape
            glass.contentView.addSubview(content)
        }

        /// The glass goes. Before iOS 26 it is only cleared, because making a blur again costs a frame.
        func dissolve() {
            if #available(iOS 26.0, *) { glass.effect = nil } else { glass.alpha = 0 }
        }

        func gather() {
            if #available(iOS 26.0, *) { glass.effect = effect } else { glass.alpha = 1 }
        }

        /// Puts a breath of `color` in the glass.
        func wash(_ color: UIColor?) {
            guard #available(iOS 26.0, *) else { return }
            let next = UIGlassEffect(style: .regular)
            next.tintColor = color
            effect = next
            if glass.effect != nil { glass.effect = next }
        }

        /// What is drawn on the glass is as large as the glass is, so no word stands outside it on the way.
        func stand(in frame: CGRect) {
            glass.frame = frame
            let share = min(frame.width / max(rest.width, 1), frame.height / max(rest.height, 1), 1)
            content.transform = share < 1 ? CGAffineTransform(scaleX: share, y: share) : .identity
            content.bounds = CGRect(origin: .zero, size: rest.size)
            content.center = CGPoint(x: frame.width / 2, y: frame.height / 2)
            FaceGlass.round(glass, shape, height: frame.height)
        }
    }

    /// A panel that belongs to no chat yet. One is kept standing (`ChatSpares`), hidden in the window of the chat in
    /// front and saying what that chat says, so a press only has to show it.
    init() {
        find = FaceQuickKey(title: String(localized: "Find"), spoken: String(localized: "Find"), symbol: "magnifyingglass")
        copyKey = FaceQuickKey(
            title: String(localized: "Copy"), spoken: String(localized: "Copy Last Answer"), symbol: "doc.on.doc")
        share = FaceQuickKey(
            title: String(localized: "Share"), spoken: String(localized: "Share transcript"), symbol: "square.and.arrow.up")
        quick = [find, copyKey, share].map { Pane($0, .capsule) }
        let made = Dictionary(uniqueKeysWithValues: FacePanelReading.Place.allCases.map { ($0, FacePlaceKey(title: $0.title, symbol: $0.symbol, hue: $0.hue)) })
        places = made
        placesPane = Pane(
            PlaceGrid(keys: FacePanelReading.Place.allCases.compactMap { made[$0] }), .card(PlaceGrid.corner), interactive: false)
        super.init(frame: .zero)
        maximumContentSizeCategory = .accessibilityMedium
        accessibilityViewIsModal = true
        build()
        say(reading, first: true)
    }

    /// Makes it the panel of the chat `anchor` is the face of. What it already says is not said again, and it is laid
    /// out again only when what it says or where it hangs from changed.
    func belong(to anchor: HeaderFaceButton, reading next: FacePanelReading, verbs: Verbs) {
        self.anchor = anchor
        self.verbs = verbs
        let moved = faceFrame != hungFrom
        guard next != reading || moved else { return }
        say(next)
        arrangeAgain()
    }

    /// Whose panel it is.
    func hangs(from face: HeaderFaceButton) -> Bool { anchor === face }

    private func arrangeAgain() {
        laidOut = (.zero, .zero)
        setNeedsLayout()
    }

    /// Where the face is in the panel.
    var faceFrame: CGRect { anchor?.faceFrame(in: self) ?? CGRect(x: bounds.midX, y: safeAreaInsets.top, width: 0, height: 0) }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        shade.type = .radial
        shade.opacity = 0
        layer.addSublayer(shade)
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.delaysContentTouches = false
        if #available(iOS 26.0, *) {
            for edge in [scroll.topEdgeEffect, scroll.bottomEdgeEffect, scroll.leftEdgeEffect, scroll.rightEdgeEffect] { edge.isHidden = true }
        }
        addSubview(scroll)
        scroll.addSubview(container)
        for pane in [mindPane] + quick + [placesPane] { container.contentView.addSubview(pane.glass) }

        mind.models.open { [weak self] in self?.verbs?.models() ?? [] }
        mind.models.addAction(UIAction { [weak self] _ in self?.takeCatalog() }, for: .touchUpInside)
        mind.step.addAction(
            UIAction { [weak self] _ in self.map { panel in panel.close { [beat = panel.mind.pulse.picked] in panel.verbs?.step(beat) } } },
            for: .touchUpInside)
        mind.gauges.onOpen = { [weak self] kind in self.map { panel in panel.close { panel.verbs?.gauge(kind) } } }
        let quickly: [(FaceQuickKey, KeyPath<Verbs, @MainActor () -> Void>)] = [(find, \.find), (copyKey, \.copy), (share, \.share)]
        for (key, verb) in quickly {
            key.addAction(
                UIAction { [weak self] _ in self.map { panel in panel.close { panel.verbs?[keyPath: verb]() } } }, for: .touchUpInside)
        }
        for (place, key) in places {
            key.open { [weak self] in self?.verbs?.place(place).map { $0.telling { self?.close() } } ?? [] }
        }

        let outside = PressGesture(target: self, action: #selector(pressedOutside(_:)))
        outside.cancelsTouchesInView = false
        outside.delegate = self
        scroll.addGestureRecognizer(outside)

        shut.isAccessibilityElement = true
        shut.accessibilityTraits = .button
        shut.accessibilityLabel = String(localized: "Close")
        shut.isUserInteractionEnabled = false
        addSubview(shut)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (panel: FacePanelView, _) in
            panel.paintShade()
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (panel: FacePanelView, _) in
            panel.arrangeAgain()
        }
    }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }

    /// With no party to choose from, the model's row is the catalog's own door.
    private func takeCatalog() {
        guard !reading.mind.hasParty else { return }
        close(then: verbs?.catalog)
    }

    @objc private func pressedOutside(_ press: UITapGestureRecognizer) {
        Theme.Haptics.land(strength: 0.2)
        close()
    }
}

extension FacePanelView: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let point = touch.location(in: container.contentView)
        return !allPanes.contains { $0.glass.frame.contains(point) }
    }
}

extension FacePanelView {
    /// Says what the chat is now. The turn's own row is made again only when what the chat offers there changed.
    func show(_ next: FacePanelReading) {
        guard next != reading, !isLeaving else { return }
        let turned = next.turn != reading.turn
        let remeasured = turned || (next.mind.pulse == nil) != (reading.mind.pulse == nil)
            || next.mind.gauges.isEmpty != reading.mind.gauges.isEmpty
        say(next)
        guard remeasured, window != nil else { return }
        let fresh = turned ? turnPanes.flatMap { $0 } : []
        arrange()
        fresh.forEach { $0.content.alpha = 0 }
        UIView.animate(springDuration: 0.36, bounce: 0.12) {
            self.allPanes.forEach { $0.stand(in: $0.rest) }
            fresh.forEach { $0.content.alpha = 1 }
        }
    }

    private func say(_ next: FacePanelReading, first: Bool = false) {
        let turned = first || next.turn != reading.turn
        reading = next
        mind.show(next.mind)
        if first || next.mind.model.chip != washed {
            washed = next.mind.model.chip
            mindPane.wash(washed.map { FaceGlass.breath(of: Theme.Color.modelIdentity($0)) })
        }
        copyKey.isEnabled = next.hasAnswer
        for (place, key) in places { key.say(next.facts[place]) }
        if turned { rebuildTurn() }
    }

    /// How long the turn has run, told every second it does.
    func tick(_ time: String?) {
        turnPanes.first?.first.flatMap { $0.content as? FaceTurnKey }?.say(reading.turn.first == [.stop] ? time : nil)
    }

    private func rebuildTurn() {
        turnPanes.flatMap { $0 }.forEach { $0.glass.removeFromSuperview() }
        turnPanes = reading.turn.map { row in
            row.enumerated().map { index, verb in
                let look = verb.look(leads: index == 0)
                let key = FaceTurnKey(
                    title: look.title, symbol: look.symbol, leads: index == 0, ink: look.ink, isWide: row.count == 1)
                if index > 0, verb == .regenerate { key.showGlyphAlone() }
                key.addAction(UIAction { [weak self] _ in self.map { panel in panel.close { panel.verbs?.turn(verb) } } }, for: .touchUpInside)
                return Pane(key, .capsule, tint: look.tint)
            }
        }
        for pane in turnPanes.flatMap({ $0 }) { container.contentView.addSubview(pane.glass) }
    }

    var allPanes: [Pane] { turnPanes.flatMap { $0 } + [mindPane] + quick + [placesPane] }
}

extension FacePanelView {
    override func layoutSubviews() {
        super.layoutSubviews()
        shade.frame = bounds
        scroll.frame = bounds
        shut.frame = bounds
        guard bounds.size != laidOut.size || safeAreaInsets != laidOut.insets, bounds.width > 0 else { return }
        laidOut = (bounds.size, safeAreaInsets)
        settle()
        DispatchQueue.main.async { [weak self] in self?.followFace() }
    }

    private func settle() {
        arrange()
        allPanes.forEach { $0.stand(in: $0.rest) }
        paintShade()
        hungFrom = faceFrame
    }

    /// The bar the face is in may be laid out after the panel when the window turns, and the panel goes where it went.
    private func followFace() {
        guard !isLeaving, window != nil, faceFrame != hungFrom else { return }
        settle()
    }

    /// Works out where every pane rests, without moving one.
    private func arrange() {
        let area = bounds.inset(by: safeAreaInsets).inset(by: UIEdgeInsets(top: 4, left: 0, bottom: 8, right: 0))
        let face = faceFrame
        func heights(across width: CGFloat) -> FacePanelLayout.Heights {
            let scale = min(1.5, UIFontMetrics(forTextStyle: .body).scaledValue(for: 100, compatibleWith: traitCollection) / 100)
            return FacePanelLayout.Heights(
                turn: reading.turn.map { ($0 == [.stopWork] ? 50 : 60) * scale }, mind: mind.height(across: width),
                quick: 46 * scale, places: PlaceGrid.height(scale: scale))
        }
        var tall = heights(across: FacePanelLayout.column(in: area, isShort: false))
        let isShort = FacePanelLayout.isShort(tall, face: face, in: area)
        if isShort { tall = heights(across: FacePanelLayout.column(in: area, isShort: true)) }
        let layout = FacePanelLayout(heights: tall, face: face, in: area, isShort: isShort)
        let origin = layout.frame.origin

        for (row, frame) in zip(turnPanes, layout.turn) {
            for (pane, slot) in zip(row, FaceTurnKey.slots(row.count, in: frame, circleLast: reading.endsInCircle)) {
                pane.rest = slot.offsetBy(dx: origin.x, dy: origin.y)
            }
        }
        mindPane.rest = layout.mind.offsetBy(dx: origin.x, dy: origin.y)
        let third = (layout.quick.width - 2 * FacePanelLayout.gap) / 3
        for (index, pane) in quick.enumerated() {
            pane.rest = CGRect(
                x: origin.x + layout.quick.minX + CGFloat(index) * (third + FacePanelLayout.gap), y: origin.y + layout.quick.minY,
                width: third, height: layout.quick.height)
        }
        placesPane.rest = layout.places.offsetBy(dx: origin.x, dy: origin.y)
        let whole = layout.scrolls ? origin.y + layout.content.height + bounds.maxY - area.maxY : bounds.height
        container.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, whole))
        scroll.contentSize = container.frame.size
        scroll.isScrollEnabled = layout.scrolls
    }

    /// The page goes dim and the face stays lit, so the panel reads as its own.
    private func paintShade() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let face = faceFrame
        let dim = UIColor.black.withAlphaComponent(traitCollection.userInterfaceStyle == .dark ? 0.46 : 0.2)
        let radius = max(face.width, face.height) * 1.15
        let middle = CGPoint(x: face.midX / bounds.width, y: face.midY / bounds.height)
        shade.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor, dim.cgColor]
        shade.locations = [0, 0.4, 1]
        shade.startPoint = middle
        shade.endPoint = CGPoint(x: middle.x + radius / bounds.width, y: middle.y + radius / bounds.height)
    }
}

#if DEBUG
    extension FacePanelView {
        var stagedLayers: (words: [CALayer], moving: [CALayer]) {
            (allPanes.map(\.content.layer), allPanes.map(\.glass.layer) + mind.pulse.stagedBars)
        }
    }
#endif

extension FacePanelView {
    /// A finger that never left the glass since it pressed the face: whatever it is over lights up.
    func slide(to point: CGPoint) {
        let control = control(at: point)
        if control !== under {
            leave()
            under = control
            if let key = control as? FaceKey, key.isEnabled {
                key.isHighlighted = true
                Theme.Haptics.selection()
            }
        }
        if let pulse = control as? FacePulse { pulse.slide(to: convert(point, to: pulse).x) }
    }

    /// The finger lifted: what it was over is taken, and over nothing the panel stays for a tap.
    func lift() {
        let control = under
        under = nil
        (control as? FaceKey)?.isHighlighted = false
        if let key = control as? FaceKey, key.isEnabled { key.take() }
    }

    func leave() {
        (under as? FaceKey)?.isHighlighted = false
        under = nil
    }

    private func control(at point: CGPoint) -> UIControl? {
        guard !isLeaving else { return nil }
        var view = hitTest(point, with: nil)
        while let here = view, here !== self {
            if let control = here as? UIControl { return control }
            view = here.superview
        }
        return nil
    }
}
