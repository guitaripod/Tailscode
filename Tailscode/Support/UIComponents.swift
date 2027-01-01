import TailscodeCore
import UIKit

extension UIView {
    /// Puts the view in `host` and holds it to all four of its edges.
    func pin(to host: UIView) {
        translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: host.topAnchor), bottomAnchor.constraint(equalTo: host.bottomAnchor),
            leadingAnchor.constraint(equalTo: host.leadingAnchor), trailingAnchor.constraint(equalTo: host.trailingAnchor),
        ])
    }
}

final class PrimaryButton: UIButton {
    private lazy var work = ButtonWorkMark(on: self, tint: Theme.Color.onAccent)

    init(title: String) {
        super.init(frame: .zero)
        var config = Theme.Glass.buttonConfiguration(prominent: true)
        config.title = title
        config.cornerStyle = .large
        config.buttonSize = .large
        configuration = config
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A press that is out keeps the button's own colour, with the mark of the work drawn in what reads on it: on the
    /// grey of a disabled button that mark could not be seen.
    func setLoading(_ loading: Bool) {
        work.show(loading, on: self)
        isEnabled = true
        isUserInteractionEnabled = !loading
    }

    func setTitle(_ title: String) {
        configuration?.title = title
    }
}

/// The same shape as ``PrimaryButton`` without the claim: only one action on a
/// screen can be the primary one.
final class SecondaryButton: UIButton {
    private lazy var work = ButtonWorkMark(on: self, tint: Theme.Color.label)

    init(title: String) {
        super.init(frame: .zero)
        var config = Theme.Glass.buttonConfiguration()
        config.title = title
        config.baseForegroundColor = Theme.Color.label
        config.cornerStyle = .large
        config.buttonSize = .large
        configuration = config
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func setLoading(_ loading: Bool) {
        work.show(loading, on: self)
        isEnabled = !loading
    }

    func setTitle(_ title: String) {
        configuration?.title = title
    }
}

final class FormField: UIView {
    let textField = UITextField()
    /// Fired by the keyboard's return key, so a form can be submitted without
    /// dismissing the keyboard and hunting for the button.
    var onSubmit: (() -> Void)?
    private let titleLabel = UILabel()
    private let revealButton = UIButton(type: .system)

    init(
        title: String,
        placeholder: String,
        secure: Bool = false,
        keyboard: UIKeyboardType = .default,
        contentType: UITextContentType? = nil,
        capitalization: UITextAutocapitalizationType = .none,
        returnKey: UIReturnKeyType = .done
    ) {
        super.init(frame: .zero)
        titleLabel.text = title.localizedUppercase
        titleLabel.font = Theme.Ramp.font(.panelFootnote)
        titleLabel.textColor = Theme.Color.secondaryLabel
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityLabel = title

        textField.placeholder = placeholder
        textField.borderStyle = .roundedRect
        textField.isSecureTextEntry = secure
        textField.keyboardType = keyboard
        textField.textContentType = contentType
        textField.autocapitalizationType = capitalization
        textField.autocorrectionType = .no
        textField.spellCheckingType = .no
        textField.returnKeyType = returnKey
        textField.enablesReturnKeyAutomatically = false
        textField.clearButtonMode = secure ? .never : .whileEditing
        textField.font = Theme.Ramp.font(.answer)
        textField.adjustsFontForContentSizeCategory = true
        textField.accessibilityLabel = title
        textField.addAction(UIAction { [weak self] _ in self?.onSubmit?() }, for: .primaryActionTriggered)

        let stack = UIStackView(arrangedSubviews: [titleLabel, textField])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        if secure { installRevealButton() }
    }

    /// A password typed blind on a phone is the most common reason a correct
    /// password is reported wrong, so a secure field can always show itself.
    private func installRevealButton() {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(
            systemName: "eye",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .regular))
        config.baseForegroundColor = Theme.Color.secondaryLabel
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Theme.Spacing.s, bottom: 0, trailing: Theme.Spacing.s)
        revealButton.configuration = config
        revealButton.accessibilityLabel = String(localized: "Show password")
        revealButton.frame = CGRect(x: 0, y: 0, width: 44, height: 34)
        revealButton.addAction(UIAction { [weak self] _ in self?.toggleReveal() }, for: .touchUpInside)
        textField.rightView = revealButton
        textField.rightViewMode = .always
    }

    private func toggleReveal() {
        Theme.Haptics.selection()
        let revealing = textField.isSecureTextEntry
        textField.isSecureTextEntry = !revealing
        revealButton.configuration?.image = UIImage(
            systemName: revealing ? "eye.slash" : "eye",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .regular))
        revealButton.accessibilityLabel =
            revealing ? String(localized: "Hide password") : String(localized: "Show password")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var text: String { textField.text ?? "" }
    func setText(_ value: String) { textField.text = value }
}

final class EmptyStateView: UIView {
    init(symbol: String, title: String, message: String) {
        super.init(frame: .zero)
        let image = UIImageView(
            image: UIImage(systemName: symbol, withConfiguration:
                UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)))
        image.tintColor = Theme.Color.tertiaryLabel
        image.contentMode = .scaleAspectFit

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.textColor = Theme.Color.label
        titleLabel.textAlignment = .center

        let messageLabel = UILabel()
        messageLabel.text = message
        messageLabel.font = Theme.Ramp.font(.panelLabel)
        messageLabel.textColor = Theme.Color.secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [image, titleLabel, messageLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Theme.Spacing.xl),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Theme.Spacing.xl),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

final class BannerView: UIView {
    private let glass = Theme.Glass.view()
    private let icon = UIImageView()
    private let label = UILabel()
    private var visible = false
    private var announced: String?

    init() {
        super.init(frame: .zero)
        isHidden = true
        isAccessibilityElement = true
        accessibilityTraits = .button

        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        addSubview(glass)

        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)

        label.font = Theme.Ramp.font(.panelDetail)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .left
        label.numberOfLines = 3
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.xs),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.xs),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),

            icon.leadingAnchor.constraint(equalTo: glass.leadingAnchor, constant: Theme.Spacing.m),
            icon.centerYAnchor.constraint(equalTo: glass.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20),

            label.topAnchor.constraint(equalTo: glass.topAnchor, constant: Theme.Spacing.s),
            label.bottomAnchor.constraint(equalTo: glass.bottomAnchor, constant: -Theme.Spacing.s),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Theme.Spacing.s),
            label.trailingAnchor.constraint(equalTo: glass.trailingAnchor, constant: -Theme.Spacing.m),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// - Parameter hint: what a press on the banner does, spoken after the words, because the
    ///   banner is a button and a screen reader cannot see that.
    func show(
        _ text: String, color: UIColor, symbol: String = "wifi.exclamationmark",
        hint: String? = nil
    ) {
        label.text = text
        accessibilityLabel = text
        accessibilityHint = hint
        if announced != text {
            announced = text
            UIAccessibility.post(notification: .announcement, argument: text)
        }
        label.textColor = color
        icon.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        icon.tintColor = color
        Theme.Glass.tint(glass, with: color)
        guard !visible else { return }
        visible = true
        isHidden = false
        guard !UIAccessibility.isReduceMotionEnabled else {
            alpha = 1
            transform = .identity
            return
        }
        alpha = 0
        transform = CGAffineTransform(translationX: 0, y: -12)
        UIView.animate(
            withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4
        ) {
            self.alpha = 1
            self.transform = .identity
        }
    }

    func hide() {
        guard visible else { return }
        visible = false
        announced = nil
        guard !UIAccessibility.isReduceMotionEnabled else {
            alpha = 0
            isHidden = true
            transform = .identity
            return
        }
        UIView.animate(
            withDuration: 0.2,
            animations: {
                self.alpha = 0
                self.transform = CGAffineTransform(translationX: 0, y: -12)
            },
            completion: { _ in
                guard !self.visible else { return }
                self.isHidden = true
                self.transform = .identity
            })
    }
}

/// Empty-chat hero with tappable glass prompt-starter chips.
final class ChatEmptyStateView: UIView {
    var onSuggestion: ((String) -> Void)?

    private let scroll = UIScrollView()
    private var contentHeights: [NSLayoutConstraint] = []

    /// How much of the bottom edge the chat's own chrome covers, so the starters are centred in
    /// what can be seen and a large type size can scroll the last one clear of the facts row.
    var bottomClearance: CGFloat = 0 {
        didSet {
            guard abs(bottomClearance - oldValue) > 0.5 else { return }
            scroll.contentInset.bottom = bottomClearance
            contentHeights.forEach { $0.constant = -bottomClearance }
        }
    }

    init() {
        super.init(frame: .zero)
        let image = UIImageView(
            image: UIImage(
                systemName: "sparkles",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 40, weight: .regular)))
        image.tintColor = Theme.Color.accent
        image.contentMode = .scaleAspectFit

        let titleLabel = UILabel()
        titleLabel.text = ChatSuggestion.headline
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.textColor = Theme.Color.label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [image, titleLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.m
        stack.setCustomSpacing(Theme.Spacing.xl, after: titleLabel)

        for suggestion in ChatSuggestion.all {
            var config = Theme.Glass.buttonConfiguration()
            config.image = UIImage(
                systemName: suggestion.symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
            config.title = suggestion.title
            config.imagePadding = Theme.Spacing.s
            config.baseForegroundColor = Theme.Color.label
            let metrics = UIFontMetrics(forTextStyle: .body)
            let vertical = metrics.scaledValue(for: 10)
            let horizontal = metrics.scaledValue(for: 14)
            config.contentInsets = NSDirectionalEdgeInsets(
                top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
            let button = UIButton(configuration: config)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: TouchSlop.hit).isActive = true
            button.addAction(
                UIAction { [weak self] _ in
                    Theme.Haptics.selection()
                    self?.onSuggestion?(suggestion.prompt)
                }, for: .touchUpInside)
            stack.addArrangedSubview(button)
            stack.setCustomSpacing(Theme.Spacing.s, after: button)
        }

        arrange(stack)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (view: ChatEmptyStateView, _) in view.arrange(stack)
        }
        scroll.alwaysBounceVertical = false
        scroll.showsVerticalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        addSubview(scroll)
        let content = scroll.contentLayoutGuide
        let frame = scroll.frameLayoutGuide
        let floor = content.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor)
        let settled = content.heightAnchor.constraint(equalTo: frame.heightAnchor)
        settled.priority = .defaultLow
        contentHeights = [floor, settled]
        NSLayoutConstraint.activate([
            floor,
            settled,
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.widthAnchor.constraint(equalTo: frame.widthAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: Theme.Spacing.xl),
            stack.bottomAnchor.constraint(
                lessThanOrEqualTo: content.bottomAnchor, constant: -Theme.Spacing.xl),
            content.heightAnchor.constraint(
                greaterThanOrEqualTo: stack.heightAnchor, constant: 2 * Theme.Spacing.xl),
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: -Theme.Spacing.xl)
                .withPriority(.defaultHigh),
            stack.leadingAnchor.constraint(
                greaterThanOrEqualTo: content.leadingAnchor, constant: Theme.Spacing.xl),
            stack.trailingAnchor.constraint(
                lessThanOrEqualTo: content.trailingAnchor, constant: -Theme.Spacing.xl),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Starters are centred while their words fit on a line each, and take the full width once the
    /// reader's type is large enough that a centred capsule would wrap a title into a circle.
    private func arrange(_ stack: UIStackView) {
        stack.alignment =
            traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .fill : .center
    }
}

/// One line over the work, gone again by itself. With an offer it stays long enough to be read and
/// answered, on a button beside the words.
final class ToastView: UIView {
    /// What stands behind the words: glass over a page of text, and a thick material over pictures, which
    /// glass lets through until neither can be read.
    enum Ground {
        case glass
        case material
    }

    private let glass: UIVisualEffectView
    private let label = UILabel()
    private var autoHideTask: Task<Void, Never>?
    private let offer: StudioOffer?
    private var slide: CGFloat = 10

    /// The words give up their one line only to the edge of the screen. A stack shares its width among
    /// everything in it that could wrap, a button's title included, and would fold a short sentence to
    /// the width of the word beside it.
    private static let keepsLine = UILayoutPriority(999)

    init(message: String, offer: StudioOffer? = nil, on ground: Ground = .glass) {
        self.offer = offer
        glass =
            ground == .glass
            ? Theme.Glass.view() : UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true

        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.layer.cornerRadius = Theme.Radius.control
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        addSubview(glass)

        label.text = message
        label.font = Theme.Ramp.font(.panelLabel)
        label.textColor = ground == .glass ? Theme.Color.onGlass : Theme.Color.label
        label.textAlignment = .center
        label.numberOfLines = 4
        label.setContentCompressionResistancePriority(Self.keepsLine, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [label])
        row.spacing = Theme.Spacing.m
        row.alignment = .center
        row.axis =
            traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        row.translatesAutoresizingMaskIntoConstraints = false
        if let offer { row.addArrangedSubview(button(for: offer)) }
        addSubview(row)

        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),

            row.topAnchor.constraint(equalTo: topAnchor, constant: offer == nil ? Theme.Spacing.m : 4),
            row.bottomAnchor.constraint(
                equalTo: bottomAnchor, constant: offer == nil ? -Theme.Spacing.m : -4),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            row.trailingAnchor.constraint(
                equalTo: trailingAnchor, constant: offer == nil ? -Theme.Spacing.l : -Theme.Spacing.xs),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func button(for offer: StudioOffer) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        var title = AttributedString(offer.title)
        title.font = Theme.Ramp.font(.control)
        config.attributedTitle = title
        let button = UIButton(
            configuration: config,
            primaryAction: UIAction { [weak self] _ in
                Theme.Haptics.tap()
                offer.perform()
                self?.leave()
            })
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }

    func flash(in parent: UIView, above anchor: NSLayoutYAxisAnchor, duration: TimeInterval = 2.0) {
        enter(
            parent, from: 10, at: bottomAnchor.constraint(equalTo: anchor, constant: -Theme.Spacing.m),
            duration: duration)
    }

    /// Comes down from the top of a window, the way the system's own banners do, for a line about
    /// something that is not on this screen: the foot of one is where its own controls are.
    func drop(in window: UIWindow, duration: TimeInterval = 4.0) {
        enter(
            window, from: -10,
            at: topAnchor.constraint(
                equalTo: window.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.s),
            duration: duration)
    }

    private func enter(
        _ parent: UIView, from offset: CGFloat, at edge: NSLayoutConstraint, duration: TimeInterval
    ) {
        autoHideTask?.cancel()
        for case let earlier as ToastView in parent.subviews where earlier !== self { earlier.leave() }
        parent.addSubview(self)
        NSLayoutConstraint.activate([
            centerXAnchor.constraint(equalTo: parent.safeAreaLayoutGuide.centerXAnchor), edge,
            widthAnchor.constraint(
                lessThanOrEqualTo: parent.safeAreaLayoutGuide.widthAnchor,
                constant: -2 * Theme.Spacing.l),
        ])
        slide = offset
        alpha = 0
        transform = CGAffineTransform(translationX: 0, y: offset)
        isHidden = false
        UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseOut) {
            self.alpha = 1
            self.transform = .identity
        }
        let stay = offer == nil ? duration : max(duration, UIAccessibility.isVoiceOverRunning ? 15 : 6)
        autoHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(stay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.leave()
        }
    }

    func leave() {
        autoHideTask?.cancel()
        isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.2, animations: {
            self.alpha = 0
            self.transform = CGAffineTransform(translationX: 0, y: self.slide)
        }, completion: { _ in
            self.removeFromSuperview()
        })
    }
}

final class AttachmentChip: UIView {
    let onRemove: () -> Void
    /// Takes what is attached to the Studio, for a picture or a clip.
    private var studio: (errands: [StudioErrand], act: @MainActor (StudioErrand) -> Void)?

    /// Offers the Studio under a long press, and as actions to VoiceOver.
    func offerStudio(_ errands: [StudioErrand], act: @escaping @MainActor (StudioErrand) -> Void) {
        guard !errands.isEmpty else { return }
        studio = (errands, act)
        addInteraction(UIContextMenuInteraction(delegate: self))
        accessibilityCustomActions = errands.map { errand in
            UIAccessibilityCustomAction(name: errand.title) { _ in
                act(errand)
                return true
            }
        }
    }

    /// The chip of a file the upload desk carries: its first frame, and its length and size or how
    /// far it has come. A press on a video plays it.
    convenience init(carrying attachment: PendingAttachment, onRemove: @escaping () -> Void) {
        let poster = AttachmentPoster(attachment)
        self.init(label: attachment.name, detail: poster.detail, front: poster, onRemove: onRemove)
        poster.onDetail = { [weak self] in self?.detailLabel.text = $0 }
        guard attachment.isVideo else { return }
        carried = attachment
        addGestureRecognizer(PressGesture(target: self, action: #selector(play)))
    }

    private var carried: PendingAttachment?
    private let detailLabel = UILabel()

    @objc private func play() {
        carried.map { AttachmentPoster.play($0, from: self) }
    }

    init(
        label: String, detail: String? = nil, image: UIImage? = nil, front: UIView? = nil,
        onRemove: @escaping () -> Void
    ) {
        self.onRemove = onRemove
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.secondaryBackground
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous

        let iconView: UIView
        if let front {
            iconView = front
        } else if let image {
            let iv = UIImageView(image: image)
            iv.contentMode = .scaleAspectFill
            iv.clipsToBounds = true
            iv.layer.cornerRadius = 4
            iv.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                iv.widthAnchor.constraint(equalToConstant: 28),
                iv.heightAnchor.constraint(equalToConstant: 28),
            ])
            iconView = iv
        } else {
            let iv = UIImageView(image: UIImage(
                systemName: "doc",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)))
            iv.tintColor = Theme.Color.secondaryLabel
            iv.contentMode = .scaleAspectFit
            iv.translatesAutoresizingMaskIntoConstraints = false
            iconView = iv
        }

        let titleLabel = UILabel()
        titleLabel.text = label
        titleLabel.font = Theme.Ramp.font(.panelFootnote)
        titleLabel.textColor = Theme.Color.label
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        detailLabel.text = detail
        detailLabel.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 12, weight: .regular))
        detailLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(detailLabel)

        let removeButton = UIButton(type: .system)
        var removeConfig = UIButton.Configuration.plain()
        removeConfig.image = UIImage(
            systemName: "xmark.circle.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium))
        removeConfig.baseForegroundColor = Theme.Color.tertiaryLabel
        removeConfig.contentInsets = .zero
        removeButton.configuration = removeConfig
        removeButton.translatesAutoresizingMaskIntoConstraints = false
        removeButton.addAction(UIAction { [weak self] _ in self?.onRemove() }, for: .touchUpInside)

        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(removeButton)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.s),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: Theme.Spacing.s),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: detail == nil ? 480 : 140),
            detailLabel.leadingAnchor.constraint(
                equalTo: titleLabel.trailingAnchor, constant: detail == nil ? 0 : Theme.Spacing.s),
            detailLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            detailLabel.trailingAnchor.constraint(equalTo: removeButton.leadingAnchor, constant: -Theme.Spacing.xs),

            removeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.s),
            removeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: 20),
            removeButton.heightAnchor.constraint(equalToConstant: 20),

            heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

extension AttachmentChip: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let studio else { return nil }
        return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) { [weak self] _ in
            let remove = UIAction(
                title: String(localized: "Remove"), image: UIImage(systemName: "xmark"),
                attributes: .destructive
            ) { _ in self?.onRemove() }
            return UIMenu(children: [StudioCourier.rows(studio.errands, act: studio.act), remove])
        }
    }
}
