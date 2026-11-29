import CodingAgentKit
import TailscodeCore
import UIKit

/// The heading over a list of results, with a line beside it: who read the rows, when the
/// person's own model did.
final class ShippedHeaderView: UICollectionReusableView {
    private let titleLabel = UILabel()
    private let noteLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.Ramp.font(.sectionLabel)
        titleLabel.textColor = Theme.Color.secondaryLabel
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        noteLabel.font = Theme.Ramp.font(.panelFootnote)
        noteLabel.textColor = Theme.Color.special
        noteLabel.textAlignment = .right
        noteLabel.lineBreakMode = .byTruncatingHead
        noteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [titleLabel, noteLabel])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.alignment = .firstBaseline
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            row.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.xs),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, note: String?) {
        titleLabel.text = title.uppercased()
        noteLabel.text = note
        noteLabel.isHidden = note == nil
        accessibilityLabel = [title, note].compactMap { $0 }.joined(separator: ", ")
        isAccessibilityElement = true
        accessibilityTraits = .header
    }
}

/// How far a commit got, as a capsule beside its row's facts.
final class ShippedReachPill: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = Theme.Ramp.font(.metricLabel)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    /// Work that has not left its machine is the one reach that asks to be seen, so it is the one
    /// that is filled; the rest are an outline in the ink of what they say.
    func configure(_ reach: ShippedReach) {
        let ink: UIColor
        switch reach {
        case .released: ink = Theme.Color.accent
        case .pushed, .kept: ink = Theme.Color.secondaryLabel
        case .local: ink = Theme.Color.warning
        }
        label.text = reach.words
        label.textColor = ink
        layer.borderWidth = reach.needsNotice ? 0 : 1
        layer.borderColor = ink.withAlphaComponent(0.55).resolvedColor(with: traitCollection).cgColor
        backgroundColor = reach.needsNotice ? ink.withAlphaComponent(0.2) : .clear
    }
}

/// One commit and the conversation that made it: what changed on up to two lines, then how far
/// it got with when, in which chat and where, and last the model's sentence when it wrote one.
final class ShippedSearchCell: UICollectionViewListCell {
    struct Model: Hashable {
        let row: ShippedSearch.Row
        let namesServer: Bool
    }

    private let titleLabel = UILabel()
    private let pill = ShippedReachPill()
    private let detailLabel = UILabel()
    private let whyLabel = UILabel()
    private var reach = ShippedReach.pushed

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.textColor = Theme.Color.label
        titleLabel.numberOfLines = 2

        detailLabel.font = Theme.Ramp.font(.panelFootnote)
        detailLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.numberOfLines = 1
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        whyLabel.font = Theme.Ramp.font(.panelFootnote)
        whyLabel.textColor = Theme.Color.special
        whyLabel.numberOfLines = 0

        let facts = UIStackView(arrangedSubviews: [pill, detailLabel])
        facts.axis = .horizontal
        facts.spacing = 6
        facts.alignment = .center

        let column = UIStackView(arrangedSubviews: [titleLabel, facts, whyLabel])
        column.axis = .vertical
        column.spacing = 4
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.s),
            column.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.s),
        ])
        accessories = [.disclosureIndicator()]
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: ShippedSearchCell, _) in
            cell.pill.configure(cell.reach)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ model: Model) {
        let row = model.row
        titleLabel.text = ShippedWords.label(row.commit.subject)
        reach = ShippedReach(row.commit)
        pill.configure(reach)
        detailLabel.text = ShippedWords.detail(row, namesServer: model.namesServer)
        whyLabel.text = row.why
        whyLabel.isHidden = row.why == nil
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = ShippedWords.spoken(row, namesServer: model.namesServer)
    }
}

/// A model that is already running, offered once, above the rows it would read: the line says
/// which and where, what would be sent, and the two presses are yes and not now.
final class ShippedOfferCell: UICollectionViewListCell {
    private let lineLabel = UILabel()
    private let hintLabel = UILabel()
    private let accept = UIButton(configuration: Theme.Glass.buttonConfiguration())
    private let decline = UIButton(configuration: .plain())
    private var onAnswer: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        lineLabel.font = Theme.Ramp.font(.cardTitle)
        lineLabel.textColor = Theme.Color.label
        lineLabel.numberOfLines = 0
        hintLabel.font = Theme.Ramp.font(.panelFootnote)
        hintLabel.textColor = Theme.Color.secondaryLabel
        hintLabel.numberOfLines = 0
        hintLabel.text = ShippedWords.offerHint

        accept.configuration?.title = ShippedWords.offerAction
        accept.addAction(UIAction { [weak self] _ in self?.onAnswer?(true) }, for: .primaryActionTriggered)
        decline.configuration?.title = ShippedWords.offerDismiss
        decline.configuration?.baseForegroundColor = Theme.Color.secondaryLabel
        decline.addAction(UIAction { [weak self] _ in self?.onAnswer?(false) }, for: .primaryActionTriggered)
        let buttons = UIStackView(arrangedSubviews: [accept, decline, UIView()])
        buttons.axis = .horizontal
        buttons.spacing = Theme.Spacing.s
        buttons.alignment = .center

        let column = UIStackView(arrangedSubviews: [lineLabel, hintLabel, buttons])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.setCustomSpacing(Theme.Spacing.s, after: hintLabel)
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            column.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.s),
        ])
        var ground = UIBackgroundConfiguration.listCell()
        ground.backgroundColor = Theme.Color.special.withAlphaComponent(0.10)
        backgroundConfiguration = ground
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(text: String, onAnswer: @escaping (Bool) -> Void) {
        self.onAnswer = onAnswer
        lineLabel.text = text
    }
}
