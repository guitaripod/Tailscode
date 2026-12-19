import TailscodeCore
import UIKit

/// An agent's face on the board: its program's own mark on a tile of the agent's colour, the mark
/// of the house it thinks with on the tile's upper corner where that is another house's, and what
/// it is doing in a badge on the lower one, which moves in step with every other mark in the app.
/// Two agents that are different programs, or think with different houses' models, never wear the
/// same face; one that is settled dims its tile and keeps its badge.
@MainActor
final class AgentFaceView: UIView {
    enum Size {
        case row, card, peek

        var side: CGFloat {
            switch self {
            case .row: return 38
            case .card: return 42
            case .peek: return 56
            }
        }
    }

    let badge: ActivityBadgeView
    private let size: Size
    private let tile = UIView()
    private let markView = UIImageView()
    private let initialLabel = UILabel()
    private let mindDisc = UIView()
    private let mindView = UIImageView()
    private let badgeDisc = UIView()
    private var crest: AgentCrest?

    /// The colour of whatever the face stands on, which the two corner discs are cut from so they
    /// read as notches in the tile rather than stickers on it.
    var ground: UIColor = Theme.Color.groupedBackground {
        didSet {
            mindDisc.backgroundColor = ground
            badgeDisc.backgroundColor = ground
        }
    }

    init(size: Size) {
        self.size = size
        badge = ActivityBadgeView(pointSize: (size.side * 0.27).rounded())
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        let side = size.side
        tile.layer.cornerRadius = (side * 0.3).rounded()
        tile.layer.cornerCurve = .continuous
        tile.layer.borderWidth = 1
        markView.contentMode = .center
        initialLabel.font = .systemFont(ofSize: (side * 0.42).rounded(), weight: .bold)
        initialLabel.textAlignment = .center
        let mindSide = (side * 0.44).rounded()
        mindDisc.layer.cornerRadius = mindSide / 2
        mindView.contentMode = .center
        let badgeSide = (side * 0.5).rounded()
        badgeDisc.layer.cornerRadius = badgeSide / 2
        for view in [tile, markView, initialLabel, mindDisc, mindView, badgeDisc, badge] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        addSubview(tile)
        tile.addSubview(markView)
        tile.addSubview(initialLabel)
        addSubview(mindDisc)
        mindDisc.addSubview(mindView)
        addSubview(badgeDisc)
        badgeDisc.addSubview(badge)
        let notch = (side * 0.1).rounded()
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: side + notch),
            heightAnchor.constraint(equalToConstant: side + notch),
            tile.leadingAnchor.constraint(equalTo: leadingAnchor),
            tile.topAnchor.constraint(equalTo: topAnchor, constant: notch),
            tile.widthAnchor.constraint(equalToConstant: side),
            tile.heightAnchor.constraint(equalToConstant: side),
            markView.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            markView.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            initialLabel.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            initialLabel.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            mindDisc.widthAnchor.constraint(equalToConstant: mindSide),
            mindDisc.heightAnchor.constraint(equalToConstant: mindSide),
            mindDisc.trailingAnchor.constraint(equalTo: trailingAnchor),
            mindDisc.topAnchor.constraint(equalTo: topAnchor),
            mindView.centerXAnchor.constraint(equalTo: mindDisc.centerXAnchor),
            mindView.centerYAnchor.constraint(equalTo: mindDisc.centerYAnchor),
            badgeDisc.widthAnchor.constraint(equalToConstant: badgeSide),
            badgeDisc.heightAnchor.constraint(equalToConstant: badgeSide),
            badgeDisc.trailingAnchor.constraint(equalTo: trailingAnchor),
            badgeDisc.bottomAnchor.constraint(equalTo: bottomAnchor),
            badge.centerXAnchor.constraint(equalTo: badgeDisc.centerXAnchor),
            badge.centerYAnchor.constraint(equalTo: badgeDisc.centerYAnchor),
        ])
        ground = Theme.Color.groupedBackground
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (face: AgentFaceView, _) in
            face.paint()
        }
    }

    /// Wears `crest` with `icon` in the badge; a settled agent's tile goes quiet and its badge
    /// stays bright, because the badge is what is news about it.
    func show(_ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool = false) {
        self.crest = crest
        badge.show(icon, spoken: nil)
        badgeDisc.isHidden = icon == nil
        tile.alpha = settled ? 0.55 : 1
        mindDisc.alpha = settled ? 0.55 : 1
        let side = size.side
        if let mark = crest?.agent {
            markView.image = BrandMarkImage.template(mark, side: (side * 0.56).rounded())
            markView.isHidden = false
            initialLabel.isHidden = true
        } else {
            markView.image = nil
            markView.isHidden = true
            initialLabel.text = crest?.initial ?? "·"
            initialLabel.isHidden = false
        }
        if let mind = crest?.mind {
            mindView.image = BrandMarkImage.template(mind, side: (side * 0.28).rounded())
            mindView.tintColor = Theme.Color.brandMark(mind)
            mindDisc.isHidden = false
        } else {
            mindDisc.isHidden = true
        }
        paint()
    }

    func prepareForReuse() {
        badge.prepareForReuse()
        crest = nil
    }

    private func paint() {
        let hue = crest.map(Theme.Color.crest) ?? Theme.Color.secondaryLabel
        let resolved = hue.resolvedColor(with: traitCollection)
        let dark = traitCollection.userInterfaceStyle == .dark
        tile.backgroundColor = resolved.withAlphaComponent(dark ? 0.2 : 0.14)
        tile.layer.borderColor = resolved.withAlphaComponent(dark ? 0.42 : 0.3).cgColor
        let ink = crest?.inksAgent == true ? resolved : Theme.Color.label.resolvedColor(with: traitCollection)
        markView.tintColor = ink
        initialLabel.textColor = resolved
    }
}
