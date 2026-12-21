import TailscodeCore
import UIKit

/// One fighter's card on the arena's roster: a dot in its ink, its name and move, its chat, a bar of
/// the window it has left, and while it waits on the person the whole of what it asks with the
/// buttons that answer it. A press anywhere else on the card opens its peek.
@MainActor
final class ArenaCardView: UIView {
    var onPeek: (() -> Void)?
    var onAllow: (() -> Void)?
    var onDeny: (() -> Void)?
    var onAnswer: (() -> Void)?

    private static let width: CGFloat = 196
    private static let askWidth: CGFloat = 288

    private let dot = UIView()
    private let name = UILabel()
    private let move = UILabel()
    private let title = UILabel()
    private let track = UIView()
    private let fill = UIView()
    private let left = UILabel()
    private let askText = UILabel()
    private let status = UILabel()
    private let allow = UIButton(type: .system)
    private let deny = UIButton(type: .system)
    private let answer = UIButton(type: .system)
    private let buttons = UIStackView()
    private let askStack = UIStackView()
    private let meter = UIStackView()
    private var widthRule: NSLayoutConstraint!
    private var fillRule: NSLayoutConstraint!
    private var card: ArenaCard?

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        backgroundColor = UIColor(white: 0.04, alpha: 0.66)
        dot.layer.cornerRadius = 4
        Self.label(name, style: .subheadline, size: 15, weight: .semibold, alpha: 1)
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.72
        Self.label(move, style: .caption2, size: 11, weight: .bold, alpha: 1)
        move.setContentCompressionResistancePriority(.required, for: .horizontal)
        move.setContentHuggingPriority(.required, for: .horizontal)
        Self.label(title, style: .caption1, size: 12, weight: .regular, alpha: 0.7)
        Self.label(left, style: .caption2, size: 11, weight: .medium, alpha: 0.7)
        left.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 11, weight: .medium), maximumPointSize: 16)
        left.setContentHuggingPriority(.required, for: .horizontal)
        track.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        track.layer.cornerRadius = 2
        fill.layer.cornerRadius = 2
        askText.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(
            for: .monospacedSystemFont(ofSize: 12, weight: .regular), maximumPointSize: 18)
        askText.adjustsFontForContentSizeCategory = true
        askText.textColor = .white
        askText.numberOfLines = 0
        Self.label(status, style: .caption1, size: 12, weight: .semibold, alpha: 0.85)
        status.numberOfLines = 0
        configureButtons()
        assemble()
        isAccessibilityElement = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(pressed)))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func label(_ label: UILabel, style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight, alpha: CGFloat) {
        label.font = UIFontMetrics(forTextStyle: style).scaledFont(
            for: .systemFont(ofSize: size, weight: weight), maximumPointSize: size * 1.45)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = UIColor.white.withAlphaComponent(alpha)
        label.numberOfLines = 1
    }

    private func configureButtons() {
        var yes = Theme.Glass.buttonConfiguration(prominent: true)
        yes.title = String(localized: "Allow")
        yes.buttonSize = .small
        allow.configuration = yes
        var no = Theme.Glass.buttonConfiguration()
        no.title = String(localized: "Deny")
        no.buttonSize = .small
        deny.configuration = no
        var chat = Theme.Glass.buttonConfiguration(prominent: true)
        chat.title = String(localized: "Answer in chat")
        chat.buttonSize = .small
        answer.configuration = chat
        allow.addAction(UIAction { [weak self] _ in self?.onAllow?() }, for: .primaryActionTriggered)
        deny.addAction(UIAction { [weak self] _ in self?.onDeny?() }, for: .primaryActionTriggered)
        answer.addAction(UIAction { [weak self] _ in self?.onAnswer?() }, for: .primaryActionTriggered)
        buttons.axis = .horizontal
        buttons.spacing = Theme.Spacing.s
        buttons.distribution = .fillEqually
        for button in [allow, deny, answer] { buttons.addArrangedSubview(button) }
    }

    private func assemble() {
        let head = UIStackView(arrangedSubviews: [dot, name, move])
        head.axis = .horizontal
        head.alignment = .center
        head.spacing = 6
        track.addSubview(fill)
        for part in [track, left] as [UIView] { meter.addArrangedSubview(part) }
        meter.axis = .horizontal
        meter.alignment = .center
        meter.spacing = Theme.Spacing.s
        askStack.axis = .vertical
        askStack.spacing = Theme.Spacing.s
        for part in [askText, status, buttons] as [UIView] { askStack.addArrangedSubview(part) }
        let column = UIStackView(arrangedSubviews: [head, title, meter, askStack])
        column.axis = .vertical
        column.spacing = 6
        column.setCustomSpacing(Theme.Spacing.s, after: meter)
        for part in [column, dot, fill] as [UIView] { part.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(column)
        widthRule = widthAnchor.constraint(equalToConstant: Self.width)
        fillRule = fill.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            widthRule,
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            column.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.s + 2),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.s - 2),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            track.heightAnchor.constraint(equalToConstant: 4),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            fillRule,
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeFill()
    }

    /// How tall a card asking a two-line question stands at the reader's text size, which the
    /// arena keeps its ground clear of so a fighter is never hidden behind its own ask.
    var askingHeight: CGFloat {
        let meter = max(4, left.font.lineHeight)
        let ask = askText.font.lineHeight * 2
        let button = max(30, (allow.titleLabel?.font.lineHeight ?? 17) + 14)
        return (Theme.Spacing.s + 2) * 2 + name.font.lineHeight + 6 + title.font.lineHeight + 6 + meter
            + Theme.Spacing.s + ask + Theme.Spacing.s + button
    }

    private func placeFill() {
        let share = card?.health.map { CGFloat(max(0, min(1, $0))) } ?? 0
        let width = track.bounds.width * share
        if abs(fillRule.constant - width) > 0.5 { fillRule.constant = width }
    }

    func configure(_ card: ArenaCard, ask: AgentAsk?, action: WatchAction?) {
        self.card = card
        meter.isHidden = false
        let ink = card.ink.color()
        dot.backgroundColor = ink
        fill.backgroundColor = ink
        name.text = card.name
        title.text = card.title
        let moveTitle = card.move.title
        move.text = moveTitle?.uppercased()
        move.textColor = ink
        move.isHidden = moveTitle == nil
        left.text = card.health.map { Self.percent($0) } ?? "—"
        let waiting = card.needsYou && ask != nil
        let warn = Theme.Color.warning
        layer.borderColor = (waiting ? warn : ink.withAlphaComponent(0.28 + 0.6 * card.flash)).cgColor
        layer.borderWidth = waiting ? 1.5 : 1
        widthRule.constant = waiting ? Self.askWidth : Self.width
        askStack.isHidden = !waiting
        if let ask, waiting { configureAsk(ask, action: action) }
        placeFill()
        speak(card, ask: waiting ? ask : nil)
    }

    /// A running agent with no fight: its chat, what it is doing, and the stands it sits in.
    func configure(seat chip: WallChip) {
        card = nil
        let ink = UIColor.white.withAlphaComponent(0.45)
        dot.backgroundColor = ink
        name.text = chip.title
        title.text = chip.words
        move.text = ArenaStands.label.uppercased()
        move.textColor = ink
        move.isHidden = false
        meter.isHidden = true
        askStack.isHidden = true
        layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        layer.borderWidth = 1
        widthRule.constant = Self.width
        accessibilityLabel = ArenaStands.spoken(chip)
        accessibilityHint = String(localized: "Opens its peek")
        accessibilityCustomActions = []
    }

    private func configureAsk(_ ask: AgentAsk, action: WatchAction?) {
        askText.text = ask.object ?? ask.lead
        allow.isHidden = !ask.isApproval
        deny.isHidden = !ask.isApproval
        answer.isHidden = ask.isApproval
        let busy = action?.isBusy ?? false
        for button in [allow, deny, answer] { button.isEnabled = !busy }
        switch action {
        case .busy(.approve): status.text = String(localized: "Allowing…")
        case .busy(.deny): status.text = String(localized: "Denying…")
        case .done(.approve): status.text = String(localized: "Allowed")
        case .done(.deny): status.text = String(localized: "Denied")
        case .failed(let why): status.text = why
        case .hint, nil: status.text = nil
        }
        status.textColor = {
            if case .failed = action { return Theme.Color.danger }
            return UIColor.white.withAlphaComponent(0.85)
        }()
        status.isHidden = status.text == nil
        buttons.isHidden = { if case .done = action { return true } else { return false } }()
    }

    private static func percent(_ share: Double) -> String {
        (max(0, min(1, share))).formatted(.percent.precision(.fractionLength(0)))
    }

    /// What VoiceOver reads for the card, and the answers it offers as actions.
    private func speak(_ card: ArenaCard, ask: AgentAsk?) {
        var parts = [card.name, card.title, card.status]
        if let health = card.health {
            parts.append(String(localized: "\(Self.percent(health)) of its window left"))
        }
        if let title = card.move.title { parts.append(title) }
        if let ask { parts.append(ask.object ?? ask.lead) }
        accessibilityLabel = parts.filter { !$0.isEmpty }.joined(separator: ", ")
        accessibilityHint = String(localized: "Opens its peek")
        var answers: [UIAccessibilityCustomAction] = []
        if let ask, ask.isApproval {
            answers.append(UIAccessibilityCustomAction(name: String(localized: "Allow")) { [weak self] _ in
                self?.onAllow?()
                return true
            })
            answers.append(UIAccessibilityCustomAction(name: String(localized: "Deny")) { [weak self] _ in
                self?.onDeny?()
                return true
            })
        } else if ask != nil {
            answers.append(UIAccessibilityCustomAction(name: String(localized: "Answer in chat")) { [weak self] _ in
                self?.onAnswer?()
                return true
            })
        }
        accessibilityCustomActions = answers
    }

    override func accessibilityActivate() -> Bool {
        onPeek?()
        return true
    }

    @objc private func pressed() {
        onPeek?()
    }
}
