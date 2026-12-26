import CoreGraphics
import CoreText
import Foundation
import MidgarStage
import TailscodeCore

/// A card being painted for the Pro tour. Its measures count from the top left corner, the way a card is designed,
/// on a Core Graphics context that counts from the bottom left; `box` turns one into the other.
struct ProCanvas {
    let context: CGContext
    let size: CGSize

    /// - Parameter ground: the colour the whole card starts in.
    init?(_ size: CGSize, ground: MidgarHeroColor) {
        guard
            let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: ProStage.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        self.context = context
        self.size = size
        context.setFillColor(ProStage.color(ground))
        context.fill(CGRect(origin: .zero, size: size))
    }

    var image: CGImage? { context.makeImage() }

    func box(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: size.height - top - height, width: width, height: height)
    }

    func point(_ x: CGFloat, _ top: CGFloat) -> CGPoint {
        CGPoint(x: x, y: size.height - top)
    }

    func fill(_ box: CGRect, radius: CGFloat = 0, with ink: MidgarHeroColor, alpha: CGFloat = 1) {
        context.setFillColor(ProStage.color(ink, alpha: alpha))
        context.addPath(rounded(box, radius))
        context.fillPath()
    }

    func outline(_ box: CGRect, radius: CGFloat, with ink: MidgarHeroColor, alpha: CGFloat = 1, width: CGFloat) {
        context.setStrokeColor(ProStage.color(ink, alpha: alpha))
        context.setLineWidth(width)
        context.addPath(rounded(box.insetBy(dx: width / 2, dy: width / 2), max(radius - width / 2, 0)))
        context.strokePath()
    }

    /// One stroke through `points`, with round ends and corners.
    func stroke(_ points: [CGPoint], with ink: MidgarHeroColor, alpha: CGFloat = 1, width: CGFloat) {
        guard let first = points.first else { return }
        context.setStrokeColor(ProStage.color(ink, alpha: alpha))
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.move(to: first)
        points.dropFirst().forEach { context.addLine(to: $0) }
        context.strokePath()
    }

    /// `tint` falling from the top edge and gone `depth` down.
    func wash(with tint: MidgarHeroColor, strength: CGFloat, reaching depth: CGFloat) {
        let colors = [ProStage.color(tint, alpha: strength), ProStage.color(tint, alpha: 0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: ProStage.colorSpace, colors: colors, locations: [0, 1]) else { return }
        context.drawLinearGradient(gradient, start: point(0, 0), end: point(0, depth), options: [])
    }

    /// An SF Symbol in one colour, as large as fits `box`.
    func glyph(_ name: String, in box: CGRect, ink: MidgarHeroColor, alpha: CGFloat = 1) {
        guard let drawn = ProStage.glyph(name, color: ink, pointSize: Self.glyphPointSize) else { return }
        context.saveGState()
        context.setAlpha(alpha)
        context.draw(drawn, in: ProStage.fitted(CGSize(width: drawn.width, height: drawn.height), in: box))
        context.restoreGState()
    }

    /// An avatar as it was sculpted, at rest in the square `box`.
    func sculpt(_ avatar: BrandMark, in box: CGRect) {
        SculptStudio.shared.prepare(avatar, side: Double(box.width))
        context.saveGState()
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        _ = context.lay(.rest(avatar), in: CGRect(x: box.minX, y: size.height - box.maxY, width: box.width, height: box.height))
        context.restoreGState()
    }

    /// One line of text in the middle of `box`'s height, cut short where it is wider than the box.
    ///
    /// - Parameter isCentred: true sets the line in the middle of the box's width, false at its leading edge.
    func write(
        _ text: String, size: CGFloat, isBold: Bool = true, ink: MidgarHeroColor, in box: CGRect, isCentred: Bool = false
    ) {
        var line = Self.line(text, size: size, isBold: isBold, ink: ink)
        if ProStage.width(of: line) > box.width {
            line = CTLineCreateTruncatedLine(line, box.width, .end, Self.line("…", size: size, isBold: isBold, ink: ink)) ?? line
        }
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let wide = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        context.textPosition = CGPoint(
            x: isCentred ? box.midX - wide / 2 : box.minX, y: box.midY - (ascent - descent) / 2)
        CTLineDraw(line, context)
    }

    private func rounded(_ box: CGRect, _ radius: CGFloat) -> CGPath {
        let fits = max(min(radius, box.width / 2, box.height / 2), 0)
        return CGPath(roundedRect: box, cornerWidth: fits, cornerHeight: fits, transform: nil)
    }

    private static func line(_ text: String, size: CGFloat, isBold: Bool, ink: MidgarHeroColor) -> CTLine {
        guard !isBold else { return ProStage.nameLine(text, size: size, ink: ink) }
        let font =
            CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): ProStage.color(ink),
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    private static let glyphPointSize: CGFloat = 96
}
