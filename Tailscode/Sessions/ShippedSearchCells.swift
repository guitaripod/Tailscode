import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// The heading over a list of results, with a line beside it: who read the rows, when the
/// person's own model did.
final class ShippedHeaderView: UICollectionReusableView {
    private let titleLabel = UILabel()
    private let spark = UIImageView(image: UIImage(systemName: "sparkles"))
    private let noteLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.Ramp.font(.sectionLabel)
        titleLabel.textColor = Theme.Color.secondaryLabel
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        spark.tintColor = Theme.Color.special
        spark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Theme.Ramp.font(.panelFootnote))
        spark.setContentHuggingPriority(.required, for: .horizontal)
        spark.setContentCompressionResistancePriority(.required, for: .horizontal)
        noteLabel.font = Theme.Ramp.font(.panelFootnote)
        noteLabel.textColor = Theme.Color.special
        noteLabel.textAlignment = .right
        noteLabel.lineBreakMode = .byTruncatingHead
        noteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let said = UIStackView(arrangedSubviews: [spark, noteLabel])
        said.axis = .horizontal
        said.spacing = 4
        said.alignment = .center
        let row = UIStackView(arrangedSubviews: [titleLabel, UIView(), said])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.alignment = .center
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

    /// - Parameter reading: a model is reading the rows this moment: the sparkles pulse and the
    ///   line shimmers until it has.
    func configure(title: String, note: String?, reading: Bool = false) {
        titleLabel.text = title.uppercased()
        noteLabel.text = note
        noteLabel.isHidden = note == nil
        spark.isHidden = note == nil
        if reading {
            spark.addSymbolEffect(.variableColor.iterative, options: .repeating)
            if !UIAccessibility.isReduceMotionEnabled, noteLabel.layer.animation(forKey: "shimmer") == nil {
                let shimmer = CABasicAnimation(keyPath: "opacity")
                shimmer.preferredFrameRateRange = MidgarFrameRate.ambient.range()
                shimmer.fromValue = 0.5
                shimmer.toValue = 1
                shimmer.duration = 1.1
                shimmer.autoreverses = true
                shimmer.repeatCount = .infinity
                noteLabel.layer.add(shimmer, forKey: "shimmer")
            }
        } else {
            spark.removeAllSymbolEffects()
            noteLabel.layer.removeAnimation(forKey: "shimmer")
        }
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
/// The results list and the card under the search box both draw a commit with it.
final class ShippedRowView: UIView {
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
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ShippedRowView, _) in
            view.pill.configure(view.reach)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// What the row says, for a check: the commit and the model's sentence.
    var said: (title: String, why: String?) {
        (titleLabel.text ?? "", whyLabel.isHidden ? nil : whyLabel.text)
    }

    func configure(_ row: ShippedSearch.Row, namesServer: Bool) {
        titleLabel.text = ShippedWords.label(row.commit.subject)
        reach = ShippedReach(row.commit)
        pill.configure(reach)
        detailLabel.text = ShippedWords.detail(row, namesServer: namesServer)
        whyLabel.text = row.why
        whyLabel.isHidden = row.why == nil
    }
}

final class ShippedSearchCell: UICollectionViewListCell {
    struct Model: Hashable {
        let row: ShippedSearch.Row
        let namesServer: Bool
    }

    private let body = ShippedRowView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        body.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(body)
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            body.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            body.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.s),
            body.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.s),
        ])
        accessories = [.disclosureIndicator()]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ model: Model) {
        body.configure(model.row, namesServer: model.namesServer)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = ShippedWords.spoken(model.row, namesServer: model.namesServer)
    }
}

/// A question under the rows, answered with yes or not now: a model already running offered to
/// read them, or, where nobody could, the person asked to set up a model of their own. The line
/// says which, the hint what would be sent, and the two presses answer.
final class ShippedAskView: UIView {
    private let lineLabel = UILabel()
    private let hintLabel = UILabel()
    private let accept = UIButton(configuration: ShippedAskView.acceptConfiguration())
    private let decline = UIButton(configuration: .plain())

    /// The yes is the press the card is there for, so it is the filled one, at the card's own size.
    private static func acceptConfiguration() -> UIButton.Configuration {
        var config = Theme.Glass.buttonConfiguration(prominent: true)
        let font = Theme.Ramp.font(.cardTitle)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = font
            return outgoing
        }
        return config
    }
    private var onAnswer: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        lineLabel.font = Theme.Ramp.font(.cardTitle)
        lineLabel.textColor = Theme.Color.label
        lineLabel.numberOfLines = 0
        hintLabel.font = Theme.Ramp.font(.panelFootnote)
        hintLabel.textColor = Theme.Color.secondaryLabel
        hintLabel.numberOfLines = 0

        accept.addAction(UIAction { [weak self] _ in self?.answer(true) }, for: .primaryActionTriggered)
        decline.configuration?.title = ShippedWords.offerDismiss
        decline.configuration?.baseForegroundColor = Theme.Color.secondaryLabel
        decline.addAction(UIAction { [weak self] _ in self?.answer(false) }, for: .primaryActionTriggered)
        let buttons = UIStackView(arrangedSubviews: [accept, decline, UIView()])
        buttons.axis = .horizontal
        buttons.spacing = Theme.Spacing.s
        buttons.alignment = .center

        let spark = UIImageView(image: UIImage(systemName: "sparkles"))
        spark.tintColor = Theme.Color.special
        spark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Theme.Ramp.font(.cardTitle))
        spark.setContentHuggingPriority(.required, for: .horizontal)
        spark.setContentCompressionResistancePriority(.required, for: .horizontal)
        let line = UIStackView(arrangedSubviews: [spark, lineLabel])
        line.axis = .horizontal
        line.spacing = 6
        line.alignment = .firstBaseline

        let column = UIStackView(arrangedSubviews: [line, hintLabel, buttons])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.setCustomSpacing(Theme.Spacing.s, after: hintLabel)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var said: [String] {
        [lineLabel.text ?? "", accept.configuration?.title ?? "", decline.configuration?.title ?? ""]
    }

    func configure(
        text: String, action: String = ShippedWords.offerAction, hint: String = ShippedWords.offerHint,
        onAnswer: @escaping (Bool) -> Void
    ) {
        self.onAnswer = onAnswer
        lineLabel.text = text
        hintLabel.text = hint
        accept.configuration?.title = action
    }

    private func answer(_ yes: Bool) {
        Theme.Haptics.tap()
        onAnswer?(yes)
    }
}

final class ShippedOfferCell: UICollectionViewListCell {
    private let ask = ShippedAskView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        ask.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(ask)
        NSLayoutConstraint.activate([
            ask.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            ask.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            ask.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            ask.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.s),
        ])
        var ground = UIBackgroundConfiguration.listCell()
        ground.backgroundColor = Theme.Color.special.withAlphaComponent(0.10)
        backgroundConfiguration = ground
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(
        text: String, action: String = ShippedWords.offerAction, hint: String = ShippedWords.offerHint,
        onAnswer: @escaping (Bool) -> Void
    ) {
        ask.configure(text: text, action: action, hint: hint, onAnswer: onAnswer)
    }
}
