import AppKit
import TailscodeCore

/// An agent's face on the board: its program's own mark on a tile of the agent's colour, the mark
/// of the house it thinks with on the tile's upper corner where that is another house's, and what
/// it is doing in a badge on the lower one, which moves in step with every other mark in the app.
/// The phone's face, drawn the same way, so an agent looks like itself on every desk.
@MainActor
final class AgentFaceView: NSView {
    enum Size {
        case row, card, peek

        var side: CGFloat {
            let points: CGFloat
            switch self {
            case .row: points = 30
            case .card: points = 34
            case .peek: points = 46
            }
            return (points * MacTheme.UIScale.factor).rounded()
        }
    }

    let badge: ActivityBadgeView
    private let size: Size
    private let markView = NSImageView()
    private let initial = NSTextField(labelWithString: "")
    private let mindView = NSImageView()
    private(set) var crest: AgentCrest?
    private var settled = false
    private var hasBadge = false

    /// The colour of whatever the face stands on, which the two corner discs are cut from so they
    /// read as notches in the tile rather than stickers on it.
    var ground: NSColor = MacTheme.Color.canvas {
        didSet { needsDisplay = true }
    }

    init(size: Size) {
        self.size = size
        badge = ActivityBadgeView(pointSize: (size.side * 0.3).rounded())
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

    private var notch: CGFloat { (size.side * 0.1).rounded() }
    private var tileRect: CGRect { CGRect(x: 0, y: notch, width: size.side, height: size.side) }
    private var mindRect: CGRect {
        let side = (size.side * 0.44).rounded()
        return CGRect(x: bounds.width - side, y: 0, width: side, height: side)
    }
    private var badgeRect: CGRect {
        let side = (size.side * 0.52).rounded()
        return CGRect(x: bounds.width - side, y: bounds.height - side, width: side, height: side)
    }

    /// Wears `crest` with `icon` in the badge; a settled agent's tile goes quiet and its badge
    /// stays bright, because the badge is what is news about it.
    func show(_ crest: AgentCrest?, icon: ActivityIcon?, settled: Bool = false) {
        self.crest = crest
        self.settled = settled
        hasBadge = icon != nil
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
        let tile = NSBezierPath(roundedRect: tileRect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
        hue.withAlphaComponent((dark ? 0.2 : 0.14) * fade).setFill()
        tile.fill()
        hue.withAlphaComponent((dark ? 0.42 : 0.3) * fade).setStroke()
        tile.lineWidth = 1
        tile.stroke()
        ground.setFill()
        if !mindView.isHidden { NSBezierPath(ovalIn: mindRect).fill() }
        if hasBadge { NSBezierPath(ovalIn: badgeRect).fill() }
    }
}
