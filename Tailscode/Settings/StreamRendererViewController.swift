import TailscodeCore
import UIKit

/// The mark a feature wears while it is still being proven. Small, quiet and never a warning: it
/// is an invitation with its own footing stated, and something wearing it must still work.
@MainActor
final class AlphaBadge: UILabel {
    init() {
        super.init(frame: .zero)
        text = String(localized: "ALPHA")
        font = Theme.Ramp.font(.panelFootnote)
        textAlignment = .center
        textColor = Theme.Color.special
        backgroundColor = Theme.Color.special.withAlphaComponent(0.14)
        layer.cornerRadius = 5
        layer.cornerCurve = .continuous
        clipsToBounds = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (badge: AlphaBadge, _) in
            badge.textColor = Theme.Color.special
            badge.backgroundColor = Theme.Color.special.withAlphaComponent(0.14)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 12, height: size.height + 4)
    }
}

/// Where Metal Chat is switched on, and where it makes its case.
///
/// The screen leads with the switch and says plainly what the name means and what it buys, then
/// proves it: a reveal cannot be judged from a percentage any more than a haptic can, so below the
/// words both hands run, on the same sentence, from the same clock, one above the other. What the
/// previews write is what the transcript will write: the same pacer, the same gate, the same
/// shared arithmetic, the same two renderers. Touching a preview chooses it too, and the switch
/// throws itself to match.
@MainActor
final class StreamRendererViewController: UIViewController {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var cards: [StreamRendererCard] = []
    private let toggle = MetalChatSwitch()
    private let state = UILabel()
    private var told: String?
    private var link: CADisplayLink?
    private var began: CFTimeInterval = 0
    private let footnote = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = MetalChatWords.name
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        syncSelection()
        NotificationCenter.default.addObserver(
            self, selector: #selector(retune),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        start()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stop()
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = Theme.Spacing.l
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(
                equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(
                equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.xxl),
            stack.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            stack.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
        ])

        stack.addArrangedSubview(hero())
        stack.addArrangedSubview(meaning())
        stack.setCustomSpacing(Theme.Spacing.xl, after: stack.arrangedSubviews[1])
        stack.addArrangedSubview(sideBySide())
        for choice in StreamRenderer.allCases {
            let card = StreamRendererCard(choice: choice)
            card.onPick = { [weak self] in self?.choose(choice) }
            cards.append(card)
            stack.addArrangedSubview(card)
        }
        stack.addArrangedSubview(footnoteLabel())
    }

    /// The name, the switch and what the switch is doing right now, on one pane.
    private func hero() -> UIView {
        let name = UILabel()
        name.text = MetalChatWords.name
        name.font = Theme.Ramp.font(.headline)
        name.adjustsFontForContentSizeCategory = true
        name.setContentHuggingPriority(.required, for: .horizontal)

        let heading = UIStackView(arrangedSubviews: [name, AlphaBadge()])
        heading.axis = .horizontal
        heading.alignment = .center
        heading.spacing = Theme.Spacing.s

        let tagline = UILabel()
        tagline.text = MetalChatWords.tagline
        tagline.font = Theme.Ramp.font(.panelDetail)
        tagline.textColor = Theme.Color.secondaryLabel
        tagline.textAlignment = .center
        tagline.numberOfLines = 0

        toggle.isEnabled = AuroraInkView.isAvailable
        toggle.addTarget(self, action: #selector(thrown), for: .valueChanged)

        state.font = Theme.Ramp.font(.panelFootnote)
        state.textColor = Theme.Color.secondaryLabel
        state.textAlignment = .center
        state.numberOfLines = 0

        let column = UIStackView(arrangedSubviews: [heading, tagline, toggle, state])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = Theme.Spacing.s
        column.setCustomSpacing(Theme.Spacing.xl, after: tagline)
        column.setCustomSpacing(Theme.Spacing.l, after: toggle)
        NSLayoutConstraint.activate([
            tagline.widthAnchor.constraint(lessThanOrEqualTo: column.widthAnchor),
            state.widthAnchor.constraint(lessThanOrEqualTo: column.widthAnchor),
        ])
        return card(column)
    }

    /// What the name means and why it is worth switching on, in the reader's own type size.
    private func meaning() -> UIView {
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = Theme.Spacing.s

        column.addArrangedSubview(heading(MetalChatWords.meaningTitle))
        column.addArrangedSubview(paragraph(MetalChatWords.meaning))
        column.setCustomSpacing(Theme.Spacing.xl, after: column.arrangedSubviews[1])
        column.addArrangedSubview(heading(MetalChatWords.reasonsTitle))
        column.setCustomSpacing(Theme.Spacing.m, after: column.arrangedSubviews[2])
        for reason in MetalChatWords.reasons {
            let row = reasonRow(reason)
            column.addArrangedSubview(row)
            column.setCustomSpacing(Theme.Spacing.l, after: row)
        }
        return card(column)
    }

    private func heading(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.cardTitle)
        label.numberOfLines = 0
        label.accessibilityTraits = .header
        return label
    }

    private func paragraph(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelDetail)
        label.textColor = Theme.Color.secondaryLabel
        label.numberOfLines = 0
        return label
    }

    /// One reason: its mark in the accent on a tile of the same, its title, and the sentence that
    /// earns it. Read as one element, title first.
    private func reasonRow(_ reason: MetalChatWords.Reason) -> UIView {
        let icon = UIImageView(
            image: UIImage(
                systemName: reason.symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)))
        icon.tintColor = Theme.Color.accent
        icon.contentMode = .center
        icon.backgroundColor = Theme.Color.accent.withAlphaComponent(0.14)
        icon.layer.cornerRadius = 10
        icon.layer.cornerCurve = .continuous
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 36),
            icon.heightAnchor.constraint(equalToConstant: 36),
        ])
        registerForTraitChanges([ThemeIdentityTrait.self]) { (_: StreamRendererViewController, _) in
            icon.tintColor = Theme.Color.accent
            icon.backgroundColor = Theme.Color.accent.withAlphaComponent(0.14)
        }

        let title = UILabel()
        title.text = reason.title
        title.font = Theme.Ramp.font(.rowTitleStrong)
        title.numberOfLines = 0

        let column = UIStackView(arrangedSubviews: [title, paragraph(reason.body)])
        column.axis = .vertical
        column.spacing = 2

        let row = UIStackView(arrangedSubviews: [icon, column])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = Theme.Spacing.m
        row.isAccessibilityElement = true
        row.accessibilityLabel = "\(reason.title). \(reason.body)"
        return row
    }

    /// The heading over the two running previews, and how an answer arrives, which is the same
    /// under either hand.
    private func sideBySide() -> UIView {
        let detail = paragraph(
            String(
                localized:
                    "Text does not leave a model the way it is read — it arrives in lumps. Tailscode holds a buffer and plays it out at a speed that changes slowly, so a model that pauses to think reads as a hand slowing rather than a frame dropping. That much is the same either way. What you are choosing is the hand."
            ))
        let column = UIStackView(arrangedSubviews: [heading(MetalChatWords.sideBySideTitle), detail])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0, leading: Theme.Spacing.xs, bottom: 0, trailing: Theme.Spacing.xs)
        column.isLayoutMarginsRelativeArrangement = true
        return column
    }

    /// The screen's one surface idiom: content floating on glass, the same pane the previews are
    /// cut from.
    private func card(_ content: UIView) -> UIView {
        let glass = Theme.Glass.view()
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        glass.translatesAutoresizingMaskIntoConstraints = false

        content.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glass)
        container.addSubview(content)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: Theme.Spacing.l),
            content.bottomAnchor.constraint(
                equalTo: container.bottomAnchor, constant: -Theme.Spacing.l),
            content.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: Theme.Spacing.l),
            content.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        return container
    }

    private func footnoteLabel() -> UILabel {
        footnote.font = Theme.Ramp.font(.panelFootnote)
        footnote.textColor = Theme.Color.secondaryLabel
        footnote.numberOfLines = 0
        footnote.textAlignment = .center
        footnote.text = AuroraInkView.isAvailable ? MetalChatWords.alphaNote : MetalChatWords.unavailable
        return footnote
    }

    /// A preview was touched: the setting follows it and the switch throws itself to match, which
    /// is where the touch is felt.
    private func choose(_ choice: StreamRenderer) {
        guard choice != StreamRendererSetting.choice else { return }
        StreamRendererSetting.set(choice)
        toggle.setOn(choice == .aurora, animated: view.window != nil)
        syncSelection()
    }

    @objc private func thrown() {
        StreamRendererSetting.set(toggle.isOn ? .aurora : .classic)
        syncSelection()
    }

    private func syncSelection() {
        let chosen = StreamRendererSetting.choice
        toggle.setOn(chosen == .aurora, animated: false)
        for card in cards {
            card.setChosen(card.choice == chosen)
            card.setAvailable(card.choice == .classic || AuroraInkView.isAvailable)
        }
        let said = AuroraInkView.isAvailable ? MetalChatWords.state(on: chosen == .aurora) : MetalChatWords.unavailable
        guard told != said else { return }
        let first = told == nil
        told = said
        if first || view.window == nil || UIAccessibility.isReduceMotionEnabled {
            state.text = said
        } else {
            retell()
        }
    }

    /// The caption under the switch says its new sentence once the old one has gone: two
    /// sentences of different lengths, centred and crossfaded, read as one smudge of both.
    private func retell() {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            self.state.alpha = 0
        } completion: { _ in
            self.state.text = self.told
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
                self.state.alpha = 1
            }
        }
    }

    /// One clock for both previews. Two hands writing the same sentence are only comparable if they
    /// are writing it at the same moment, and two display links drifting a frame apart would put
    /// the difference between them in the wrong place. The rate is the one every cascade in this
    /// client runs at (`CAFrameRateRange.cascadeTempo`) rather than a number this screen picked,
    /// because a preview that wrote at a different rate from the transcript would be a picture of
    /// a hand nobody's answers are written by.
    ///
    /// A reader who has asked for less movement is handed the sentence whole instead of a blank
    /// card: reduced motion drops the movement and nothing else, and the words standing still are
    /// exactly what the transcript gives them under the same setting.
    private func start() {
        guard link == nil else { return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            for card in cards { card.settle() }
            return
        }
        began = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = .cascadeTempo
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Reads the reader's mind again when they change it while this screen is up.
    ///
    /// These two previews loop for as long as the screen is open, which makes them among the
    /// longest-running motion in the app, and a decision taken once when the screen appeared would
    /// leave both hands writing under a preference already changed — or leave a reader who allowed
    /// movement back looking at two cards that never move again. A screen nobody is on has no
    /// clock to re-decide; it decides on its way in.
    @objc private func retune() {
        guard view.window != nil else { return }
        stop()
        start()
    }

    private func stop() {
        link?.invalidate()
        link = nil
        for card in cards { card.rest() }
    }

    @objc private func tick(_ link: CADisplayLink) {
        for card in cards { card.advance(to: link.timestamp, since: began) }
    }
}

/// One hand, running.
@MainActor
final class StreamRendererCard: UIControl {
    let choice: StreamRenderer

    private let glass = Theme.Glass.view()
    private let preview: StreamRendererPreview
    private let name = UILabel()
    private let summary = UILabel()
    private let mark = UIImageView()
    private let badge = AlphaBadge()
    private var chosen = false

    var onPick: (() -> Void)?

    init(choice: StreamRenderer) {
        self.choice = choice
        preview = StreamRendererPreview(choice: choice)
        super.init(frame: .zero)
        build()
        addTarget(self, action: #selector(picked), for: .touchUpInside)
        accessibilityTraits = .button
        answersPointer(cornerRadius: Theme.Radius.card)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { showsPress(isHighlighted) }
    }

    private func build() {
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)

        name.text = choice.title
        name.font = Theme.Ramp.font(.cardTitle)
        name.setContentHuggingPriority(.required, for: .horizontal)

        summary.text = choice.summary
        summary.font = Theme.Ramp.font(.panelDetail)
        summary.textColor = Theme.Color.secondaryLabel
        summary.numberOfLines = 0

        mark.contentMode = .scaleAspectFit
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.tintColor = Theme.Color.accent

        badge.isHidden = !choice.isAlpha

        let heading = UIStackView(arrangedSubviews: [name, badge, spacer(), mark])
        heading.axis = .horizontal
        heading.alignment = .center
        heading.spacing = Theme.Spacing.s

        let column = UIStackView(arrangedSubviews: [preview, heading, summary])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.isUserInteractionEnabled = false
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)

        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.l),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.l),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
        ])
    }

    private func spacer() -> UIView {
        let view = UIView()
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func setChosen(_ value: Bool) {
        chosen = value
        mark.image = UIImage(
            systemName: value ? "checkmark.circle.fill" : "circle",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .regular))
        mark.tintColor = value ? Theme.Color.accent : Theme.Color.tertiaryLabel
        layer.borderWidth = value ? 1.5 : 0
        layer.borderColor = value ? Theme.Color.accent.cgColor : nil
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        accessibilityLabel = choice.spoken
        accessibilityValue =
            value ? String(localized: "Selected") : String(localized: "Not selected")
    }

    /// A hand this device cannot run is shown and refused rather than hidden: a preview nobody can
    /// pick still says what the choice would have been, and a row that vanished would read as a
    /// version of the app missing a feature rather than as a device without the hardware.
    func setAvailable(_ value: Bool) {
        isEnabled = value
        alpha = value ? 1 : 0.45
        if !value {
            accessibilityValue = String(localized: "Unavailable on this device")
        }
    }

    func advance(to time: CFTimeInterval, since began: CFTimeInterval) {
        preview.advance(to: time, since: began)
    }

    func rest() { preview.rest() }

    func settle() { preview.settle() }

    @objc private func picked() { onPick?() }
}
