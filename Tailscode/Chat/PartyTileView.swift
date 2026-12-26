import TailscodeCore
import UIKit

/// One slot of the party as a tile at the head of the full list: the mark of the company that
/// makes the model, the name the slot goes by, the one other thing worth a word, and its level as
/// the five bars every level is drawn as.
///
/// A tile is one button to a finger and to a screen reader. Every touch in it lands on it
/// (`hitTest`) and what lies under the finger is read as where on the tile the press was, so
/// nothing a tile draws can swallow a tap. While the party is being arranged the same tile turns
/// its name into a field and wears a well for the model and one for the level; what a press on
/// either does is not decided here, the tile only reports.
@MainActor
final class PartyTileView: UIControl {
    /// How the lane has its tiles drawn.
    struct Pose: Equatable {
        var isArranging = false
        /// The mark beside the words, for a short screen and for a party nobody has filled yet.
        var isFlat = false
        /// Whether the chat's turn is running, the only time the slot in use breathes.
        var isBusy = false
        /// Whether this is the slot the next pick fills.
        var isFilling = false
    }

    static let radius: CGFloat = 18
    private static let pad: CGFloat = 12
    private static let markSide: CGFloat = 26
    /// The mark and the edge of a tile that only stands to be taken, which is kept as low as three
    /// short lines so the list under the party begins sooner.
    private static let standingMark: CGFloat = 22
    private static let standingPad: CGFloat = 10

    let slot: Int
    var onTake: (() -> Void)?
    var onRelease: (() -> Void)?
    var onRename: ((String?) -> Void)?
    var onStep: (() -> Void)?
    var onReplace: (() -> Void)?
    var onMove: ((Int) -> Void)?
    var onStartRename: (() -> Void)?
    var onNameFocus: ((Bool) -> Void)?
    /// The name being typed took another line, or gave one back.
    var onNameGrow: (() -> Void)?
    var onMenu: ((PartyTileView) -> UIContextMenuConfiguration?)?

    private(set) var card: PartyCard
    private(set) var pose = Pose()
    private var lastTouch: CGPoint?

    private let ring = UIView()
    private let dashes = CAShapeLayer()
    private let mark = UIImageView()
    private let number = UILabel()
    private let title = UILabel()
    private let detail = UILabel()
    private let meter = EffortMeterView()
    private let nameField = UITextView()
    private let underline = UIView()
    private let modelWell = PartyWellView()
    private let levelWell = PartyWellView()
    private let grip = UIImageView()
    private let badge = SlopButton(type: .custom)
    private let hollowMark = UIImageView()
    private let hollowWord = UILabel()

    init(slot: Int) {
        self.slot = slot
        self.card = .hollow(slot)
        super.init(frame: .zero)
        build()
        draw()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        layer.cornerRadius = Self.radius
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button

        ring.isUserInteractionEnabled = false
        ring.layer.cornerRadius = Self.radius
        ring.layer.cornerCurve = .continuous
        ring.layer.borderWidth = 2
        dashes.fillColor = nil
        dashes.lineWidth = 1.5
        dashes.lineDashPattern = [5, 4]
        layer.addSublayer(dashes)

        number.font = PartyType.font(11, .regular, mono: true)
        title.font = PartyType.font(16, .semibold)
        title.textColor = Theme.Color.label
        title.numberOfLines = 2
        detail.font = PartyType.font(12.5, .regular)
        detail.numberOfLines = 2
        mark.contentMode = .center
        meter.scale = 0.9

        nameField.font = PartyType.font(16, .semibold)
        nameField.textColor = Theme.Color.label
        nameField.backgroundColor = .clear
        nameField.isScrollEnabled = false
        nameField.textContainerInset = .zero
        nameField.textContainer.lineFragmentPadding = 0
        nameField.returnKeyType = .done
        nameField.autocorrectionType = .no
        nameField.delegate = self
        nameField.accessibilityLabel = String(localized: "Name")

        grip.image = UIImage(
            systemName: "line.3.horizontal",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        grip.tintColor = Theme.Color.tertiaryLabel
        grip.contentMode = .center

        hollowMark.image = UIImage(
            systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        hollowMark.contentMode = .center
        hollowWord.font = PartyType.font(13, .regular)
        hollowWord.numberOfLines = 2
        hollowWord.textAlignment = .center

        var close = UIButton.Configuration.plain()
        close.image = UIImage(
            systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        close.baseForegroundColor = Theme.Color.label
        close.contentInsets = .zero
        badge.configuration = close
        badge.backgroundColor = Theme.Color.groupedSurface
        badge.layer.cornerRadius = Self.badgeSide / 2
        badge.layer.borderWidth = 1
        badge.accessibilityLabel = String(localized: "Release")
        badge.addAction(UIAction { [weak self] _ in self?.onRelease?() }, for: .touchUpInside)

        for label in [number, title, detail, hollowWord] { label.adjustsFontForContentSizeCategory = true }
        nameField.adjustsFontForContentSizeCategory = true
        for view in [
            mark, number, title, detail, meter, nameField, underline, modelWell, levelWell, grip, hollowMark,
            hollowWord, ring, badge,
        ] { addSubview(view) }

        addAction(UIAction { [weak self] _ in self?.tapped() }, for: .touchUpInside)
        addInteraction(UIContextMenuInteraction(delegate: self))
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (tile: PartyTileView, _) in tile.paint()
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (tile: PartyTileView, _) in tile.draw() }
    }

    private static let badgeSide: CGFloat = 26

    /// Whether the type is so large that a name needs a second line to be read at all.
    private var isRoomy: Bool { !pose.isFlat && traitCollection.preferredContentSizeCategory.isAccessibilityCategory }

    /// Everything the tile says, from one reading. The same call redraws it after a rename, a
    /// level, a swap or a release, so a tile has no state of its own to fall out of step, and one
    /// that says what it already says draws nothing.
    @discardableResult
    func wear(_ reading: PartyCard, pose next: Pose) -> Bool {
        guard reading != card || next != pose else { return false }
        card = reading
        pose = next
        draw()
        return true
    }

    private func draw() {
        let hollow = card.isHollow
        let arranging = pose.isArranging && !hollow
        let standing = !pose.isArranging && !hollow
        mark.image = card.mark.map { BrandMarkImage.image($0, side: arranging || pose.isFlat ? Self.markSide : Self.standingMark) } ?? Self.unplaced
        number.text = "\(card.chord)"
        title.numberOfLines = isRoomy ? 2 : 1
        title.adjustsFontSizeToFitWidth = !isRoomy
        title.minimumScaleFactor = 0.85
        detail.numberOfLines = title.numberOfLines
        title.text = Self.name(of: card)
        if !nameField.isFirstResponder { nameField.text = card.title }
        let said = Self.detail(of: card, isFlat: !isRoomy)
        detail.attributedText = said
        let levels = card.takesLevels && card.note == nil
        meter.reading = Self.bars(of: card)
        modelWell.show(card.modelWord, meter: nil)
        levelWell.show(
            card.preset?.effort == .server ? String(localized: "server") : card.level ?? "",
            meter: Self.bars(of: card))
        hollowWord.text =
            pose.isArranging || pose.isFilling
            ? String(localized: "Fill slot \(card.chord)") : String(localized: "Slot \(card.chord)")

        mark.alpha = hollow ? 0 : 1
        number.alpha = standing ? 1 : 0
        title.alpha = standing ? 1 : 0
        detail.alpha = standing ? 1 : 0
        meter.alpha = standing && levels ? 1 : 0
        nameField.alpha = arranging ? 1 : 0
        nameField.isUserInteractionEnabled = arranging
        underline.alpha = arranging ? 1 : 0
        modelWell.alpha = arranging ? 1 : 0
        levelWell.alpha = arranging && card.takesLevels ? 1 : 0
        grip.alpha = arranging ? 1 : 0
        badge.alpha = arranging ? 1 : 0
        badge.isUserInteractionEnabled = arranging
        hollowMark.alpha = hollow ? 1 : 0
        hollowWord.alpha = hollow ? 1 : 0
        alpha = standing && card.isAway ? 0.5 : 1
        paint()
        applyMotion()
        describe()
        setNeedsLayout()
    }

    /// The name on the tile. A model with no name of its own goes by its short word, because the
    /// mark over it already says whose it is.
    static func name(of card: PartyCard) -> String { card.name ?? card.modelWord }

    /// The one other thing a tile has room to say: what stops a take, else what the name hides and
    /// where the work would go, else how hard the model is asked to think.
    static func detail(of card: PartyCard, isFlat: Bool = false) -> NSAttributedString? {
        guard !card.isHollow else { return nil }
        if let note = card.note { return words(note, Theme.Color.warning) }
        guard !card.isAway else { return words(card.subtitle, Theme.Color.secondaryLabel) }
        let model = card.name == nil ? nil : card.modelWord
        let parts = [model, card.machine.map { "\u{2197}\u{FE0E}\u{00A0}" + $0 }].compactMap { $0 }
        if !parts.isEmpty { return words(parts.joined(separator: isFlat ? "\u{00A0}· " : "\n"), Theme.Color.secondaryLabel) }
        if card.preset?.effort == .server, card.takesLevels {
            return words(String(localized: "server"), Theme.Color.secondaryLabel)
        }
        return card.level.map { words($0, Theme.Color.secondaryLabel) }
    }

    private static func words(_ text: String, _ color: UIColor) -> NSAttributedString {
        NSAttributedString(
            string: text, attributes: [.font: PartyType.font(12.5, .regular), .foregroundColor: color])
    }

    private static func bars(of card: PartyCard) -> EffortMeterView.Reading {
        guard case .level(let level)? = card.preset?.effort else { return .hidden }
        return EffortMeterView.Reading(
            heat: card.bars, level: level, isPower: ModelDial.isPower(level),
            isServer: card.bars == 0 && !ModelDial.isEmber(level), isEmber: ModelDial.isEmber(level))
    }

    private static let unplaced = UIImage(
        systemName: "circle.dotted", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .regular))

    private func paint() {
        let hollow = card.isHollow
        let inUse = card.isInUse && !pose.isArranging
        backgroundColor =
            hollow ? .clear : UIColor.label.withAlphaComponent(inUse ? 0.13 : 0.06)
        mark.tintColor = card.mark.map { Theme.Color.brandMark($0.mark) } ?? Theme.Color.tertiaryLabel
        number.textColor = Theme.Color.tertiaryLabel
        let lead = pose.isFilling ? Theme.Color.accent : Theme.Color.secondaryLabel
        hollowMark.tintColor = lead
        hollowWord.textColor = lead
        ring.isHidden = !(inUse && !pose.isFilling)
        ring.layer.borderColor = Theme.Color.accent.resolvedColor(with: traitCollection).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dashes.isHidden = !(hollow || pose.isFilling)
        dashes.strokeColor =
            (pose.isFilling ? Theme.Color.accent : Theme.Color.tertiaryLabel.withAlphaComponent(0.7))
            .resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
        underline.backgroundColor = Theme.Color.accent.withAlphaComponent(nameField.isFirstResponder ? 1 : 0.4)
        badge.layer.borderColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor
    }

    /// Whether the list the tile leads is on screen: one that waits for its press holds still.
    var isOnStage = false {
        didSet { if isOnStage != oldValue { applyMotion() } }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { applyMotion() }
    }

    /// The ring breathes in light alone: one that grew would leave the tile and be cut by the row.
    private func applyMotion() {
        ring.layer.setActivityMotion(isOnStage && pose.isBusy && !ring.isHidden ? .working : .still, grows: false)
    }

    override var isHighlighted: Bool {
        didSet {
            guard !pose.isArranging || card.isHollow else { return }
            alpha = isHighlighted ? 0.7 : (card.isAway && !card.isHollow ? 0.5 : 1)
        }
    }

    private func describe() {
        accessibilityLabel = card.spoken
        accessibilityTraits = card.isInUse ? [.button, .selected] : .button
        guard !card.isHollow else {
            accessibilityCustomActions = nil
            return
        }
        var actions: [UIAccessibilityCustomAction] = []
        func add(_ name: String, _ run: @escaping @MainActor () -> Void) {
            actions.append(
                UIAccessibilityCustomAction(name: name) { _ in
                    run()
                    return true
                })
        }
        add(String(localized: "Rename")) { [weak self] in self?.onStartRename?() }
        if card.takesLevels { add(String(localized: "Change level")) { [weak self] in self?.onStep?() } }
        add(String(localized: "Replace…")) { [weak self] in self?.onReplace?() }
        if slot > 0 { add(String(localized: "Move earlier")) { [weak self] in self?.onMove?(-1) } }
        if slot < ModelParty.size - 1 {
            add(String(localized: "Move later")) { [weak self] in self?.onMove?(1) }
        }
        add(String(localized: "Release")) { [weak self] in self?.onRelease?() }
        accessibilityCustomActions = actions
    }
}

extension PartyTileView {
    private struct Plan {
        var mark = CGRect.zero
        var number = CGRect.zero
        var title = CGRect.zero
        var detail = CGRect.zero
        var meter = CGRect.zero
        var name = CGRect.zero
        var model = CGRect.zero
        var level = CGRect.zero
        var grip = CGRect.zero
        var height: CGFloat = 0
    }

    /// How tall the tile comes out at a width.
    func height(at width: CGFloat) -> CGFloat {
        if card.isHollow {
            let word = hollowWord.sizeThatFits(CGSize(width: width - 2 * Self.pad, height: .greatestFiniteMagnitude))
            return pose.isFlat ? max(44, ceil(word.height) + 2 * Self.pad) : ceil(word.height) + 52
        }
        return plan(width: width, height: 0).height
    }

    private func plan(width: CGFloat, height: CGFloat) -> Plan {
        if pose.isArranging { return arranged(width: width) }
        return pose.isFlat ? flat(width: width, height: height) : standing(width: width, height: height)
    }

    private func fit(_ label: UILabel, _ width: CGFloat) -> CGSize {
        let size = label.sizeThatFits(CGSize(width: max(0, width), height: .greatestFiniteMagnitude))
        return CGSize(width: min(ceil(size.width), max(0, width)), height: ceil(size.height))
    }

    /// The mark, the level and the slot's number on one line and the words right under it, so the
    /// names of a row of tiles stand on one line and each has the tile's whole width for its own.
    private func standing(width: CGFloat, height: CGFloat) -> Plan {
        let pad = Self.standingPad, side = Self.standingMark
        let inner = width - 2 * pad
        var plan = Plan()
        let tag = fit(number, inner)
        let bars = meter.alpha > 0 ? meter.intrinsicContentSize : .zero
        let name = fit(title, inner)
        let word = detail.attributedText == nil ? .zero : fit(detail, inner)
        let words = name.height + (word.height > 0 ? 1 + word.height : 0)
        let head = max(side, tag.height)
        plan.height = max(height, pad + head + 5 + words + pad - 1)
        plan.mark = CGRect(x: pad, y: pad + (head - side) / 2, width: side, height: side)
        plan.number = CGRect(
            x: width - pad - tag.width, y: pad + (head - tag.height) / 2, width: tag.width, height: tag.height)
        plan.meter = CGRect(
            x: plan.number.minX - 7 - bars.width, y: pad + (head - bars.height) / 2, width: bars.width, height: bars.height)
        plan.title = CGRect(x: pad, y: pad + head + 5, width: inner, height: name.height)
        plan.detail = CGRect(x: pad, y: plan.title.maxY + 1, width: word.width, height: word.height)
        return plan
    }

    /// The mark beside the words.
    private func flat(width: CGFloat, height: CGFloat) -> Plan {
        let left = Self.pad + Self.markSide + 10
        let inner = width - left - Self.pad
        var plan = Plan()
        let tag = fit(number, inner)
        let bars = meter.alpha > 0 ? meter.intrinsicContentSize : .zero
        let name = fit(title, inner - tag.width - 6)
        let word = detail.attributedText == nil ? .zero : fit(detail, inner - (bars.width > 0 ? bars.width + 6 : 0))
        let words = name.height + (word.height > 0 ? 1 + word.height : 0)
        plan.height = max(height, words + 18)
        let top = (plan.height - words) / 2
        plan.mark = CGRect(
            x: Self.pad, y: (plan.height - Self.markSide) / 2, width: Self.markSide, height: Self.markSide)
        plan.number = CGRect(x: width - Self.pad - tag.width, y: top + 2, width: tag.width, height: tag.height)
        plan.title = CGRect(x: left, y: top, width: name.width, height: name.height)
        plan.detail = CGRect(x: left, y: top + words - word.height, width: word.width, height: word.height)
        plan.meter = CGRect(
            x: width - Self.pad - bars.width, y: top + words - bars.height - 1, width: bars.width, height: bars.height)
        return plan
    }

    /// The name as a field, the model and the level as a well each, and a grip to carry it by.
    private func arranged(width: CGFloat) -> Plan {
        let inner = width - 2 * Self.pad
        var plan = Plan()
        plan.mark = CGRect(x: Self.pad + 10, y: Self.pad, width: Self.markSide, height: Self.markSide)
        plan.grip = CGRect(x: width - Self.pad - 20, y: Self.pad + 2, width: 20, height: 20)
        let name = nameField.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
        plan.name = CGRect(x: Self.pad, y: plan.mark.maxY + 8, width: inner, height: ceil(name.height))
        let well = PartyWellView.height
        plan.model = CGRect(x: Self.pad - 4, y: plan.name.maxY + 9, width: inner + 8, height: well)
        plan.level = CGRect(x: Self.pad - 4, y: plan.model.maxY + 5, width: inner + 8, height: well)
        plan.height = (card.takesLevels ? plan.level.maxY : plan.model.maxY) + Self.pad - 4
        return plan
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ring.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dashes.frame = bounds
        dashes.path =
            UIBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), cornerRadius: Self.radius - 0.75).cgPath
        CATransaction.commit()
        badge.bounds = CGRect(x: 0, y: 0, width: Self.badgeSide, height: Self.badgeSide)
        badge.center = CGPoint(x: 6, y: 6)
        guard !card.isHollow else { return layHollow() }
        let plan = self.plan(width: bounds.width, height: bounds.height)
        mark.frame = plan.mark
        if pose.isArranging {
            nameField.frame = plan.name
            underline.frame = CGRect(x: plan.name.minX, y: plan.name.maxY + 1, width: plan.name.width, height: 1)
            modelWell.frame = plan.model
            levelWell.frame = plan.level
            grip.frame = plan.grip
        } else {
            number.frame = plan.number
            title.frame = plan.title
            detail.frame = plan.detail
            meter.frame = plan.meter
        }
    }

    private func layHollow() {
        let word = hollowWord.sizeThatFits(
            CGSize(width: bounds.width - 2 * Self.pad, height: .greatestFiniteMagnitude))
        guard pose.isFlat else {
            let tall = 24 + 6 + word.height
            let top = (bounds.height - tall) / 2
            hollowMark.frame = CGRect(x: bounds.midX - 12, y: top, width: 24, height: 24)
            hollowWord.frame = CGRect(x: Self.pad, y: top + 30, width: bounds.width - 2 * Self.pad, height: word.height)
            return
        }
        let wide = 18 + 6 + word.width
        let left = max(Self.pad, (bounds.width - wide) / 2)
        hollowMark.frame = CGRect(x: left, y: bounds.midY - 12, width: 18, height: 24)
        hollowWord.frame = CGRect(
            x: left + 24, y: bounds.midY - word.height / 2, width: min(word.width, bounds.width - left - 24 - Self.pad),
            height: word.height)
    }
}

extension PartyTileView {
    var isNameFocused: Bool { nameField.isFirstResponder }

    func focusName() {
        guard !card.isHollow, pose.isArranging else { return }
        nameField.becomeFirstResponder()
        nameField.selectAll(nil)
    }

    func endNaming() { nameField.resignFirstResponder() }

    /// The strip along the top a finger carries the tile by while the party is being arranged.
    var handle: CGRect { CGRect(x: 0, y: 0, width: bounds.width, height: Self.pad + Self.markSide + 6) }

    /// Where the last press lifted, because a tile is one control and the press says which part of
    /// it was meant: while arranging the two wells are buttons, everywhere else the tile is taken.
    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        lastTouch = touch?.location(in: self)
        super.endTracking(touch, with: event)
    }

    private func tapped() {
        defer { lastTouch = nil }
        if nameField.isFirstResponder {
            nameField.resignFirstResponder()
            return
        }
        guard pose.isArranging, !card.isHollow else {
            onTake?()
            return
        }
        guard let lastTouch else { return }
        if card.takesLevels, levelWell.frame.insetBy(dx: -4, dy: -2).contains(lastTouch) {
            onStep?()
        } else if modelWell.frame.insetBy(dx: -4, dy: -3).contains(lastTouch) {
            onReplace?()
        }
    }

    /// A press the way `endTracking` reports it: where on the tile it lifted, or nowhere.
    func press(at point: CGPoint?) {
        lastTouch = point
        sendActions(for: .touchUpInside)
    }

    /// The middles of the two wells, in the tile's own space.
    var modelWellCenter: CGPoint { CGPoint(x: modelWell.frame.midX, y: modelWell.frame.midY) }
    var levelWellCenter: CGPoint { CGPoint(x: levelWell.frame.midX, y: levelWell.frame.midY) }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event)
            || (badge.isUserInteractionEnabled && badge.point(inside: convert(point, to: badge), with: event))
    }

    /// Every touch inside a tile lands on the tile, except on the two things in it that are
    /// controls of their own: the name field and the release badge.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        let own: [UIView] = [badge, nameField]
        return own.first { hit === $0 || hit.isDescendant(of: $0) } ?? self
    }

    /// The tile picked up: a little larger, tilted, and a shadow under it, carried by the finger.
    func lift(by translation: CGPoint) {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 8)
        layer.shadowRadius = 14
        layer.shadowOpacity = 0.35
        backgroundColor = Theme.Color.secondaryBackground
        transform = CGAffineTransform(translationX: translation.x, y: translation.y)
            .rotated(by: -1.5 * .pi / 180).scaledBy(x: 1.04, y: 1.04)
    }

    func settle() {
        transform = .identity
        layer.shadowOpacity = 0
        paint()
    }

    /// The tile as a hold lifts it, cut to its own corners.
    var previewTarget: UITargetedPreview {
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = Theme.Color.secondaryBackground
        parameters.visiblePath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.radius)
        return UITargetedPreview(view: self, parameters: parameters)
    }

    func setTargeted(_ targeted: Bool) {
        layer.borderWidth = targeted ? 2 : 0
        layer.borderColor = Theme.Color.accent.resolvedColor(with: traitCollection).cgColor
    }
}

extension PartyTileView: UITextViewDelegate {
    func textViewDidBeginEditing(_ textView: UITextView) {
        paint()
        onNameFocus?(true)
    }

    func textViewDidChange(_ textView: UITextView) { onNameGrow?() }

    func textView(
        _ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String
    ) -> Bool {
        if text == "\n" {
            textView.resignFirstResponder()
            return false
        }
        let current = textView.text ?? ""
        guard let span = Range(range, in: current) else { return true }
        return current.replacingCharacters(in: span, with: text).count <= ModelParty.nameLimit
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        let entered = ModelParty.normalized(textView.text)
        let unchanged = entered == card.name || (card.name == nil && entered == card.title)
        textView.text = card.title
        paint()
        onNameFocus?(false)
        guard !unchanged else { return }
        onRename?(entered)
    }
}

extension PartyTileView {
    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !card.isHollow, !nameField.isFirstResponder else { return nil }
        return onMenu?(self)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        previewTarget
    }
}

/// One line of a tile that a press changes: the model behind a slot, or the level it is asked at.
@MainActor
final class PartyWellView: UIView {
    static var height: CGFloat { max(28, ceil(PartyType.font(12.5, .medium).lineHeight) + 12) }

    private let label = UILabel()
    private let meter = EffortMeterView()
    private let chevron = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = 9
        layer.cornerCurve = .continuous
        backgroundColor = Theme.Color.accent.withAlphaComponent(0.14)
        label.font = PartyType.font(12.5, .medium)
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        label.textColor = Theme.Color.accent
        chevron.image = UIImage(
            systemName: "chevron.up.chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold))
        chevron.tintColor = Theme.Color.accent
        chevron.contentMode = .center
        meter.scale = 0.8
        [label, meter, chevron].forEach(addSubview)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The words, and the bars in the chevron's place for a level.
    func show(_ words: String, meter reading: EffortMeterView.Reading?) {
        label.text = words
        meter.isHidden = reading == nil
        chevron.isHidden = reading != nil
        if let reading { meter.reading = reading }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let tail = meter.isHidden ? CGSize(width: 12, height: 16) : meter.intrinsicContentSize
        let end = CGRect(
            x: bounds.width - 9 - tail.width, y: (bounds.height - tail.height) / 2, width: tail.width, height: tail.height)
        meter.frame = end
        chevron.frame = end
        label.frame = CGRect(x: 9, y: 0, width: max(0, end.minX - 9 - 5), height: bounds.height)
    }
}
