import TailscodeCore
import UIKit

/// A press on a family heading, carrying which heading it was. A supplementary view is recycled, so
/// the gesture has to know its own section rather than the one the view held last time.
final class SectionTapRecognizer: UITapGestureRecognizer {
    private let section: String
    private let handler: (String) -> Void

    init(section: String, handler: @escaping (String) -> Void) {
        self.section = section
        self.handler = handler
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(fire))
    }

    @objc private func fire() {
        guard state == .ended else { return }
        handler(section)
    }
}

/// A view that answers with the size it was built for, so a hand-laid strip can be measured like
/// anything else in the row.
final class FixedWidthView: UIView {
    private let size: CGSize

    init(width: CGFloat, height: CGFloat) {
        size = CGSize(width: width, height: height)
        super.init(frame: CGRect(origin: .zero, size: size))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { size }
}

/// The stack above the list, which tells its owner when it changes size.
final class BandView: UIStackView {
    var onResize: (() -> Void)?
    private var measured: CGFloat = -1

    override func layoutSubviews() {
        super.layoutSubviews()
        guard abs(bounds.height - measured) > 0.5 else { return }
        measured = bounds.height
        onResize?()
    }
}

/// One capsule per machine, scrolling sideways. The name, a dot for a machine that is not
/// answering, and the count in the quieter register; the selected one wears the accent. The same
/// row of capsules serves the doors under the machines — one press each, the one in force wearing
/// the accent.
final class ChipStripView: UIScrollView {
    struct Chip: Equatable {
        let title: String
        let count: Int
        let detail: String
        /// A dot before the name, in the colour of what it says; nil for nothing to say.
        let dot: UIColor?
        /// The character before the name, where the chip is a service's or an agent's.
        let mark: MarkLook?

        init(title: String, count: Int, detail: String, dot: UIColor?, mark: MarkLook? = nil) {
            self.title = title
            self.count = count
            self.detail = detail
            self.dot = dot
            self.mark = mark
        }

        init(_ machine: ModelMachine) {
            self.init(
                title: machine.title, count: machine.count, detail: machine.detail,
                dot: machine.state.wearsDot
                    ? ChooserBriefingViewController.colour(machine.state.tone) : nil)
        }

        init(_ door: ModelDoor) {
            self.init(
                title: door.title, count: door.count, detail: door.detail,
                dot: door.kind == .local ? Theme.Color.info : nil, mark: door.mark)
        }
    }

    var onPick: ((Int) -> Void)?
    /// A long press, or the context menu, on a chip: the card that explains it.
    var onInfo: ((Int) -> Void)?
    private let row = UIStackView()
    /// What the chips on the strip were made from, so being told the same again makes nothing.
    private var said: (chips: [Chip], selected: Int, font: UIFont)?
    /// As wide as its chips and no wider, for a strip that shares its line with another.
    private(set) lazy var hugsChips: NSLayoutConstraint = {
        let width = widthAnchor.constraint(equalTo: row.widthAnchor, constant: 2 * Theme.Spacing.l)
        width.priority = .defaultHigh
        return width
    }()

    init() {
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        alwaysBounceHorizontal = false
        contentInset = UIEdgeInsets(
            top: 0, left: Theme.Spacing.l, bottom: 0, right: Theme.Spacing.l)
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor, constant: Theme.Spacing.xs),
            row.bottomAnchor.constraint(
                equalTo: contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.xs),
            row.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            heightAnchor.constraint(equalTo: row.heightAnchor, constant: 2 * Theme.Spacing.xs),
        ])
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func render(_ chips: [Chip], selected: Int) {
        let font = Theme.Ramp.font(.chip)
        if let said, said.chips == chips, said.selected == selected, said.font == font { return }
        said = (chips, selected, font)
        for view in row.arrangedSubviews { view.removeFromSuperview() }
        for (index, chip) in chips.enumerated() {
            let button = Self.button(chip, selected: index == selected)
            button.addAction(UIAction { [weak self] _ in self?.onPick?(index) }, for: .touchUpInside)
            button.menu = UIMenu(children: [
                UIAction(
                    title: String(localized: "About \(chip.title)"),
                    image: UIImage(systemName: "info.circle")
                ) { [weak self] _ in self?.onInfo?(index) }
            ])
            button.showsMenuAsPrimaryAction = false
            button.accessibilityHint = String(localized: "Hold for what is behind it")
            row.addArrangedSubview(button)
        }
        layoutIfNeeded()
        if row.arrangedSubviews.indices.contains(selected) { bringIntoView(row.arrangedSubviews[selected].frame) }
    }

    /// How much of the next chip shows past the one in force, which is what says the strip goes on.
    private static let glimpse: CGFloat = 36

    /// Scrolls no further than it takes to show the chip at `frame` with the strip's margin and a
    /// glimpse of its neighbour beside it. The system's own way there stops at the content's edge and never in the margin, which
    /// stood the first chip of a strip that overflows against the edge of the screen.
    private func bringIntoView(_ frame: CGRect) {
        let first = -contentInset.left
        let last = max(first, contentSize.width + contentInset.right - bounds.width)
        let start = frame.minX - contentInset.left - Self.glimpse
        let end = frame.maxX + contentInset.right + Self.glimpse - bounds.width
        contentOffset.x = min(max(min(max(contentOffset.x, end), start), first), last)
    }

    private static func button(_ chip: Chip, selected: Bool) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: 6, leading: Theme.Spacing.m, bottom: 6, trailing: Theme.Spacing.m)
        configuration.titleLineBreakMode = .byTruncatingTail
        configuration.baseBackgroundColor =
            selected ? Theme.Color.accent : UIColor.label.withAlphaComponent(0.07)
        let ink = selected ? Theme.Color.onAccent : Theme.Color.label
        let quiet = selected ? Theme.Color.onAccent.withAlphaComponent(0.7) : Theme.Color.secondaryLabel
        let title = NSMutableAttributedString(
            string: chip.title, attributes: Theme.Ramp.attributes(.chip, color: ink))
        title.append(
            NSAttributedString(
                string: "  \(chip.count)", attributes: Theme.Ramp.attributes(.rowMeta, color: quiet)))
        configuration.attributedTitle = AttributedString(title)
        if let mark = chip.mark {
            let tint = selected ? Theme.Color.onAccent : Theme.Color.brandMark(mark.mark)
            let isTinted = selected || mark.badge == nil
            configuration.image = isTinted ? BrandMarkImage.stencil(mark, side: 14) : BrandMarkImage.image(mark, side: 14)
            configuration.imagePadding = Theme.Spacing.xs
            if isTinted {
                configuration.imageColorTransformer = UIConfigurationColorTransformer { _ in tint }
            }
        } else if let dot = chip.dot {
            configuration.image = UIImage(
                systemName: "circle.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 6, weight: .bold))
            configuration.imagePadding = Theme.Spacing.xs
            configuration.imageColorTransformer = UIConfigurationColorTransformer { _ in dot }
        }
        let button = UIButton(configuration: configuration)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.accessibilityLabel = "\(chip.title). \(chip.detail)"
        button.accessibilityTraits = selected ? [.button, .selected] : .button
        return button
    }
}
