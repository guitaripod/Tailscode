import TailscodeCore
import UIKit

/// Everything a card wears over its glass that never changes as it moves: the light along its edges,
/// the theme's pattern, the blade down its leading side with the light it spills, all cut to the
/// card's rounded corners.
///
/// It is one picture per shape, drawn once and shared by every card of that shape, because a
/// transcript full of agents is the same card twenty times over in different words.
struct CardDress: Hashable {
    /// A colour as its four bytes, so two ways of saying the same colour are the same dress.
    struct Ink: Hashable {
        let bytes: UInt32

        init(_ color: UIColor) {
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            var alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            bytes = [red, green, blue, alpha].reduce(0) {
                $0 << 8 | UInt32((min(1, max(0, $1)) * 255).rounded())
            }
        }

        var color: UIColor {
            func share(_ shift: UInt32) -> CGFloat { CGFloat(bytes >> shift & 0xFF) / 255 }
            return UIColor(red: share(24), green: share(16), blue: share(8), alpha: share(0))
        }
    }

    let tone: Ink
    /// How wide the blade down the leading side is, or zero for a card with none.
    let rail: CGFloat
    let glow: Double
    let pattern: Projection.Pattern?
    let share: Double
    let rim: GlassRim?
    /// The colour of the light along the rim, which is the theme's own glass made brighter.
    let glint: Ink?
    /// A line around the card for someone who asked for more contrast.
    let outline: Ink?

    init(tone: UIColor, rail: CGFloat, isDelegated: Bool, traits: UITraitCollection) {
        let scenery = traits.scenery
        let projection = isDelegated ? scenery?.projection : nil
        self.tone = Ink(tone.resolvedColor(with: traits))
        self.rail = rail
        glow = rail > 0 ? scenery?.bladeGlow ?? 0 : 0
        pattern = projection?.pattern
        share = projection?.share ?? 0
        let asksContrast = traits.accessibilityContrast == .high
        let isDark = traits.userInterfaceStyle == .dark
        rim = asksContrast ? nil : .regular(dark: isDark)
        let pane = GlassTone.regular(dark: isDark).color(
            over: Theme.Color.background.resolvedColor(with: traits))
        glint = rim.map { Ink($0.glint(over: pane)) }
        outline = asksContrast ? Ink(Theme.Color.secondaryLabel.resolvedColor(with: traits)) : nil
    }

    var projection: Projection? { pattern.map { Projection($0, share: share) } }

    /// The part of a card one picture covers.
    enum Cut: Hashable {
        case whole(CGSize)
        /// The top of a card too tall to be one picture, what repeats down its middle, and its foot.
        case head(width: CGFloat)
        case run(width: CGFloat)
        case foot(CGSize)
        /// A card with no pattern and no light along its edges is the same at every size but for its
        /// corners, so one small picture stretches to all of them.
        case stretched

        var size: CGSize {
            switch self {
            case .whole(let size), .foot(let size): return size
            case .head(let width), .run(let width): return CGSize(width: width, height: Self.runHeight)
            case .stretched: return CGSize(width: Self.stretchedSide, height: Self.stretchedSide)
            }
        }

        /// A whole number of every pattern's rows, so a run starts where the last one stopped.
        static let runHeight: CGFloat = 120
        static let tallestWhole: CGFloat = 256
        /// What stands still at each edge of a stretched picture: the corner's whole curve and the
        /// blade's light.
        static let edge: CGFloat = 22
        static let stretchedSide: CGFloat = edge * 2 + 1

        /// The whole card's rectangle as this part's own coordinates see it.
        var card: CGRect {
            let beyond = Self.runHeight
            switch self {
            case .whole, .stretched: return CGRect(origin: .zero, size: size)
            case .head(let width): return CGRect(x: 0, y: 0, width: width, height: Self.runHeight + beyond)
            case .run(let width):
                return CGRect(x: 0, y: -beyond, width: width, height: Self.runHeight + 2 * beyond)
            case .foot(let size):
                return CGRect(x: 0, y: -beyond, width: size.width, height: size.height + beyond)
            }
        }
    }

    /// How a card too tall to be one picture is made up below its head: so many runs, and what is
    /// left for the foot.
    static func runs(in height: CGFloat) -> (count: Int, foot: CGFloat) {
        let shortestFoot: CGFloat = 40
        let count = max(0, Int((height - Cut.runHeight - shortestFoot) / Cut.runHeight))
        return (count, height - Cut.runHeight * CGFloat(count + 1))
    }

    /// The one picture a card of a size takes, or nil for a card made up of several.
    func cut(for size: CGSize) -> Cut? {
        if pattern == nil, rim == nil, min(size.width, size.height) >= Cut.stretchedSide {
            return .stretched
        }
        return size.height <= Cut.tallestWhole ? .whole(size) : nil
    }
}

/// The pictures of `CardDress`, kept while there is room and given back when the system asks.
@MainActor
enum CardDressing {
    private final class Shape: NSObject {
        let dress: CardDress
        let cut: CardDress.Cut
        let scale: CGFloat

        init(_ dress: CardDress, _ cut: CardDress.Cut, _ scale: CGFloat) {
            self.dress = dress
            self.cut = cut
            self.scale = scale
        }

        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(dress)
            hasher.combine(cut)
            hasher.combine(scale)
            return hasher.finalize()
        }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Shape else { return false }
            return scale == other.scale && cut == other.cut && dress == other.dress
        }
    }

    private static let mostBytes = 32 * 1024 * 1024
    private static let pictures: NSCache<Shape, CGImage> = {
        let cache = NSCache<Shape, CGImage>()
        cache.totalCostLimit = mostBytes
        return cache
    }()
    private static let lamps: NSCache<NSNumber, CGImage> = {
        let cache = NSCache<NSNumber, CGImage>()
        cache.countLimit = 12
        return cache
    }()

    static func picture(of dress: CardDress, cut: CardDress.Cut, scale: CGFloat) -> CGImage? {
        let shape = Shape(dress, cut, scale)
        if let kept = pictures.object(forKey: shape) { return kept }
        guard let made = ScrollCost.time("pane.dress", { CardDressPainter.paint(dress, cut: cut, scale: scale) })
        else { return nil }
        pictures.setObject(made, forKey: shape, cost: made.bytesPerRow * made.height)
        return made
    }

    /// The light in a card's corner as a quarter of a disc at full strength, which the layer showing
    /// it dims to the theme's.
    static func lamp(_ ink: CardDress.Ink) -> CGImage? {
        let key = NSNumber(value: ink.bytes)
        if let kept = lamps.object(forKey: key) { return kept }
        guard let made = CardDressPainter.lamp(ink) else { return nil }
        lamps.setObject(made, forKey: key)
        return made
    }
}

/// How a card's dress is drawn, in points from the card's top leading corner with y running down.
enum CardDressPainter {
    static func paint(_ dress: CardDress, cut: CardDress.Cut, scale: CGFloat) -> CGImage? {
        let size = cut.size
        guard let context = canvas(size, scale: scale) else { return nil }
        let card = cut.card
        context.addPath(
            UIBezierPath(roundedRect: card, cornerRadius: Theme.Radius.card).cgPath)
        context.clip()
        if let projection = dress.projection {
            SceneryPainter.drawPattern(
                of: projection, tone: dress.tone.color.cgColor, in: context,
                rect: CGRect(origin: .zero, size: size))
        }
        drawBlade(of: dress, down: card, in: context)
        if let rim = dress.rim, let glint = dress.glint {
            draw(rim, glint: glint.color, around: card, in: context, scale: scale)
        }
        if let outline = dress.outline {
            context.addPath(
                UIBezierPath(
                    roundedRect: card.insetBy(dx: 0.5, dy: 0.5), cornerRadius: Theme.Radius.card - 0.5
                ).cgPath)
            context.setStrokeColor(outline.color.cgColor)
            context.setLineWidth(1)
            context.strokePath()
        }
        return context.makeImage()
    }

    /// The card's signal, drawn as a bar down its leading edge. Under a theme that lights its blades
    /// the bar is a core lifted toward white inside its own colour's light, which falls into the card
    /// and not out of it because the card ends at the bar, as a pane of glass lit from its edge does;
    /// under any other it is a plain bar.
    private static func drawBlade(of dress: CardDress, down card: CGRect, in context: CGContext) {
        guard dress.rail > 0 else { return }
        let tone = dress.tone.color
        context.saveGState()
        if dress.glow > 0 {
            let spread = CGFloat(dress.glow) * 0.6
            context.setShadow(
                offset: .zero, blur: spread * 2 * abs(context.ctm.a),
                color: tone.withAlphaComponent(0.95).cgColor)
        }
        context.setFillColor((dress.glow > 0 ? tone.liftedTowardWhite(0.55) : tone).cgColor)
        context.fill(CGRect(x: 0, y: card.minY, width: dress.rail, height: card.height))
        context.restoreGState()
    }

    /// The shade first and the light over it, a line of the display at a time.
    private static func draw(
        _ rim: GlassRim, glint: UIColor, around card: CGRect, in context: CGContext, scale: CGFloat
    ) {
        let line = 1 / scale
        drawShade(around: card, in: context, line: line)
        let isEven = card.height <= GlassRim.tallestEven
        guard let light = isEven ? nil : falloff(of: glint) else {
            return eachLine(of: rim.light, line: line) { inset, share in
                context.setFillColor(glint.withAlphaComponent(share).cgColor)
                context.fill([
                    CGRect(x: card.minX, y: card.minY + inset, width: card.width, height: line),
                    CGRect(x: card.minX, y: card.maxY - inset - line, width: card.width, height: line),
                ])
            }
        }
        eachLine(of: rim.light, line: line) { inset, share in
            context.saveGState()
            context.clip(to: [
                CGRect(x: card.minX, y: card.minY + inset, width: card.width, height: line),
                CGRect(x: card.minX, y: card.maxY - inset - line, width: card.width, height: line),
            ])
            context.setAlpha(share)
            context.drawLinearGradient(
                light, start: CGPoint(x: card.minX, y: 0), end: CGPoint(x: card.maxX, y: 0), options: [])
            context.restoreGState()
        }
    }

    /// The shade down both sides and, further in, under the top. Where the two meet the nearer edge's
    /// has the place to itself, so a corner is mitred and never twice as dark.
    private static func drawShade(around card: CGRect, in context: CGContext, line: CGFloat) {
        let top = card.minY + GlassRim.shadeDrop
        eachLine(of: GlassRim.shadeRise, line: line) { inset, share in
            context.setFillColor(gray: 0, alpha: share)
            context.fill(CGRect(x: card.minX, y: card.minY + inset, width: card.width, height: line))
        }
        eachLine(of: GlassRim.shade, line: line) { inset, share in
            let height = max(0, card.maxY - inset - (top + inset + line))
            context.setFillColor(gray: 0, alpha: share)
            context.fill([
                CGRect(x: card.minX + inset, y: top + inset, width: card.width - inset * 2, height: line),
                CGRect(x: card.minX + inset, y: top + inset + line, width: line, height: height),
                CGRect(x: card.maxX - inset - line, y: top + inset + line, width: line, height: height),
            ])
        }
    }

    private static func eachLine(
        of stops: [CGFloat], line: CGFloat, _ draw: (_ inset: CGFloat, _ share: CGFloat) -> Void
    ) {
        for index in 0..<Int((GlassRim.reach(of: stops) / line).rounded(.up)) {
            let share = GlassRim.share(of: stops, at: (CGFloat(index) + 0.5) * line)
            if share > 0 { draw(CGFloat(index) * line, share) }
        }
    }

    /// The light along an edge, from one corner over the middle to the other.
    private static func falloff(of glint: UIColor) -> CGGradient? {
        let half = GlassRim.falloff
        let shares = half.reversed() + half.dropFirst()
        let places = shares.indices.map { CGFloat($0) / CGFloat(shares.count - 1) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGGradient(
            colorsSpace: space, colors: shares.map { glint.withAlphaComponent($0).cgColor } as CFArray,
            locations: places)
    }

    static func lamp(_ ink: CardDress.Ink) -> CGImage? {
        let side: CGFloat = 128
        guard let context = canvas(CGSize(width: side, height: side), scale: 1),
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let light = CGGradient(
                colorsSpace: space,
                colors: [ink.color.cgColor, ink.color.withAlphaComponent(0).cgColor] as CFArray,
                locations: [0, 1])
        else { return nil }
        context.drawRadialGradient(
            light, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: side - 1, options: [])
        return context.makeImage()
    }

    private static func canvas(_ size: CGSize, scale: CGFloat) -> CGContext? {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                    | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        return context
    }
}
