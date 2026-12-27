import TailscodeCore
import TailscodeMetal
import UIKit

/// One chat's part in the day: the sign of what sort of work it was, the sentence it came to, and
/// under it which chat, how much and what still waits. Its changes open under it.
final class JournalRowView: UIControl {
    static let inkTraits: [UITrait] = [
        UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self,
        UITraitHorizontalSizeClass.self, UITraitAccessibilityContrast.self,
    ]
    private static let changesShown = 12

    var onOpen: ((JournalBoard.Row) -> Void)?
    var onToggle: ((JournalBoard.Row) -> Void)?

    private(set) var row: JournalBoard.Row?
    private let tile = UIView()
    private let sign = UIImageView()
    private let ink: InkView
    private let chat = JournalStyle.label(JournalStyle.small(), Theme.Color.secondaryLabel, lines: 1)
    private let facts = UIStackView()
    private let fold = UIButton(configuration: .plain())
    private let foot = UIStackView()
    private let changes = UIStackView()
    private var isOpen = false

    override init(frame: CGRect) {
        ink = InkView(style: JournalStyle.line(.current))
        super.init(frame: frame)
        tile.layer.cornerRadius = 10
        tile.layer.cornerCurve = .continuous
        tile.translatesAutoresizingMaskIntoConstraints = false
        tile.isUserInteractionEnabled = false
        sign.contentMode = .center
        sign.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        sign.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(sign)

        facts.spacing = 6
        facts.alignment = .center
        facts.addArrangedSubview(chat)
        fold.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 0)
        fold.configuration?.imagePlacement = .trailing
        fold.configuration?.imagePadding = 4
        fold.configuration?.baseForegroundColor = Theme.Color.secondaryLabel
        fold.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
        fold.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = JournalStyle.small(.medium)
            return outgoing
        }
        fold.setContentCompressionResistancePriority(.required, for: .horizontal)
        fold.setContentHuggingPriority(.required, for: .horizontal)
        fold.addAction(UIAction { [weak self] _ in if let self, let row { onToggle?(row) } }, for: .primaryActionTriggered)

        changes.axis = .vertical
        changes.spacing = 9
        changes.isHidden = true
        [facts, fold].forEach(foot.addArrangedSubview)
        foot.alignment = .center
        let words = UIStackView(arrangedSubviews: [ink, foot, changes])
        words.axis = .vertical
        words.spacing = 3
        words.setCustomSpacing(8, after: foot)
        words.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tile)
        addSubview(words)
        let beside = words.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
        beside.priority = .defaultHigh
        let low = heightAnchor.constraint(equalToConstant: 0)
        low.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            beside, low, tile.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -14),
            tile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            tile.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            tile.widthAnchor.constraint(equalToConstant: JournalStyle.tileSide),
            tile.heightAnchor.constraint(equalToConstant: JournalStyle.tileSide),
            sign.centerXAnchor.constraint(equalTo: tile.centerXAnchor), sign.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            words.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 12),
            words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            words.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 12),
            words.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
            foot.heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
        ])
        addAction(UIAction { [weak self] _ in if let self, let row { onOpen?(row) } }, for: .primaryActionTriggered)
        isContextMenuInteractionEnabled = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = String(localized: "Opens the chat")
        answersPointer(cornerRadius: JournalStyle.cardRadius)
        registerForTraitChanges(Self.inkTraits) { (row: Self, _) in row.ink.style = JournalStyle.line(row.traitCollection) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { ink.style = JournalStyle.line(traitCollection) }
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.3) { self.alpha = self.isHighlighted ? 0.55 : 1 }
        }
    }

    func show(_ next: JournalBoard.Row, isOpen: Bool) {
        ink.isStill = UIAccessibility.isReduceMotionEnabled
        ink.show(.init(next.words, lines: 2))
        guard next != row || isOpen != self.isOpen else { return }
        let was = row
        row = next
        setSign(next, was: was)
        chat.text = next.title
        chat.numberOfLines = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 2 : 1
        chat.isHidden = next.title == next.words.text
        setUnsent(next.unsent)
        fold.isHidden = next.changes.isEmpty
        fold.configuration?.title = ChatListStatus.count(next.changes.count)
        fold.configuration?.image = UIImage(systemName: isOpen ? "chevron.up" : "chevron.down")
        foot.isHidden = chat.isHidden && fold.isHidden && next.unsent == 0
        accessibilityLabel = next.spoken
        accessibilityCustomActions = next.changes.isEmpty ? nil : [
            UIAccessibilityCustomAction(name: JournalWords.changes(next.changes.count)) { [weak self] _ in
                if let self, let row { onToggle?(row) }
                return true
            }
        ]
        if isOpen != self.isOpen || (isOpen && next.changes != was?.changes) {
            self.isOpen = isOpen
            setChanges(isOpen ? next.changes : [])
        }
    }

    /// The sign comes with the first word about the chat, so it says that somebody has looked.
    private func setSign(_ next: JournalBoard.Row, was: JournalBoard.Row?) {
        let symbol = next.isAsking ? "questionmark" : next.kind?.symbol ?? (next.changes.isEmpty ? "bubble.left" : "circle.dotted")
        let tint = next.isAsking ? Theme.Color.warning : next.kind.map(JournalStyle.tint) ?? Theme.Color.secondaryLabel
        let image = UIImage(systemName: symbol)
        if let was, was.kind != next.kind, window != nil, let image {
            sign.setSymbolImage(image, contentTransition: .replace.downUp)
        } else {
            sign.image = image
        }
        sign.tintColor = tint
        tile.backgroundColor = tint.withAlphaComponent(next.kind == nil && !next.isAsking ? 0.10 : 0.17)
        if next.isWorking {
            sign.addSymbolEffect(.pulse, options: .repeating)
        } else {
            sign.removeAllSymbolEffects()
        }
    }

    private func setUnsent(_ count: Int) {
        facts.arrangedSubviews.dropFirst().forEach { $0.removeFromSuperview() }
        guard count > 0 else { return }
        let dot = UIImageView(image: UIImage(systemName: "arrow.up.circle"))
        dot.tintColor = Theme.Color.danger
        dot.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: JournalStyle.small())
        dot.setContentHuggingPriority(.required, for: .horizontal)
        let words = JournalStyle.label(JournalStyle.small(), Theme.Color.danger, lines: 1)
        words.text = JournalWords.unsent(count)
        words.setContentCompressionResistancePriority(.required, for: .horizontal)
        facts.addArrangedSubview(dot)
        facts.addArrangedSubview(words)
        facts.addArrangedSubview(UIView())
    }

    private func setChanges(_ next: [JournalPage.Change]) {
        changes.arrangedSubviews.forEach { $0.removeFromSuperview() }
        changes.isHidden = next.isEmpty
        for change in next.suffix(Self.changesShown).reversed() { changes.addArrangedSubview(Self.line(change)) }
        guard next.count > Self.changesShown else { return }
        let more = JournalStyle.label(JournalStyle.tiny(), Theme.Color.tertiaryLabel, lines: 1)
        more.text = JournalWords.showMore(next.count - Self.changesShown)
        changes.addArrangedSubview(more)
    }

    private static func line(_ change: JournalPage.Change) -> UIView {
        let time = JournalStyle.label(JournalStyle.tiny(), Theme.Color.tertiaryLabel, lines: 1)
        time.text = change.at.formatted(date: .omitted, time: .shortened)
        time.setContentHuggingPriority(.required, for: .horizontal)
        time.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = JournalStyle.label(JournalStyle.small(), change.pushed == false ? Theme.Color.danger : Theme.Color.label, lines: 3)
        words.text = JournalText.lead(change.subject)
        let row = UIStackView(arrangedSubviews: [time, words])
        row.alignment = .firstBaseline
        row.spacing = 10
        return row
    }

    /// Lights up for a moment, for whoever was sent here by a name over the page.
    func beckon() {
        let glow = UIView(frame: bounds.insetBy(dx: 4, dy: 2))
        glow.backgroundColor = Theme.Color.accent.withAlphaComponent(0.18)
        glow.layer.cornerRadius = JournalStyle.cardRadius - 4
        glow.layer.cornerCurve = .continuous
        glow.isUserInteractionEnabled = false
        insertSubview(glow, at: 0)
        UIView.animate(withDuration: 1.1, delay: 0.35) { glow.alpha = 0 } completion: { _ in glow.removeFromSuperview() }
    }
}

extension JournalRowView {
    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let row else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            var actions = [
                UIAction(title: String(localized: "Open Chat"), image: UIImage(systemName: "bubble.left.and.bubble.right")) { _ in
                    self?.onOpen?(row)
                },
                UIAction(title: String(localized: "Copy"), image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = row.words.text
                },
            ]
            if !row.changes.isEmpty {
                actions.insert(
                    UIAction(title: JournalWords.changes(row.changes.count), image: UIImage(systemName: "list.bullet")) { _ in
                        self?.onToggle?(row)
                    }, at: 1)
            }
            return UIMenu(children: actions)
        }
    }
}
