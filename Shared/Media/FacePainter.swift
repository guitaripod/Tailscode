import CoreGraphics
import TailscodeCore

/// Paints one frame of a living face with Core Graphics into a context whose y runs down, for the
/// phone's faces and the Mac's alike: the tile lit by its pose, the main character with its eyes
/// and windows cut through it, what flies around it, and the corner mark standing in the notch cut
/// out of the tile's upper corner. Nothing here moves anything; the frame says where everything is.
struct FacePainter {
    /// The tile's square, in the context's points.
    let tile: CGRect
    /// The disc cut out of the tile's upper corner for the corner mark, or none.
    let disc: CGRect?
    /// Other discs cut out of the tile, for what a client stands in them (the unread dot).
    var notches: [CGRect] = []
    /// The colour each ink stands for here.
    let ink: (FaceInk) -> CGColor
    let dark: Bool

    /// The faces' shared shape: a tile `side` across, standing `notch` below the top of a square
    /// `side + notch` across, with the corner disc in that square's upper corner.
    static func layout(side: CGFloat, notch: CGFloat, corner: Bool) -> (tile: CGRect, disc: CGRect?) {
        let tile = CGRect(x: 0, y: notch, width: side, height: side)
        guard corner else { return (tile, nil) }
        let d = (side * 0.44).rounded()
        return (tile, CGRect(x: side + notch - d, y: 0, width: d, height: d))
    }

    /// The unread dot's side on a tile `side` across, and the disc cut round it in the square's
    /// lower corner.
    static func dot(side: CGFloat, notch: CGFloat) -> (dot: CGFloat, disc: CGRect) {
        let dot = max(7, (side * 0.26).rounded())
        let d = dot + 2 * max(2, (side * 0.06).rounded())
        return (dot, CGRect(x: side + notch - d, y: side + notch - d, width: d, height: d))
    }

    func paint(_ frame: FaceFrame, in context: CGContext) {
        let side = tile.width
        let radius = side * 0.3
        let tint = mixed(frame.tile.tint)
        context.saveGState()
        context.addPath(CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        for cut in [disc].compactMap({ $0 }) + notches {
            context.addRect(tile.insetBy(dx: -2, dy: -2))
            context.addEllipse(in: cut)
            context.clip(using: .evenOdd)
        }
        context.setAlpha(CGFloat(frame.tile.opacity))
        ground(frame.tile, tint: tint, in: context)
        border(frame.tile, tint: tint, radius: radius, in: context)
        hero(frame, in: context)
        sparks(frame.sparks, in: context)
        context.restoreGState()
        corner(frame, in: context)
    }

    /// The tint's mix of the pose's colours, by each one's share.
    private func mixed(_ shares: [FaceInk: Double]) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        var r = 0.0, g = 0.0, b = 0.0
        for (key, share) in shares {
            let c = FacePainter.rgb(ink(key))
            r += Double(c.r) * share
            g += Double(c.g) * share
            b += Double(c.b) * share
        }
        return (CGFloat(r), CGFloat(g), CGFloat(b))
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func rgb(_ color: CGColor) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let c = rgba(color)
        return (c.r, c.g, c.b)
    }

    static func rgba(_ color: CGColor) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
        let converted = color.converted(to: space, intent: .defaultIntent, options: nil) ?? color
        let parts = converted.components ?? [0, 0, 0, 1]
        if parts.count >= 4 { return (parts[0], parts[1], parts[2], parts[3]) }
        let gray = parts.first ?? 0
        return (gray, gray, gray, parts.count > 1 ? parts[1] : 1)
    }

    private func color(_ c: (r: CGFloat, g: CGFloat, b: CGFloat), _ alpha: Double) -> CGColor {
        CGColor(colorSpace: FacePainter.space, components: [c.r, c.g, c.b, CGFloat(max(0, min(1, alpha)))])
            ?? CGColor(gray: 0, alpha: 0)
    }

    /// The tint laid over whatever the face sits on, heavier at the top than the bottom.
    private func ground(_ look: FaceTile, tint: (r: CGFloat, g: CGFloat, b: CGFloat), in context: CGContext) {
        let colors = [color(tint, look.top), color(tint, look.bottom)] as CFArray
        guard let gradient = CGGradient(colorsSpace: FacePainter.space, colors: colors, locations: [0, 1]) else {
            return
        }
        context.drawLinearGradient(
            gradient, start: CGPoint(x: tile.midX, y: tile.minY), end: CGPoint(x: tile.midX, y: tile.maxY), options: [])
    }

    /// The border in the tint, and the light sweeping round it while work is in flight.
    private func border(
        _ look: FaceTile, tint: (r: CGFloat, g: CGFloat, b: CGFloat), radius: CGFloat, in context: CGContext
    ) {
        let width = CGFloat(look.edgeLine(side: Double(tile.width)))
        let inset = tile.insetBy(dx: width / 2, dy: width / 2)
        let r = max(0, radius - width / 2)
        context.addPath(CGPath(roundedRect: inset, cornerWidth: r, cornerHeight: r, transform: nil))
        context.setLineWidth(width)
        context.setStrokeColor(color(tint, look.edge))
        context.strokePath()
        let glints = look.comet(side: Double(tile.width), radius: Double(radius), inset: Double(width / 2))
        guard !glints.isEmpty else { return }
        let light = dark ? (tint.r + (1 - tint.r) * 0.25, tint.g + (1 - tint.g) * 0.25, tint.b + (1 - tint.b) * 0.25) : tint
        context.setLineWidth(width * 1.8)
        context.setLineCap(.butt)
        for glint in glints {
            context.move(to: CGPoint(x: tile.minX + CGFloat(glint.x0), y: tile.minY + CGFloat(glint.y0)))
            context.addLine(to: CGPoint(x: tile.minX + CGFloat(glint.x1), y: tile.minY + CGFloat(glint.y1)))
            context.setStrokeColor(color(light, glint.alpha))
            context.strokePath()
        }
    }

    /// The map from the 24-unit box the frame is drawn in to the tile: the mark a little over half
    /// the tile, in its middle.
    private var heroMap: CGAffineTransform {
        let unit = tile.width * 0.56 / 24
        return CGAffineTransform(
            a: unit, b: 0, c: 0, d: unit, tx: tile.midX - 12 * unit, ty: tile.midY - 12 * unit)
    }

    /// The main character in a layer of its own, so what is cut through it shows the tile behind.
    private func hero(_ frame: FaceFrame, in context: CGContext) {
        guard !frame.hero.isEmpty else { return }
        let map = heroMap
        context.saveGState()
        context.setAlpha(CGFloat(frame.tile.opacity * frame.heroAlpha))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let heroInk = ink(frame.heroInk)
        for role in [FaceShape.Role.ink, .cut, .over] {
            context.setBlendMode(role == .cut ? .destinationOut : .normal)
            context.setFillColor(role == .cut ? CGColor(gray: 0, alpha: 1) : heroInk)
            for shape in frame.hero where shape.role == role {
                context.addPath(FacePainter.path(shape.outline, map))
                context.fillPath(using: shape.evenOdd ? .evenOdd : .winding)
            }
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func sparks(_ sparks: [FaceSpark], in context: CGContext) {
        let map = heroMap
        for spark in sparks {
            let c = FacePainter.rgba(ink(spark.ink))
            context.setFillColor(color((c.r, c.g, c.b), spark.alpha * Double(c.a)))
            context.addPath(FacePainter.path(spark.outline, map))
            context.fillPath(using: .winding)
        }
    }

    /// The corner mark in its notch, on whatever the face sits on.
    private func corner(_ frame: FaceFrame, in context: CGContext) {
        guard let disc, !frame.corner.isEmpty else { return }
        let unit = tile.width * 0.28 / 24
        let map = CGAffineTransform(
            a: unit, b: 0, c: 0, d: unit, tx: disc.midX - 12 * unit, ty: disc.midY - 12 * unit)
        context.saveGState()
        context.setAlpha(CGFloat(frame.tile.opacity))
        context.setFillColor(ink(.corner))
        for shape in frame.corner {
            context.addPath(FacePainter.path(shape.outline, map))
            context.fillPath(using: shape.evenOdd ? .evenOdd : .winding)
        }
        context.restoreGState()
    }

    static func path(_ outline: BrandOutline, _ map: CGAffineTransform) -> CGPath {
        let path = CGMutablePath()
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x), y: CGFloat(y)).applying(map)
        }
        for step in outline.steps {
            switch step {
            case .move(let x, let y): path.move(to: point(x, y))
            case .line(let x, let y): path.addLine(to: point(x, y))
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                path.addCurve(to: point(x, y), control1: point(x1, y1), control2: point(x2, y2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
