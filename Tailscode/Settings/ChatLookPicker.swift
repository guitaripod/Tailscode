import TailscodeCore
import UIKit

/// The looks of the chat list side by side, each a small list drawn by the real row, one press
/// apart: two by two on a phone, in one row where there is room. Settings and a newcomer's first
/// machine show the same picker.
@MainActor
final class ChatLookPicker: UIView {
    var onPick: ((ChatRowPreset) -> Void)?

    private let tiles = ChatRowPreset.allCases.map { ChatLookTile($0) }
    private let pairs = UIStackView()
    private var isWide: Bool?

    private static let gap = Theme.Spacing.m
    /// Where four tiles still show their rows at a size somebody can read.
    private static let wideEnough: CGFloat = 620

    init() {
        super.init(frame: .zero)
        pairs.axis = .vertical
        pairs.spacing = Self.gap
        pairs.distribution = .fillEqually
        pairs.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pairs)
        NSLayoutConstraint.activate([
            pairs.topAnchor.constraint(equalTo: topAnchor),
            pairs.bottomAnchor.constraint(equalTo: bottomAnchor).withPriority(UILayoutPriority(999)),
            pairs.leadingAnchor.constraint(equalTo: leadingAnchor),
            pairs.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        for tile in tiles {
            tile.addAction(
                UIAction { [weak self] _ in
                    Theme.Haptics.selection()
                    self?.onPick?(tile.preset)
                }, for: .primaryActionTriggered)
        }
        accessibilityContainerType = .semanticGroup
        accessibilityLabel = ChatListSettingsWords.rowsTitle
        arrange(wide: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lets the lists run longer where a page has room under them, never shorter than a phone's.
    func stand(_ height: CGFloat) {
        for tile in tiles { tile.stand(height) }
    }

    /// Whether the four looks stand in one row.
    var isOneRow: Bool { isWide == true }

    /// Marks the look that is on.
    func show(_ chosen: ChatRowPreset) {
        for tile in tiles { tile.isSelected = tile.preset == chosen }
    }

    override func layoutSubviews() {
        if bounds.width > 0 { arrange(wide: bounds.width >= Self.wideEnough) }
        super.layoutSubviews()
    }

    private func arrange(wide: Bool) {
        guard wide != isWide else { return }
        isWide = wide
        pairs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let across = wide ? tiles.count : 2
        for start in stride(from: 0, to: tiles.count, by: across) {
            let row = UIStackView(arrangedSubviews: Array(tiles[start..<min(start + across, tiles.count)]))
            row.axis = .horizontal
            row.spacing = Self.gap
            row.distribution = .fillEqually
            pairs.addArrangedSubview(row)
        }
        invalidateIntrinsicContentSize()
    }
}

/// One look: a small list of real rows, cut off at its foot the way a list runs on past a screen,
/// with the look's name and how many chats it shows at a time.
@MainActor
final class ChatLookTile: UIControl {
    let preset: ChatRowPreset

    private let screen = UIView()
    private let list = UIStackView()
    private let fade = CAGradientLayer()
    private let name = UILabel()
    private let count = UILabel()
    private let check = UIImageView()
    private var laidFor: CGSize = .zero
    private lazy var tall = screen.heightAnchor.constraint(equalToConstant: Self.screenHeight)

    /// How small the rows are drawn against the real list's.
    private static let scale: CGFloat = 0.5
    private static let screenHeight: CGFloat = 196
    /// Where the longest list still has chats to show at its foot.
    private static let tallest: CGFloat = 292
    /// The room over the first row, so a round corner never cuts into it.
    private static let headroom: CGFloat = 4
    /// How much of a window's height the chat list's rows have, its bars and headings left out.
    private static let listShare: CGFloat = 0.74

    init(_ preset: ChatRowPreset) {
        self.preset = preset
        super.init(frame: .zero)
        build()
        fill()
        registerForTraitChanges([
            UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self,
        ]) { (tile: ChatLookTile, _) in
            tile.laidFor = .zero
            tile.setNeedsLayout()
            tile.ring()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func stand(_ height: CGFloat) {
        let height = min(max(height.rounded(), Self.screenHeight), Self.tallest)
        guard tall.constant != height else { return }
        tall.constant = height
        laidFor = .zero
        setNeedsLayout()
    }

    private func build() {
        screen.backgroundColor = Theme.Color.groupedSurface
        screen.layer.cornerRadius = Theme.Radius.card
        screen.layer.cornerCurve = .continuous
        screen.clipsToBounds = true
        screen.isUserInteractionEnabled = false
        screen.accessibilityElementsHidden = true
        screen.translatesAutoresizingMaskIntoConstraints = false
        list.axis = .vertical
        list.transform = CGAffineTransform(scaleX: Self.scale, y: Self.scale)
        list.layer.anchorPoint = .zero
        screen.addSubview(list)
        screen.layer.addSublayer(fade)

        name.text = preset.title
        name.font = Theme.Ramp.font(.rowTitleUnread)
        name.textColor = Theme.Color.label
        name.numberOfLines = 2
        count.font = Theme.Ramp.font(.panelFootnote)
        count.textColor = Theme.Color.secondaryLabel
        count.numberOfLines = 2
        count.text = ChatListSettingsWords.fits(10)
        for label in [name, count] { label.adjustsFontForContentSizeCategory = true }
        check.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        check.setContentHuggingPriority(.required, for: .horizontal)
        check.setContentCompressionResistancePriority(.required, for: .horizontal)

        let words = UIStackView(arrangedSubviews: [name, count])
        words.axis = .vertical
        let foot = UIStackView(arrangedSubviews: [words, check])
        foot.alignment = .center
        foot.spacing = Theme.Spacing.xs
        foot.isUserInteractionEnabled = false
        foot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(screen)
        addSubview(foot)
        NSLayoutConstraint.activate([
            screen.topAnchor.constraint(equalTo: topAnchor),
            screen.leadingAnchor.constraint(equalTo: leadingAnchor),
            screen.trailingAnchor.constraint(equalTo: trailingAnchor),
            tall,
            foot.topAnchor.constraint(equalTo: screen.bottomAnchor, constant: Theme.Spacing.s),
            foot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.xs),
            foot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.xs),
            foot.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            bottomAnchor.constraint(equalTo: foot.bottomAnchor).withPriority(.defaultHigh),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = preset.title
        accessibilityHint = preset.explanation
        addInteraction(UIPointerInteraction(delegate: nil))
        ring()
    }

    private func fill() {
        let vocabulary = ChatListFixture.vocabulary()
        for row in ChatLookPreview.rows() {
            let facts = ChatRowFacts(
                row: row.model, vocabulary: vocabulary, ask: ChatListFixture.asks[row.model.entry.session.id],
                missed: ChatListFixture.missed[row.model.entry.session.id], section: row.section, preset: preset)
            let view = ChatRowContentView(configuration: ChatRowConfiguration(facts: facts))
            view.isAccessibilityElement = false
            if row.model.state.needsYou { view.backgroundColor = ChatRowCell.attentionSurface }
            list.addArrangedSubview(view)
            let rule = UIView()
            rule.backgroundColor = Theme.Color.separator
            rule.translatesAutoresizingMaskIntoConstraints = false
            rule.heightAnchor.constraint(equalToConstant: 1).isActive = true
            list.addArrangedSubview(rule)
        }
    }

    override var isSelected: Bool {
        didSet { if isSelected != oldValue { ring() } }
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: 0.16) { self.alpha = self.isHighlighted ? 0.7 : 1 }
        }
    }

    private func ring() {
        screen.layer.borderWidth = isSelected ? 2.5 : 1
        let ink = isSelected ? Theme.Color.accent : Theme.Color.separator
        screen.layer.borderColor = ink.resolvedColor(with: traitCollection).cgColor
        check.image = UIImage(systemName: isSelected ? "checkmark.circle.fill" : "circle")
        check.tintColor = isSelected ? Theme.Color.accent : Theme.Color.tertiaryLabel
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        let ground = Theme.Color.groupedSurface.resolvedColor(with: traitCollection)
        fade.colors = [ground.withAlphaComponent(0).cgColor, ground.cgColor]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = CGSize(width: screen.bounds.width, height: window?.bounds.height ?? 0)
        guard size.width > 0, size != laidFor else { return }
        laidFor = size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = CGRect(x: 0, y: screen.bounds.height - 28, width: screen.bounds.width, height: 28)
        CATransaction.commit()
        let width = size.width / Self.scale
        _ = lay(width: width)
        let heights = lay(width: width)
        list.center = CGPoint(x: 0, y: Self.headroom)
        guard size.height > 0 else { return }
        let fits = ChatLookPreview.fits(heights.map { Double($0 + 1) }, in: Double(size.height * Self.listShare))
        count.text = ChatListSettingsWords.fits(fits)
        accessibilityValue = count.text
    }

    /// Stands the rows at `width` and answers how tall each came out. A row's title wraps to the
    /// width it was last laid out at, so only the second pass over a new width measures it right.
    private func lay(width: CGFloat) -> [CGFloat] {
        let heights = list.arrangedSubviews.compactMap { $0 as? ChatRowContentView }.map {
            $0.systemLayoutSizeFitting(
                CGSize(width: width, height: 0), withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            ).height
        }
        list.bounds = CGRect(x: 0, y: 0, width: width, height: heights.reduce(CGFloat(heights.count), +))
        list.layoutIfNeeded()
        return heights
    }
}
