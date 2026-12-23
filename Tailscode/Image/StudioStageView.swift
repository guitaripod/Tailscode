import TailscodeCore
import UIKit

/// Everything the stage is told, in one value, so the view is handed a state rather than asked to
/// reach back into a studio. The image studio and the video forge describe themselves in the same
/// shape and one view draws both, so a picture and a clip are watched arriving the same way.
struct StudioStageState {
    enum Face: Equatable {
        case empty
        case waiting
        case painting
        case finished
        case failed
        case stopped
    }

    var face: Face = .empty
    /// The line over the stage: what the machine is doing, or what stopped it.
    var sentence: String?
    /// Under that line while a render has nothing of its own to show yet: what is standing in for it,
    /// or that nobody has to stay and watch.
    var note: String?
    var tone: ActivityTone = .quiet
    /// The face the sentence breathes on while the work is out. Nil holds perfectly still.
    var activity: ActivityKind?
    /// The picture held on the stage: a finished one, or the previous one under a wait.
    var picture: UIImage?
    /// The machine's sketch of the picture so far, filling the stage while one is painted.
    var sketch: UIImage?
    /// Height over width of the rectangle the render lands in, decided before it starts.
    var ratio: CGFloat = 1
    /// Over the sketch, so it is never taken for the finished picture.
    var sketchCaption: String?
    /// Under a finished picture: the words that made it and what it cost.
    var caption: String?
    var facts: String?
    /// The line along the stage's bottom edge: one fraction per segment, empty for no line.
    var bar: [Double] = []
    var starters: [StudioStarter] = []
    var emptyTitle: String?
    var emptyBody: String?
    /// What can be done about the state it is in, the one worth a press without reading the rest first.
    var remedies: [String] = []
    /// A picture the machine already holds, dimmed behind an empty stage, and how much of it shows.
    var behind: UIImage?
    var behindLight: CGFloat = 0.18
    /// The words are written and nothing is painted yet: the stage shows the rectangle the render will land in.
    var isFramed = false
    var spoken: String?
    var isOpenable = false
    /// The symbol an empty, waiting or stopped stage wears: a picture's or a clip's.
    var glyph = ImageGenEntryPoint.symbol
    /// A clip is playing in `overlay`, which crosses over the sketch once, in the rectangle the
    /// sketch used.
    var overlayVisible = false
    /// How far the picture under the words is let go of: a held picture under a wait, a sketch
    /// being decoded, a stopped render's last picture.
    var dim: CGFloat = 0

    /// Whether something stands on the stage that a hand can take hold of.
    var holdsPicture: Bool { picture != nil && (face == .finished || face == .failed || face == .stopped) }
}

/// The room: the picture, the clip or the sketch of one, in a rectangle that never changes size
/// while a render runs. An empty stage argues for itself with starters, a wait says what the
/// machine is doing on a glyph that breathes, a failure holds still in the failure tone with what
/// can be done about it (over the picture it did not replace, when there is one), and the sketch
/// fills the stage and crosses over to the finished picture once.
///
/// Where there is a shelf to go along, the stage is dragged sideways to the picture beside this one,
/// the way a photo is.
///
/// Frames are placed by hand rather than by constraints because the rectangle the render lands in
/// is arithmetic on the stage's own size and the ratio asked for, and a sketch replacing the last
/// one must change pixels and nothing else.
final class StudioStageView: UIView {
    var onOpen: (() -> Void)?
    var onStarter: ((Int) -> Void)?
    var onRemedy: ((Int) -> Void)?
    /// A press on a stage with nothing to open, or a flick down on any: somebody is done with the keyboard.
    var onAside: (() -> Void)?
    /// Takes the stage one along the shelf. Without somebody to ask, the stage is not dragged.
    var onStep: ((Int) -> Void)? {
        didSet { slide.isEnabled = onStep != nil }
    }
    /// Whether there is anything that way.
    var canStep: ((Int) -> Bool)?
    /// A clip's player, drawn in the same rectangle as the picture would be.
    let overlay = UIView()

    static let pictureRadius: CGFloat = 8
    private static let margin: CGFloat = 12
    private static let line: CGFloat = 2
    /// Under this height the lines over a picture would take more than they say: the picture has it all.
    private static let headerRoom: CGFloat = 170

    private let header = UILabel()
    private let facts = UILabel()
    private let badge = ActivityBadgeView(pointSize: 16)
    private let headerRow = UIStackView()
    /// What a sideways drag moves: the picture and whatever is written over it.
    private let carrier = UIView()
    private let content = UIView()
    private let held = UIImageView()
    private let behind = UIImageView()
    private let scrim = UIView()
    private let frameline = UIView()
    private let sketchChip = UILabel()
    private let centre = UIStackView()
    private let centreGlyph = UIImageView()
    private let centreBadge = ActivityBadgeView(pointSize: 26)
    private let centreTitle = UILabel()
    private let centreBody = UILabel()
    private let starters = StudioStarterGrid()
    private lazy var startersWidth = starters.widthAnchor.constraint(equalToConstant: 0)
    private lazy var startersHeight = starters.heightAnchor.constraint(equalToConstant: 0)
    private let remedy = UIButton(type: .system)
    private let otherRemedies = UIStackView()
    private let progress = StudioProgressLine()
    private lazy var slide = UIPanGestureRecognizer(target: self, action: #selector(slid))
    private var offeredRemedies: [String] = []
    private var state = StudioStageState()
    private var wantsHeader = false
    private var wantsStarters = false
    private var wantsBody = false
    private var wantsGlyph = false
    private var wantsOthers = false

    /// The rectangle the picture is drawn in, for whatever takes hold of it: a menu, a drag, or the
    /// viewer it flies out to.
    var pictureView: UIView { content }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.background
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        clipsToBounds = true

        header.numberOfLines = 2
        header.textAlignment = .center
        facts.numberOfLines = 1
        facts.textAlignment = .center
        facts.adjustsFontSizeToFitWidth = true
        facts.minimumScaleFactor = 0.75
        let lines = UIStackView(arrangedSubviews: [header, facts])
        lines.axis = .vertical
        lines.spacing = 2
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = Theme.Spacing.s
        headerRow.addArrangedSubview(badge)
        headerRow.addArrangedSubview(lines)

        content.clipsToBounds = true
        content.layer.cornerRadius = Self.pictureRadius
        content.layer.cornerCurve = .continuous
        content.backgroundColor = Theme.Color.codeBackground
        held.contentMode = .scaleAspectFit
        held.isAccessibilityElement = false
        behind.contentMode = .scaleAspectFill
        behind.isAccessibilityElement = false
        scrim.backgroundColor = Theme.Color.background
        scrim.alpha = 0
        scrim.isUserInteractionEnabled = false
        sketchChip.numberOfLines = 1
        sketchChip.textAlignment = .center
        sketchChip.layer.cornerRadius = 9
        sketchChip.layer.masksToBounds = true
        sketchChip.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        sketchChip.isAccessibilityElement = false
        overlay.isHidden = true
        content.addSubview(held)
        content.addSubview(scrim)
        content.addSubview(overlay)
        content.addSubview(sketchChip)

        centreTitle.numberOfLines = 0
        centreTitle.textAlignment = .center
        centreBody.numberOfLines = 0
        centreBody.textAlignment = .center
        centreGlyph.contentMode = .center
        starters.onPick = { [weak self] index in self?.onStarter?(index) }
        for side in [startersWidth, startersHeight] {
            side.priority = UILayoutPriority(999)
            side.isActive = true
        }
        frameline.isHidden = true
        frameline.isUserInteractionEnabled = false
        frameline.layer.cornerRadius = Self.pictureRadius
        frameline.layer.cornerCurve = .continuous
        frameline.layer.borderWidth = 1
        remedy.addAction(UIAction { [weak self] _ in self?.onRemedy?(0) }, for: .touchUpInside)
        otherRemedies.axis = .horizontal
        otherRemedies.spacing = Theme.Spacing.s
        centre.axis = .vertical
        centre.alignment = .center
        centre.spacing = Theme.Spacing.s
        [centreGlyph, centreBadge, centreTitle, centreBody, starters, remedy, otherRemedies].forEach(
            centre.addArrangedSubview)
        centre.setCustomSpacing(Theme.Spacing.m, after: centreBody)

        addSubview(behind)
        addSubview(headerRow)
        addSubview(carrier)
        carrier.addSubview(frameline)
        carrier.addSubview(content)
        carrier.addSubview(centre)
        addSubview(progress)
        addGestureRecognizer(PressGesture(target: self, action: #selector(tapped)))
        let flick = UISwipeGestureRecognizer(target: self, action: #selector(flicked))
        flick.direction = .down
        addGestureRecognizer(flick)
        slide.delegate = self
        slide.isEnabled = false
        slide.maximumNumberOfTouches = 1
        addGestureRecognizer(slide)
        sinksWhenPressed { [weak self] _ in
            guard let self, self.state.isOpenable else { return nil }
            return self.content
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inner = bounds.insetBy(dx: Self.margin, dy: 0)
        behind.frame = bounds
        headerRow.isHidden = !wantsHeader || bounds.height < Self.headerRoom
        let headerSize = headerSize(within: inner.width - Theme.Spacing.l)
        let headerHeight = headerRow.isHidden ? 0 : min(headerSize.height, bounds.height * 0.4)
        let headerWidth = min(headerSize.width, inner.width - 2 * Theme.Spacing.s)
        headerRow.frame = CGRect(
            x: bounds.midX - headerWidth / 2, y: Theme.Spacing.s, width: headerWidth,
            height: headerHeight)
        let top = headerRow.isHidden ? Self.margin : headerRow.frame.maxY + Theme.Spacing.s
        let bottom = bounds.height - Self.margin - Self.line
        let region = CGRect(
            x: inner.minX, y: top, width: inner.width, height: max(0, bottom - top))
        let picture = Self.fit(ratio: state.ratio, in: region)
        carrier.setFrameKeepingTransform(bounds)
        content.setFrameKeepingTransform(picture)
        held.frame = content.bounds
        scrim.frame = content.bounds
        overlay.frame = content.bounds
        let chip = sketchChip.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 24))
        sketchChip.frame = CGRect(x: 8, y: 8, width: chip.width + 14, height: 22)
        sketchChip.alpha = sketchChip.frame.maxX <= content.bounds.width - 8 ? 1 : 0
        frameline.frame = picture
        frameline.backgroundColor = Theme.Color.background.withAlphaComponent(0.35)
        frameline.layer.borderColor = Theme.Color.tertiaryLabel.resolvedColor(with: traitCollection).cgColor
        let centreArea = centreInPicture ? picture : region
        let width = centreWidth(in: centreArea.width, of: inner.width)
        var height: CGFloat = 0
        UIView.performWithoutAnimation { height = fitCentre(width: width, into: centreArea.height) }
        centre.frame = CGRect(
            x: centreArea.midX - width / 2, y: centreArea.midY - height / 2, width: width, height: height)
        progress.frame = CGRect(
            x: 0, y: bounds.height - Self.line, width: bounds.width, height: Self.line)
    }

    /// No wider than what it says, so the mark that breathes stands right beside the words it is about.
    private func headerSize(within width: CGFloat) -> CGSize {
        let natural = headerRow.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        guard natural.width > width else { return natural }
        return headerRow.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
    }

    /// How wide the centre column is: inside the lines of a frame, as wide as cards are of use, or with
    /// room to breathe on both sides of a sentence.
    private func centreWidth(in area: CGFloat, of stage: CGFloat) -> CGFloat {
        if state.isFramed { return max(0, area - 2 * Theme.Spacing.s) }
        guard wantsStarters else { return max(0, stage - 2 * Theme.Spacing.xl) }
        return max(0, min(stage, StudioStarterGrid.maximumWidth))
    }

    /// What the centre column drops, in the order it can best be spared, when the stage has been
    /// shrunk — by a keyboard, by Larger Text — below what all of it needs: what the starters say of
    /// themselves, the starters, then the explaining line, then the glyph, then the lesser things to do.
    /// The sentence itself and the first thing to do about it are never dropped. Never called inside an
    /// animation: a stack loses count of a view that is shown and hidden again within one, and shows it.
    private func fitCentre(width: CGFloat, into available: CGFloat) -> CGFloat {
        let drops: [(UIView, Bool)] = [
            (starters, wantsStarters), (centreBody, wantsBody), (centreGlyph, wantsGlyph),
            (otherRemedies, wantsOthers),
        ]
        for (view, wanted) in drops { view.isHidden = !wanted }
        startersWidth.constant = width
        startersHeight.constant = wantsStarters ? starters.height(within: width, detailed: true) : 0
        func measured() -> CGFloat {
            centre.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height
        }
        var wanted = measured()
        if wanted > available, wantsStarters {
            startersHeight.constant = starters.height(within: width, detailed: false)
            wanted = measured()
        }
        for (view, _) in drops where wanted > available && !view.isHidden {
            view.isHidden = true
            wanted = measured()
        }
        return min(wanted, max(available, 0))
    }

    private var centreInPicture: Bool {
        switch state.face {
        case .waiting: return true
        case .empty: return state.isFramed
        case .failed, .stopped, .painting, .finished: return false
        }
    }

    private static func fit(ratio: CGFloat, in region: CGRect) -> CGRect {
        guard region.width > 0, region.height > 0, ratio > 0 else { return region }
        var width = region.width
        var height = width * ratio
        if height > region.height {
            height = region.height
            width = height / ratio
        }
        return CGRect(
            x: region.midX - width / 2, y: region.midY - height / 2, width: width, height: height)
    }

    func apply(_ next: StudioStageState) {
        let previous = state
        state = next
        let sketching = next.sketch != nil && (next.face == .painting || next.face == .waiting)
        let shown = sketching ? next.sketch : next.picture
        let keepSketch = next.overlayVisible && !previous.overlayVisible
        let crossing = !sketching && next.face == .finished
            && (previous.face == .painting || previous.face == .waiting) && previous.sketch != nil
            && held.image != nil && !UIAccessibility.isReduceMotionEnabled
        if crossing {
            UIView.transition(
                with: held, duration: 0.24, options: [.transitionCrossDissolve, .curveEaseOut]
            ) {
                self.held.image = shown
            }
        } else if !keepSketch, !Self.isSame(held.image, shown) {
            held.image = shown
        }
        held.isHidden = shown == nil && !keepSketch
        scrim.alpha = shown == nil ? 0 : next.dim
        applyOverlay(next.overlayVisible, previous: previous.overlayVisible)
        let visual = shown != nil || next.overlayVisible
        content.isHidden = !(visual || next.face == .waiting)
        content.backgroundColor = Theme.Color.codeBackground
        applyHeader(next)
        applyChip(next)
        applyCentre(next, holding: visual)
        behind.image = next.face == .empty ? next.behind : nil
        behind.alpha = next.behindLight
        frameline.isHidden = !(next.face == .empty && next.isFramed)
        progress.apply(next.bar)
        let interactive = next.face == .empty || next.face == .failed
        isAccessibilityElement = !interactive
        accessibilityLabel = next.spoken ?? next.sentence ?? next.caption
        accessibilityTraits = next.isOpenable
            ? [.image, .button] : (next.activity != nil ? .updatesFrequently : .staticText)
        setNeedsLayout()
        guard next.isFramed, previous.isFramed, next.ratio != previous.ratio, window != nil,
            !UIAccessibility.isReduceMotionEnabled
        else { return }
        reshape()
    }

    /// Takes the frame to another shape in sight, so a press on the shape's chip is seen to do something.
    private func reshape() {
        UIView.animate(
            withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.layoutIfNeeded()
        }
    }

    /// Takes in the size somebody reads at.
    func restyle() {
        offeredRemedies = []
        starters.restyle()
        apply(state)
    }

    /// Whether two images draw the same decoded picture, whichever wrapper each came in.
    private static func isSame(_ one: UIImage?, _ other: UIImage?) -> Bool {
        if one === other { return true }
        guard let mine = one?.cgImage, let theirs = other?.cgImage else { return false }
        return mine === theirs
    }

    private func applyOverlay(_ visible: Bool, previous: Bool) {
        guard visible != previous || overlay.isHidden == visible else { return }
        if !visible {
            overlay.isHidden = true
            overlay.alpha = 1
            return
        }
        overlay.isHidden = false
        guard !UIAccessibility.isReduceMotionEnabled, held.image != nil else {
            overlay.alpha = 1
            held.image = nil
            return
        }
        overlay.alpha = 0
        UIView.animate(
            withDuration: 0.24, delay: 0, options: [.curveEaseOut],
            animations: { self.overlay.alpha = 1 },
            completion: { _ in self.held.image = nil })
    }

    /// The words that made a picture get two lines and what it cost a line of its own under them, so a
    /// brief as long as a paragraph never pushes the numbers off the stage. While a stage waits, its
    /// centre says what for, and the line up here only which words it is for: the box below may hold
    /// others by now.
    private func applyHeader(_ next: StudioStageState) {
        let words: String
        let ink: UIColor
        switch next.face {
        case .finished: (words, ink) = (next.caption ?? "", Theme.Color.label)
        case .waiting: (words, ink) = (next.caption ?? "", Theme.Color.secondaryLabel)
        case .painting: (words, ink) = (next.sentence ?? "", Theme.Color.secondaryLabel)
        case .stopped: (words, ink) = (next.sentence ?? "", Theme.Color.warning)
        case .empty, .failed: (words, ink) = ("", Theme.Color.label)
        }
        let numbers = next.face == .finished ? next.facts ?? "" : ""
        header.attributedText = NSAttributedString(
            string: words, attributes: Theme.Ramp.attributes(.panelFootnote, color: ink, alignment: .center))
        header.lineBreakMode = .byTruncatingTail
        header.numberOfLines = next.face == .waiting ? 1 : 2
        header.isHidden = words.isEmpty
        facts.attributedText = NSAttributedString(
            string: numbers,
            attributes: Theme.Ramp.attributes(
                .panelFootnote, color: Theme.Color.secondaryLabel, alignment: .center))
        facts.isHidden = numbers.isEmpty
        let sentenceOnly = next.face == .painting
        badge.activity = sentenceOnly ? next.activity : nil
        badge.isHidden = !sentenceOnly || next.activity == nil
        wantsHeader = !(words.isEmpty && numbers.isEmpty)
    }

    private func applyChip(_ next: StudioStageState) {
        let showing = next.sketch != nil && next.face == .painting && next.sketchCaption != nil
        sketchChip.isHidden = !showing
        guard showing else { return }
        sketchChip.attributedText = NSAttributedString(
            string: " \(next.sketchCaption ?? "") ",
            attributes: Theme.Ramp.attributes(.sectionLabel, color: .white))
    }

    private func applyCentre(_ next: StudioStageState, holding: Bool) {
        let showing: Bool
        switch next.face {
        case .empty, .failed, .waiting: showing = true
        case .stopped: showing = !holding
        case .painting, .finished: showing = false
        }
        centre.isHidden = !showing
        guard showing else { return }
        let breathing = next.face == .waiting && next.activity != nil
        centreBadge.activity = breathing ? next.activity : nil
        centreBadge.isHidden = !breathing
        wantsGlyph = !breathing
        let failed = next.face == .failed
        centreGlyph.image = UIImage(
            systemName: failed ? "exclamationmark.triangle" : next.glyph,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .regular))
        centreGlyph.tintColor = failed ? Theme.Color.danger : Theme.Color.tertiaryLabel
        let title = next.face == .empty ? next.emptyTitle : next.sentence
        let onPicture = holding && next.face != .empty
        centreTitle.isHidden = (title ?? "").isEmpty
        centreTitle.attributedText = NSAttributedString(
            string: title ?? "",
            attributes: Theme.Ramp.attributes(
                .cardTitle, color: failed ? Theme.Color.danger : Theme.Color.label,
                alignment: .center))
        let body: String?
        switch next.face {
        case .empty: body = next.emptyBody
        case .failed: body = next.caption
        case .waiting: body = next.note
        case .painting, .finished, .stopped: body = nil
        }
        wantsBody = !(body ?? "").isEmpty
        centre.setCustomSpacing(
            wantsBody ? (next.isFramed ? 2 : Theme.Spacing.s) : Theme.Spacing.l, after: centreTitle)
        centreBody.attributedText = NSAttributedString(
            string: body ?? "",
            attributes: Theme.Ramp.attributes(
                .panelFootnote, color: onPicture ? Theme.Color.label : Theme.Color.secondaryLabel,
                alignment: .center))
        centreBody.numberOfLines = failed ? 3 : 0
        wantsStarters = next.face == .empty && !next.starters.isEmpty
        if wantsStarters { starters.show(next.starters) }
        applyRemedies(failed || next.face == .empty ? next.remedies : [])
    }

    private func applyRemedies(_ words: [String]) {
        remedy.isHidden = words.isEmpty
        wantsOthers = words.count > 1
        guard words != offeredRemedies else { return }
        offeredRemedies = words
        if let first = words.first {
            var config = Theme.Glass.buttonConfiguration(prominent: words.count > 1)
            config.cornerStyle = .capsule
            var title = AttributedString(first)
            title.font = Theme.Ramp.font(.control)
            config.attributedTitle = title
            remedy.configuration = config
            remedy.accessibilityLabel = first
        }
        otherRemedies.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, title) in words.enumerated().dropFirst() {
            var config = Theme.Glass.buttonConfiguration()
            config.cornerStyle = .capsule
            config.buttonSize = .small
            var label = AttributedString(title)
            label.font = Theme.Ramp.font(.sectionLabel)
            config.attributedTitle = label
            let button = UIButton(configuration: config)
            button.accessibilityLabel = title
            button.addAction(
                UIAction { [weak self] _ in self?.onRemedy?(index) }, for: .touchUpInside)
            otherRemedies.addArrangedSubview(button)
        }
    }

    @objc private func tapped() {
        guard state.isOpenable else { onAside?(); return }
        onOpen?()
    }

    @objc private func flicked() { onAside?() }
}

/// Going along the shelf with the stage itself.
extension StudioStageView: UIGestureRecognizerDelegate {
    private static let commitShare: CGFloat = 0.26
    private static let commitVelocity: CGFloat = 620

    private var canTurn: Bool { canStep?(1) == true || canStep?(-1) == true }

    /// VoiceOver goes along the shelf with a flick up or down, where a sideways one is already its own.
    override var accessibilityTraits: UIAccessibilityTraits {
        get { canTurn ? super.accessibilityTraits.union(.adjustable) : super.accessibilityTraits }
        set { super.accessibilityTraits = newValue }
    }

    override func accessibilityIncrement() { walk(1) }

    override func accessibilityDecrement() { walk(-1) }

    private func walk(_ step: Int) {
        guard canStep?(step) == true else { return }
        onStep?(step)
        UIAccessibility.post(notification: .layoutChanged, argument: self)
    }

    /// Only a drag that is plainly sideways is the shelf's; anything else is left to whatever else
    /// wants it.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === slide else { return super.gestureRecognizerShouldBegin(gesture) }
        let moved = slide.velocity(in: self)
        return abs(moved.x) > abs(moved.y) * 1.4 && canTurn
    }

    @objc private func slid(_ gesture: UIPanGestureRecognizer) {
        let along = gesture.translation(in: self).x
        let step = (along < 0 ? 1 : -1) * readingDirection
        let open = canStep?(step) == true
        switch gesture.state {
        case .changed:
            let reach = open ? along : along / (1 + abs(along) / 90)
            carrier.transform = CGAffineTransform(translationX: reach, y: 0)
            carrier.alpha = open ? 1 - min(0.45, abs(along) / max(bounds.width, 1) * 0.6) : 1
        case .ended:
            let speed = gesture.velocity(in: self).x
            let committed = open && speed * along >= 0
                && (abs(along) > bounds.width * Self.commitShare || abs(speed) > Self.commitVelocity)
            committed ? turn(step, leaving: along < 0 ? -1 : 1) : settle()
        case .cancelled, .failed: settle()
        default: break
        }
    }

    /// The shelf runs the way the language reads, so the next picture is always further on.
    private var readingDirection: Int {
        effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
    }

    private func settle() {
        UIView.animate(
            withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0,
            options: [.allowUserInteraction]
        ) {
            self.carrier.transform = .identity
            self.carrier.alpha = 1
        }
    }

    /// The picture leaves the way it was pushed and the next one arrives from the other side.
    private func turn(_ step: Int, leaving side: CGFloat) {
        let away = bounds.width * 0.6
        UIView.animate(withDuration: 0.14, delay: 0, options: [.curveEaseIn]) {
            self.carrier.transform = CGAffineTransform(translationX: side * away, y: 0)
            self.carrier.alpha = 0
        } completion: { _ in
            self.onStep?(step)
            self.layoutIfNeeded()
            self.carrier.transform =
                UIAccessibility.isReduceMotionEnabled
                ? .identity : CGAffineTransform(translationX: -side * away * 0.6, y: 0)
            self.settle()
        }
    }
}

/// The line along the stage's bottom edge: two points tall, one segment per pass of the render,
/// each filling to its own fraction. It belongs to the stage rather than to the window because it
/// measures the thing the stage is showing, and it is absent — never sitting at zero — until the
/// machine has a count to fill it from.
final class StudioProgressLine: UIView {
    private var segments: [UIView] = []
    private var fills: [UIView] = []
    private var fractions: [Double] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func apply(_ next: [Double]) {
        guard next != fractions else { return }
        let rebuilt = next.count != fractions.count
        fractions = next
        isHidden = next.isEmpty
        if rebuilt {
            (segments + fills).forEach { $0.removeFromSuperview() }
            segments = next.map { _ in
                let track = UIView()
                track.backgroundColor = Theme.Color.separator
                return track
            }
            fills = next.map { _ in
                let fill = UIView()
                fill.backgroundColor = Theme.Color.accent
                return fill
            }
            zip(segments, fills).forEach { track, fill in
                addSubview(track)
                addSubview(fill)
            }
        }
        let animate = !rebuilt && !UIAccessibility.isReduceMotionEnabled && window != nil
        UIView.animate(withDuration: animate ? 0.25 : 0, delay: 0, options: [.curveEaseOut]) {
            self.layoutFills()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutFills()
    }

    private func layoutFills() {
        guard !segments.isEmpty else { return }
        let gap: CGFloat = segments.count > 1 ? 2 : 0
        let width = (bounds.width - gap * CGFloat(segments.count - 1)) / CGFloat(segments.count)
        for (index, track) in segments.enumerated() {
            let x = CGFloat(index) * (width + gap)
            track.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
            let share = CGFloat(max(0, min(1, fractions[index])))
            fills[index].frame = CGRect(x: x, y: 0, width: width * share, height: bounds.height)
        }
    }
}

/// Where a sketch becomes a bitmap. A frame arrives on the socket's queue and is decoded there,
/// ready to draw, so the main thread never pays for a decode between two refreshes — and a frame
/// larger than a sketch can honestly be is dropped rather than decoded, because the machine bounds
/// them to a few hundred pixels and anything bigger is not one.
enum StudioSketch {
    static let ceiling = 4 * 1024 * 1024

    static func decode(_ frame: ImageGenPreviewFrame) -> UIImage? {
        guard frame.bytes.count <= ceiling, let image = UIImage(data: frame.bytes) else { return nil }
        return image.preparingForDisplay() ?? image
    }
}
