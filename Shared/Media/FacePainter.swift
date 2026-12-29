import CoreGraphics
import TailscodeCore

/// Paints one frame of a living face with Core Graphics into a context whose y runs down, for the
/// phone's faces and the Mac's alike: the glow and the flames of the aura its effort gives off,
/// the main character over them with its eyes and windows cut through it, what flies around it,
/// the lightning and glitter over everything, and the corner mark standing in a disc cut out of
/// the face's upper corner. There is no tile: the character fills its square and the aura burns
/// past it. Nothing here moves anything; the frame says where everything is.
struct FacePainter {
    /// The face's square, in the context's points; its aura reaches past it by up to `bleed`.
    let box: CGRect
    /// The disc cut out of the face's upper corner for the corner mark, or none.
    let disc: CGRect?
    /// Other discs cut out of the face, for what a client stands in them (the unread dot).
    var notches: [CGRect] = []
    /// How much of the square the 24-unit box the marks are drawn in fills.
    var heroShare: CGFloat = FacePainter.heroShare
    /// The colour each ink stands for here.
    let ink: (FaceInk) -> CGColor
    let dark: Bool

    /// The share of its square a face's main character is drawn across.
    static let heroShare: CGFloat = 0.7
    /// The share of its disc a sculpted corner mark is drawn across.
    static let cornerSculptShare: CGFloat = 0.84
    /// The share the face standing alone in a floating bar is drawn across: nothing beside it
    /// needs the air the others keep.
    static let barHeroShare: CGFloat = 0.8

    /// How far past its square a face of `side` may draw its aura.
    static func bleed(side: CGFloat) -> CGFloat { (side * 0.24).rounded(.up) }

    /// A face's square `side` across, with the corner disc in its upper corner.
    static func layout(side: CGFloat, corner: Bool) -> (box: CGRect, disc: CGRect?) {
        let box = CGRect(x: 0, y: 0, width: side, height: side)
        guard corner else { return (box, nil) }
        let d = (side * 0.4).rounded()
        return (box, CGRect(x: side - d, y: 0, width: d, height: d))
    }

    /// The side of what stands in the lower corner of a face `side` across, and the disc cut round
    /// it there, or none.
    static func badge(_ badge: FaceBadge, side: CGFloat) -> (mark: CGFloat, disc: CGRect)? {
        guard badge != .none else { return nil }
        let (mark, disc) = badge.measure(side: side)
        return (mark, CGRect(x: side - disc, y: side - disc, width: disc, height: disc))
    }

    /// The whole face in one picture, for a face drawn once.
    func paint(_ frame: FaceFrame, in context: CGContext) {
        context.saveGState()
        context.setAlpha(CGFloat(frame.opacity))
        paintAura(frame.aura, glows: true, in: context)
        context.restoreGState()
        paintFace(frame, in: context)
    }

    /// The aura behind the character, its glow too unless the client lights that itself, for a
    /// layer that is painted again only when `FaceAura.drawing` changes and faded as a whole.
    func paintAura(_ aura: FaceAura, glows: Bool, in context: CGContext) {
        context.saveGState()
        cutCorners(in: context)
        let map = heroMap
        if glows { self.glows(aura.glows, map: map, in: context) }
        lights(aura.behind, map: map, in: context)
        context.restoreGState()
    }

    /// The character, what flies around it, the lightning or glitter over it unless a layer of its
    /// own carries that, a transformation's light round it and its silhouette lit while one plays,
    /// and the corner mark: everything that moves with every frame. `alone` says nothing has been
    /// painted in `context` yet, where eyes are cut straight out of it.
    func paintFace(_ frame: FaceFrame, front: Bool = true, alone: Bool = false, in context: CGContext) {
        context.saveGState()
        cutCorners(in: context)
        context.setAlpha(CGFloat(frame.opacity))
        let map = heroMap
        glows(frame.burst.glows, map: map, in: context)
        lights(frame.burst.behind, map: map, in: context)
        if !sculpture(frame, map: map, in: context) {
            hero(frame, map: map, alone: alone && frame.burst.isEmpty, in: context)
            if let flash = frame.flash { silhouette(frame, lit: flash, map: map, in: context) }
        }
        sparks(frame.sparks, map: map, in: context)
        if front { lights(frame.aura.front, map: map, in: context) }
        lights(frame.burst.front, map: map, in: context)
        context.restoreGState()
        corner(frame, in: context)
    }

    /// The character as it was sculpted, all of it turned toward a flash that lights it, where it is large enough
    /// for that to be seen.
    private func sculpture(_ frame: FaceFrame, map: CGAffineTransform, in context: CGContext) -> Bool {
        guard let sculpt = frame.sculpt else { return false }
        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(CGFloat(frame.opacity * frame.heroAlpha))
        return context.lay(sculpt, in: CGRect(x: map.tx, y: map.ty, width: 24 * map.a, height: 24 * map.a), flash: frame.flash)
    }

    /// The character's whole silhouette, eyes and windows filled, in `flash`'s light over its own
    /// inks, faded as one.
    private func silhouette(_ frame: FaceFrame, lit flash: FaceFlash, map: CGAffineTransform, in context: CGContext) {
        let shapes = frame.hero.filter { $0.role != .cut }
        guard flash.alpha > 0.005, !shapes.isEmpty else { return }
        let paths = shapes.map { FacePainter.path($0.outline, map) }
        let bounds = paths.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }.insetBy(dx: -1, dy: -1).integral
        context.saveGState()
        context.setAlpha(CGFloat(flash.alpha * frame.heroAlpha))
        context.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
        context.setFillColor(FacePainter.color(flash.color, 1))
        for (shape, path) in zip(shapes, paths) {
            context.addPath(path)
            context.fillPath(using: shape.evenOdd ? .evenOdd : .winding)
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// The lightning, embers or glitter over the character, for a layer painted with the aura.
    func paintFront(_ aura: FaceAura, in context: CGContext) {
        context.saveGState()
        cutCorners(in: context)
        lights(aura.front, map: heroMap, in: context)
        context.restoreGState()
    }

    /// Clips the corner disc and the notches out of whatever is drawn next.
    private func cutCorners(in context: CGContext) {
        let cuts = [disc].compactMap { $0 } + notches
        guard !cuts.isEmpty else { return }
        context.addRect(box.insetBy(dx: -box.width, dy: -box.height))
        for cut in cuts { context.addEllipse(in: cut) }
        context.clip(using: .evenOdd)
    }

    /// Each glow of `aura` as the circle it lights in the context, for a client that lights it with
    /// a gradient layer the GPU draws.
    func glowCircles(_ aura: FaceAura) -> [(center: CGPoint, radius: CGFloat, color: CGColor, alpha: CGFloat)] {
        let map = heroMap
        return aura.glows.filter { $0.alpha > 0.005 }.map { glow in
            (
                CGPoint(x: glow.x, y: glow.y).applying(map), CGFloat(glow.radius) * map.a,
                FacePainter.color(glow.color, 1), CGFloat(glow.alpha)
            )
        }
    }

    /// The colours and stops a glow fades through, from its middle to its edge.
    static let glowStops: [(location: CGFloat, share: CGFloat)] = [(0, 1), (0.45, 0.4), (1, 0)]

    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func color(_ c: FaceRGB, _ alpha: Double) -> CGColor {
        CGColor(
            colorSpace: space,
            components: [CGFloat(c.red), CGFloat(c.green), CGFloat(c.blue), CGFloat(max(0, min(1, alpha)))])
            ?? CGColor(gray: 0, alpha: 0)
    }

    /// How many points one unit of the 24-unit box is drawn across.
    var unit: CGFloat { box.width * heroShare / 24 }

    /// The map from the 24-unit box the frame is drawn in to the square: the character across most
    /// of it, in its middle.
    private var heroMap: CGAffineTransform {
        return CGAffineTransform(a: unit, b: 0, c: 0, d: unit, tx: box.midX - 12 * unit, ty: box.midY - 12 * unit)
    }

    /// Each glow as a soft disc, full at its middle and gone at its edge.
    private func glows(_ glows: [FaceGlow], map: CGAffineTransform, in context: CGContext) {
        for glow in glows where glow.alpha > 0.005 {
            let colors = FacePainter.glowStops.map { FacePainter.color(glow.color, glow.alpha * Double($0.share)) } as CFArray
            let locations = FacePainter.glowStops.map(\.location)
            guard let gradient = CGGradient(colorsSpace: FacePainter.space, colors: colors, locations: locations)
            else { continue }
            let center = CGPoint(x: glow.x, y: glow.y).applying(map)
            context.drawRadialGradient(
                gradient, startCenter: center, startRadius: 0, endCenter: center,
                endRadius: CGFloat(glow.radius) * map.a, options: [])
        }
    }

    private func lights(_ lights: [FaceLight], map: CGAffineTransform, in context: CGContext) {
        for light in lights where light.alpha > 0.005 {
            context.addPath(FacePainter.path(light.outline, map))
            guard light.line > 0 else {
                context.setFillColor(FacePainter.color(light.color, light.alpha))
                context.fillPath(using: .winding)
                continue
            }
            context.setStrokeColor(FacePainter.color(light.color, light.alpha))
            context.setLineWidth(CGFloat(light.line) * map.a)
            context.setLineJoin(.bevel)
            context.strokePath()
        }
    }

    /// The main character, in a layer of its own the size of the character when something is cut
    /// through it over something already painted, so the cut shows the aura behind, or when it is
    /// faded, so its overlaps fade as one.
    private func hero(_ frame: FaceFrame, map: CGAffineTransform, alone: Bool, in context: CGContext) {
        guard !frame.hero.isEmpty else { return }
        let paths = frame.hero.map { FacePainter.path($0.outline, map) }
        let alpha = CGFloat(frame.opacity * frame.heroAlpha)
        let layered = alpha < 0.999 || (!alone && frame.hero.contains { $0.role == .cut })
        context.saveGState()
        if layered {
            context.setAlpha(alpha)
            let bounds = paths.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }.insetBy(dx: -1, dy: -1).integral
            context.beginTransparencyLayer(in: bounds, auxiliaryInfo: nil)
        }
        let heroInk = ink(frame.heroInk)
        for role in [FaceShape.Role.ink, .cut, .over] {
            context.setBlendMode(role == .cut ? .destinationOut : .normal)
            context.setFillColor(role == .cut ? CGColor(gray: 0, alpha: 1) : heroInk)
            for (shape, path) in zip(frame.hero, paths) where shape.role == role {
                context.addPath(path)
                context.fillPath(using: shape.evenOdd ? .evenOdd : .winding)
            }
        }
        if layered { context.endTransparencyLayer() }
        context.restoreGState()
    }

    private func sparks(_ sparks: [FaceSpark], map: CGAffineTransform, in context: CGContext) {
        for spark in sparks {
            let color = ink(spark.ink)
            context.setFillColor(color.copy(alpha: color.alpha * CGFloat(spark.alpha)) ?? color)
            context.addPath(FacePainter.path(spark.outline, map))
            context.fillPath(using: .winding)
        }
    }

    /// The corner mark in its disc, on whatever the face sits on.
    private func corner(_ frame: FaceFrame, in context: CGContext) {
        guard let disc, !frame.corner.isEmpty, !cornerSculpture(frame, in: disc, of: context) else { return }
        let unit = disc.width * 0.66 / 24
        let map = CGAffineTransform(a: unit, b: 0, c: 0, d: unit, tx: disc.midX - 12 * unit, ty: disc.midY - 12 * unit)
        context.saveGState()
        context.setAlpha(CGFloat(frame.opacity))
        context.setFillColor(ink(.corner))
        for shape in frame.corner {
            context.addPath(FacePainter.path(shape.outline, map))
            context.fillPath(using: shape.evenOdd ? .evenOdd : .winding)
        }
        context.restoreGState()
    }

    /// The corner mark as it was sculpted, which stands closer to its disc's edge than the flat one: its own shade
    /// tells it from what is round it.
    private func cornerSculpture(_ frame: FaceFrame, in disc: CGRect, of context: CGContext) -> Bool {
        guard let sculpt = frame.cornerSculpt else { return false }
        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(CGFloat(frame.opacity))
        let inset = disc.width * (1 - FacePainter.cornerSculptShare) / 2
        return context.lay(sculpt, in: disc.insetBy(dx: inset, dy: inset), room: 2)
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
