import UIKit

/// The brief in one piece of glass, the same on the pictures' screen and on the clips', in the order it
/// is read: how, what to start from, the words, go.
///
/// Across the foot it is the floor of the screen: its glass runs to the bottom edge and under the home
/// indicator, and only what is in it rides the keyboard. Beside the picture it is a card with height to
/// spend, so the words get all of it and the button stands under them.
final class StudioDock: UIView {
    enum Form {
        /// Across the foot of the screen, as tall as its words.
        case floor
        /// A card beside the picture, the words over the button.
        case card
        /// A card a keyboard has left room for little more than the words in.
        case low
    }

    let chips = StudioChipFlow()
    let startFrom = StudioStartSlot()
    let box = StudioPromptBox()
    let go = StudioGoButton()
    private(set) var form = Form.floor

    private let glass = Theme.Glass.view()
    private var forms: [Form: [NSLayoutConstraint]] = [:]

    private static let margin = Theme.Spacing.m
    private static let head = Theme.Spacing.s
    private static let gap: CGFloat = 6
    private static let foot = Theme.Spacing.xs

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        glass.translatesAutoresizingMaskIntoConstraints = false
        chips.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        let content = glass.contentView
        [chips, startFrom, box, go].forEach(content.addSubview)
        let slot = StudioGoButton.height
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            chips.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.head),
            chips.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.margin),
            chips.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.margin),
            startFrom.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.margin),
            startFrom.widthAnchor.constraint(equalToConstant: slot),
            startFrom.heightAnchor.constraint(equalToConstant: slot),
            go.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -Self.margin),
            go.bottomAnchor.constraint(equalTo: startFrom.bottomAnchor),
        ])
        let resting = box.bottomAnchor.constraint(
            equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -Self.foot)
        resting.priority = UILayoutPriority(999)
        let abreast = [
            startFrom.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            box.leadingAnchor.constraint(equalTo: startFrom.trailingAnchor, constant: Theme.Spacing.s),
            go.leadingAnchor.constraint(equalTo: box.trailingAnchor, constant: Theme.Spacing.s),
        ]
        forms[.floor] = abreast + [
            box.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Self.gap), resting,
        ]
        forms[.low] = abreast + [
            box.topAnchor.constraint(equalTo: content.topAnchor, constant: Self.head),
            box.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.head),
        ]
        forms[.card] = [
            box.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Self.gap),
            box.leadingAnchor.constraint(equalTo: startFrom.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: go.trailingAnchor),
            startFrom.topAnchor.constraint(equalTo: box.bottomAnchor, constant: Theme.Spacing.s),
            startFrom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.head),
            go.leadingAnchor.constraint(equalTo: startFrom.trailingAnchor, constant: Theme.Spacing.s),
        ]
        stand(.floor)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The words ride the keyboard while the dock is the floor. A card stands clear of it as a whole.
    func ride(_ keyboard: NSLayoutYAxisAnchor) {
        let over = box.bottomAnchor.constraint(lessThanOrEqualTo: keyboard, constant: -Self.foot)
        forms[.floor]?.append(over)
        over.isActive = form == .floor
    }

    func take(_ next: Form) {
        guard next != form else { return }
        forms[form].map(NSLayoutConstraint.deactivate)
        stand(next)
    }

    private func stand(_ next: Form) {
        form = next
        chips.isHidden = next == .low
        box.fillsItsRoom = next != .floor
        go.fillsItsRow = next == .card
        forms[next].map(NSLayoutConstraint.activate)
        round(foot: next == .floor ? 0 : Theme.Radius.card)
    }

    private func round(foot radius: CGFloat) {
        if #available(iOS 26.0, *) {
            glass.cornerConfiguration = .uniformEdges(
                topRadius: .fixed(Theme.Radius.card), bottomRadius: .fixed(radius))
        } else {
            glass.layer.cornerRadius = Theme.Radius.card
            glass.layer.cornerCurve = .continuous
            glass.layer.maskedCorners = radius > 0
                ? [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
                : [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            glass.clipsToBounds = true
        }
    }

    /// What everything but the words takes of the height of a floor this wide.
    func overhead(within width: CGFloat) -> CGFloat {
        Self.head + chips.sizeThatFits(CGSize(width: width - 2 * Self.margin, height: 0)).height
            + Self.gap + Self.foot
    }
}
