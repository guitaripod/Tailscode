import MidgarStage
import UIKit

/// The line under the Pro sheet's headline that names the card in front of the hero's tour: that benefit's symbol
/// and its own words, over a dot for every card. It follows the hero as its hand moves along, and a tap asks the
/// hero for the next card. Every benefit's line is laid out at once and only one is shown, so nothing under the
/// caption moves when it changes.
@MainActor
final class ProTourCaption: UIControl {
    /// One card of the tour as the caption tells it.
    struct Stop: Equatable {
        let benefit: ProStage.Benefit
        let symbol: String
        let text: String
    }

    private let stops: [Stop]
    private let lines: [UILabel]
    private let dots: [UIView]
    private var dotWidths: [NSLayoutConstraint] = []
    private var shown = 0

    /// - Parameter stops: the benefits that have a card, the one whose card hangs in front first.
    init(stops: [Stop]) {
        self.stops = stops
        lines = stops.map(Self.line)
        dots = stops.map { _ in UIView() }
        super.init(frame: .zero)
        build()
        mark()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Names `benefit`'s card. The old words fade out before the new ones fade in, at the display's full rate, so
    /// two lines are never read through each other; under Reduce Motion they change at once. A card that passes
    /// while another is already asked for never shows its words.
    func show(_ benefit: ProStage.Benefit) {
        guard let place = stops.firstIndex(where: { $0.benefit == benefit }), place != shown else { return }
        let before = shown
        shown = place
        mark()
        if UIAccessibility.isReduceMotionEnabled || window == nil {
            for (index, line) in lines.enumerated() {
                line.layer.removeAllAnimations()
                line.alpha = index == place ? 1 : 0
            }
            return
        }
        lines[before].fadeAtFullRate(to: 0, over: Self.fadeOut) { [weak self] in
            guard let self, self.shown == place else { return }
            self.lines[place].fadeAtFullRate(to: 1, over: Self.fadeIn)
        }
    }

    /// The benefit after the one that is named, for a hero that cannot move its own hand.
    var following: ProStage.Benefit? {
        stops.isEmpty ? nil : stops[(shown + 1) % stops.count].benefit
    }

    private var before: ProStage.Benefit? {
        stops.isEmpty ? nil : stops[(shown + stops.count - 1) % stops.count].benefit
    }

    /// Called when VoiceOver steps the caption back, with the benefit to bring.
    var onStepBack: ((ProStage.Benefit) -> Void)?

    override func accessibilityIncrement() {
        sendActions(for: .touchUpInside)
    }

    override func accessibilityDecrement() {
        if let before { onStepBack?(before) }
    }

    private func build() {
        isAccessibilityElement = true
        accessibilityTraits = [.button, .adjustable]
        let row = UIStackView(arrangedSubviews: dots)
        row.axis = .horizontal
        row.spacing = Self.dot
        row.alignment = .center
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        let rises = row.topAnchor.constraint(equalTo: topAnchor)
        rises.priority = .defaultLow
        NSLayoutConstraint.activate([
            rises,
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.heightAnchor.constraint(equalToConstant: Self.dot),
        ])
        for line in lines {
            line.alpha = 0
            line.translatesAutoresizingMaskIntoConstraints = false
            addSubview(line)
            NSLayoutConstraint.activate([
                line.topAnchor.constraint(equalTo: topAnchor),
                line.leadingAnchor.constraint(equalTo: leadingAnchor),
                line.trailingAnchor.constraint(equalTo: trailingAnchor),
                row.topAnchor.constraint(greaterThanOrEqualTo: line.bottomAnchor, constant: Theme.Spacing.s),
            ])
        }
        lines.first?.alpha = 1
        for dot in dots {
            dot.layer.cornerRadius = Self.dot / 2
            dot.heightAnchor.constraint(equalToConstant: Self.dot).isActive = true
            let width = dot.widthAnchor.constraint(equalToConstant: Self.dot)
            width.isActive = true
            dotWidths.append(width)
        }
    }

    /// Lengthens and colours the dot of the benefit that is named, and tells VoiceOver which one that is.
    private func mark() {
        for (place, dot) in dots.enumerated() {
            dot.backgroundColor = place == shown ? Theme.Color.accent : Theme.Color.secondaryLabel.withAlphaComponent(0.35)
            dotWidths[place].constant = place == shown ? Self.dot * 3 : Self.dot
        }
        guard stops.indices.contains(shown) else { return }
        accessibilityLabel = stops[shown].text
        accessibilityValue = "\(shown + 1)/\(stops.count)"
    }

    private static func line(_ stop: Stop) -> UILabel {
        let font = Theme.Ramp.font(.panelLabel)
        let words = NSMutableAttributedString()
        if let symbol = UIImage(systemName: stop.symbol, withConfiguration: UIImage.SymbolConfiguration(font: font, scale: .medium)) {
            let mark = NSMutableAttributedString(attachment: NSTextAttachment(image: symbol.withRenderingMode(.alwaysTemplate)))
            mark.addAttribute(.foregroundColor, value: Theme.Color.accent, range: NSRange(location: 0, length: mark.length))
            words.append(mark)
            words.append(NSAttributedString(string: "  "))
        }
        words.append(NSAttributedString(string: stop.text, attributes: [.foregroundColor: Theme.Color.label]))
        words.addAttribute(.font, value: font, range: NSRange(location: 0, length: words.length))
        let label = UILabel()
        label.attributedText = words
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }

    private static let dot: CGFloat = 6
    private static let fadeOut: TimeInterval = 0.12
    private static let fadeIn: TimeInterval = 0.18
}

/// The list of what Pro adds, a row for each perk. A row whose benefit has a card in the hero's tour answers a tap
/// by asking for that card, and the row of the card in front is marked.
@MainActor
final class ProPerkList: UIStackView {
    private var rows: [(benefit: ProStage.Benefit?, row: ProPerkRow)] = []

    /// Called with the benefit of the row that was tapped.
    var onPick: ((ProStage.Benefit) -> Void)?

    init(_ perks: [(symbol: String, text: String)]) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = 0
        for perk in perks {
            let benefit = ProStage.Benefit(perkSymbol: perk.symbol)
            let row = ProPerkRow(symbol: perk.symbol, text: perk.text)
            row.isUserInteractionEnabled = benefit != nil
            row.addTarget(self, action: #selector(picked(_:)), for: .touchUpInside)
            rows.append((benefit, row))
            addArrangedSubview(row)
        }
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    /// Marks the row of `benefit`, whose card is in front, and no other.
    func mark(_ benefit: ProStage.Benefit?) {
        for entry in rows {
            entry.row.isMarked = benefit != nil && entry.benefit == benefit
        }
    }

    @objc private func picked(_ row: ProPerkRow) {
        guard let benefit = rows.first(where: { $0.row === row })?.benefit else { return }
        onPick?(benefit)
    }
}

/// One perk: its symbol in the accent beside its words, on a plate that shows while the row is marked.
@MainActor
final class ProPerkRow: UIControl {
    private let plate = UIView()

    var isMarked = false {
        didSet { plate.isHidden = !isMarked }
    }

    init(symbol: String, text: String) {
        super.init(frame: .zero)
        let icon = UIImageView(
            image: UIImage(
                systemName: symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)))
        icon.tintColor = Theme.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)

        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelLabel)
        label.numberOfLines = 0

        plate.backgroundColor = Theme.Color.accent.withAlphaComponent(0.12)
        plate.layer.cornerRadius = Theme.Radius.control
        plate.layer.cornerCurve = .continuous
        plate.isHidden = true
        plate.isUserInteractionEnabled = false
        plate.translatesAutoresizingMaskIntoConstraints = false
        addSubview(plate)

        let row = UIStackView(arrangedSubviews: [icon, label])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.m
        row.alignment = .top
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 26),
            row.topAnchor.constraint(equalTo: topAnchor, constant: Self.inset),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.inset),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            plate.topAnchor.constraint(equalTo: topAnchor),
            plate.bottomAnchor.constraint(equalTo: bottomAnchor),
            plate.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -Theme.Spacing.s),
            plate.trailingAnchor.constraint(equalTo: trailingAnchor, constant: Theme.Spacing.s),
        ])
        isAccessibilityElement = true
        accessibilityLabel = text
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Half the gap between two rows, which a row carries above and below its words so its plate fills the gap.
    private static let inset = Theme.Spacing.m / 2
}

/// The foot of the Pro sheet, which stays in place under what scrolls: the price note, the purchase with its price
/// on the button, the restore and what the store last said. Its ground is the sheet's own, so nothing shows
/// through it, and its text stops growing at the largest regular size, as a system bar's does.
@MainActor
final class ProPurchaseBar: UIView {
    init(_ parts: [UIView]) {
        super.init(frame: .zero)
        backgroundColor = Theme.Color.groupedBackground
        maximumContentSizeCategory = .extraExtraExtraLarge
        translatesAutoresizingMaskIntoConstraints = false
        let rule = UIView()
        rule.backgroundColor = Theme.Color.separator
        rule.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rule)
        let column = UIStackView(arrangedSubviews: parts)
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        let rests = column.bottomAnchor.constraint(equalTo: bottomAnchor)
        rests.priority = .defaultHigh
        NSLayoutConstraint.activate([
            rule.topAnchor.constraint(equalTo: topAnchor),
            rule.leadingAnchor.constraint(equalTo: leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1 / 3),
            column.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            column.bottomAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.bottomAnchor, constant: -Theme.Spacing.s),
            column.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -Theme.Spacing.l),
            rests,
            column.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            column.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
