import AppKit
import TailscodeCore

/// Draws what something wears (`MarkLook`): its character, and where it has a decoration a round cut out
/// of the character's upper right corner with the decoration in it, each in its own colour.
enum MarkPaint {
    /// Draws into a square of a context whose y runs down. The round is clipped away rather than wiped,
    /// so whatever is behind the icon is never touched.
    static func draw(_ look: MarkLook, in square: CGRect, context: CGContext, mark: NSColor, badge: NSColor) {
        let side = square.width
        context.saveGState()
        context.translateBy(x: square.minX, y: square.minY)
        context.saveGState()
        if look.badge != nil {
            let around = CGMutablePath()
            around.addRect(CGRect(x: -side, y: -side, width: side * 3, height: side * 3))
            around.addEllipse(in: rect(MarkLook.Layout.cut(side: side)))
            context.addPath(around)
            context.clip(using: .evenOdd)
        }
        fill(look.mark, MarkLook.Layout.mark(side: side, hasBadge: look.badge != nil), mark, context)
        context.restoreGState()
        if let decoration = look.badge { fill(decoration, MarkLook.Layout.badge(side: side), badge, context) }
        context.restoreGState()
    }

    private static func fill(_ mark: BrandMark, _ square: MarkLook.Layout.Square, _ color: NSColor, _ context: CGContext) {
        context.saveGState()
        context.translateBy(x: square.x, y: square.y)
        context.addPath(mark.outline.path(side: square.side))
        context.setFillColor(color.cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    static func rect(_ square: MarkLook.Layout.Square) -> CGRect {
        CGRect(x: square.x, y: square.y, width: square.side, height: square.side)
    }
}

/// An icon standing in a view, in its own colours, or nothing where there is none.
@MainActor
final class MarkLookView: NSView {
    var look: MarkLook? {
        didSet { if look != oldValue { needsDisplay = true } }
    }
    private let side: CGFloat

    init(_ look: MarkLook?, side: CGFloat) {
        self.look = look
        self.side = side
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: side, height: side) }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let look, let context = NSGraphicsContext.current?.cgContext else { return }
        MarkPaint.draw(
            look, in: bounds, context: context, mark: MacTheme.Color.brandMark(look.mark),
            badge: MacTheme.Color.brandMark(look.badge ?? look.mark))
    }
}

@MainActor
enum BrandMarkImage {
    /// The icon with `gap` points of room after it, for a control that draws its image as it comes: an
    /// accessory-bar button neither tints a template nor leaves room between its image and its title.
    /// `color` draws both parts in one colour, for a control that is selected; without it each wears its
    /// own. The colours are read at each draw, so they follow the appearance.
    static func inked(_ look: MarkLook, side: CGFloat, color: NSColor?, gap: CGFloat) -> NSImage {
        let mark = color ?? MacTheme.Color.brandMark(look.mark)
        let badge = color ?? MacTheme.Color.brandMark(look.badge ?? look.mark)
        return NSImage(size: NSSize(width: side + gap, height: side), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            MarkPaint.draw(
                look, in: CGRect(x: 0, y: 0, width: side, height: side), context: context, mark: mark, badge: badge)
            return true
        }
    }

    /// The icon `side` points square, or that much room where there is none, so names keep one left edge
    /// down a list that mixes makers.
    static func slot(_ look: MarkLook?, side: CGFloat) -> NSView {
        let view = MarkLookView(look, side: side)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: side),
            view.heightAnchor.constraint(equalToConstant: side),
        ])
        return view
    }
}
