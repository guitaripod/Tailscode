import CoreGraphics
import Foundation
import TailscodeCore

/// Core's miniature conversation (`ThemePreview`) over the theme's own sky, drawn with Core
/// Graphics for the phone, the iPad and the Mac.
///
/// Drawn into a context whose origin is the top leading corner with y running down, as everything
/// `SceneryPainter` draws is, and scaled from the design's box to whatever width it is given.
enum ThemePreviewPainter {
    static func draw(_ palette: Palette, in context: CGContext, rect: CGRect) {
        let scale = rect.width / ThemePreview.width
        guard scale > 0, scale.isFinite else { return }
        let box = CGRect(x: 0, y: 0, width: ThemePreview.width, height: rect.height / scale)
        context.saveGState()
        context.clip(to: rect)
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(SceneryPainter.color(palette.canvas))
        context.fill(box)
        if let scenery = palette.scenery {
            drawSky(scenery, canvas: palette.canvas, in: context, box: box)
        }
        for mark in ThemePreview.marks(for: palette) { draw(mark, scale: scale, in: context) }
        context.restoreGState()
    }

    private static func drawSky(
        _ scenery: Scenery, canvas: String, in context: CGContext, box: CGRect
    ) {
        let small = ThemePreview.skyScale
        context.saveGState()
        context.scaleBy(x: small, y: small)
        SceneryPainter.drawSky(
            scenery, canvas: canvas, in: context,
            sky: CGRect(x: 0, y: 0, width: box.width / small, height: box.height / small))
        context.restoreGState()
        SceneryPainter.drawBrightStars(
            of: scenery, counts: ThemePreview.brightStars, scale: 0.8, in: context, rect: box)
        guard !scenery.horizon.isEmpty else { return }
        let size = ThemePreview.horizonScale
        let span = SceneryPainter.span(of: scenery.horizon)
        context.saveGState()
        context.scaleBy(x: size, y: size)
        SceneryPainter.drawHorizon(
            scenery.horizon, in: context, horizon: ThemePreview.horizon / size,
            leading: (box.width - ThemePreview.horizonInset) / size - span.upperBound,
            width: span.upperBound)
        context.restoreGState()
    }

    /// One mark, its light under it. A shadow ignores the context's own scale, so the light is
    /// scaled by hand.
    private static func draw(_ mark: ThemePreview.Mark, scale: CGFloat, in context: CGContext) {
        let rect = CGRect(x: mark.x, y: mark.y, width: mark.width, height: mark.height)
        let shape = CGPath(
            roundedRect: rect, cornerWidth: mark.radius, cornerHeight: mark.radius, transform: nil)
        context.saveGState()
        if mark.glow > 0 {
            context.setShadow(
                offset: .zero, blur: mark.glow * scale * 1.6,
                color: SceneryPainter.color(mark.light))
        }
        context.setFillColor(SceneryPainter.color(mark.color, alpha: mark.alpha))
        context.addPath(shape)
        context.fillPath()
        context.restoreGState()
        guard let wrap = mark.wrap else { return }
        context.saveGState()
        context.addPath(shape)
        context.clip()
        SceneryPainter.drawProjection(
            wrap, tone: SceneryPainter.color(mark.light), in: context, rect: rect)
        context.restoreGState()
    }
}
