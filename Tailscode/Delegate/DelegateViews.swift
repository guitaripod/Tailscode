import CodingAgentKit
import TailscodeCore
import UIKit

extension DelegateRungState {
    /// The ink one rung wears at the size of a dot: lit where the run is or passed, marked where it
    /// failed or was held, and faint where the run never had business.
    var pipColor: UIColor {
        switch self {
        case .current, .passed: return Theme.Color.success
        case .failed: return Theme.Color.danger
        case .held: return Theme.Color.warning
        case .pending: return Theme.Color.tertiaryLabel
        case .belowStart, .beyondCeiling, .skipped: return Theme.Color.tertiaryLabel.withAlphaComponent(0.35)
        }
    }
}

extension ActivityTone {
    /// Ink for words that carry a tone, where quiet means secondary rather than faint.
    var inkColor: UIColor { self == .quiet ? Theme.Color.secondaryLabel : color }
}

/// A word in a capsule, tinted by what it means: where a pass's patch went or how a run stopped.
final class DelegatePill: UIView {
    private let label = UILabel()

    init() {
        super.init(frame: .zero)
        label.font = Theme.Ramp.font(.pill)
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        layer.cornerCurve = .continuous
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func show(_ text: String?, tone: ActivityTone) {
        label.text = text
        isHidden = text == nil
        let ink = tone.inkColor
        label.textColor = ink
        backgroundColor = ink.withAlphaComponent(0.14)
    }
}

/// A run's ladder at the size of a row: one dot per rung, cheapest first.
final class DelegateRungPips: UIStackView {
    init() {
        super.init(frame: .zero)
        axis = .horizontal
        spacing = 3
        alignment = .center
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    func show(_ rungs: [DelegateRungState]) {
        while arrangedSubviews.count > rungs.count { arrangedSubviews.last?.removeFromSuperview() }
        while arrangedSubviews.count < rungs.count {
            let dot = UIView()
            dot.layer.cornerRadius = 3
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.widthAnchor.constraint(equalToConstant: 6).isActive = true
            dot.heightAnchor.constraint(equalToConstant: 6).isActive = true
            addArrangedSubview(dot)
        }
        for (dot, state) in zip(arrangedSubviews, rungs) { dot.backgroundColor = state.pipColor }
        isHidden = rungs.isEmpty
    }
}

/// One run as a row of the board: what it is doing to the eye, the goal and its pill, where it is,
/// and the ladder in dots beside the repository and the age. Every word is `DelegateRunRow`'s.
final class DelegateRunRowCell: UICollectionViewListCell {
    private let badge = ActivityBadgeView(pointSize: 13)
    private let dot = UIView()
    private let headline = UILabel()
    private let pill = DelegatePill()
    private let detail = UILabel()
    private let pips = DelegateRungPips()
    private let meta = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        headline.font = Theme.Ramp.font(.rowTitle)
        headline.textColor = Theme.Color.label
        headline.numberOfLines = 2
        headline.adjustsFontForContentSizeCategory = true
        detail.font = Theme.Ramp.font(.panelDetail)
        detail.textColor = Theme.Color.secondaryLabel
        detail.numberOfLines = 2
        detail.adjustsFontForContentSizeCategory = true
        meta.font = Theme.Ramp.font(.rowMeta)
        meta.textColor = Theme.Color.tertiaryLabel
        meta.adjustsFontForContentSizeCategory = true
        meta.numberOfLines = 0
        dot.layer.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false

        let lead = UIView()
        lead.translatesAutoresizingMaskIntoConstraints = false
        badge.translatesAutoresizingMaskIntoConstraints = false
        lead.addSubview(badge)
        lead.addSubview(dot)

        let titleRow = UIStackView(arrangedSubviews: [headline, pill])
        titleRow.axis = .horizontal
        titleRow.alignment = .firstBaseline
        titleRow.spacing = Theme.Spacing.s
        pill.setContentHuggingPriority(.required, for: .horizontal)
        headline.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let metaRow = UIStackView(arrangedSubviews: [pips, meta])
        metaRow.axis = .horizontal
        metaRow.alignment = .center
        metaRow.spacing = Theme.Spacing.s

        let column = UIStackView(arrangedSubviews: [titleRow, detail, metaRow])
        column.axis = .vertical
        column.spacing = 3
        column.setCustomSpacing(Theme.Spacing.s, after: detail)

        let row = UIStackView(arrangedSubviews: [lead, column])
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = Theme.Spacing.m
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            lead.widthAnchor.constraint(equalToConstant: 20),
            lead.heightAnchor.constraint(equalToConstant: 20),
            badge.centerXAnchor.constraint(equalTo: lead.centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: lead.centerYAnchor),
            dot.centerXAnchor.constraint(equalTo: lead.centerXAnchor),
            dot.centerYAnchor.constraint(equalTo: lead.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m + 2),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m - 2),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.xs),
        ])
        accessories = [.disclosureIndicator()]
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ row: DelegateRunRow) {
        headline.text = row.headline
        pill.show(row.badge, tone: row.tone)
        detail.text = row.detail
        detail.isHidden = row.detail.isEmpty
        pips.show(row.rungs)
        meta.text = [row.repo, row.age].filter { !$0.isEmpty }.joined(separator: " · ")
        badge.activity = row.activity
        dot.isHidden = row.activity != nil
        dot.backgroundColor = row.tone.color
        accessibilityLabel = row.spoken
    }
}

/// A view inside a list cell that draws its own contents rather than the list's. The insets are its
/// own: a list cell's margins are not a promise of any height above and below, and a view pinned to
/// them can end up touching the card's edge.
final class DelegateHostCell: UICollectionViewListCell {
    let host = UIView()
    private var edges: [NSLayoutConstraint] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        host.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(host)
        edges = [
            host.topAnchor.constraint(equalTo: contentView.topAnchor),
            contentView.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            host.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        ]
        NSLayoutConstraint.activate(edges)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Where a view stands in the list: held off its own card's edges, as wide as the cards around
    /// it, or bare words on the ground, which line up with the words on the cards. A section rounds
    /// its cells whether or not they have a card, so words set at the edge would lose their corners.
    enum Place {
        case card
        case wide
        case words

        fileprivate var insets: [CGFloat] {
            switch self {
            case .card: return [Theme.Spacing.l, Theme.Spacing.l, Theme.Spacing.l, Theme.Spacing.l]
            case .wide: return [0, 0, Theme.Spacing.xs, Theme.Spacing.xs]
            case .words: return [0, 0, Theme.Spacing.l, Theme.Spacing.l]
            }
        }
    }

    /// Places one view inside the cell, replacing whatever was there.
    func place(_ view: UIView, as place: Place = .card) {
        for (edge, inset) in zip(edges, place.insets) { edge.constant = inset }
        guard view.superview !== host else { return }
        for old in host.subviews { old.removeFromSuperview() }
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        ])
    }
}

extension UICollectionViewLayout {
    /// The delegate screens' list: a section with a title keeps the room its title needs, and one
    /// without has only a gap between cards, where an empty header would leave a hole.
    static func delegateList(
        titled: @escaping (Int) -> Bool, separators: @escaping UICollectionLayoutListConfiguration.ItemSeparatorHandler
    ) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { index, environment in
            let hasTitle = titled(index)
            var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
            config.headerMode = hasTitle ? .supplementary : .none
            config.itemSeparatorHandler = separators
            let section = UICollectionViewCompositionalLayout.readableSection(using: config, environment: environment)
            section.contentInsets.top = hasTitle ? 0 : Theme.Spacing.s
            section.contentInsets.bottom = Theme.Spacing.s
            return section
        }
    }
}
