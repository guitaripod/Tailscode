import UIKit

/// The brief in one piece of glass, the same on the pictures' screen and on the clips', in the order it
/// is read: how, what to start from, the words, go.
///
/// Across the foot it is an island of glass with the picture going on under it, as close to the edges as its
/// corners follow the screen's own, and it rides the keyboard whole. Beside the picture it is a card with
/// height to spend, so the words get all of it and the button stands under them.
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

    private static let margin: CGFloat = 10
    private static let head: CGFloat = 10
    private static let gap = Theme.Spacing.s
    private static let foot: CGFloat = 10
    /// How far into the home indicator's own part of the screen what is in it may come down.
    private static let sink = Theme.Spacing.s
    /// How round everything in it is: what an edge this far inside its own rounds to.
    static let innerRadius: CGFloat = 20
    private static let radius: CGFloat = 30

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
        let resting = box.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -Self.foot)
        resting.priority = UILayoutPriority(StudioRoom.resting.rawValue - 2)
        let abreast = [
            startFrom.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            box.leadingAnchor.constraint(equalTo: startFrom.trailingAnchor, constant: Theme.Spacing.s),
            go.leadingAnchor.constraint(equalTo: box.trailingAnchor, constant: Theme.Spacing.s),
        ]
        forms[.floor] = abreast + [
            box.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: Self.gap), resting,
            box.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -Self.foot),
            box.bottomAnchor.constraint(
                lessThanOrEqualTo: safeAreaLayoutGuide.bottomAnchor, constant: Self.sink),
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
        round()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// It rides the keyboard while it stands at the foot. A card stands clear of it by itself.
    func ride(_ keyboard: NSLayoutYAxisAnchor) {
        let over = bottomAnchor.constraint(lessThanOrEqualTo: keyboard, constant: -StudioRoom.shore)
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
    }

    private func round() {
        if #available(iOS 26.0, *) {
            glass.cornerConfiguration = .uniformEdges(
                topRadius: .fixed(Self.radius), bottomRadius: .containerConcentric(minimum: Self.radius))
        } else {
            glass.layer.cornerRadius = Self.radius
            glass.layer.cornerCurve = .continuous
            glass.clipsToBounds = true
        }
    }

    /// What everything but the words takes of the height of a floor this wide.
    func overhead(within width: CGFloat) -> CGFloat {
        Self.head + chips.sizeThatFits(CGSize(width: width - 2 * Self.margin, height: 0)).height
            + Self.gap
    }

    /// What it takes under its words on a screen that keeps this much of its foot to itself.
    func foot(over safe: CGFloat) -> CGFloat { max(Self.foot, safe - Self.sink - StudioRoom.shore) }
}
