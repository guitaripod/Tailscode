import MidgarCore
import TailscodeCore
import UIKit

/// The pieces the Your model page is laid from. A card is a plain fill: the page has many of them and moves while
/// a model writes, and a pane of glass costs a pass of its own on every frame.
@MainActor
enum YourModelParts {
    static func label(_ text: String, _ role: TypeRole, isQuiet: Bool = false) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(role)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = isQuiet ? Theme.Color.secondaryLabel : Theme.Color.label
        label.numberOfLines = 0
        return label
    }

    static func section(_ title: String, _ body: UIView) -> UIView {
        let heading = label(title.uppercased(), .sectionLabel, isQuiet: true)
        heading.accessibilityTraits = .header
        let column = UIStackView(arrangedSubviews: [inset(heading), body])
        column.axis = .vertical
        column.spacing = 8
        return column
    }

    private static func inset(_ view: UIView) -> UIView {
        let holder = UIStackView(arrangedSubviews: [view])
        holder.isLayoutMarginsRelativeArrangement = true
        holder.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4)
        return holder
    }

    static func card(_ content: UIView, padding: CGFloat = 16) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.Color.groupedSurface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        content.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(content)
        let bottom = content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -padding)
        bottom.priority = .init(999)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: padding),
            bottom,
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: padding),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -padding),
        ])
        return card
    }

    /// A drawing, a title and what it means, with something at the end.
    static func row(symbol: String, title: String, detail: String, isLit: Bool = false, trailing: UIView?) -> UIView {
        let glyph = UIImageView(image: UIImage(systemName: symbol))
        glyph.tintColor = isLit ? Theme.Color.accent : Theme.Color.secondaryLabel
        glyph.contentMode = .scaleAspectFit
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        glyph.widthAnchor.constraint(equalToConstant: 30).isActive = true
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        let words = UIStackView(arrangedSubviews: [label(title, .rowTitle), label(detail, .panelDetail, isQuiet: true)])
        words.axis = .vertical
        words.spacing = 2
        let row = UIStackView(arrangedSubviews: [glyph, words] + (trailing.map { [$0] } ?? []))
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 9, leading: 0, bottom: 9, trailing: 0)
        if trailing is UISwitch { return row }
        row.isAccessibilityElement = true
        row.accessibilityLabel = [title, detail, (trailing as? UILabel)?.text].compactMap(\.self).joined(separator: ". ")
        return row
    }

    static func button(_ title: String, isMain: Bool = false, _ action: @escaping () -> Void) -> UIButton {
        var look = isMain ? UIButton.Configuration.filled() : .gray()
        look.title = title
        look.cornerStyle = .capsule
        look.contentInsets = NSDirectionalEdgeInsets(top: 11, leading: 18, bottom: 11, trailing: 18)
        if isMain {
            look.baseBackgroundColor = Theme.Color.accent
            look.baseForegroundColor = Theme.Color.onAccent
        }
        let button = UIButton(configuration: look)
        button.titleLabel?.numberOfLines = 0
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    /// Something worth a press, with what it is for.
    static func offer(_ title: String, _ body: String, _ action: String, _ press: @escaping () -> Void) -> UIView {
        let column = UIStackView(arrangedSubviews: [label(title, .cardTitle), label(body, .panelDetail, isQuiet: true), button(action, isMain: true, press)])
        column.axis = .vertical
        column.spacing = 8
        return column
    }
}

/// A part of the page that is one line until somebody wants it, and filled only then.
@MainActor
final class YourModelFold: UIStackView {
    var isOpen: Bool { !content.isHidden }
    var onToggle: (() -> Void)?
    private let head = UIControl()
    private let content = UIStackView()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.down"))

    init(title: String, detail: String) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 14
        content.axis = .vertical
        content.spacing = 14
        content.isHidden = true
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = UIStackView(arrangedSubviews: [
            YourModelParts.label(title, .cardTitle), YourModelParts.label(detail, .panelDetail, isQuiet: true),
        ])
        words.axis = .vertical
        words.spacing = 2
        let row = UIStackView(arrangedSubviews: [words, chevron])
        row.alignment = .center
        row.spacing = 12
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        head.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: head.topAnchor), row.bottomAnchor.constraint(equalTo: head.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: head.leadingAnchor), row.trailingAnchor.constraint(equalTo: head.trailingAnchor),
        ])
        head.isAccessibilityElement = true
        head.accessibilityLabel = title
        head.accessibilityHint = detail
        head.accessibilityTraits = .button
        head.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .touchUpInside)
        addArrangedSubview(head)
        addArrangedSubview(content)
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    func fill(_ views: [UIView]) {
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views.forEach(content.addArrangedSubview)
    }

    private func toggle() {
        Theme.Haptics.selection()
        content.isHidden.toggle()
        let isOpen = !content.isHidden
        head.accessibilityValue = isOpen ? Localized.text("Open") : nil
        content.alpha = 0
        UIView.animate(withDuration: 0.25) {
            self.chevron.transform = isOpen ? CGAffineTransform(rotationAngle: .pi) : .identity
            self.content.alpha = 1
        }
        onToggle?()
    }
}

/// The head of the page: who writes, what that costs and where it runs, and the one button where something is
/// missing.
@MainActor
final class YourModelHeroView: UIStackView {
    var onPress: ((YourModelPage.Action) -> Void)?
    private let glyph = UIImageView(image: UIImage(systemName: "sparkles"))
    private let title = UILabel()
    private let body = YourModelParts.label("", .cardBody, isQuiet: true)
    private let facts = UIStackView()
    private let bar = UIProgressView(progressViewStyle: .default)
    private lazy var button = YourModelParts.button("", isMain: true) { [weak self] in
        guard let self, let action = page?.action?.kind else { return }
        onPress?(action)
    }
    private var page: YourModelPage?

    init() {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 10
        alignment = .fill
        glyph.contentMode = .left
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .largeTitle, scale: .medium)
        title.font = Theme.Font.display(.title1, weight: .bold)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = Theme.Color.label
        title.numberOfLines = 0
        title.accessibilityTraits = .header
        facts.axis = .vertical
        facts.spacing = 8
        bar.progressTintColor = Theme.Color.accent
        for view in [glyph, title, body, facts, bar, button] { addArrangedSubview(view) }
        setCustomSpacing(18, after: body)
        setCustomSpacing(18, after: facts)
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4)
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    func draw(_ next: YourModelPage) {
        let last = page
        page = next
        title.text = next.title
        body.text = next.body
        glyph.tintColor = next.tone == .ready ? Theme.Color.accent : Theme.Color.secondaryLabel
        breathe(next.tone == .working)
        button.isHidden = next.action == nil
        if let action = next.action { button.configuration?.title = action.title }
        bar.isHidden = next.progress == nil
        if let progress = next.progress { bar.setProgress(Float(progress), animated: last?.progress != nil) }
        guard last?.facts != next.facts else { return }
        facts.isHidden = next.facts.isEmpty
        facts.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for fact in next.facts { facts.addArrangedSubview(Self.line(fact)) }
    }

    /// The glyph breathes while something is under way, on the render server alone.
    private func breathe(_ on: Bool) {
        glyph.layer.removeAnimation(forKey: "breathe")
        guard on, !UIAccessibility.isReduceMotionEnabled else { return }
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        breath.fromValue = 1
        breath.toValue = 0.35
        breath.duration = 0.9
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        glyph.layer.add(breath, forKey: "breathe")
    }

    private static func line(_ fact: YourModelPage.Fact) -> UIView {
        let glyph = UIImageView(image: UIImage(systemName: symbol(fact.kind)))
        glyph.tintColor = Theme.Color.accent
        glyph.contentMode = .center
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .large)
        glyph.widthAnchor.constraint(equalToConstant: 26).isActive = true
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [glyph, YourModelParts.label(fact.text, .cardBody)])
        row.spacing = 8
        row.alignment = .center
        return row
    }

    private static func symbol(_ kind: YourModelPage.Fact.Kind) -> String {
        switch kind {
        case .free: "tag.fill"
        case .stays: "lock.fill"
        case .offline: "airplane"
        case .rests: "moon.fill"
        case .size: "arrow.down.circle.fill"
        case .removable: "trash.fill"
        }
    }
}

/// What the model does, on a real turn: the commands an agent ran fold into what a person reads. A light runs
/// down the commands while the model reads them, and they gather into the telling when it lands. Everything that
/// moves is a transform or an opacity handed to the render server whole, so the main thread draws no frame of it.
@MainActor
final class YourModelShowView: UIView {
    var onAgain: (() -> Void)?
    private let lines: [UILabel]
    private let log = UIStackView()
    private let told = UIStackView()
    private let title = YourModelParts.label("", .panelTitle)
    private let now = YourModelParts.label("", .cardBody)
    private let caption = YourModelParts.label("", .panelFootnote, isQuiet: true)
    private lazy var again = YourModelParts.button(YourModelPageWords.tellAgain) { [weak self] in
        Theme.Haptics.tap()
        self?.onAgain?()
    }
    private var show: YourModelShow?

    private static let rest: Float = 0.7

    init() {
        lines = YourModelShow.lines.map { line in
            let label = UILabel()
            label.text = line.text
            label.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 12.5, weight: .regular))
            label.adjustsFontForContentSizeCategory = true
            label.textColor = Theme.Color.secondaryLabel
            label.lineBreakMode = .byTruncatingTail
            label.layer.opacity = Self.rest
            label.isAccessibilityElement = false
            return label
        }
        super.init(frame: .zero)
        log.axis = .vertical
        log.spacing = 5
        log.addArrangedSubview(YourModelParts.label(YourModelPageWords.showBefore, .panelFootnote, isQuiet: true))
        lines.forEach(log.addArrangedSubview)
        told.axis = .vertical
        told.spacing = 4
        told.addArrangedSubview(title)
        told.addArrangedSubview(now)
        let rule = UIView()
        rule.backgroundColor = Theme.Color.separator
        rule.heightAnchor.constraint(equalToConstant: 1 / max(traitCollection.displayScale, 1)).isActive = true
        caption.setContentHuggingPriority(.defaultLow, for: .horizontal)
        again.setContentHuggingPriority(.required, for: .horizontal)
        let foot = UIStackView(arrangedSubviews: [caption, again])
        foot.spacing = 12
        foot.alignment = .center
        let column = UIStackView(arrangedSubviews: [log, rule, told, foot])
        column.axis = .vertical
        column.spacing = 14
        let card = YourModelParts.card(column)
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor), card.bottomAnchor.constraint(equalTo: bottomAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor), card.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, show?.stage == .reading { read() }
    }

    func draw(_ next: YourModelShow, animated: Bool) {
        let last = show
        show = next
        caption.text = Self.caption(next)
        again.isHidden = next.stage == .example || next.stage == .reading
        guard next.stage != .reading else { return read() }
        title.text = NeuralGistWords.mark + " " + next.title
        now.text = next.now
        lines.forEach { $0.layer.removeAllAnimations() }
        told.layer.removeAllAnimations()
        told.layer.opacity = 1
        guard animated, last?.stage == .reading, next.stage == .told, window != nil, !UIAccessibility.isReduceMotionEnabled
        else { return }
        gather()
    }

    /// The light that runs down the lines.
    private func read() {
        told.layer.opacity = 0.2
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let start = CACurrentMediaTime()
        for (index, line) in lines.enumerated() {
            let light = CAKeyframeAnimation(keyPath: "opacity")
            light.preferredFrameRateRange = MidgarFrameRate.drift.range()
            light.values = [0.3, 1, 0.3, 0.3]
            light.keyTimes = [0, 0.22, 0.6, 1]
            light.duration = 1.17
            light.repeatCount = .infinity
            light.beginTime = start + Double(index) * 0.13
            light.fillMode = .backwards
            light.isRemovedOnCompletion = false
            line.layer.add(light, forKey: "light")
        }
    }

    /// The lines gather into the telling and come back to rest.
    private func gather() {
        let start = CACurrentMediaTime()
        let depth = log.bounds.height
        for (index, line) in lines.enumerated() {
            let fall = CAKeyframeAnimation(keyPath: "transform.translation.y")
            fall.values = [0, depth - line.frame.minY + 20, 0]
            fall.keyTimes = [0, 0.55, 1]
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.9, 0, 0, Self.rest]
            fade.keyTimes = [0, 0.5, 0.7, 1]
            let both = CAAnimationGroup()
            both.preferredFrameRateRange = MidgarFrameRate.motion.range()
            both.animations = [fall, fade]
            both.duration = 0.9
            both.beginTime = start + Double(lines.count - 1 - index) * 0.03
            both.fillMode = .backwards
            both.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            line.layer.add(both, forKey: "gather")
        }
        let rise = CASpringAnimation(keyPath: "transform.scale")
        rise.preferredFrameRateRange = MidgarFrameRate.motion.range()
        rise.fromValue = 0.94
        rise.toValue = 1
        rise.damping = 16
        rise.stiffness = 220
        rise.duration = rise.settlingDuration
        let light = CABasicAnimation(keyPath: "opacity")
        light.preferredFrameRateRange = MidgarFrameRate.motion.range()
        light.fromValue = 0
        light.toValue = 1
        light.duration = 0.3
        for (key, animation) in [("rise", rise as CAAnimation), ("light", light)] {
            animation.beginTime = start + 0.32
            animation.fillMode = .backwards
            told.layer.add(animation, forKey: key)
        }
    }

    private static func caption(_ show: YourModelShow) -> String {
        switch show.stage {
        case .example: YourModelPageWords.showExample
        case .reading: YourModelPageWords.showReading
        case .told: show.took ?? ""
        case .failed: YourModelPageWords.showFailed
        }
    }
}

/// One model in a list: its name and what it is on the left, a mark on the right that says
/// whether it is the one in use. A press chooses it.
final class YourModelRow: UIControl {
    init(title: String, detail: String, chosen: Bool) {
        super.init(frame: .zero)
        let text = UIStackView(arrangedSubviews: [
            YourModelParts.label(title, .rowTitle), YourModelParts.label(detail, .panelDetail, isQuiet: true),
        ])
        text.axis = .vertical
        text.spacing = 2
        let mark = UIImageView(image: UIImage(systemName: chosen ? "checkmark.circle.fill" : "circle"))
        mark.tintColor = chosen ? Theme.Color.accent : Theme.Color.tertiaryLabel
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        let line = UIStackView(arrangedSubviews: [text, mark])
        line.axis = .horizontal
        line.alignment = .center
        line.spacing = Theme.Spacing.m
        line.isUserInteractionEnabled = false
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.s),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.s),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityValue = detail
        accessibilityTraits = chosen ? [.button, .selected] : .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }
}
