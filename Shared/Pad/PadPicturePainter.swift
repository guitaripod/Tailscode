import CoreGraphics
import CoreText
import Foundation
import TailscodeCore

/// Paints a controller with everything that is being pressed lit, for the page that shows it. The iPhone and
/// the Mac paint the same one.
struct PadPicturePainter {
    struct Colours {
        var body, rim, part, ink, lit, litInk, screen: CGColor
    }

    let picture: PadPicture
    let kind: PadKind

    init(_ kind: PadKind) {
        self.kind = kind
        picture = PadPicture.of(kind)
    }

    /// How tall it is at a width.
    func height(at width: CGFloat) -> CGFloat { (width * picture.height).rounded(.up) }

    /// Paints it in a place whose `y` grows downwards.
    func paint(_ snapshot: PadSnapshot, has buttons: PadButtons, in place: CGRect, _ colours: Colours, on context: CGContext) {
        let size = place.width
        context.saveGState()
        context.translateBy(x: place.minX, y: place.minY)
        let body = CGMutablePath()
        for stroke in picture.body { Self.add(stroke, to: body, size) }
        context.addPath(body)
        context.setFillColor(colours.body)
        context.fillPath()
        context.addPath(body)
        context.setStrokeColor(colours.rim)
        context.setLineWidth(max(1, size * 0.005))
        context.strokePath()
        if let screen = picture.screen {
            context.addPath(Self.rounded(screen, 0.02, size))
            context.setFillColor(colours.screen)
            context.fillPath()
        }
        for part in picture.parts(for: kind) where buttons.has(part.button) || !Self.isExtra(part.button) {
            paint(part, snapshot, colours, size, context)
        }
        context.restoreGState()
    }

    /// The buttons not every pad of a family has.
    private static func isExtra(_ button: PadButton) -> Bool { [.p1, .p2, .p3, .p4, .share].contains(button) }

    private func paint(_ part: PadPicture.Part, _ snapshot: PadSnapshot, _ colours: Colours, _ size: CGFloat, _ context: CGContext) {
        let isDown = snapshot.isDown(part.button)
        let pull = part.button == .l2 ? snapshot.l2 : part.button == .r2 ? snapshot.r2 : isDown ? 1 : 0
        var frame = PadPicture.frame(of: part.shape)
        let path: CGPath
        switch part.shape {
        case .round:
            if let side = part.stick {
                let base = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height).insetBy(dx: -0.012, dy: -0.012)
                context.setStrokeColor(colours.rim)
                context.setLineWidth(max(1, size * 0.005))
                context.strokeEllipse(in: Self.scaled(base, size))
                let lean = snapshot.stick(side)
                frame.x += lean.x * 0.026
                frame.y -= lean.y * 0.026
            }
            path = CGPath(ellipseIn: Self.scaled(CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height), size), transform: nil)
        case .bar(_, let corner): path = Self.rounded(frame, corner, size)
        }
        context.addPath(path)
        context.setFillColor(colours.part)
        context.fillPath()
        let isLeaning = part.stick.map { !snapshot.stick($0).isResting } ?? false
        if pull > 0.02 || isLeaning {
            context.saveGState()
            context.addPath(path)
            context.clip()
            context.setFillColor(colours.lit)
            let whole = path.boundingBox
            context.setAlpha(isDown || part.stick == nil ? 1 : 0.55)
            context.fill(CGRect(x: whole.minX, y: whole.minY, width: whole.width * (part.stick == nil ? CGFloat(pull) : 1), height: whole.height))
            context.restoreGState()
        }
        letter(part, frame, isDown ? colours.litInk : colours.ink, size, context)
    }

    /// What is printed on the four of the face, which are told apart by nothing else.
    private func letter(_ part: PadPicture.Part, _ frame: SplitRect, _ colour: CGColor, _ size: CGFloat, _ context: CGContext) {
        guard [.a, .b, .x, .y].contains(part.button) else { return }
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, frame.height * size * 0.58, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, 12, nil)
        let words = NSAttributedString(
            string: PadGlyph.of(part.button, on: kind).text,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
            ])
        let line = CTLineCreateWithAttributedString(words)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: frame.midX * size - bounds.midX, y: frame.midY * size + bounds.midY)
        context.scaleBy(x: 1, y: -1)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private static func scaled(_ rect: CGRect, _ size: CGFloat) -> CGRect {
        CGRect(x: rect.minX * size, y: rect.minY * size, width: rect.width * size, height: rect.height * size)
    }

    private static func rounded(_ rect: SplitRect, _ corner: Double, _ size: CGFloat) -> CGPath {
        let frame = scaled(CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height), size)
        let radius = min(CGFloat(corner) * size, frame.width / 2, frame.height / 2)
        return CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    private static func add(_ stroke: PadPicture.Stroke, to path: CGMutablePath, _ size: CGFloat) {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CGFloat(x) * size, y: CGFloat(y) * size) }
        switch stroke {
        case .move(let x, let y): path.move(to: at(x, y))
        case .line(let x, let y): path.addLine(to: at(x, y))
        case .curve(let ax, let ay, let bx, let by, let x, let y): path.addCurve(to: at(x, y), control1: at(ax, ay), control2: at(bx, by))
        case .close: path.closeSubpath()
        }
    }
}
