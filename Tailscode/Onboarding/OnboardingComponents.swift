import TailscodeCore
import UIKit

/// One step of setup as a card that knows whether it is done. A badge that never
/// changes turns a five-minute, two-machine procedure into a rendered document;
/// this one is a checklist.
@MainActor
final class SetupStepCard: UIView {
    enum Status: Equatable {
        case pending
        case active
        case done
    }

    let content = UIStackView()
    private let badge = UIView()
    private let badgeNumber = UILabel()
    private let badgeCheck = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let statusPill = StatusPillView()
    private let index: Int
    private let total: Int
    private var status: Status = .pending
    private weak var headerText: UIStackView?

    init(index: Int, total: Int, title: String, detail: String) {
        self.index = index
        self.total = total
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.groupedSurface
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous

        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.layer.cornerRadius = 15
        badge.layer.borderWidth = 1.5
        badgeNumber.text = "\(index)"
        badgeNumber.font = Theme.Ramp.font(.control)
        badgeNumber.textAlignment = .center
        badgeNumber.translatesAutoresizingMaskIntoConstraints = false
        badgeCheck.image = UIImage(
            systemName: "checkmark",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold))
        badgeCheck.tintColor = .white
        badgeCheck.contentMode = .center
        badgeCheck.isHidden = true
        badgeCheck.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(badgeNumber)
        badge.addSubview(badgeCheck)

        titleLabel.text = title
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = Theme.Color.label
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityLabel = String(localized: "Step \(index) of \(total): \(title)")

        detailLabel.text = detail
        detailLabel.font = Theme.Ramp.font(.panelDetail)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.numberOfLines = 0

        content.axis = .vertical
        content.spacing = Theme.Spacing.m

        let headerText = UIStackView(arrangedSubviews: [titleLabel, statusPill])
        headerText.axis = .horizontal
        headerText.spacing = Theme.Spacing.s
        headerText.alignment = .center
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(UILayoutPriority(249), for: .horizontal)
        statusPill.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        statusPill.setContentHuggingPriority(.required, for: .horizontal)

        let column = UIStackView(arrangedSubviews: [headerText, detailLabel, content])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.setCustomSpacing(Theme.Spacing.m, after: detailLabel)
        column.translatesAutoresizingMaskIntoConstraints = false

        addSubview(badge)
        addSubview(column)
        NSLayoutConstraint.activate([
            badge.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.l),
            badge.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            badge.widthAnchor.constraint(equalToConstant: 30),
            badge.heightAnchor.constraint(equalToConstant: 30),
            badgeNumber.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            badgeNumber.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
            badgeCheck.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            badgeCheck.centerYAnchor.constraint(equalTo: badge.centerYAnchor),

            column.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.l + Theme.Spacing.xs),
            column.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.l - Theme.Spacing.xs)
                .withPriority(UILayoutPriority(999)),
            badge.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -Theme.Spacing.l),
        ])
        self.headerText = headerText
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: SetupStepCard, _) in
            view.applyStatus(animated: false)
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (view: SetupStepCard, _) in view.applyHeaderAxis()
        }
        applyStatus(animated: false)
        applyHeaderAxis()
    }

    /// A status chip beside the title is one line only while both fit on it. At accessibility
    /// text sizes, or with a chip as long as a tailnet address on a narrow phone, the chip squeezes
    /// the title onto two lines, so the header becomes two rows instead.
    private func applyHeaderAxis() {
        guard let headerText else { return }
        let stacked =
            traitCollection.preferredContentSizeCategory.isAccessibilityCategory || !headerFitsOneLine
        guard (headerText.axis == .vertical) != stacked else { return }
        headerText.axis = stacked ? .vertical : .horizontal
        headerText.alignment = stacked ? .leading : .center
        headerText.spacing = stacked ? Theme.Spacing.xs : Theme.Spacing.s
    }

    /// Measured from what the title and the chip ask for and the width of the column the header
    /// fills, which is placed by this card's own pass and depends on no axis of the header's, so
    /// the answer is there on the first layout and cannot flip the layout back.
    private var headerFitsOneLine: Bool {
        guard let room = headerText?.superview?.bounds.width, room > 0, !statusPill.isHidden else {
            return true
        }
        let wanted =
            titleLabel.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            ).width + Theme.Spacing.s
            + statusPill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        return wanted <= room
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyHeaderAxis()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func setStatus(_ status: Status, animated: Bool = true) {
        guard status != self.status else { return }
        self.status = status
        applyStatus(animated: animated)
    }

    func setDetail(_ text: String?) {
        detailLabel.text = text
        detailLabel.isHidden = text?.isEmpty != false
    }

    func setTitle(_ text: String) {
        guard titleLabel.text != text else { return }
        titleLabel.text = text
        titleLabel.accessibilityLabel = String(localized: "Step \(index) of \(total): \(text)")
    }

    func setPill(_ text: String?, symbol: String = "checkmark.circle.fill", tint: UIColor = Theme.Color.success) {
        statusPill.set(text, symbol: symbol, tint: tint)
        setNeedsLayout()
    }

    /// A step with nothing under its sentence ends at the sentence. An empty stack still takes
    /// the gap in front of it, which left a done step with a taller foot than the steps around it.
    func contentDidChange() {
        content.isHidden = content.arrangedSubviews.isEmpty
        spaceHeader()
    }

    /// The title keeps its sentence close, and a card that follows it with no sentence between stands off it.
    private func spaceHeader() {
        guard let headerText, let column = headerText.superview as? UIStackView else { return }
        let isBare = detailLabel.isHidden && !content.isHidden
        column.setCustomSpacing(isBare ? Theme.Spacing.m : Theme.Spacing.xs, after: headerText)
    }

    private func applyStatus(animated: Bool) {
        let apply = {
            switch self.status {
            case .pending:
                self.badge.backgroundColor = .clear
                self.badge.layer.borderColor = Theme.Color.tertiaryLabel.resolvedColor(
                    with: self.traitCollection).cgColor
                self.badgeNumber.textColor = Theme.Color.tertiaryLabel
                self.badgeNumber.isHidden = false
                self.badgeCheck.isHidden = true
            case .active:
                self.badge.backgroundColor = Theme.Color.accent
                self.badge.layer.borderColor = UIColor.clear.cgColor
                self.badgeNumber.textColor = .white
                self.badgeNumber.isHidden = false
                self.badgeCheck.isHidden = true
            case .done:
                self.badge.backgroundColor = Theme.Color.success
                self.badge.layer.borderColor = UIColor.clear.cgColor
                self.badgeNumber.isHidden = true
                self.badgeCheck.isHidden = false
            }
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            apply()
            return
        }
        UIView.transition(with: badge, duration: 0.25, options: .transitionCrossDissolve, animations: apply)
        if status == .done { badgeCheck.addSymbolEffect(.bounce) }
    }
}

/// A row that becomes a column at accessibility text sizes, where two controls
/// side by side leave each one a few characters wide.
@MainActor
final class AdaptiveRow: UIStackView {
    private let standardAlignment: UIStackView.Alignment

    init(_ views: [UIView], alignment: UIStackView.Alignment = .center) {
        standardAlignment = alignment
        super.init(frame: .zero)
        views.forEach(addArrangedSubview)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (row: AdaptiveRow, _) in row.apply()
        }
        apply()
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    private func apply() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        axis = accessible ? .vertical : .horizontal
        alignment = accessible ? .leading : standardAlignment
        spacing = accessible ? Theme.Spacing.xs : Theme.Spacing.s
    }
}

@MainActor
final class StatusPillView: UIView {
    private let icon = UIImageView()
    private let label = UILabel()
    private let stack = UIStackView()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
        icon.contentMode = .center
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.font = Theme.Ramp.font(.panelFootnote)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingMiddle
        stack.axis = .horizontal
        stack.spacing = Theme.Spacing.xs
        stack.alignment = .center
        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(label)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String?, symbol: String, tint: UIColor) {
        guard let text else {
            isHidden = true
            return
        }
        isHidden = false
        label.text = text
        label.textColor = tint
        icon.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        icon.tintColor = tint
        accessibilityLabel = text
    }
}

/// A command that has to be typed on another machine. Copy only reaches a Mac
/// with Universal Clipboard, so the block can hand the text to anything that
/// takes text — AirDrop, Messages, Mail — and it wraps instead of clipping the
/// one string the user must transcribe exactly.
@MainActor
final class CommandBlockView: UIView {
    var onShare: ((String, UIView) -> Void)?
    var onCopy: (() -> Void)?

    private let command: String
    private let label = UILabel()
    private let copyButton = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)
    private var resetTask: Task<Void, Never>?

    init(command: String, copyLabel: String? = nil, offersShare: Bool = true) {
        self.command = command
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = UIColor(red: 0.07, green: 0.08, blue: 0.09, alpha: 1)
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous

        label.attributedText = Self.render(command)
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.accessibilityAttributedLabel = NSAttributedString(
            string: command,
            attributes: [.accessibilitySpeechPunctuation: true])

        configure(
            copyButton, symbol: "doc.on.doc", label: copyLabel ?? String(localized: "Copy command"))
        configure(
            shareButton, symbol: "square.and.arrow.up",
            label: String(localized: "Send command to another device"))
        shareButton.isHidden = !offersShare
        copyButton.addAction(UIAction { [weak self] _ in self?.copy() }, for: .touchUpInside)
        shareButton.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.tap()
                self.onShare?(self.command, self.shareButton)
            }, for: .touchUpInside)

        let buttons = UIStackView(arrangedSubviews: [copyButton, shareButton])
        buttons.axis = .horizontal
        buttons.spacing = 0
        buttons.translatesAutoresizingMaskIntoConstraints = false

        addSubview(label)
        addSubview(buttons)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            buttons.topAnchor.constraint(equalTo: label.bottomAnchor, constant: Theme.Spacing.xs),
            buttons.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.xs),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.xs),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func configure(_ button: UIButton, symbol: String, label: String) {
        var config = UIButton.Configuration.plain()
        config.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        config.baseForegroundColor = UIColor(white: 0.72, alpha: 1)
        config.contentInsets = NSDirectionalEdgeInsets(top: 11, leading: 11, bottom: 11, trailing: 11)
        button.configuration = config
        button.accessibilityLabel = label
    }

    private func copy() {
        UIPasteboard.general.string = command
        onCopy?()
        Theme.Haptics.success()
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Command copied"))
        setCopyGlyph("checkmark", tint: Theme.Color.success)
        resetTask?.cancel()
        resetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self.setCopyGlyph("doc.on.doc", tint: UIColor(white: 0.72, alpha: 1))
        }
    }

    private func setCopyGlyph(_ symbol: String, tint: UIColor) {
        let apply = { [weak self] in
            self?.copyButton.configuration?.image = UIImage(
                systemName: symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
            self?.copyButton.configuration?.baseForegroundColor = tint
        }
        guard !UIAccessibility.isReduceMotionEnabled else {
            apply()
            return
        }
        UIView.transition(with: copyButton, duration: 0.2, options: .transitionCrossDissolve, animations: apply)
    }

    /// Each line reads as `$ command`, the prompt tinted, forced left-to-right so
    /// a shell command never reverses under an RTL language.
    private static func render(_ command: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let font = Theme.Font.scaledMono(.footnote)
        let promptColor = UIColor(red: 0.40, green: 0.85, blue: 0.55, alpha: 1)
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = .leftToRight
        paragraph.lineSpacing = 2
        let lines = command.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, line) in lines.enumerated() {
            result.append(
                NSAttributedString(
                    string: "$ ",
                    attributes: [.font: font, .foregroundColor: promptColor, .paragraphStyle: paragraph]))
            result.append(
                NSAttributedString(
                    string: String(line),
                    attributes: [
                        .font: font, .foregroundColor: UIColor(white: 0.94, alpha: 1),
                        .paragraphStyle: paragraph,
                    ]))
            if index < lines.count - 1 { result.append(NSAttributedString(string: "\n")) }
        }
        return result
    }
}

/// What is actually wrong, and the one tap that fixes it.
@MainActor
final class DiagnosisCardView: UIView {
    var onAction: (() -> Void)?

    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let actionButton = UIButton(type: .system)
    private let column = UIStackView()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous
        isHidden = true

        icon.contentMode = .center
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)

        titleLabel.font = Theme.Ramp.font(.panelLabel)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        detailLabel.font = Theme.Ramp.font(.panelDetail)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.numberOfLines = 0

        var config = UIButton.Configuration.gray()
        config.cornerStyle = .capsule
        config.buttonSize = .small
        actionButton.configuration = config
        actionButton.isHidden = true
        actionButton.addAction(UIAction { [weak self] _ in self?.onAction?() }, for: .touchUpInside)

        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.alignment = .leading
        column.addArrangedSubview(titleLabel)
        column.addArrangedSubview(detailLabel)
        column.addArrangedSubview(actionButton)
        column.setCustomSpacing(Theme.Spacing.m, after: detailLabel)
        column.translatesAutoresizingMaskIntoConstraints = false

        addSubview(icon)
        addSubview(column)
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            icon.widthAnchor.constraint(equalToConstant: 20),
            column.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Theme.Spacing.s),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ diagnosis: ConnectDiagnosis, tint: UIColor = Theme.Color.warning) {
        icon.image = UIImage(
            systemName: diagnosis.symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        icon.tintColor = tint
        titleLabel.text = diagnosis.title
        titleLabel.textColor = Theme.Color.label
        detailLabel.text = diagnosis.detail
        backgroundColor = tint.withAlphaComponent(0.12)
        if let action = diagnosis.actionTitle {
            actionButton.configuration?.title = action
            actionButton.isHidden = false
        } else {
            actionButton.isHidden = true
        }
        reveal()
        UIAccessibility.post(
            notification: .announcement, argument: "\(diagnosis.title). \(diagnosis.detail)")
    }

    func hide() {
        guard !isHidden else { return }
        isHidden = true
        alpha = 0
    }

    private func reveal() {
        guard isHidden else { return }
        isHidden = false
        guard !UIAccessibility.isReduceMotionEnabled else {
            alpha = 1
            return
        }
        alpha = 0
        transform = CGAffineTransform(translationX: 0, y: -6)
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.3) {
            self.alpha = 1
            self.transform = .identity
        }
    }
}

/// The primary action, docked above the safe area on the page it belongs to, so it is never the
/// thing that scrolled away.
@MainActor
final class OnboardingFooterBar: UIView {
    let primary = PrimaryButton(title: "")
    private let ground = FadeScrimView(fade: Theme.Spacing.l, canvas: Theme.Color.groupedBackground)
    private let secondary = UIButton(type: .system)
    private let stack = UIStackView()
    private var secondaryAction: UIAction?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        ground.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ground)

        secondary.isHidden = true
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xs
        stack.addArrangedSubview(primary)
        stack.addArrangedSubview(secondary)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            ground.topAnchor.constraint(equalTo: topAnchor, constant: -Theme.Spacing.l),
            ground.leadingAnchor.constraint(equalTo: leadingAnchor).withPriority(.defaultHigh),
            ground.trailingAnchor.constraint(equalTo: trailingAnchor).withPriority(.defaultHigh),
            ground.bottomAnchor.constraint(equalTo: bottomAnchor).withPriority(.defaultHigh),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -2 * Theme.Spacing.l),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            stack.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * Theme.Spacing.l)
                .withPriority(UILayoutPriority(999)),
            stack.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -Theme.Spacing.s),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The bar is docked above the keyboard's guide, which rests on the safe area, so a ground that
    /// stopped at the bar's own edges left a strip of passing page under it beside the home
    /// indicator and, held sideways, beside the sensor housing. The ground runs to the edges of the
    /// screen it is on instead, and the buttons stay where the bar is.
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        guard let superview else { return }
        NSLayoutConstraint.activate([
            ground.leadingAnchor.constraint(equalTo: superview.leadingAnchor),
            ground.trailingAnchor.constraint(equalTo: superview.trailingAnchor),
            ground.bottomAnchor.constraint(equalTo: superview.bottomAnchor),
        ])
    }

    var hasContent: Bool { !primary.isHidden || !secondary.isHidden }

    func setPrimaryHidden(_ hidden: Bool) {
        primary.isHidden = hidden
    }

    func setSecondary(title: String?, hint: String? = nil, action: @escaping () -> Void = {}) {
        if let secondaryAction { secondary.removeAction(secondaryAction, for: .touchUpInside) }
        secondaryAction = nil
        guard let title else {
            secondary.isHidden = true
            return
        }
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = Theme.Color.accent
        config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
        secondary.configuration = config
        secondary.accessibilityHint = hint
        secondary.isHidden = false
        let next = UIAction { _ in action() }
        secondaryAction = next
        secondary.addAction(next, for: .touchUpInside)
    }
}
