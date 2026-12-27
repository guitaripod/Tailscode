import CoreGraphics
import Foundation
import TailscodeCore

/// Core's scenery drawn with Core Graphics, once, for the two clients that have it.
///
/// Everything here is drawn into a context whose origin is the top leading corner with y running
/// down, which is UIKit's own and what a flipped AppKit view gives. A sky is drawn for the whole
/// window and seen through whichever view asked, so two panes side by side show one sky rather
/// than the same stars twice: the caller says where the window's sky lies in its own
/// coordinates and the context's clip does the rest. Nothing is kept between draws but inks and
/// outlines: a sky is a few hundred shapes and a handful of gradients, and a view that draws it
/// does so once for a size.
enum SceneryPainter {
    /// The colours, halos and outlines a sky draws, kept from one draw to the next: a sky is a
    /// thousand stars in a handful of tints, and re-parsing a hex and building a gradient per star
    /// is most of what a resize tick spends. The lock is the only state the painter has, and every
    /// entry is a pure function of what it was made for, so two draws racing make the same value.
    private final class Ink: @unchecked Sendable {
        static let shared = Ink()
        private let lock = NSLock()
        private var colors: [String: CGColor] = [:]
        private var halos: [String: CGGradient] = [:]
        private var outlines: [Glint: CGPath] = [:]

        func color(_ hex: String, alpha: Double) -> CGColor {
            lock.lock()
            defer { lock.unlock() }
            return cachedColor(hex, alpha: alpha)
        }

        /// One halo per tint and share: the star's own alpha is the context's, so the gradient the
        /// discs spill is the same gradient whichever star is wearing it.
        func halo(_ tint: String, share: Double) -> CGGradient? {
            let key = "\(tint)@\(share)"
            lock.lock()
            defer { lock.unlock() }
            if let made = halos[key] { return made }
            let stops = [(0.0, 1.0), (0.25, 0.78), (0.5, 0.37), (0.75, 0.1), (1.0, 0.0)]
            let colors = stops.map { cachedColor(tint, alpha: $0.1) }
            let locations = stops.map { CGFloat($0.0) }
            let made = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
                locations: locations)
            halos[key] = made
            return made
        }

        /// A glint's outline at unit radius around the origin, as Core draws it.
        func outline(_ glint: Glint) -> CGPath? {
            guard let points = glint.outline else { return nil }
            lock.lock()
            defer { lock.unlock() }
            if let made = outlines[glint] { return made }
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: $0.x, y: $0.y) })
            path.closeSubpath()
            outlines[glint] = path
            return path
        }

        private func cachedColor(_ hex: String, alpha: Double) -> CGColor {
            let key = "\(hex)@\(alpha)"
            if let made = colors[key] { return made }
            let channels = Contrast.channels(hex) ?? (red: 0.5, green: 0.5, blue: 0.5)
            let made = CGColor(
                srgbRed: CGFloat(channels.red), green: CGFloat(channels.green),
                blue: CGFloat(channels.blue), alpha: CGFloat(alpha))
            colors[key] = made
            return made
        }
    }

    /// The ground and everything on it: the canvas colour, the washes, the stars, and what
    /// stands on the canvas's lower edge in front of them. Opaque, so the view that draws it
    /// needs nothing behind it.
    static func drawSky(_ scenery: Scenery, canvas: String, in context: CGContext, sky: CGRect) {
        context.saveGState()
        context.setFillColor(color(canvas))
        context.fill(context.boundingBoxOfClipPath)
        for wash in scenery.washes { draw(wash, in: context, sky: sky) }
        if let field = scenery.field {
            for layer in field.layers { draw(layer, of: field, in: context, sky: sky) }
        }
        for ridge in scenery.ground {
            switch ridge {
            case .dune(let dune): draw(dune, in: context, sky: sky)
            case .clouds(let bank): draw(bank, in: context, sky: sky)
            }
        }
        context.restoreGState()
    }

    /// One layer of stars, each lit as its own shape wherever its tile repeats inside what is
    /// being drawn. Core's tile is a picture for a client that can only lay pictures; here a
    /// star is a few points of geometry, so nothing is kept between draws and a star is as
    /// sharp as the display it is on. A star with a halo spills the share of its light Core
    /// gives it, falling away the way Core's own tile does.
    private static func draw(
        _ layer: StarField.Layer, of field: StarField, in context: CGContext, sky: CGRect
    ) {
        let side = CGFloat(layer.tile)
        guard side > 0 else { return }
        let stars = field.stars(in: layer)
        let reach = CGFloat(StarField.reach(of: layer))
        let seen = context.boundingBoxOfClipPath.intersection(sky).insetBy(dx: -reach, dy: -reach)
        guard !seen.isNull, !seen.isEmpty else { return }
        let columns = Int(((seen.minX - sky.minX) / side).rounded(.down))...Int(
            ((seen.maxX - sky.minX) / side).rounded(.down))
        let rows = Int(((seen.minY - sky.minY) / side).rounded(.down))...Int(
            ((seen.maxY - sky.minY) / side).rounded(.down))
        let outline = Ink.shared.outline(layer.glint)
        for row in rows {
            for column in columns {
                let origin = CGPoint(
                    x: sky.minX + CGFloat(column) * side, y: sky.minY + CGFloat(row) * side)
                for star in stars {
                    let centre = CGPoint(x: origin.x + CGFloat(star.x), y: origin.y + CGFloat(star.y))
                    guard seen.contains(centre) else { continue }
                    light(star, halo: layer.halo, outline: outline, at: centre, in: context)
                }
            }
        }
    }

    private static func light(
        _ star: StarField.Star, halo: Double, outline: CGPath?, at centre: CGPoint,
        in context: CGContext
    ) {
        let radius = CGFloat(star.radius)
        if halo > 0, let spill = Ink.shared.halo(star.tint, share: halo) {
            context.saveGState()
            context.setAlpha(CGFloat(star.alpha * halo))
            context.drawRadialGradient(
                spill, startCenter: centre, startRadius: 0, endCenter: centre,
                endRadius: radius * 3.2, options: [])
            context.restoreGState()
        }
        context.setFillColor(
            Ink.shared.color(star.tint, alpha: min(star.alpha, Scenery.starAlphaCeiling)))
        fill(outline, radius: radius, at: centre, in: context)
    }

    /// A glint's outline, or a disc where it has none, filled at `radius` around `centre` in
    /// whatever fill the context holds.
    private static func fill(
        _ outline: CGPath?, radius: CGFloat, at centre: CGPoint, in context: CGContext
    ) {
        guard let outline else {
            context.fillEllipse(
                in: CGRect(
                    x: centre.x - radius, y: centre.y - radius, width: radius * 2,
                    height: radius * 2))
            return
        }
        var placed = CGAffineTransform(translationX: centre.x, y: centre.y)
            .scaledBy(x: radius, y: radius)
        guard let shape = outline.copy(using: &placed) else { return }
        context.addPath(shape)
        context.fillPath()
    }

    /// A wash is a circle of light in the sky's own unit square, which makes it the ellipse a
    /// wide window needs without a second set of numbers.
    private static func draw(_ wash: SkyWash, in context: CGContext, sky: CGRect) {
        guard sky.width > 0, sky.height > 0,
            let gradient = gradient([(0, wash.color, wash.alpha), (1, wash.color, 0)])
        else { return }
        let corners = [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)]
        let farthest = corners.map { hypot($0.0 - wash.x, $0.1 - wash.y) }.max() ?? 1
        context.saveGState()
        context.translateBy(x: sky.minX, y: sky.minY)
        context.scaleBy(x: sky.width, y: sky.height)
        let centre = CGPoint(x: wash.x, y: wash.y)
        context.drawRadialGradient(
            gradient, startCenter: centre, startRadius: 0, endCenter: centre,
            endRadius: CGFloat(farthest * wash.reach), options: [])
        context.restoreGState()
    }

    /// A dune is the upper arc of a wide ellipse resting on the sky's lower edge: one flat tint,
    /// and a line of light along its crest.
    private static func draw(_ dune: Dune, in context: CGContext, sky: CGRect) {
        let radiusX = CGFloat(dune.reach) * sky.width
        let radiusY = CGFloat(dune.height)
        let bounds = CGRect(
            x: sky.minX + CGFloat(dune.x) * sky.width - radiusX, y: sky.maxY - radiusY,
            width: radiusX * 2, height: radiusY * 2)
        context.saveGState()
        context.clip(to: sky)
        context.setFillColor(color(dune.color, alpha: dune.alpha))
        context.fillEllipse(in: bounds)
        context.setStrokeColor(color(dune.crest, alpha: Ridge.crestAlpha))
        context.setLineWidth(CGFloat(Ridge.crestWidth))
        context.strokeEllipse(in: bounds.insetBy(dx: 0.6, dy: 0.6))
        context.restoreGState()
    }

    /// A bank of cloud is its top traced every half point across what is being drawn, counted
    /// along the window's sky so the strip is one strip under every pane: one flat tint below the
    /// line, and the line itself in light.
    private static func draw(_ bank: CloudBank, in context: CGContext, sky: CGRect) {
        let seen = context.boundingBoxOfClipPath.intersection(sky)
        guard !seen.isNull, seen.width > 0, sky.maxY - CGFloat(bank.peak) - 2 < seen.maxY else {
            return
        }
        let puffs = bank.puffs
        let start = (seen.minX - 1).rounded(.down)
        let end = (seen.maxX + 1).rounded(.up)
        let top = CGMutablePath()
        var x = start
        while x <= end {
            let point = CGPoint(
                x: x, y: sky.maxY - CGFloat(bank.top(at: Double(x - sky.minX), puffs: puffs)))
            if x == start { top.move(to: point) } else { top.addLine(to: point) }
            x += 0.5
        }
        let body = top.mutableCopy() ?? CGMutablePath()
        body.addLine(to: CGPoint(x: end, y: sky.maxY + 1))
        body.addLine(to: CGPoint(x: start, y: sky.maxY + 1))
        body.closeSubpath()
        context.saveGState()
        context.clip(to: sky)
        context.setFillColor(color(bank.color, alpha: bank.alpha))
        context.addPath(body)
        context.fillPath()
        context.setStrokeColor(color(bank.crest, alpha: Ridge.crestAlpha))
        context.setLineWidth(CGFloat(Ridge.crestWidth))
        context.setLineJoin(.round)
        context.addPath(top)
        context.strokePath()
        context.restoreGState()
    }

    /// What stands on a horizon: nothing of it is drawn below the line, so a body whose rise is
    /// less than its radius is going down. `leading` is where their own distances are counted
    /// from.
    static func drawHorizon(
        _ bodies: [HorizonBody], in context: CGContext, horizon: CGFloat, leading: CGFloat,
        width: CGFloat
    ) {
        context.saveGState()
        context.clip(to: CGRect(x: leading - 400, y: horizon - 400, width: width + 800, height: 400))
        for body in bodies {
            let centre = CGPoint(x: leading + CGFloat(body.x), y: horizon - CGFloat(body.rise))
            draw(body, at: centre, in: context)
        }
        context.restoreGState()
    }

    private static func draw(_ body: HorizonBody, at centre: CGPoint, in context: CGContext) {
        let radius = CGFloat(body.radius)
        switch body.form {
        case .sun(let core, let corona):
            let stops = body.sunStops(core: core, corona: corona)
            guard let light = gradient(stops.map { ($0.at, $0.color, $0.alpha) }) else { return }
            context.drawRadialGradient(
                light, startCenter: centre, startRadius: 0, endCenter: centre,
                endRadius: CGFloat(body.reach), options: [])
        case .crescent(let face, let glow, _):
            drawGlow(of: body, glow: glow, at: centre, in: context)
            let shadow = body.shadowOffset
            let moon = CGRect(
                x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
            context.saveGState()
            context.addEllipse(in: moon)
            context.clip()
            context.addRect(moon.insetBy(dx: -2, dy: -2))
            context.addEllipse(in: moon.offsetBy(dx: CGFloat(shadow.x), dy: CGFloat(shadow.y)))
            context.clip(using: .evenOdd)
            context.setFillColor(color(face, alpha: body.alpha))
            context.fill(moon)
            context.restoreGState()
        case .glint(let glint, let face, let glow):
            drawGlow(of: body, glow: glow, at: centre, in: context)
            context.setFillColor(color(face, alpha: body.alpha))
            fill(Ink.shared.outline(glint), radius: radius, at: centre, in: context)
        case .bow(let bands, let band):
            context.saveGState()
            context.setAlpha(CGFloat(body.alpha))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setLineWidth(CGFloat(band) + 0.4)
            for (index, hex) in bands.enumerated() {
                let arc = radius - CGFloat(band) * (CGFloat(index) + 0.5)
                guard arc > 0 else { break }
                context.setStrokeColor(color(hex))
                context.addArc(
                    center: centre, radius: arc, startAngle: 0, endAngle: .pi * 2,
                    clockwise: false)
                context.strokePath()
            }
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }

    private static func drawGlow(
        of body: HorizonBody, glow: String, at centre: CGPoint, in context: CGContext
    ) {
        guard let light = gradient(body.glowStops.map { ($0.at, glow, $0.alpha) }) else { return }
        context.drawRadialGradient(
            light, startCenter: centre, startRadius: 0, endCenter: centre,
            endRadius: CGFloat(body.reach), options: [])
    }

    /// How wide the bodies stand, from the leading one's light to the trailing one's, for a
    /// client that has to make room for them rather than being handed a bar's whole width.
    static func span(of bodies: [HorizonBody]) -> ClosedRange<CGFloat> {
        let span = HorizonBody.span(of: bodies)
        return CGFloat(span.lowerBound)...CGFloat(span.upperBound)
    }

    /// What lies over a delegated card, in the colour its edge is wearing now: the projector's
    /// scan lines or a present's polka dots, and the light in the corner the edge starts from.
    static func drawProjection(
        _ projection: Projection, tone: CGColor, in context: CGContext, rect: CGRect
    ) {
        guard projection.share > 0 else { return }
        drawPattern(of: projection, tone: tone, in: context, rect: rect)
        drawLamp(of: projection, tone: tone, in: context, rect: rect)
    }

    /// The scan lines or the dots alone, from `rect`'s top leading corner.
    static func drawPattern(
        of projection: Projection, tone: CGColor, in context: CGContext, rect: CGRect
    ) {
        guard projection.share > 0, let ink = tone.copy(alpha: CGFloat(projection.share)) else { return }
        context.saveGState()
        context.clip(to: rect)
        switch projection.pattern {
        case .scanLines:
            context.setFillColor(ink)
            context.fill(
                stride(from: rect.minY, to: rect.maxY, by: CGFloat(projection.pitch)).map {
                    CGRect(x: rect.minX, y: $0, width: rect.width, height: 1)
                })
        case .polkaDots:
            drawDots(pitch: CGFloat(projection.pitch), ink: ink, in: context, rect: rect)
        }
        context.restoreGState()
    }

    /// The light in the corner the edge starts from, alone.
    static func drawLamp(
        of projection: Projection, tone: CGColor, in context: CGContext, rect: CGRect
    ) {
        guard let bright = tone.copy(alpha: CGFloat(projection.lamp)), let clear = tone.copy(alpha: 0),
            let lamp = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [bright, clear] as CFArray,
                locations: [0, 1])
        else { return }
        context.saveGState()
        context.clip(to: rect)
        context.drawRadialGradient(
            lamp, startCenter: rect.origin, startRadius: 0, endCenter: rect.origin,
            endRadius: hypot(rect.width, rect.height) * lampReach, options: [])
        context.restoreGState()
    }

    /// How far the lamp's light falls, as a share of the card's diagonal.
    static let lampReach: CGFloat = 0.62

    /// The dots of a present, laid as one tile over and over. A card holds a couple of thousand of
    /// them, and as one path of ellipses they took the processor longer than everything else on the
    /// card together. A tile is whole pixels at every scale a screen has; where it would not be, the
    /// dots are drawn as the shapes they are.
    private static func drawDots(
        pitch: CGFloat, ink: CGColor, in context: CGContext, rect: CGRect
    ) {
        let scale = abs(context.ctm.a)
        let side = (pitch * scale).rounded()
        guard side >= pitch, abs(side - pitch * scale) < 0.001, abs(abs(context.ctm.d) - scale) < 0.001,
            let tile = dotTile(side: Int(side), scale: scale, pitch: pitch, ink: ink)
        else {
            context.setFillColor(ink)
            addDots(pitch: pitch, to: context, rect: rect)
            context.fillPath()
            return
        }
        context.interpolationQuality = .none
        context.draw(
            tile, in: CGRect(x: rect.minX, y: rect.minY, width: pitch, height: pitch), byTiling: true)
    }

    private static func dotTile(side: Int, scale: CGFloat, pitch: CGFloat, ink: CGColor) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(ink)
        addDots(pitch: pitch, to: context, rect: CGRect(x: 0, y: 0, width: pitch, height: pitch))
        context.fillPath()
        return context.makeImage()
    }

    /// Every other row of dots stands half a pitch along, a quarter of a pitch in from the corner.
    private static func addDots(pitch: CGFloat, to context: CGContext, rect: CGRect) {
        let dot = CGFloat(Projection.dotRadius)
        var row = 0
        var y = rect.minY + pitch / 4
        while y < rect.maxY + dot {
            var x = rect.minX + pitch / 4 + (row % 2 == 0 ? 0 : pitch / 2)
            while x < rect.maxX + dot {
                context.addEllipse(in: CGRect(x: x - dot, y: y - dot, width: dot * 2, height: dot * 2))
                x += pitch
            }
            y += pitch / 2
            row += 1
        }
    }

    /// A theme's card in a picker: a few of its own stars, taken from each layer in the order it
    /// draws them, and what stands on its horizon, standing on a line near the card's foot.
    /// `footing` is how far above the card's lower edge that line lies: a card keeps its row of
    /// signals along its foot, and a sun behind that row is a sun nobody sees. A card is looked
    /// at rather than read, so the sky is a little brighter here than it is behind a
    /// conversation.
    static func drawCard(
        _ scenery: Scenery, in context: CGContext, rect: CGRect, footing: CGFloat
    ) {
        context.saveGState()
        context.clip(to: rect)
        drawBrightStars(of: scenery, counts: [9, 8, 4, 3], scale: 0.95, in: context, rect: rect)
        if !scenery.horizon.isEmpty {
            let room = span(of: scenery.horizon)
            drawHorizon(
                scenery.horizon, in: context, horizon: rect.maxY - footing,
                leading: rect.maxX - room.upperBound - 26, width: room.upperBound)
        }
        context.restoreGState()
    }

    /// The first few stars of each layer, spread over `rect` and a little brighter than they are
    /// behind a conversation: a card is too small to show a sky's own.
    static func drawBrightStars(
        of scenery: Scenery, counts: [Int], scale: CGFloat, in context: CGContext, rect: CGRect
    ) {
        guard let field = scenery.field else { return }
        for (index, layer) in field.layers.enumerated() {
            let side = CGFloat(layer.tile)
            let outline = Ink.shared.outline(layer.glint)
            for star in field.stars(in: layer).prefix(index < counts.count ? counts[index] : 3) {
                let centre = CGPoint(
                    x: rect.minX + CGFloat(star.x) / side * rect.width,
                    y: rect.minY + CGFloat(star.y) / side * rect.height)
                context.setFillColor(
                    color(star.tint, alpha: min(Scenery.starAlphaCeiling, star.alpha * 1.5)))
                fill(
                    outline, radius: max(0.7, CGFloat(star.radius) * scale), at: centre, in: context)
            }
        }
    }

    static func color(_ hex: String, alpha: Double = 1) -> CGColor {
        Ink.shared.color(hex, alpha: alpha)
    }

    private static func gradient(_ stops: [(Double, String, Double)]) -> CGGradient? {
        let colors = stops.map { color($0.1, alpha: $0.2) } as CFArray
        let locations = stops.map { CGFloat($0.0) }
        return CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors,
            locations: locations)
    }
}
