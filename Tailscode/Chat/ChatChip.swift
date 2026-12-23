import TailscodeCore
import UIKit

/// How far a touch target may reach past what is drawn. A chip is 30 points tall and a finger is
/// not, so the target is outset to the chat chrome's hit size rather than the chip being drawn
/// taller.
enum TouchSlop {
    static var hit: CGFloat { CGFloat(ChatChrome.chip(on: .touch).hit) }

    static func area(of bounds: CGRect, minimum: CGFloat = TouchSlop.hit) -> CGRect {
        bounds.insetBy(
            dx: -max(0, (minimum - bounds.width) / 2), dy: -max(0, (minimum - bounds.height) / 2))
    }

    static func clamped(_ point: CGPoint, in bounds: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX - 0.5),
            y: min(max(point.y, bounds.minY), bounds.maxY - 0.5))
    }
}

/// A button whose touch target is at least a finger wide however small it is drawn.
class SlopButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        TouchSlop.area(of: bounds).contains(point)
    }
}

/// One chip of the chat's facts row, drawn from `ChatChrome.factChip`: a compact capsule with a
/// small glyph, one type role, an opaque fill and a 44-point target.
///
/// The fill is the canvas with a share of the ink mixed in, never a translucent grey, so the
/// transcript passing under the row cannot print through the chip. Tone is carried on the glyph
/// alone; the words stay in the theme's ink. A control is outlined and a fact is not.
///
/// The row over Home's box is made of the same chips. There every one of them is a choice, so they
/// all wear one fill (`ChatChrome.choiceFill`), and one can hold a menu: on the press
/// (`showsMenuAsPrimaryAction`), or behind a hold beside a press of its own.
@MainActor
final class ChatChip: UIControl {
    let kind: ChatChrome.Kind
    private let fill: ChatChrome.Fill
    private let metrics = ChatChrome.factChip(on: .touch)
    private let iconView = UIImageView()
    private let badge = ActivityBadgeView(pointSize: CGFloat(ChatChrome.factChip(on: .touch).iconSize))
    private let label = UILabel()
    private let content = UIStackView()
    private var shownImage: UIImage?
    private var shownSymbol: String?
    private var shownTone: ActivityTone = .quiet
    private var shownLive: ActivityIcon?
    private var labelCeiling = NSLayoutConstraint()
    private var heldWidth = NSLayoutConstraint()
    private var iconSlot: NSLayoutConstraint?
    private(set) var needsMeasure = true

    init(kind: ChatChrome.Kind, fill: ChatChrome.Fill? = nil) {
        self.kind = kind
        self.fill = fill ?? ChatChrome.fill(kind)
        super.init(frame: .zero)
        build()
    }

    /// The choices behind the chip.
    var menu: UIMenu? {
        didSet { isContextMenuInteractionEnabled = menu != nil }
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let menu else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in menu })
    }

    /// Whether the chip says something is on that is off by default: the accent all over, which is the
    /// one thing read without stopping to look.
    var isAccented = false {
        didSet {
            guard isAccented != oldValue else { return }
            paint()
        }
    }

    /// Lets the words be cut short when the row is out of room, before anything beside them gives way.
    func yields(downTo least: CGFloat) {
        let low = UILayoutPriority(240)
        label.setContentCompressionResistancePriority(low, for: .horizontal)
        setContentCompressionResistancePriority(low, for: .horizontal)
        let floor = widthAnchor.constraint(greaterThanOrEqualToConstant: least)
        floor.priority = .defaultHigh
        floor.isActive = true
    }

    /// The most points the words may take before they are cut short.
    func limitText(toPoints width: CGFloat) {
        labelCeiling.isActive = false
        labelCeiling = label.widthAnchor.constraint(lessThanOrEqualToConstant: width)
        labelCeiling.isActive = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var text: String? {
        get { label.text }
        set {
            guard label.text != newValue else { return }
            label.text = newValue
            needsMeasure = true
        }
    }

    override var isHidden: Bool {
        didSet {
            guard oldValue, !isHidden else { return }
            needsMeasure = true
            if let waiting = waitingSymbol {
                waitingSymbol = nil
                setSymbol(waiting.name, tone: waiting.tone)
            }
            onReveal?(self)
        }
    }

    /// Told the moment the chip has something to show, which is when its row takes it in.
    var onReveal: ((ChatChip) -> Void)?
    private var ceiling: (reference: UIView, share: CGFloat)?
    /// The glyph asked for while the chip had nothing to show yet: making a symbol's picture is a
    /// cost every chip of every chat would pay at open, and most are never shown.
    private var waitingSymbol: (name: String?, tone: ActivityTone)?

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        guard superview != nil, let ceiling, isDescendant(ofAncestorOf: ceiling.reference) else { return }
        self.ceiling = nil
        limitText(toShareOf: ceiling.reference, share: ceiling.share)
    }

    /// Whether this chip and `other` hang in one tree, which a constraint between them needs.
    private func isDescendant(ofAncestorOf other: UIView) -> Bool {
        var root: UIView = self
        while let up = root.superview { root = up }
        return other.isDescendant(of: root)
    }

    /// The width this chip's words ask for with no minimum on it, which is what the row's slots
    /// record: measured from the content stack so the held width it is given cannot feed back into
    /// what it measures.
    var naturalWidth: CGFloat {
        needsMeasure = false
        let fitted = content.systemLayoutSizeFitting(
            UIView.layoutFittingCompressedSize, withHorizontalFittingPriority: .fittingSizeLevel,
            verticalFittingPriority: .fittingSizeLevel)
        return ceil(fitted.width) + CGFloat(metrics.padding) * 2
    }

    func setNeedsMeasure() { needsMeasure = true }

    /// The least this chip is wide, so it keeps the room of the widest it has been.
    func hold(_ width: CGFloat) {
        guard heldWidth.constant != width else { return }
        heldWidth.constant = width
    }

    /// Keeps the icon's room whether or not the picture in it is the widest, so a ring that gives
    /// way to a symbol, or the other way round, leaves the words where they were.
    func reserveIcon(symbols: [String], minimum: CGFloat) {
        let configuration = UIImage.SymbolConfiguration(
            pointSize: CGFloat(metrics.iconSize), weight: .semibold)
        let widest = symbols.compactMap {
            UIImage(systemName: $0, withConfiguration: configuration)?.size.width
        }.max() ?? 0
        iconSlot?.isActive = false
        iconSlot = iconView.widthAnchor.constraint(equalToConstant: ceil(max(widest, minimum)))
        iconSlot?.isActive = true
        needsMeasure = true
    }

    /// The most of `reference`'s width the words may take before they truncate, for a chip whose
    /// text is a sentence: a share of the room there is rather than a number of points, so a wide
    /// window gives it more and a narrow one less.
    func limitText(toShareOf reference: UIView, share: CGFloat) {
        guard isDescendant(ofAncestorOf: reference) else {
            ceiling = (reference, share)
            return
        }
        labelCeiling.isActive = false
        labelCeiling = label.widthAnchor.constraint(
            lessThanOrEqualTo: reference.widthAnchor, multiplier: share)
        labelCeiling.isActive = true
    }

    var textColor: UIColor {
        get { label.textColor }
        set { label.textColor = newValue }
    }

    /// An SF Symbol at the chip's icon size, its colour the tone's.
    func setSymbol(_ name: String?, tone: ActivityTone = .quiet) {
        guard !isHidden || superview != nil else {
            waitingSymbol = (name, tone)
            return
        }
        shownSymbol = name
        shownTone = tone
        shownImage = nil
        shownLive = nil
        needsMeasure = true
        badge.show(nil, spoken: nil)
        iconView.image = name.flatMap {
            UIImage(
                systemName: $0,
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: CGFloat(metrics.iconSize), weight: .semibold))
        }
        iconView.tintColor = isAccented ? Theme.Color.onAccent : Self.glyphColor(kind, tone: tone)
        iconView.isHidden = name == nil
    }

    /// A drawn glyph that carries its own colour, such as the context ring.
    func setImage(_ image: UIImage?) {
        waitingSymbol = nil
        shownImage = image
        shownSymbol = nil
        shownLive = nil
        needsMeasure = true
        badge.show(nil, spoken: nil)
        iconView.image = image
        iconView.isHidden = image == nil
    }

    /// The vocabulary's own mark for work in flight, which breathes unless the reader has asked
    /// for less movement.
    func setLive(_ icon: ActivityIcon?) {
        waitingSymbol = nil
        guard icon != shownLive else { return }
        shownLive = icon
        shownSymbol = nil
        shownImage = nil
        needsMeasure = true
        iconView.image = nil
        iconView.isHidden = true
        badge.show(icon, spoken: nil)
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.5 }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        TouchSlop.area(of: bounds).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    private func build() {
        backgroundColor = Self.fillColor(fill)
        layer.cornerCurve = .continuous
        if fill.outlined {
            layer.borderWidth = 1
            layer.borderColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor
        }

        label.font = Theme.Ramp.font(ChatChrome.factRole(on: .touch))
        label.adjustsFontForContentSizeCategory = true
        label.textColor = kind == .fact ? Theme.Color.secondaryLabel : Theme.Color.label
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(UILayoutPriority(999), for: .horizontal)

        iconView.contentMode = .center
        iconView.isHidden = true
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)

        answersPointer(cornerRadius: CGFloat(metrics.height) / 2)

        content.axis = .horizontal
        content.alignment = .center
        content.spacing = CGFloat(metrics.iconGap)
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        [iconView, badge, label].forEach(content.addArrangedSubview)
        addSubview(content)

        let height = heightAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(metrics.height))
        heldWidth = widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
        NSLayoutConstraint.activate([
            height, heldWidth,
            content.leadingAnchor.constraint(
                equalTo: leadingAnchor, constant: CGFloat(metrics.padding)),
            content.trailingAnchor.constraint(
                equalTo: trailingAnchor, constant: -CGFloat(metrics.padding)),
            content.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 3),
            content.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -3),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (chip: ChatChip, _) in
            chip.paint()
        }
    }

    private func paint() {
        backgroundColor = isAccented ? Theme.Color.accent : Self.fillColor(fill)
        if fill.outlined {
            layer.borderColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor
        }
        label.textColor = isAccented
            ? Theme.Color.onAccent : kind == .fact ? Theme.Color.secondaryLabel : Theme.Color.label
        iconView.tintColor = isAccented ? Theme.Color.onAccent : Self.glyphColor(kind, tone: shownTone)
    }

    /// The canvas with a share of the ink mixed in, resolved for whichever theme and face is
    /// showing, so it is one opaque colour.
    static func fillColor(share: Double) -> UIColor { fillColor(dark: share, light: share) }

    static func fillColor(_ fill: ChatChrome.Fill) -> UIColor {
        fillColor(dark: fill.inkShare, light: fill.inkShareOnLight)
    }

    private static func fillColor(dark: Double, light: Double) -> UIColor {
        UIColor { traits in
            let share = traits.userInterfaceStyle == .light ? light : dark
            let canvas = Theme.Color.background.resolvedColor(with: traits)
            let ink = Theme.Color.label.resolvedColor(with: traits)
            return ink.withAlphaComponent(CGFloat(share)).blended(over: canvas, traits: traits)
        }
    }

    private static func glyphColor(_ kind: ChatChrome.Kind, tone: ActivityTone) -> UIColor {
        let resolved = ChatChrome.glyphTone(kind, tone: tone)
        return resolved == .quiet ? Theme.Color.secondaryLabel : resolved.color
    }
}

/// The facts row: the model that answers and how hard, then the chips that say what else is true of
/// the conversation, in one line that scrolls sideways before it would ever wrap, hidden when it has
/// nothing to say.
///
/// The model leads and stays: it is the one of them that is pressed, slid along and swiped, none of
/// which could be told from a scroll in a chip that scrolls, and it has to be where the thumb left it.
/// What scrolls goes out of sight at its edge.
@MainActor
final class ChatFactsRow: UIView {
    /// The model and its level, once the chat has them to choose.
    var lead: ModelDialPill? {
        didSet {
            guard lead !== oldValue else { return }
            oldValue?.removeFromSuperview()
            seatLead()
            refresh()
        }
    }

    private let scroll = FactsScrollView()
    private let stack = UIStackView()
    private let chips: [ChatChip]
    private weak var bleedHost: UIView?
    private var leadConstraints: [NSLayoutConstraint] = []
    /// The most of the row the model may take before its name is cut, which leaves the next chip in sight.
    private static let leadShare: CGFloat = 0.7
    private var scrollLeading = NSLayoutConstraint()
    private var scrollTrailing = NSLayoutConstraint()
    private var slots = StatusBandSlots()

    init(chips: [ChatChip]) {
        self.chips = chips
        super.init(frame: .zero)
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceHorizontal = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.clipsToBounds = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = CGFloat(ChatChrome.factChip(on: .touch).spacing)
        stack.translatesAutoresizingMaskIntoConstraints = false
        chips.forEach {
            $0.isHidden = true
            $0.onReveal = { [weak self] chip in self?.seat(chip) }
        }
        scroll.addSubview(stack)
        addSubview(scroll)
        scrollLeading = scroll.leadingAnchor.constraint(equalTo: leadingAnchor)
        scrollTrailing = scroll.trailingAnchor.constraint(equalTo: trailingAnchor)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollLeading, scrollTrailing,
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            scroll.frameLayoutGuide.heightAnchor.constraint(
                equalTo: scroll.contentLayoutGuide.heightAnchor),
        ])
        isHidden = true
        accessibilityContainerType = .semanticGroup
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (row: ChatFactsRow, _) in row.resetSlots()
        }
    }

    /// A different type size is a different set of widths, so what was held at the old one is
    /// forgotten and every chip is measured again. A new conversation is a new view controller and
    /// so a new row, which is the other way the slots start over.
    private func resetSlots() {
        slots.reset()
        chips.forEach {
            $0.hold(0)
            $0.setNeedsMeasure()
        }
        refresh()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func seatLead() {
        leadConstraints = []
        scrollLeading.isActive = false
        guard let lead else {
            scrollLeading = scroll.leadingAnchor.constraint(equalTo: (bleedHost ?? self).leadingAnchor)
            scrollLeading.isActive = true
            return setNeedsLayout()
        }
        lead.translatesAutoresizingMaskIntoConstraints = false
        addSubview(lead)
        scrollLeading = scroll.leadingAnchor.constraint(equalTo: lead.trailingAnchor)
        leadConstraints = [
            scrollLeading,
            lead.leadingAnchor.constraint(equalTo: leadingAnchor),
            lead.centerYAnchor.constraint(equalTo: centerYAnchor),
            lead.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: Self.leadShare),
            stack.heightAnchor.constraint(greaterThanOrEqualTo: lead.heightAnchor),
        ]
        NSLayoutConstraint.activate(leadConstraints)
        setNeedsLayout()
    }

    /// Lets the chips scroll edge to edge: the scroll view takes the whole width of `host` that the
    /// model leaves, and the room between the row and each edge becomes content inset, so the first
    /// chip rests where the row starts and a scrolled chip leaves at the screen's edge rather than
    /// being cut off in the middle of the page.
    func bleed(to host: UIView) {
        bleedHost = host
        scrollTrailing.isActive = false
        if lead == nil {
            scrollLeading.isActive = false
            scrollLeading = scroll.leadingAnchor.constraint(equalTo: host.leadingAnchor)
        }
        scrollTrailing = scroll.trailingAnchor.constraint(equalTo: host.trailingAnchor)
        NSLayoutConstraint.activate([scrollLeading, scrollTrailing])
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let host = bleedHost, bounds.width > 0 else { return }
        let start = max(0, convert(CGPoint.zero, to: host).x - host.bounds.minX)
        let left = lead == nil ? start : stack.spacing
        let right = max(0, host.bounds.width - start - bounds.width)
        let inset = scroll.contentInset
        guard abs(inset.left - left) > 0.5 || abs(inset.right - right) > 0.5 else { return }
        let atStart = scroll.contentOffset.x <= -inset.left + 0.5
        scroll.contentInset = UIEdgeInsets(top: 0, left: left, bottom: 0, right: right)
        if atStart { scroll.contentOffset.x = -left }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        TouchSlop.area(of: lead == nil ? scroll.frame : bounds.union(scroll.frame)).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled,
            self.point(inside: point, with: event)
        else { return nil }
        if let lead, let hit = lead.hitTest(convert(point, to: lead), with: event) { return hit }
        let inner = scroll.frame.contains(point) ? point : TouchSlop.clamped(point, in: scroll.frame)
        return scroll.hitTest(convert(inner, to: scroll), with: event)
    }

    /// Takes a chip into the row at its place among the ones already there. A chip joins when it
    /// first has something to say and stays: most of them never do in a given conversation, and a
    /// chip that hangs in the row hidden is still views and constraints carried through every push.
    private func seat(_ chip: ChatChip) {
        guard chip.superview == nil, let place = chips.firstIndex(where: { $0 === chip }) else { return }
        let before = chips[..<place].filter { $0.superview != nil }.count
        stack.insertArrangedSubview(chip, at: before)
    }

    /// Whether there is a model to name or any chip has something to say, and so whether the row
    /// takes room at all.
    var hasContent: Bool { lead != nil || chips.contains { !$0.isHidden } }

    /// Each chip keeps the room of the widest it has been, as a minimum: the row scrolls, so a
    /// chip that grows costs the ones after it a nudge once and never a reflow of the ones before.
    private func holdWidths() {
        let row = bounds.width > 0 ? Double(bounds.width) : nil
        for (index, chip) in chips.enumerated() where !chip.isHidden && chip.needsMeasure {
            let id = String(index)
            slots.widen(id, to: Double(chip.naturalWidth), in: row)
            chip.hold(CGFloat(slots.width(of: id, in: row)))
        }
    }

    func refresh() {
        holdWidths()
        let show = hasContent
        guard isHidden == show else { return }
        isHidden = !show
    }
}

/// Chips scrolling out from under whatever leads them, over a chat's box and over Home's. Those on their
/// way out fade into that edge, and at rest nothing is drawn over them.
final class FactsScrollView: UIScrollView {
    private static let fade: CGFloat = 16
    private lazy var veil: CAGradientLayer = {
        let veil = CAGradientLayer()
        veil.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        return veil
    }()

    override func layoutSubviews() {
        super.layoutSubviews()
        let isBackward = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let past = isBackward
            ? contentSize.width + contentInset.right - bounds.width - contentOffset.x : contentOffset.x + contentInset.left
        guard past > 0.5, bounds.width > Self.fade else {
            if layer.mask != nil { layer.mask = nil }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        veil.startPoint = CGPoint(x: isBackward ? 1 : 0, y: 0.5)
        veil.endPoint = CGPoint(x: isBackward ? 0 : 1, y: 0.5)
        veil.locations = [0, NSNumber(value: Double(min(past, Self.fade) / bounds.width))]
        veil.frame = bounds.insetBy(dx: 0, dy: -20)
        if layer.mask !== veil { layer.mask = veil }
        CATransaction.commit()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        TouchSlop.area(of: bounds).contains(point)
    }
}

/// Canvas fading to clear, laid behind the facts row so transcript text that scrolls toward the
/// chips fades out before it reaches them, with solid canvas under the row itself.
@MainActor
final class FadeScrimView: UIView {
    private let gradient = CAGradientLayer()
    private let fade: CGFloat
    private let canvas: UIColor

    init(fade: CGFloat, canvas: UIColor = Theme.Color.background) {
        self.fade = fade
        self.canvas = canvas
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        layer.addSublayer(gradient)
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        paint()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: FadeScrimView, _) in view.paint()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        let share = bounds.height > 0 ? min(1, Double(fade / bounds.height)) : 0
        gradient.locations = [0, NSNumber(value: share), 1]
        CATransaction.commit()
    }

    private func paint() {
        let canvas = canvas.resolvedColor(with: traitCollection)
        gradient.colors = [
            canvas.withAlphaComponent(0).cgColor, canvas.cgColor, canvas.cgColor,
        ]
    }
}
