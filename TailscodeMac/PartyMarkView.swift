import AppKit
import TailscodeCore

/// Who stands for a model on a card: the creature drawn for its maker, in the creature's own
/// colour with its light round it, the same one the lists, the iPhone and the iPad show. A model
/// nobody here can place is a dotted circle, and a hollow slot a drawn one with a plus, so the
/// grid keeps its shape whether or not a model is in it.
///
/// It is a stack of layers rather than a drawing so the glow can be a real shadow and so the whole
/// figure can be lifted and carried by its card without a redraw.
@MainActor
final class PartyMarkView: NSView {
    private enum Showing {
        case creature(MarkLook)
        case unplaced
        case hollow
    }

    private let figure = CAShapeLayer()
    /// What is left of the figure where its decoration stands in it.
    private let around = CAShapeLayer()
    private let badge = CAShapeLayer()
    /// The creature as it was sculpted, in place of the figure and its badge where it is large enough to be seen.
    private let sculpture = CALayer()
    private let ring = CAShapeLayer()
    private let plus = CAShapeLayer()
    private var showing = Showing.hollow
    private var isAway = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        figure.fillRule = .evenOdd
        figure.shadowOffset = .zero
        sculpture.shadowOffset = .zero
        around.fillRule = .evenOdd
        badge.fillRule = .evenOdd
        ring.fillColor = nil
        ring.lineWidth = 1.5
        plus.fillColor = nil
        plus.lineWidth = 1.8
        plus.lineCap = .round
        for sublayer in [figure, badge, sculpture, ring, plus] { layer?.addSublayer(sublayer) }
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { true }

    /// Stands `mark` on the card, its light out when the machine behind it does not answer.
    func show(_ mark: MarkLook?, away: Bool = false) {
        showing = mark.map(Showing.creature) ?? .unplaced
        isAway = away
        restyle()
    }

    /// The empty slot: a circle to be filled.
    func showHollow() {
        showing = .hollow
        restyle()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let side = min(bounds.width, bounds.height)
        for part in [figure, badge, sculpture, ring, plus] { part.frame = bounds }
        if case .creature(let look) = showing {
            figure.path = Self.path(of: look.mark, in: MarkLook.Layout.mark(side: side, hasBadge: look.badge != nil))
            figure.shadowRadius = side * 0.2
            badge.path = look.badge.map { Self.path(of: $0, in: MarkLook.Layout.badge(side: side)) }
            figure.mask = look.badge == nil ? nil : around
            around.frame = figure.bounds
            let left = CGMutablePath()
            left.addRect(figure.bounds.insetBy(dx: -side, dy: -side))
            left.addEllipse(in: MarkPaint.rect(MarkLook.Layout.cut(side: side)))
            around.path = left
            sculpture.frame = CGRect(x: 0, y: 0, width: side, height: side)
            sculpture.contents = picture(of: look, side: side)
            sculpture.shadowRadius = side * 0.2
            sculpture.isHidden = sculpture.contents == nil
            figure.isHidden = !sculpture.isHidden
            badge.isHidden = look.badge == nil || !sculpture.isHidden
        }
        let round = bounds.insetBy(dx: ring.lineWidth / 2, dy: ring.lineWidth / 2)
        ring.path = CGPath(ellipseIn: round, transform: nil)
        plus.path = Self.cross(in: bounds)
        CATransaction.commit()
    }

    /// The creature and its decoration as they were sculpted, or nothing where the card is too small for that.
    private func picture(of look: MarkLook, side: CGFloat) -> CGImage? {
        let scale = window?.backingScaleFactor ?? 2
        guard SculptStudio.shows(look.mark, pixels: Double(side * scale)) else { return nil }
        return FaceAuraPress.image(size: CGSize(width: side, height: side), scale: scale) { context in
            effectiveAppearance.performAsCurrentDrawingAppearance {
                MarkPaint.draw(
                    look, in: CGRect(x: 0, y: 0, width: side, height: side), context: context,
                    mark: MacTheme.Color.brandMark(look.mark), badge: MacTheme.Color.brandMark(look.badge ?? look.mark))
            }
        }
    }

    private static func path(of mark: BrandMark, in square: MarkLook.Layout.Square) -> CGPath {
        var place = CGAffineTransform(translationX: square.x, y: square.y)
        let outline = mark.outline.path(side: square.side)
        return outline.copy(using: &place) ?? outline
    }

    private static func cross(in box: CGRect) -> CGPath {
        let arm = box.width * 0.18
        let cross = CGMutablePath()
        cross.move(to: CGPoint(x: box.midX - arm, y: box.midY))
        cross.addLine(to: CGPoint(x: box.midX + arm, y: box.midY))
        cross.move(to: CGPoint(x: box.midX, y: box.midY - arm))
        cross.addLine(to: CGPoint(x: box.midX, y: box.midY + arm))
        return cross
    }

    private func restyle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            switch showing {
            case .creature(let look):
                let ink = MacTheme.Color.brandMark(look.mark).cgColor
                badge.fillColor = look.badge.map { MacTheme.Color.brandMark($0).cgColor }
                badge.isHidden = look.badge == nil
                figure.fillColor = ink
                figure.shadowColor = ink
                figure.shadowOpacity = isAway ? 0 : 0.45
                sculpture.shadowColor = ink
                sculpture.shadowOpacity = figure.shadowOpacity
                figure.isHidden = false
                ring.isHidden = true
                plus.isHidden = true
            case .unplaced, .hollow:
                let isHollow = if case .hollow = showing { true } else { false }
                figure.isHidden = true
                badge.isHidden = true
                sculpture.isHidden = true
                ring.isHidden = false
                ring.lineDashPattern = isHollow ? nil : [0.5, 4]
                ring.lineCap = isHollow ? .butt : .round
                ring.strokeColor = MacTheme.Color.tertiaryLabel.cgColor
                plus.isHidden = !isHollow
                plus.strokeColor = MacTheme.Color.secondaryLabel.cgColor
            }
        }
        CATransaction.commit()
        needsLayout = true
    }
}
