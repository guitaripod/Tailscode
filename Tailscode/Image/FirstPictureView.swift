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

/// One line for a picture of somebody's own, under the ideas and as wide as two of them. It asks once it is done
/// with, and wears the same mark as an idea that was picked.
private final class FirstPictureLine: UIView, UITextFieldDelegate {
    var onEnd: ((String) -> Void)?

    private let glass = Theme.Glass.view(interactive: false)
    private let mark = UIImageView()
    private let field = UITextField()

    private static let least: CGFloat = 46

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.isUserInteractionEnabled = false
        if #available(iOS 26.0, *) {
            glass.cornerConfiguration = .uniformCorners(radius: .fixed(Self.least / 2))
        } else {
            glass.layer.cornerRadius = Self.least / 2
            glass.layer.cornerCurve = .continuous
            glass.clipsToBounds = true
        }
        mark.tintColor = Theme.Color.accent
        mark.contentMode = .center
        field.delegate = self
        field.returnKeyType = .done
        field.clearButtonMode = .whileEditing
        field.accessibilityLabel = FirstPictureWords.ownWords
        for view in [glass, mark, field] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(greaterThanOrEqualToConstant: Self.least),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            mark.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 13),
            mark.widthAnchor.constraint(greaterThanOrEqualToConstant: 22),
            mark.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ])
        mark.setContentHuggingPriority(.required, for: .horizontal)
        addGestureRecognizer(UITapGestureRecognizer(target: field, action: #selector(becomeFirstResponder)))
        restyle()
        show(nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var words: String { field.text ?? "" }
    var isBeingWritten: Bool { field.isEditing }

    /// Shows what is asked for, and leaves a line that is being written alone.
    func show(_ asked: String?) {
        mark.image = UIImage(
            systemName: asked == nil ? "pencil" : "checkmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(.rowTitle), scale: .medium))
        if !field.isEditing { field.text = asked }
    }

    /// Empties it without a word, for an idea picked in its place.
    func putAway() {
        let end = onEnd
        onEnd = nil
        field.text = nil
        field.resignFirstResponder()
        onEnd = end
    }

    func restyle() {
        let font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 14, weight: .medium))
        field.font = font
        field.textColor = Theme.Color.label
        field.attributedPlaceholder = NSAttributedString(
            string: FirstPictureWords.ownWords, attributes: [.font: font, .foregroundColor: Theme.Color.secondaryLabel])
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func textFieldDidEndEditing(_ textField: UITextField) { onEnd?(words) }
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
    var onExplain: (() -> Void)?
    var onChoose: ((String) -> Void)?
    var onAsk: ((FirstPictureAsk?) -> Void)?
    /// What the machine is asked for first.
    var asked: FirstPictureAsk?
    /// Whether what is asked for first is painted by itself once it can be.
    var paintsFirst = !SteerGate.showsLock
    /// Whether the ideas for a first picture are held back, for somebody who has one of their own written.
    var hidesStarters = false

    private let art = PictureBirthView()
    private let scroll = UIScrollView()
    private let words = UIStackView()
    private let title = UILabel()
    private let body = UILabel()
    private let facts = UIStackView()
    private var factLines: [UILabel] = []
    private let bar = FirstPictureBar()
    private let measure = UILabel()
    private let starters = UIStackView()
    private let startersTitle = UILabel()
    private let startersGrid = StudioStarterGrid()
    private let ownLine = FirstPictureLine()
    private var startersHeight: NSLayoutConstraint!
    private let button = PrimaryButton(title: "")
    private let second = SecondaryButton(title: "")
    private let third = SecondaryButton(title: "")
    private let machines = UIButton(type: .system)
    private let note = UILabel()
    private let quiet = UIButton(type: .system)
    private let explain = UIButton(type: .system)
    private let quietRow = UIStackView()
    /// How much of the page the keyboard covers.
    private var covered: CGFloat = 0
    private(set) var face: FirstPicture?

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
        [startersTitle, startersGrid, ownLine].forEach(starters.addArrangedSubview)
        ownLine.onEnd = { [weak self] words in self?.wrote(words) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardMoved), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        startersHeight = startersGrid.heightAnchor.constraint(equalToConstant: 0)
        startersHeight.isActive = true
        startersGrid.onPick = { [weak self] index in self?.pick(index) }
        [title, body, measure, startersTitle, note].forEach { $0.numberOfLines = 0 }
        title.accessibilityTraits = .header
        for button in [explain, quiet] {
            button.titleLabel?.numberOfLines = 0
            button.titleLabel?.textAlignment = .center
            quietRow.addArrangedSubview(button)
        }
        quietRow.distribution = .fillProportionally
        explain.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.tap()
                self?.onExplain?()
            }, for: .touchUpInside)
        machines.showsMenuAsPrimaryAction = true
        machines.contentHorizontalAlignment = .leading
        [title, body, machines, facts, bar, measure, starters, button, second, third, note, quietRow].forEach(words.addArrangedSubview)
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
        for (button, act) in [(second, \FirstPicture.second), (third, \FirstPicture.third)] {
            button.addAction(
                UIAction { [weak self] _ in
                    guard let act = self?.face?[keyPath: act]?.act else { return }
                    Theme.Haptics.tap()
                    self?.onAct?(act)
                }, for: .touchUpInside)
        }
        quiet.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.tap()
                if self.face?.canStop == true {
                    self.onStop?(self.quiet)
                } else if let aside = self.face?.aside {
                    self.onAct?(aside.act)
                } else {
                    self.onOwn?()
                }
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

    /// Takes over what stands in the line half written, which asks for nothing yet.
    func takeUnfinished() -> String? {
        guard ownLine.isBeingWritten else { return nil }
        let words = ownLine.words
        ownLine.putAway()
        let next = FirstPictureAsk.reading(words)
        return next != asked && (next != nil || asked?.own != nil) ? words : nil
    }

    func restyle() {
        startersGrid.restyle()
        ownLine.restyle()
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
        write(face.second, note: face.secondNote, on: second)
        write(face.third, note: face.thirdNote, on: third)
        set(note, face.note, .panelFootnote, Theme.Color.secondaryLabel)
        writeQuiet(face)
        setNeedsLayout()
    }

    /// Another way to a picture, with what it costs inside the button.
    private func write(_ other: FirstPicture.Button?, note: String?, on button: SecondaryButton) {
        button.isHidden = other == nil
        guard let other else { return }
        button.setTitle(other.title)
        button.configuration?.subtitle = note
        button.configuration?.titleAlignment = .center
        button.configuration?.titlePadding = 2
        button.configuration?.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var next = attributes
            next.font = Theme.Ramp.font(.panelFootnote)
            next.foregroundColor = Theme.Color.secondaryLabel
            return next
        }
        button.accessibilityLabel = other.title
        button.accessibilityValue = note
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
        factLines = []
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

    private static var markWidth: CGFloat { UIFontMetrics.default.scaledValue(for: 24) }

    private func row(_ fact: FirstPicture.Fact) -> UIView {
        let mark = UIImageView(
            image: UIImage(
                systemName: fact.symbol,
                withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(.panelDetail), scale: .medium)))
        mark.tintColor = Theme.Color.accent
        mark.contentMode = .center
        mark.widthAnchor.constraint(equalToConstant: Self.markWidth).isActive = true
        let label = UILabel()
        factLines.append(label)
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
        starters.isHidden = face.phase != .working || hidesStarters
        guard !starters.isHidden else { return }
        set(startersTitle, startersLine, .panelFootnote, Theme.Color.secondaryLabel)
        startersGrid.show(
            FirstPictureIdea.all.map { idea in
                StudioStarter(
                    title: idea.title, detail: "", symbol: idea == asked?.idea ? "checkmark.circle.fill" : idea.symbol)
            })
        ownLine.show(asked?.own)
    }

    private var startersLine: String {
        asked == nil ? FirstPictureWords.chooseFirst : FirstPictureWords.chosenFirst(paints: paintsFirst)
    }

    /// Asks for an idea, or takes it back when it is the one already asked for.
    private func pick(_ index: Int) {
        let idea = FirstPictureIdea.all[index]
        Theme.Haptics.selection()
        ownLine.putAway()
        ask(for: asked?.idea == idea ? nil : .idea(idea))
    }

    /// An empty line takes back only what was written in it, never an idea.
    private func wrote(_ words: String) {
        let next = FirstPictureAsk.reading(words)
        guard next != asked, next != nil || asked?.own != nil else { return }
        ask(for: next)
    }

    private func ask(for next: FirstPictureAsk?) {
        asked = next
        write()
        onAsk?(next)
        UIAccessibility.post(notification: .announcement, argument: startersLine)
    }

    private func writeQuiet(_ face: FirstPicture) {
        let isWorking = face.phase == .working
        quietRow.isHidden = (face.phase == .ready && face.aside == nil) || face.phase == .looking
        quiet.isHidden = isWorking ? !face.canStop : face.isDevice && face.aside == nil
        quiet.configuration = Self.quietLook(
            isWorking ? FirstPictureWords.stop : face.aside?.title ?? FirstPictureWords.ownRenderer)
        explain.configuration = Self.quietLook(FirstPictureWords.howItWorks)
    }

    private static func quietLook(_ title: String) -> UIButton.Configuration {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = Theme.Color.secondaryLabel
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var next = attributes
            next.font = Theme.Ramp.font(.panelDetail)
            return next
        }
        return config
    }

    /// Keeps the line that is being written over the keyboard.
    @objc private func keyboardMoved(_ notice: Notification) {
        guard let end = notice.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let window else { return }
        let over = convert(window.convert(end, from: window.screen.coordinateSpace), from: window)
        covered = ownLine.isBeingWritten ? max(0, scroll.frame.maxY - over.minY) : 0
        setNeedsLayout()
        UIView.animate(withDuration: 0.3) {
            self.layoutIfNeeded()
            guard self.covered > 0 else { return }
            let line = self.ownLine.convert(self.ownLine.bounds, to: self.scroll)
            self.scroll.scrollRectToVisible(line.insetBy(dx: 0, dy: -Theme.Spacing.m), animated: false)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let room = bounds.inset(by: safeAreaInsets)
        guard room.width > 0, room.height > 0 else { return }
        scroll.frame = room
        let isBeside = room.width > room.height * 1.05 || room.width > 820
        isBeside ? layBeside(room.size) : layUnder(room.size)
        scroll.contentInset.bottom = covered
        if covered > 0 { scroll.isScrollEnabled = true }
    }

    private func wordsHeight(within width: CGFloat) -> CGFloat {
        if !starters.isHidden { startersHeight.constant = startersGrid.height(within: width) }
        tellFactsTheirWidth(within: width)
        return ceil(
            words.systemLayoutSizeFitting(
                CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height)
    }

    /// A fact that takes two lines is measured as two only by a label that knows how wide it will stand.
    private func tellFactsTheirWidth(within width: CGFloat) {
        let line = width - Self.markWidth - Theme.Spacing.s
        for label in factLines where label.preferredMaxLayoutWidth != line { label.preferredMaxLayoutWidth = line }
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
