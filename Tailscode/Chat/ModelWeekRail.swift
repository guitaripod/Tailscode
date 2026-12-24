import TailscodeCore
import UIKit

/// The week's own column beside the list, on an iPad held wide: the one model the shown machine's
/// list suggests, as a card that says why and against what, with the press that takes it and the
/// one that turns it down; then the whole week's board under it. The card is rebuilt only when the
/// suggestion changes, never on a keystroke that leaves it as it was.
@MainActor
final class ModelWeekRailView: UIView {
    struct Asks {
        var take: () -> Void
        var skip: () -> Void
        var inspect: () -> Void
        var takeWord: (ModelChooserRow) -> String
    }

    static let width: CGFloat = 380

    let board: ModelIntelBoardViewController
    private let asks: Asks
    private let spotSlot = UIStackView()
    private let caption = UILabel()
    private var shownSuggestion: String?
    private(set) var spot: ModelWeekSpotView?

    init(board: ModelIntelBoardViewController, asks: Asks) {
        self.board = board
        self.asks = asks
        super.init(frame: .zero)
        backgroundColor = Theme.Color.groupedBackground

        let title = UILabel()
        title.text = String(localized: "This week").uppercased()
        title.font = Theme.Ramp.font(.sectionLabel)
        title.textColor = Theme.Color.secondaryLabel
        title.adjustsFontForContentSizeCategory = true
        title.setContentHuggingPriority(.required, for: .horizontal)
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        let service = MarkLooks.current.house(.openRouter)
        let source = UIImageView(image: BrandMarkImage.image(service, side: 13))
        source.tintColor = Theme.Color.brandMark(service.mark)
        source.setContentHuggingPriority(.required, for: .horizontal)
        caption.text = board.caption
        caption.font = Theme.Ramp.font(.rowDetail)
        caption.textColor = Theme.Color.tertiaryLabel
        caption.textAlignment = .right
        caption.lineBreakMode = .byTruncatingTail
        caption.adjustsFontForContentSizeCategory = true
        let head = UIStackView(arrangedSubviews: [title, UIView(), source, caption])
        head.alignment = .center
        head.spacing = 6
        head.setCustomSpacing(Theme.Spacing.s, after: title)

        spotSlot.axis = .vertical
        let column = UIStackView(arrangedSubviews: [head, spotSlot])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.isLayoutMarginsRelativeArrangement = true
        column.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 0, trailing: 20)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        let list = board.view!
        list.translatesAutoresizingMaskIntoConstraints = false
        addSubview(list)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.topAnchor.constraint(equalTo: column.bottomAnchor, constant: Theme.Spacing.xs),
            list.leadingAnchor.constraint(equalTo: leadingAnchor),
            list.trailingAnchor.constraint(equalTo: trailingAnchor),
            list.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isAccessibilityElement = false
        accessibilityLabel = String(localized: "This week on OpenRouter")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Shows the suggestion the shown machine's list makes now, or nothing when it makes none.
    func sync(suggestion row: ModelChooserRow?, card: ModelIntelCard?) {
        let key = row.map { $0.profileID + "|" + $0.anchor + "|" + $0.detail + "|" + asks.takeWord($0) }
        guard key != shownSuggestion else { return }
        shownSuggestion = key
        spotSlot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        spot = nil
        guard let row else { return }
        let made = ModelWeekSpotView(row: row, card: card, takeWord: asks.takeWord(row), asks: asks)
        spotSlot.addArrangedSubview(made)
        spot = made
    }
}

/// Worth a look as a card of its own: the maker's mark on its tile, the model and why, its figures
/// against the person's own, and the two presses that settle it. A press on the head finds the
/// model in the list.
@MainActor
final class ModelWeekSpotView: UIView {
    let take = UIButton(type: .system)
    let skip = UIButton(type: .system)
    let head = UIControl()
    private let wash = CAGradientLayer()
    private let asks: ModelWeekRailView.Asks

    init(row: ModelChooserRow, card: ModelIntelCard?, takeWord: String, asks: ModelWeekRailView.Asks) {
        self.asks = asks
        super.init(frame: .zero)
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.insertSublayer(wash, at: 0)
        wash.cornerRadius = 20
        wash.cornerCurve = .continuous
        wash.startPoint = CGPoint(x: 0, y: 0)
        wash.endPoint = CGPoint(x: 1, y: 1)
        wash.locations = [0, 0.55, 1]

        let badge = UIView()
        badge.backgroundColor = Theme.Color.groupedSurface
        badge.layer.cornerRadius = 12
        badge.layer.cornerCurve = .continuous
        badge.isUserInteractionEnabled = false
        let look = row.mark ?? MarkLooks.current.house(.openRouter)
        let mark = UIImageView(image: BrandMarkImage.image(look, side: 28))
        mark.tintColor = Theme.Color.brandMark(look.mark)
        mark.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(mark)
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: 44),
            badge.heightAnchor.constraint(equalToConstant: 44),
            mark.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            mark.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
        ])
        let kicker = Self.label(
            String(localized: "Worth a look").uppercased(), font: Theme.Ramp.font(.sectionLabel),
            color: Theme.Color.accent)
        let title = Self.label(row.title, font: Theme.Ramp.font(.panelTitle), color: Theme.Color.label)
        let reason = Self.label(row.detail, font: Theme.Ramp.font(.rowDetail), color: Theme.Color.secondaryLabel)
        reason.isHidden = row.detail.isEmpty
        let words = UIStackView(arrangedSubviews: [kicker, title, reason])
        words.axis = .vertical
        words.spacing = 2
        words.setCustomSpacing(4, after: kicker)
        words.isUserInteractionEnabled = false
        let line = UIStackView(arrangedSubviews: [badge, words])
        line.alignment = .top
        line.spacing = Theme.Spacing.m
        line.isUserInteractionEnabled = false
        line.translatesAutoresizingMaskIntoConstraints = false
        head.addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: head.topAnchor),
            line.bottomAnchor.constraint(equalTo: head.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: head.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: head.trailingAnchor),
        ])
        head.isAccessibilityElement = true
        head.accessibilityTraits = .button
        head.accessibilityLabel = [String(localized: "Worth a look"), row.title, row.detail]
            .filter { !$0.isEmpty }.joined(separator: ", ")
        head.accessibilityHint = String(localized: "Read it beside the list")
        head.sendsPrimaryActionOnTap()
        head.addAction(UIAction { [weak self] _ in self?.asks.inspect() }, for: .primaryActionTriggered)

        var takeLook = UIButton.Configuration.filled()
        takeLook.title = takeWord
        takeLook.baseBackgroundColor = Theme.Color.accent
        takeLook.baseForegroundColor = Theme.Color.onAccent
        takeLook.cornerStyle = .capsule
        takeLook.buttonSize = .medium
        take.configuration = takeLook
        take.addAction(UIAction { [weak self] _ in self?.asks.take() }, for: .primaryActionTriggered)
        var skipLook = UIButton.Configuration.plain()
        skipLook.title = String(localized: "Don't suggest it")
        skipLook.baseForegroundColor = Theme.Color.secondaryLabel
        skipLook.buttonSize = .medium
        skip.configuration = skipLook
        skip.addAction(UIAction { [weak self] _ in self?.asks.skip() }, for: .primaryActionTriggered)
        let actions = UIStackView(arrangedSubviews: [take, skip, UIView()])
        actions.alignment = .center
        actions.spacing = Theme.Spacing.s

        var rows: [UIView] = [head]
        if let card { rows.append(ModelIntelCardView(card: card, plain: true)) }
        rows.append(actions)
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 14, trailing: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        restyle()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (spot: ModelWeekSpotView, _) in spot.restyle() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        wash.frame = bounds
    }

    private func restyle() {
        let accent = Theme.Color.accent.resolvedColor(with: traitCollection)
        wash.colors = [0.2, 0.07, 0.03].map { accent.withAlphaComponent($0).cgColor }
        layer.borderColor = accent.withAlphaComponent(0.38).cgColor
    }

    private static func label(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }
}
