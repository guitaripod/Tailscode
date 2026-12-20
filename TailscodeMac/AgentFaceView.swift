import AppKit
import TailscodeCore

/// An agent's face: its program's own mark on a tile of the agent's colour, the mark of the house
/// it thinks with on the tile's upper corner where that is another house's, and what it is doing in
/// a badge on the lower one, which moves in step with every other mark in the app. The board, an
/// ask, a peek and every chat row in the sidebar wear it, as the phone's face is drawn, so an agent
/// looks like itself on every desk. Each corner is cut out of the tile rather than painted over, so
/// the face sits on a card or on the sidebar's glass alike.
@MainActor
final class AgentFaceView: NSView {
    enum Size {
        case row, card, peek
        /// A chat row's face in the sidebar's state column.
        case list

        var side: CGFloat {
            let points: CGFloat
            switch self {
            case .row: points = 30
            case .card: points = 34
            case .peek: points = 46
            case .list: points = 24
            }
            return (points * MacTheme.UIScale.factor).rounded()
        }

        /// How far the corner marks stand out past the tile.
        var notch: CGFloat { (side * 0.1).rounded() }

        /// The face's whole width and height.
        var whole: CGFloat { side + notch }

        /// The badge's glyph against the tile's side: a row's face is small, and its badge is the
        /// state a list is scanned for, so it keeps the glyph the state column always had.
        var badgeShare: CGFloat { self == .list ? 0.42 : 0.3 }

        /// The disc the badge sits on, against the tile's side.
        var discShare: CGFloat { self == .list ? 0.6 : 0.52 }
    }

    let badge: ActivityBadgeView
    private let size: Size
    private let markView = NSImageView()
    private let initial = NSTextField(labelWithString: "")
    private let mindView = NSImageView()
    private(set) var crest: AgentCrest?
    private var settled = false
    private var hasBadge = false
    private(set) var isUnread = false

    init(size: Size) {
        self.size = size
        badge = ActivityBadgeView(pointSize: (size.side * size.badgeShare).rounded())
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
        for view in [markView, mindView] {
            view.imageScaling = .scaleNone
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        initial.font = .systemFont(ofSize: (size.side * 0.42).rounded(), weight: .bold)
        initial.alignment = .center
        initial.setAccessibilityElement(false)
        addSubview(initial)
        addSubview(badge)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size.side + notch),
            heightAnchor.constraint(equalToConstant: size.side + notch),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private var notch: CGFloat { size.notch }
    private var tileRect: CGRect { CGRect(x: 0, y: notch, width: size.side, height: size.side) }
    private var mindRect: CGRect {
        let side = (size.side * 0.44).rounded()
        return CGRect(x: bounds.width - side, y: 0, width: side, height: side)
    }
    private var badgeRect: CGRect {
        let side = (size.side * size.discShare).rounded()
        return CGRect(x: bounds.width - side, y: bounds.height - side, width: side, height: side)
    }

    /// Wears `crest` with `icon` in the badge, or the unread dot there when nothing is going on
    /// and something is new; a settled agent's tile goes quiet and its badge stays bright, because
    /// the badge is what is news about it.
    func show(_ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool = false, unread: Bool = false) {
        self.crest = crest
        self.settled = settled
        hasBadge = icon != nil
        isUnread = icon == nil && unread
        badge.show(icon, spoken: nil)
        badge.isHidden = icon == nil
        let side = size.side
        if let mark = crest?.agent {
            markView.image = BrandMarkImage.template(mark, side: (side * 0.56).rounded())
            markView.isHidden = false
            initial.isHidden = true
        } else {
            markView.isHidden = true
            initial.stringValue = crest?.initial ?? "·"
            initial.isHidden = false
        }
        if let mind = crest?.mind {
            mindView.image = BrandMarkImage.template(mind, side: (side * 0.28).rounded())
            mindView.contentTintColor = MacTheme.Color.brandMark(mind)
            mindView.isHidden = false
        } else {
            mindView.isHidden = true
        }
        let hue = crest.map(MacTheme.Color.crest) ?? MacTheme.Color.secondaryLabel
        markView.contentTintColor = crest?.inksAgent == true ? hue : MacTheme.Color.label
        initial.textColor = hue
        for view in [markView, initial, mindView] { view.alphaValue = settled ? 0.6 : 1 }
        needsLayout = true
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let tile = tileRect
        markView.frame = tile
        let text = initial.fittingSize
        initial.frame = CGRect(
            x: tile.midX - text.width / 2, y: tile.midY - text.height / 2, width: text.width, height: text.height)
        mindView.frame = mindRect
        let room = badge.intrinsicContentSize
        badge.frame = CGRect(
            x: badgeRect.midX - room.width / 2, y: badgeRect.midY - room.height / 2, width: room.width,
            height: room.height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.isDark
        let hue = (crest.map(MacTheme.Color.crest) ?? MacTheme.Color.secondaryLabel).usingColorSpace(.sRGB)
            ?? MacTheme.Color.secondaryLabel
        let fade: CGFloat = settled ? 0.6 : 1
        let radius = (size.side * 0.3).rounded()
        NSGraphicsContext.saveGraphicsState()
        let keep = NSBezierPath(rect: bounds)
        if !mindView.isHidden { keep.append(NSBezierPath(ovalIn: mindRect)) }
        if hasBadge || isUnread { keep.append(NSBezierPath(ovalIn: badgeRect)) }
        keep.windingRule = .evenOdd
        keep.addClip()
        let tile = NSBezierPath(roundedRect: tileRect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        hue.withAlphaComponent((dark ? 0.2 : 0.14) * fade).setFill()
        tile.fill()
        hue.withAlphaComponent((dark ? 0.42 : 0.3) * fade).setStroke()
        tile.lineWidth = 1
        tile.stroke()
        NSGraphicsContext.restoreGraphicsState()
        guard isUnread else { return }
        let dot = max(6, (size.side * 0.28).rounded())
        MacTheme.Color.accent.setFill()
        NSBezierPath(ovalIn: CGRect(x: badgeRect.midX - dot / 2, y: badgeRect.midY - dot / 2, width: dot, height: dot)).fill()
    }

    /// Whether the face shows its state in the badge, for a harness that reads a row's grammar.
    var showsBadge: Bool { hasBadge }
}
