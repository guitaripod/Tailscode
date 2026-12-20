import TailscodeCore
import UIKit

/// An agent's face: its program's own mark on a tile of the agent's colour, the mark of the house
/// it thinks with on the tile's upper corner where that is another house's, and what it is doing in
/// a badge on the lower one, which moves in step with every other mark in the app. The board, an
/// ask, an ending, a peek and every chat row wear it, so an agent looks like itself wherever it
/// stands; two agents that are different programs, or think with different houses' models, never
/// wear the same face. One that is settled dims its tile and keeps its badge. Each corner is cut out
/// of the tile rather than painted over, so the face sits on a card, a list or glass alike.
@MainActor
final class AgentFaceView: UIView {
    enum Size {
        case row, card, peek
        /// A chat row's face, its tile as wide as the row's type asks for.
        case list(CGFloat)

        var side: CGFloat {
            switch self {
            case .row: return 38
            case .card: return 42
            case .peek: return 56
            case .list(let side): return side
            }
        }

        /// How far the corner marks stand out past the tile.
        var notch: CGFloat { (side * 0.1).rounded() }

        /// The face's whole width and height: the tile and the notch its corners stand out by.
        var whole: CGFloat { side + notch }

        /// The badge's glyph against the tile's side: a row's face is small, and its badge is the
        /// state a list is scanned for, so it keeps the glyph a row's state column always had.
        var badgeShare: CGFloat {
            if case .list = self { return 0.4 }
            return 0.27
        }

        /// The disc the badge sits on, against the tile's side.
        var discShare: CGFloat {
            if case .list = self { return 0.58 }
            return 0.5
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
    private let unreadDot = UIView()
    private let cut = CAShapeLayer()
    private var crest: AgentCrest?
    private var shown: (crest: AgentCrest?, settled: Bool)?

    init(size: Size) {
        self.size = size
        badge = ActivityBadgeView(pointSize: (size.side * size.badgeShare).rounded())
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
        cut.fillRule = .evenOdd
        tile.layer.mask = cut
        markView.contentMode = .center
        initialLabel.font = .systemFont(ofSize: (side * 0.42).rounded(), weight: .bold)
        initialLabel.textAlignment = .center
        let mindSide = (side * 0.44).rounded()
        mindView.contentMode = .center
        let badgeSide = (side * size.discShare).rounded()
        let dotSide = max(7, (side * 0.26).rounded())
        unreadDot.backgroundColor = Theme.Color.accent
        unreadDot.layer.cornerRadius = dotSide / 2
        unreadDot.isHidden = true
        for view in [tile, markView, initialLabel, mindDisc, mindView, badgeDisc, badge, unreadDot] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        addSubview(tile)
        tile.addSubview(markView)
        tile.addSubview(initialLabel)
        addSubview(mindDisc)
        mindDisc.addSubview(mindView)
        addSubview(badgeDisc)
        badgeDisc.addSubview(badge)
        badgeDisc.addSubview(unreadDot)
        let notch = size.notch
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
            unreadDot.widthAnchor.constraint(equalToConstant: dotSide),
            unreadDot.heightAnchor.constraint(equalToConstant: dotSide),
            unreadDot.centerXAnchor.constraint(equalTo: badgeDisc.centerXAnchor),
            unreadDot.centerYAnchor.constraint(equalTo: badgeDisc.centerYAnchor),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (face: AgentFaceView, _) in
            face.paint()
        }
    }

    /// Wears `crest` with `icon` in the badge, or the unread dot there when nothing is going on
    /// and something is new; a settled agent's tile goes quiet and its badge stays bright, because
    /// the badge is what is news about it.
    func show(_ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool = false, unread: Bool = false) {
        badge.show(icon, spoken: nil)
        let dot = icon == nil && unread
        unreadDot.isHidden = !dot
        let corner = icon != nil || dot
        if badgeDisc.isHidden == corner {
            badgeDisc.isHidden = !corner
            setNeedsLayout()
        }
        guard shown == nil || shown?.crest != crest || shown?.settled != settled else { return }
        shown = (crest, settled)
        self.crest = crest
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
        setNeedsLayout()
        paint()
    }

    func prepareForReuse() {
        badge.prepareForReuse()
        crest = nil
        shown = nil
    }

    /// Cuts the corner marks that are showing out of the tile, down to whatever the face sits on.
    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(rect: tile.bounds.insetBy(dx: -2, dy: -2))
        for disc in [mindDisc, badgeDisc] where !disc.isHidden {
            path.append(UIBezierPath(ovalIn: convert(disc.frame, to: tile)))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cut.frame = tile.bounds
        cut.path = path.cgPath
        CATransaction.commit()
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
