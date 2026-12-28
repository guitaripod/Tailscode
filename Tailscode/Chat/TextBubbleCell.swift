import MidgarCore
import TailscodeCore
import UIKit

final class TextBubbleCell: UICollectionViewCell {
    static let reuseID = "TextBubbleCell"
    weak var linkDelegate: TextBubbleCellDelegate?

    let bubble = BubbleView()
    let textView = MeasuredTextView()
    /// Where a hold on the Clean mark opens its menu from: an empty button over the glyph.
    let markAnchor = UIButton(type: .custom)
    private weak var markHoldGesture: UILongPressGestureRecognizer?
    private weak var markTapGesture: UITapGestureRecognizer?
    private var markHoldTouchesMark = false
    private var markTapTouchesMark = false
    var measuresItself = false
    var leadingPin: NSLayoutConstraint!
    var trailingPin: NSLayoutConstraint!
    private var textInsetLeading: NSLayoutConstraint!
    private var textInsetTrailing: NSLayoutConstraint!
    var maxWidth: NSLayoutConstraint!
    var timestampLeading: NSLayoutConstraint?
    var timestampTrailing: NSLayoutConstraint?
    private var bubbleTop: NSLayoutConstraint!
    private var textTop: NSLayoutConstraint!
    private var textBottom: NSLayoutConstraint!
    private var heightPin: NSLayoutConstraint!
    private var placesItsWords = false
    var cascadeBase: (revision: Int, reasoning: Bool, text: NSAttributedString)?
    /// Whether the text view already wears the answer's font, ink and link style. Each of those is
    /// an edit to the whole text storage and a re-layout of the words in it, and a live answer is
    /// configured on every arrival, so a reconfigure of the same kind of row leaves them be.
    var wearsAnswerStyle = false
    private var fit: CGSize?
    /// What a prompt's size depends on besides its cell's width, set while a prompt is drawn.
    var promptFitKey: PromptFit?

    /// A prompt bubble hugs its words, so Auto Layout measures it, which lays the words out twice
    /// and cost twelve to seventeen milliseconds for a long prompt every time it scrolled into
    /// view. The bubble is the same size for the same words, type and width, so it is remembered;
    /// the air above it belongs to the row's place in the list, not to its words, and is added to
    /// the remembered bubble each time it is answered.
    struct PromptFit: Hashable {
        let text: String
        let fold: String?
        let font: UIFont?
        let padding: CGFloat
        var width: CGFloat
    }

    private static var promptBubbles: [PromptFit: CGSize] = [:]
    private static let promptFitCapacity = 512

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubble.plateRadius = Theme.Radius.bubble
        bubble.translatesAutoresizingMaskIntoConstraints = false
        textView.isEditable = false
        textView.isScrollEnabled = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.textContainer.heightTracksTextView = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.adjustsFontForContentSizeCategory = true
        textView.delegate = self
        installMarkTap()
        textView.keptHold = markHoldGesture
        textView.yieldsHoldToMenu = true
        contentView.addSubview(bubble)
        bubble.addSubview(textView)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (cell: TextBubbleCell, _) in
            cell.contentChanged()
        }

        leadingPin = bubble.leadingAnchor.constraint(
            equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l)
        trailingPin = bubble.trailingAnchor.constraint(
            equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l)
        textInsetLeading = textView.leadingAnchor.constraint(
            equalTo: bubble.leadingAnchor, constant: Theme.Spacing.m)
        textInsetTrailing = textView.trailingAnchor.constraint(
            equalTo: bubble.trailingAnchor, constant: -Theme.Spacing.m)
        maxWidth = bubble.widthAnchor.constraint(
            lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.82)
        bubbleTop = bubble.topAnchor.constraint(equalTo: contentView.topAnchor)
        textTop = textView.topAnchor.constraint(equalTo: bubble.topAnchor)
        textBottom = textView.bottomAnchor.constraint(equalTo: bubble.bottomAnchor)
        heightPin = bubble.heightAnchor.constraint(equalToConstant: 0)
        heightPin.priority = .defaultHigh

        NSLayoutConstraint.activate([
            bubbleTop,
            bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            maxWidth,
            bubble.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor),
            bubble.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),
            textInsetLeading,
            textInsetTrailing,
            textTop,
            textBottom,
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { bubble.showsPress(isHighlighted) }
    }

    var gapAbove: CGFloat = 0 {
        didSet {
            guard gapAbove != oldValue else { return }
            bubbleTop.constant = gapAbove
            contentChanged()
        }
    }

    /// The air inside the bubble above and below its words. Only a prompt has a plate, so only a
    /// prompt and an error card pad their words; prose and stamps sit on the canvas.
    func padText(_ points: CGFloat) {
        textTop.constant = points
        textBottom.constant = -points
        syncPlacedInsets()
    }

    /// Hands the words to the frame: the text view leaves the constraint engine, which re-measured
    /// the whole text for its baseline on every arrival, and the bubble places it inside the insets
    /// the constraints would have, at a height the row has already measured.
    func placeWords() {
        guard !placesItsWords else { return }
        placesItsWords = true
        NSLayoutConstraint.deactivate([textInsetLeading, textInsetTrailing, textTop, textBottom])
        textView.translatesAutoresizingMaskIntoConstraints = true
        bubble.placedContent = textView
        heightPin.isActive = true
        syncPlacedInsets()
    }

    func constrainWords() {
        guard placesItsWords else { return }
        placesItsWords = false
        heightPin.isActive = false
        bubble.placedContent = nil
        textView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([textInsetLeading, textInsetTrailing, textTop, textBottom])
    }

    private func syncPlacedInsets() {
        bubble.contentInsets = UIEdgeInsets(
            top: textTop.constant, left: textInsetLeading.constant,
            bottom: -textBottom.constant, right: -textInsetTrailing.constant)
        bubble.setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        contentView.layer.removeAllAnimations()
        contentView.alpha = 1
        contentView.transform = .identity
        bubble.layer.borderWidth = 0
        isAccessibilityElement = false
        accessibilityLabel = nil
        accessibilityHint = nil
        accessibilityTraits = []
        accessibilityCustomActions = nil
        if textView.textAlignment != .natural { textView.textAlignment = .natural }
        wearsAnswerStyle = false
        measuresItself = false
        promptFitKey = nil
        textView.measuredHeight = nil
        contentChanged()
        timestampLeading?.isActive = false
        timestampTrailing?.isActive = false
        textView.ink?.rest()
        cascadeBase = nil
    }

    /// A cell the list has put aside keeps no GPU tiles, and they are drawn again when it comes
    /// back. The list leaves a put-aside cell where it last stood, so its tiles can also have been
    /// let go for standing far off; given back for the same words, only where it stands changes,
    /// which lays nothing out, and its prompt stayed empty until the next scroll.
    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden {
                textView.ink?.releaseTiles()
            } else {
                textView.ink?.setNeedsLayout()
            }
        }
    }

    #if DEBUG
        nonisolated(unsafe) static var fitCount = 0
        nonisolated(unsafe) static var verifiedFits = 0
        private static let verifiesMeasure =
            ProcessInfo.processInfo.environment["TAILSCODE_VERIFY_TEXTFIT"] != nil
    #endif

    /// The list asks every visible cell for its size again whenever anything in it changes, and a
    /// text view answers by laying its words out twice. A row whose words, style and width are what
    /// they were when it last answered says the same height without being measured again; whatever
    /// can change either (`contentChanged()`) takes the answer back.
    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        if let fit, fit.width == layoutAttributes.size.width,
            let copy = layoutAttributes.copy() as? UICollectionViewLayoutAttributes
        {
            copy.size = fit
            return copy
        }
        #if DEBUG
            Self.fitCount += 1
        #endif
        let height = measuresItself ? measuredHeight(cellWidth: layoutAttributes.size.width) : nil
        textView.measuredHeight = height
        guard let height, let sized = layoutAttributes.copy() as? UICollectionViewLayoutAttributes
        else {
            constrainWords()
            var key = promptFitKey
            key?.width = layoutAttributes.size.width
            if let key, let bubble = Self.promptBubbles[key],
                let copy = layoutAttributes.copy() as? UICollectionViewLayoutAttributes
            {
                copy.size = CGSize(width: bubble.width, height: bubbleTop.constant + bubble.height)
                fit = copy.size
                return copy
            }
            let measured = super.preferredLayoutAttributesFitting(layoutAttributes)
            fit = measured.size
            if let key {
                if Self.promptBubbles.count >= Self.promptFitCapacity { Self.promptBubbles.removeAll() }
                Self.promptBubbles[key] = CGSize(
                    width: measured.size.width, height: measured.size.height - bubbleTop.constant)
            }
            return measured
        }
        let bubbleHeight = textTop.constant + height - textBottom.constant
        heightPin.constant = bubbleHeight
        sized.size.height = bubbleTop.constant + bubbleHeight
        #if DEBUG
            if Self.verifiesMeasure {
                constrainWords()
                textView.measuredHeight = nil
                let reference = super.preferredLayoutAttributesFitting(layoutAttributes)
                textView.measuredHeight = height
                placeWords()
                if abs(reference.size.height - sized.size.height) > 0.5 {
                    MidgarLog.info(
                        "TEXTFIT_MISMATCH ours=\(sized.size.height) uikit=\(reference.size.height) width=\(layoutAttributes.size.width) chars=\(textView.textStorage.length)", category: .performance)
                } else {
                    Self.verifiedFits += 1
                }
            }
        #endif
        fit = sized.size
        return sized
    }

    /// How tall the words are at the width this row gives them, laid out once and kept: the container
    /// is only resized when the width is not the one it already has, so the next arrival of a growing
    /// answer lays out what was added and nothing before it. The width is the row's less what the
    /// pins and the bubble's padding take, read from the constraints that take it.
    private func measuredHeight(cellWidth: CGFloat) -> CGFloat? {
        let width =
            cellWidth - leadingPin.constant + trailingPin.constant - textInsetLeading.constant
            + textInsetTrailing.constant
        guard width > 1 else { return nil }
        let container = textView.textContainer
        let target = CGSize(width: width, height: .greatestFiniteMagnitude)
        if container.size != target { container.size = target }
        container.heightTracksTextView = false
        let manager = textView.layoutManager
        manager.ensureLayout(for: container)
        let scale = traitCollection.displayScale
        guard scale > 0 else { return nil }
        return ceil(manager.usedRect(for: container).height * scale) / scale
    }

    func contentChanged() {
        fit = nil
    }

    /// Writes `text` into the view as an edit rather than a replacement. Replacing the storage
    /// invalidates every glyph already laid out, and an answer that grows by a word on every
    /// arrival was therefore laid out from its first letter again each time; an edit from the first
    /// place the new text differs lays out the words that changed and what follows them.
    func adopt(_ text: NSAttributedString) {
        let held = textView.textStorage
        let keep = Self.sharedLength(held, text)
        guard keep > 0 else {
            textView.attributedText = text
            return
        }
        guard keep < held.length || keep < text.length else { return }
        held.beginEditing()
        held.replaceCharacters(
            in: NSRange(location: keep, length: held.length - keep),
            with: text.attributedSubstring(
                from: NSRange(location: keep, length: text.length - keep)))
        held.endEditing()
    }

    /// How many leading UTF-16 units two attributed strings agree on, in characters and in every
    /// attribute they carry.
    private static func sharedLength(_ held: NSAttributedString, _ text: NSAttributedString) -> Int {
        let characters = (held.string as NSString).commonPrefix(with: text.string, options: []).utf16.count
        var verified = 0
        while verified < characters {
            var heldRun = NSRange(location: 0, length: 0)
            var textRun = NSRange(location: 0, length: 0)
            let limit = NSRange(location: verified, length: characters - verified)
            let heldAttributes = held.attributes(
                at: verified, longestEffectiveRange: &heldRun, in: limit)
            let textAttributes = text.attributes(
                at: verified, longestEffectiveRange: &textRun, in: limit)
            guard (heldAttributes as NSDictionary).isEqual(to: textAttributes) else { break }
            verified = min(heldRun.upperBound, textRun.upperBound)
        }
        return verified
    }

    /// The answer bubble hugs its text tighter than the other rows: the surface is
    /// the point, so the chrome around the words shrinks to the tokens above.
    func applyHorizontalInsets(outer: CGFloat, inner: CGFloat) {
        leadingPin.constant = outer
        trailingPin.constant = -outer
        textInsetLeading.constant = inner
        textInsetTrailing.constant = -inner
        syncPlacedInsets()
    }

    /// A prompt this device is still holding is drawn exactly as a sent one; only a send that did
    /// not go changes, taking the danger tone on its edge over a lighter plate. The change eases
    /// in and back out on a retry, and then holds still, because a settled state never moves.
    func paintSendInk(_ ink: PendingSendReading.Ink) {
        let failed = ink == .failed
        let border: CGFloat = failed ? 1.5 : 0
        let fill = failed ? Theme.Color.userBubble.withAlphaComponent(0.45) : Theme.Color.userBubble
        let wasFailed = bubble.layer.borderWidth > 0
        bubble.layer.borderColor = Theme.Color.danger.resolvedColor(with: traitCollection).cgColor
        guard wasFailed != failed, window != nil, !UIAccessibility.isReduceMotionEnabled else {
            bubble.layer.borderWidth = border
            bubble.backgroundColor = fill
            return
        }
        let edge = CABasicAnimation(keyPath: "borderWidth")
        edge.preferredFrameRateRange = MidgarFrameRate.motion.range()
        edge.fromValue = bubble.layer.borderWidth
        edge.toValue = border
        edge.duration = Self.inkEase
        edge.timingFunction = CAMediaTimingFunction(name: .easeOut)
        bubble.layer.add(edge, forKey: "sendInk")
        bubble.layer.borderWidth = border
        UIView.animate(
            withDuration: Self.inkEase, delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) { self.bubble.backgroundColor = fill }
    }

    private static let inkEase: TimeInterval = 0.25

    /// A message waiting for its turn: the words in a lighter ink on a plain plate with an outline,
    /// so it reads as not sent without being dimmed below legibility. The row is one element that
    /// says where it stands in the queue and offers the two things that can be done to it.
    func configureQueued(
        lead: String, media: QueueMedia?, count: String?, words: String, editing: Bool,
        spoken: String, hint: String, actions: [UIAccessibilityCustomAction]
    ) {
        configure(text: "\(lead) \(words)", role: .user, reasoning: false)
        if media != nil { promptFitKey = nil }
        textView.inks(false)
        let ink = editing ? Theme.Color.tertiaryLabel : Theme.Color.secondaryLabel
        bubble.backgroundColor = Theme.Color.secondaryBackground
        bubble.layer.borderWidth = 1
        bubble.layer.borderColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor
        textView.textColor = ink
        textView.attributedText = Self.queuedLine(
            lead: lead, media: media, count: count, words: words, ink: ink)
        textView.linkTextAttributes = [.foregroundColor: ink]
        isAccessibilityElement = true
        accessibilityLabel = spoken
        accessibilityHint = hint
        accessibilityTraits = .button
        accessibilityCustomActions = actions
    }

    /// The line of a waiting message: the mark of its wait, the mark of the files it carries with
    /// their number, then its words, all in one ink and at the size the words are set in.
    private static func queuedLine(
        lead: String, media: QueueMedia?, count: String?, words: String, ink: UIColor
    ) -> NSAttributedString {
        let attributes = Theme.Ramp.attributes(.prompt, color: ink)
        let line = NSMutableAttributedString(string: "\(lead) ", attributes: attributes)
        if let media, let font = attributes[.font] as? UIFont,
            let image = UIImage(
                systemName: media.symbol, withConfiguration: UIImage.SymbolConfiguration(font: font))
        {
            let mark = NSMutableAttributedString(
                attachment: NSTextAttachment(
                    image: image.withTintColor(ink, renderingMode: .alwaysOriginal)))
            mark.addAttributes(attributes, range: NSRange(location: 0, length: mark.length))
            line.append(mark)
            line.append(NSAttributedString(string: count.map { "\u{2009}\($0) " } ?? " ", attributes: attributes))
        }
        line.append(NSAttributedString(string: words, attributes: attributes))
        return line
    }
}

extension TextBubbleCell: UITextViewDelegate {
    func textView(
        _ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction
    ) -> UIAction? {
        if case .textAttachment(let attachment) = textItem.content, attachment is CleanMarkAttachment { return nil }
        guard case .link(let url) = textItem.content else { return defaultAction }
        return UIAction { [weak self] _ in
            guard let self else { return }
            self.linkDelegate?.textBubbleCell(self, didTapLink: url)
        }
    }

    func textView(
        _ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu
    ) -> UITextItem.MenuConfiguration? {
        guard case .textAttachment(let attachment) = textItem.content,
            let mark = attachment as? CleanMarkAttachment
        else { return UITextItem.MenuConfiguration(menu: defaultMenu) }
        return UITextItem.MenuConfiguration(menu: markMenu(mark))
    }
}

extension TextBubbleCell: UIGestureRecognizerDelegate {
    /// A press on the Clean mark answers on touch-up, not after the text view has waited to tell a
    /// tap from a hold: the mark sits in the words, and a text item's own tap arrives late.
    /// A hold opens the mark's menu instead; the tap waits on the hold only until the finger lifts,
    /// which is when a hold fails, so a tap is never later for it.
    fileprivate func installMarkTap() {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(markHeld(_:)))
        hold.minimumPressDuration = 0.35
        hold.delegate = self
        textView.addGestureRecognizer(hold)
        markHoldGesture = hold
        let tap = PressGesture(target: self, action: #selector(markTapped(_:)))
        tap.delegate = self
        tap.require(toFail: hold)
        textView.addGestureRecognizer(tap)
        markTapGesture = tap
    }

    private func isMarkGesture(_ gesture: UIGestureRecognizer) -> Bool {
        gesture === markHoldGesture || gesture === markTapGesture
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        guard isMarkGesture(gestureRecognizer) else { return true }
        let onMark = mark(at: touch.location(in: textView)) != nil
        if gestureRecognizer === markHoldGesture {
            markHoldTouchesMark = onMark
        } else if gestureRecognizer === markTapGesture {
            markTapTouchesMark = onMark
        }
        return onMark
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard isMarkGesture(gesture) else {
            return super.gestureRecognizerShouldBegin(gesture)
        }
        return mark(at: gesture.location(in: textView)) != nil
    }

    /// Opens the mark's menu over the glyph, as Liquid Glass like every menu the system draws.
    @objc private func markHeld(_ hold: UILongPressGestureRecognizer) {
        switch hold.state {
        case .began:
            break
        case .ended, .cancelled, .failed:
            markHoldTouchesMark = false
            return
        default:
            return
        }
        guard let (mark, rect) = markFrame(at: hold.location(in: textView)) else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.8)
        markAnchor.removeFromSuperview()
        markAnchor.frame = rect
        markAnchor.menu = markMenu(mark)
        markAnchor.showsMenuAsPrimaryAction = true
        textView.addSubview(markAnchor)
        markAnchor.performPrimaryAction()
    }

    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { false }

    /// Only a mark gesture that a finger landed on the glyph for holds the other gestures on the
    /// bubble back, so a press anywhere else on the words reaches the transcript's own menu.
    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        if gesture === markHoldGesture { return markHoldTouchesMark }
        if gesture === markTapGesture { return markTapTouchesMark }
        return false
    }

    @objc private func markTapped(_ tap: UITapGestureRecognizer) {
        markTapTouchesMark = false
        guard let mark = mark(at: tap.location(in: textView)) else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.55)
        linkDelegate?.textBubbleCell(self, pressedCleanMark: mark.address, steps: 0)
    }

    private func mark(at point: CGPoint) -> CleanMarkAttachment? { markFrame(at: point)?.mark }

    /// The Clean mark under a point, with a finger's slop around the glyph, and where it is drawn.
    private func markFrame(at point: CGPoint) -> (mark: CleanMarkAttachment, rect: CGRect)? {
        let storage = textView.textStorage
        guard storage.length > 0,
            let mark = storage.attribute(.attachment, at: storage.length - 1, effectiveRange: nil) as? CleanMarkAttachment
        else { return nil }
        let manager = textView.layoutManager
        let glyphs = manager.glyphRange(
            forCharacterRange: NSRange(location: storage.length - 1, length: 1), actualCharacterRange: nil)
        let glyph = manager.boundingRect(forGlyphRange: glyphs, in: textView.textContainer)
            .offsetBy(dx: textView.textContainerInset.left, dy: textView.textContainerInset.top)
        let slop = max(0, (TouchSlop.hit - glyph.height) / 2)
        return glyph.insetBy(dx: -slop, dy: -slop).contains(point) ? (mark, glyph) : nil
    }

    /// What a hold on the mark offers: what Clean did to this reply, opening or tidying it, and
    /// moving the whole chat a stop shorter or fuller.
    fileprivate func markMenu(_ mark: CleanMarkAttachment) -> UIMenu {
        let send: (Int) -> Void = { [weak self] steps in
            guard let self else { return }
            self.linkDelegate?.textBubbleCell(self, pressedCleanMark: mark.address, steps: steps)
        }
        var actions = [
            UIAction(title: mark.toggleTitle, image: UIImage(systemName: mark.symbol)) { _ in send(0) }
        ]
        if CleanMark.chat(mark.address) != nil {
            actions += [
                UIAction(title: Localized.text("Shorter in this chat"), image: UIImage(systemName: "text.badge.minus")) { _ in send(1) },
                UIAction(title: Localized.text("Fuller in this chat"), image: UIImage(systemName: "text.badge.plus")) { _ in send(-1) },
            ]
        }
        return UIMenu(title: mark.summary, options: .displayInline, children: actions)
    }
}
