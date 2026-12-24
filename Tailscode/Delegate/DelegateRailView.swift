import TailscodeCore
import UIKit

/// The ladder as one rail, cheapest rung at the top, the same view on the board, on a run and in the
/// composer: a mark on a line for every rung, its name with one figure or word at the far edge, and
/// what is worth knowing about it underneath. A phone is taller than it is wide, so a rung gets the
/// whole width and no name or model is ever broken across lines to fit a third of it.
final class DelegateRailView: UIView {
    /// What pressing a rung opens, or nil while the ladder is only read.
    var menu: ((String) -> UIMenu?)? { didSet { render() } }

    private let column = UIStackView()
    private var rungs: [DelegateRailRung] = []

    init() {
        super.init(frame: .zero)
        column.axis = .vertical
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ rungs: [DelegateRailRung]) {
        guard rungs != self.rungs else { return }
        self.rungs = rungs
        render()
    }

    /// The menus again for the same rungs, when a choice changed what they offer.
    func refreshMenus() {
        for (row, rung) in zip(column.arrangedSubviews, rungs) { (row as? DelegateRailRow)?.menu = menu?(rung.tier) }
    }

    private func render() {
        while column.arrangedSubviews.count > rungs.count { column.arrangedSubviews.last?.removeFromSuperview() }
        while column.arrangedSubviews.count < rungs.count { column.addArrangedSubview(DelegateRailRow()) }
        for (index, rung) in rungs.enumerated() {
            guard let row = column.arrangedSubviews[index] as? DelegateRailRow else { continue }
            row.show(
                rung, isFirst: index == 0, isLast: index == rungs.count - 1,
                climbedInto: index > 0 ? rungs[index - 1].climb : nil, menu: menu?(rung.tier))
        }
    }
}

extension DelegateRailRung {
    /// The colour of the line to the next rung, or nil where nothing climbed it.
    fileprivate var climb: UIColor? { isClimbed ? tone.color.withAlphaComponent(0.6) : nil }
}

/// One rung of the rail. Pressable only where it carries a menu, and then the whole width of it is
/// the target.
private final class DelegateRailRow: UIButton {
    private static let nodeSize: CGFloat = 28

    private let above = UIView()
    private let below = UIView()
    private let node = UIView()
    private let code = UILabel()
    private let glyph = UIImageView()
    private let working = ActivityBadgeView(pointSize: 13)
    private let name = UILabel()
    private let trailing = UILabel()
    private let picker = UIImageView(image: UIImage(systemName: "chevron.up.chevron.down"))
    private let head = UIStackView()
    private let words = UIStackView()
    private var bottomGap: NSLayoutConstraint!
    private var markDrop: NSLayoutConstraint!
    private var wordsDrop: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        showsMenuAsPrimaryAction = true
        node.layer.cornerRadius = Self.nodeSize / 2
        node.layer.borderWidth = 1.5
        code.font = Theme.Ramp.font(.rowStamp)
        code.adjustsFontSizeToFitWidth = true
        code.minimumScaleFactor = 0.6
        code.textAlignment = .center
        code.maximumContentSizeCategory = .large
        glyph.contentMode = .center
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)
        for mark in [code, glyph, working] {
            mark.translatesAutoresizingMaskIntoConstraints = false
            node.addSubview(mark)
            NSLayoutConstraint.activate([
                mark.centerXAnchor.constraint(equalTo: node.centerXAnchor),
                mark.centerYAnchor.constraint(equalTo: node.centerYAnchor),
            ])
        }
        code.widthAnchor.constraint(lessThanOrEqualTo: node.widthAnchor, constant: -6).isActive = true

        name.numberOfLines = 0
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        for label in [name, trailing] { label.adjustsFontForContentSizeCategory = true }
        picker.tintColor = Theme.Color.tertiaryLabel
        picker.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        picker.setContentHuggingPriority(.required, for: .horizontal)
        picker.setContentCompressionResistancePriority(.required, for: .horizontal)
        head.addArrangedSubview(name)
        head.addArrangedSubview(trailing)
        head.addArrangedSubview(picker)
        head.spacing = Theme.Spacing.s
        head.alignment = .firstBaseline
        words.axis = .vertical
        words.spacing = 2
        words.addArrangedSubview(head)

        for view in [above, below, node, words] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        bottomGap = words.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        markDrop = node.topAnchor.constraint(equalTo: topAnchor)
        wordsDrop = words.topAnchor.constraint(equalTo: topAnchor)
        let short = heightAnchor.constraint(equalToConstant: 0)
        short.priority = UILayoutPriority(240)
        NSLayoutConstraint.activate([
            markDrop,
            node.leadingAnchor.constraint(equalTo: leadingAnchor),
            node.widthAnchor.constraint(equalToConstant: Self.nodeSize),
            node.heightAnchor.constraint(equalToConstant: Self.nodeSize),
            node.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            above.topAnchor.constraint(equalTo: topAnchor),
            above.bottomAnchor.constraint(equalTo: node.topAnchor),
            below.topAnchor.constraint(equalTo: node.bottomAnchor),
            below.bottomAnchor.constraint(equalTo: bottomAnchor),
            wordsDrop,
            words.leadingAnchor.constraint(equalTo: node.trailingAnchor, constant: Theme.Spacing.m),
            words.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomGap,
            short,
        ])
        for joint in [above, below] {
            joint.widthAnchor.constraint(equalToConstant: 2).isActive = true
            joint.centerXAnchor.constraint(equalTo: node.centerXAnchor).isActive = true
        }
        level()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: DelegateRailRow, _) in row.level() }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (row: DelegateRailRow, _) in
            row.node.layer.borderColor = row.stroke.resolvedColor(with: row.traitCollection).cgColor
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Sets the mark and the first line of the name on one centre at any text size, whichever is taller.
    private func level() {
        name.font = Theme.Ramp.font(.rowTitleStrong)
        let slack = (Self.nodeSize - name.font.lineHeight) / 2
        wordsDrop.constant = max(0, slack)
        markDrop.constant = max(0, -slack)
    }

    /// As tall as its mark and its words, whichever is taller: a button's own size, or words pulled
    /// down to meet the mark's height, would set a rung with one line below its mark.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }

    private var stroke: UIColor = Theme.Color.separator

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }

    func show(_ rung: DelegateRailRung, isFirst: Bool, isLast: Bool, climbedInto: UIColor?, menu: UIMenu?) {
        self.menu = menu
        isUserInteractionEnabled = menu != nil
        picker.isHidden = menu == nil
        name.text = rung.title
        name.textColor = rung.isInRange ? Theme.Color.label : Theme.Color.secondaryLabel
        trailing.text = rung.trailing?.text
        trailing.isHidden = rung.trailing == nil
        trailing.font = Theme.Ramp.font(rung.trailing?.isCode == true ? .rowStamp : .panelDetail)
        trailing.textColor = rung.trailing?.tone.inkColor
        showLines(rung.lines, inRange: rung.isInRange)
        showMark(rung)
        above.isHidden = isFirst
        above.backgroundColor = climbedInto ?? Theme.Color.separator
        below.isHidden = isLast
        below.backgroundColor = rung.climb ?? Theme.Color.separator
        bottomGap.constant = isLast ? 0 : -Theme.Spacing.l
        isAccessibilityElement = true
        accessibilityLabel = rung.spoken
        accessibilityTraits = menu == nil ? .staticText : .button
    }

    private func showLines(_ lines: [DelegateRailRung.Line], inRange: Bool) {
        while words.arrangedSubviews.count > lines.count + 1 { words.arrangedSubviews.last?.removeFromSuperview() }
        while words.arrangedSubviews.count < lines.count + 1 {
            let label = UILabel()
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
            words.addArrangedSubview(label)
        }
        for (view, line) in zip(words.arrangedSubviews.dropFirst(), lines) {
            guard let label = view as? UILabel else { continue }
            label.text = line.text
            label.font = Theme.Ramp.font(line.isCode ? .rowMeta : .panelDetail)
            label.textColor = line.tone == .quiet && !inRange ? Theme.Color.tertiaryLabel : line.tone.inkColor
        }
    }

    private func showMark(_ rung: DelegateRailRung) {
        let ink = rung.isInRange ? rung.tone.inkColor : Theme.Color.tertiaryLabel
        code.isHidden = rung.mark != .code
        code.text = rung.tier
        code.textColor = ink
        working.working(rung.mark == .working)
        working.isHidden = rung.mark != .working
        let symbol: String?
        switch rung.mark {
        case .passed: symbol = "checkmark"
        case .failed: symbol = "xmark"
        case .held: symbol = "pause.fill"
        case .skipped: symbol = "forward.end"
        case .code, .working: symbol = nil
        }
        glyph.isHidden = symbol == nil
        glyph.image = symbol.flatMap { UIImage(systemName: $0) }
        let filled = rung.mark == .passed
        glyph.tintColor = filled ? Theme.Color.onAccent : ink
        node.backgroundColor = filled
            ? rung.tone.color : (rung.mark == .code && rung.tone == .quiet ? .clear : ink.withAlphaComponent(0.12))
        stroke = filled ? .clear : (rung.tone == .quiet || !rung.isInRange ? Theme.Color.separator : ink.withAlphaComponent(0.55))
        node.layer.borderColor = stroke.resolvedColor(with: traitCollection).cgColor
    }
}
