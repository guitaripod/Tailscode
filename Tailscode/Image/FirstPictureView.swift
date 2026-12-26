import MidgarCore
import TailscodeCore
import UIKit

/// The picture coming out of its noise, as a card.
private final class PictureBirthView: UIView {
    private let painter = PictureBirthPainter()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(painter.layer)
        layer.cornerRadius = 28
        layer.cornerCurve = .continuous
        layer.borderWidth = 1 / max(traitCollection.displayScale, 1)
        layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        clipsToBounds = true
        isAccessibilityElement = false
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(look), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(look), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        painter.fit(bounds)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        look()
    }

    func develop(to progress: Double, stirring: Bool) {
        painter.develop(to: progress, stirring: stirring)
    }

    @objc private func look() {
        painter.isStill = UIAccessibility.isReduceMotionEnabled
        painter.isSeen = window != nil && UIApplication.shared.applicationState != .background
    }
}

/// How far the install has come, as one line that fills.
private final class FirstPictureBar: UIView {
    private let fill = UIView()
    private var fraction: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.label.withAlphaComponent(0.10)
        fill.backgroundColor = Theme.Color.accent
        for view in [self, fill] {
            view.layer.cornerRadius = 3
            view.clipsToBounds = true
        }
        addSubview(fill)
        heightAnchor.constraint(equalToConstant: 6).isActive = true
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ next: Double) {
        fraction = CGFloat(next)
        guard window != nil, bounds.width > 0 else { return setNeedsLayout() }
        UIView.animate(withDuration: 0.6, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.setNeedsLayout()
            self.layoutIfNeeded()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = max(6, bounds.width * fraction)
        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        fill.frame = CGRect(x: isMirrored ? bounds.width - width : 0, y: 0, width: width, height: bounds.height)
    }
}

/// The Studio for somebody whose computer cannot make a picture yet: what it is, what it takes and one
/// button, with a picture coming out of its noise over it as the computer is set up.
///
/// Every word is Core's (`FirstPicture`). The picture has whatever height the words leave, over them on
/// a phone held upright and beside them where there is more width than height.
final class FirstPictureView: UIView {
    var onAct: ((FirstPicture.Act) -> Void)?
    var onStop: ((UIView) -> Void)?
    var onOwn: (() -> Void)?
    var onChoose: ((String) -> Void)?
    var onIdea: ((FirstPictureIdea?) -> Void)?
    /// The idea that is asked for, by its name in `FirstPictureIdea`.
    var picked: String?

    private let art = PictureBirthView()
    private let scroll = UIScrollView()
    private let words = UIStackView()
    private let title = UILabel()
    private let body = UILabel()
    private let facts = UIStackView()
    private let bar = FirstPictureBar()
    private let measure = UILabel()
    private let starters = UIStackView()
    private let startersTitle = UILabel()
    private let startersGrid = StudioStarterGrid()
    private var startersHeight: NSLayoutConstraint!
    private let button = PrimaryButton(title: "")
    private let machines = UIButton(type: .system)
    private let note = UILabel()
    private let quiet = UIButton(type: .system)
    private var face: FirstPicture?

    private static let margin = Theme.Spacing.l
    private static let artLeast: CGFloat = 150
    private static let artShape: CGFloat = 1.18
    private static let wordsWidest: CGFloat = 460

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.groupedBackground
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        scroll.alwaysBounceVertical = false
        scroll.contentInsetAdjustmentBehavior = .never
        addSubview(scroll)
        scroll.addSubview(art)
        scroll.addSubview(words)
        words.axis = .vertical
        words.spacing = Theme.Spacing.s
        facts.axis = .vertical
        facts.spacing = 6
        starters.axis = .vertical
        starters.spacing = Theme.Spacing.s
        [startersTitle, startersGrid].forEach(starters.addArrangedSubview)
        startersHeight = startersGrid.heightAnchor.constraint(equalToConstant: 0)
        startersHeight.isActive = true
        startersGrid.onPick = { [weak self] index in self?.pick(index) }
        [title, body, measure, startersTitle, note].forEach { $0.numberOfLines = 0 }
        title.accessibilityTraits = .header
        quiet.titleLabel?.numberOfLines = 0
        quiet.titleLabel?.textAlignment = .center
        machines.showsMenuAsPrimaryAction = true
        machines.contentHorizontalAlignment = .leading
        [title, body, machines, facts, bar, measure, starters, button, note, quiet].forEach(words.addArrangedSubview)
        words.setCustomSpacing(Theme.Spacing.m, after: body)
        words.setCustomSpacing(Theme.Spacing.m, after: machines)
        words.setCustomSpacing(Theme.Spacing.l, after: facts)
        words.setCustomSpacing(Theme.Spacing.l, after: measure)
        words.setCustomSpacing(Theme.Spacing.m, after: starters)
        button.addAction(
            UIAction { [weak self] _ in
                guard let act = self?.face?.button?.act else { return }
                Theme.Haptics.tap()
                self?.onAct?(act)
            }, for: .touchUpInside)
        quiet.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.tap()
                if self.face?.canStop == true { self.onStop?(self.quiet) } else { self.onOwn?() }
            }, for: .touchUpInside)
    }

    /// Takes in what is known now. Where the kind of screen changes the words cross over to the new ones;
    /// a number that moved is only written again.
    func show(_ next: FirstPicture) {
        guard next != face else { return }
        let isNews = face != nil && face?.phase != next.phase
        face = next
        art.develop(to: next.develops, stirring: next.stirs)
        guard isNews, window != nil else { return write() }
        UIView.transition(with: words, duration: 0.3, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.write() }
        UIAccessibility.post(notification: .screenChanged, argument: title)
    }

    func restyle() {
        startersGrid.restyle()
        write()
    }

    private func write() {
        guard let face else { return }
        set(title, face.title, .panelTitle, Theme.Color.label, font: Self.titleFont)
        set(body, face.body, .panelDetail, Theme.Color.secondaryLabel)
        writeFacts(face)
        bar.isHidden = face.fraction == nil
        face.fraction.map(bar.show)
        words.setCustomSpacing(face.measure == nil ? Theme.Spacing.l : Theme.Spacing.s, after: bar)
        set(measure, face.measure, .panelDetail, Theme.Color.label)
        writeStarters(face)
        button.isHidden = face.button == nil
        face.button.map { button.setTitle($0.title) }
        set(note, face.note, .panelFootnote, Theme.Color.secondaryLabel)
        writeQuiet(face)
        setNeedsLayout()
    }

    private static var titleFont: UIFont {
        let style = UIFont.preferredFont(forTextStyle: .title1)
        return UIFont(descriptor: style.fontDescriptor.withSymbolicTraits(.traitBold) ?? style.fontDescriptor, size: 0)
    }

    private func set(_ label: UILabel, _ text: String?, _ role: TypeRole, _ color: UIColor, font: UIFont? = nil) {
        label.isHidden = text == nil
        guard let text else { return }
        var attributes = Theme.Ramp.attributes(role, color: color)
        if let font { attributes[.font] = font }
        label.attributedText = NSAttributedString(string: text, attributes: attributes)
    }

    private func writeFacts(_ face: FirstPicture) {
        facts.arrangedSubviews.forEach { $0.removeFromSuperview() }
        machines.isHidden = face.choices.isEmpty
        let shown = face.choices.isEmpty ? face.facts : Array(face.facts.dropFirst())
        for fact in shown { facts.addArrangedSubview(row(fact)) }
        facts.isHidden = shown.isEmpty
        guard let chosen = face.choices.first(where: \.chosen) else { return }
        var config = Theme.Glass.buttonConfiguration()
        config.title = [chosen.name, chosen.card].compactMap { $0 }.joined(separator: " · ")
        config.image = UIImage(systemName: "chevron.up.chevron.down")
        config.imagePlacement = .trailing
        config.imagePadding = Theme.Spacing.s
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        config.baseForegroundColor = Theme.Color.label
        machines.configuration = config
        machines.menu = UIMenu(
            options: .singleSelection,
            children: face.choices.map { choice in
                UIAction(title: choice.name, subtitle: choice.card, state: choice.chosen ? .on : .off) { [weak self] _ in
                    Theme.Haptics.selection()
                    self?.onChoose?(choice.id)
                }
            })
    }

    private func row(_ fact: FirstPicture.Fact) -> UIView {
        let mark = UIImageView(
            image: UIImage(
                systemName: fact.symbol,
                withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(.panelDetail), scale: .medium)))
        mark.tintColor = Theme.Color.accent
        mark.contentMode = .center
        mark.widthAnchor.constraint(equalToConstant: UIFontMetrics.default.scaledValue(for: 24)).isActive = true
        let label = UILabel()
        label.numberOfLines = 0
        label.attributedText = NSAttributedString(
            string: fact.words, attributes: Theme.Ramp.attributes(.panelDetail, color: Theme.Color.label))
        let row = UIStackView(arrangedSubviews: [mark, label])
        row.spacing = Theme.Spacing.s
        row.alignment = .firstBaseline
        return row
    }

    /// While the computer works there is one thing worth doing: choosing what to ask it for.
    private func writeStarters(_ face: FirstPicture) {
        starters.isHidden = face.phase != .working
        guard face.phase == .working else { return }
        set(startersTitle, startersLine, .panelFootnote, Theme.Color.secondaryLabel)
        startersGrid.show(
            FirstPictureIdea.all.map { idea in
                StudioStarter(title: idea.title, detail: "", symbol: idea.id == picked ? "checkmark.circle.fill" : idea.symbol)
            })
    }

    private var startersLine: String {
        picked == nil ? FirstPictureWords.chooseFirst : FirstPictureWords.chosenFirst(paints: !SteerGate.showsLock)
    }

    /// Asks for an idea, or takes it back when it is the one already asked for.
    private func pick(_ index: Int) {
        let idea = FirstPictureIdea.all[index]
        Theme.Haptics.selection()
        picked = picked == idea.id ? nil : idea.id
        write()
        onIdea?(picked == nil ? nil : idea)
        UIAccessibility.post(notification: .announcement, argument: startersLine)
    }

    private func writeQuiet(_ face: FirstPicture) {
        quiet.isHidden = face.phase == .ready || face.phase == .looking
        var config = UIButton.Configuration.plain()
        config.title = face.canStop ? FirstPictureWords.stop : FirstPictureWords.ownRenderer
        config.baseForegroundColor = Theme.Color.secondaryLabel
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var next = attributes
            next.font = Theme.Ramp.font(.panelDetail)
            return next
        }
        quiet.configuration = config
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let room = bounds.inset(by: safeAreaInsets)
        guard room.width > 0, room.height > 0 else { return }
        scroll.frame = room
        let isBeside = room.width > room.height * 1.05 || room.width > 820
        isBeside ? layBeside(room.size) : layUnder(room.size)
    }

    private func wordsHeight(within width: CGFloat) -> CGFloat {
        if !starters.isHidden { startersHeight.constant = startersGrid.height(within: width, detailed: false) }
        return ceil(
            words.systemLayoutSizeFitting(
                CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height)
    }

    private func layUnder(_ room: CGSize) {
        let width = min(room.width - 2 * Self.margin, 620)
        let left = (room.width - width) / 2
        let height = wordsHeight(within: width)
        let top = Theme.Spacing.xs
        let spare = room.height - height - top - Theme.Spacing.l - Theme.Spacing.m
        let artHeight = min(max(spare, Self.artLeast), width * Self.artShape)
        let whole = top + artHeight + Theme.Spacing.l + height + Theme.Spacing.m
        let drop = max(0, (room.height - whole) / 2)
        art.frame = CGRect(x: left, y: top + drop, width: width, height: artHeight).integral
        words.frame = CGRect(x: left, y: art.frame.maxY + Theme.Spacing.l, width: width, height: height)
        scroll.contentSize = CGSize(width: room.width, height: max(room.height, whole))
        scroll.isScrollEnabled = whole > room.height + 1
    }

    private func layBeside(_ room: CGSize) {
        let gap = Theme.Spacing.xl
        let width = min((room.width - 2 * Self.margin - gap) * 0.5, Self.wordsWidest)
        let height = wordsHeight(within: width)
        let artHeight = min(room.height - 2 * Theme.Spacing.m, 720)
        let artWidth = min(room.width - 2 * Self.margin - gap - width, artHeight * 1.1)
        let across = artWidth + gap + width
        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let start = (room.width - across) / 2
        let whole = max(height + 2 * Theme.Spacing.m, artHeight + 2 * Theme.Spacing.m)
        let middle = max(whole, room.height) / 2
        art.frame = CGRect(
            x: isMirrored ? start + width + gap : start, y: (room.height - artHeight) / 2, width: artWidth, height: artHeight
        ).integral
        words.frame = CGRect(
            x: isMirrored ? start : start + artWidth + gap, y: middle - height / 2, width: width, height: height).integral
        scroll.contentSize = CGSize(width: room.width, height: max(room.height, whole))
        scroll.isScrollEnabled = whole > room.height + 1
    }
}
