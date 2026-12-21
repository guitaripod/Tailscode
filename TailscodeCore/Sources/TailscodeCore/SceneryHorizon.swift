import Foundation

/// Something standing on the horizon, and the light it throws.
///
/// The horizon is the lower edge of the bar over the conversation, because that is the one line
/// in the window nothing is ever drawn across: a sun on the canvas itself is behind every card
/// and code block that scrolls past it, and a sun seen in slivers is a rendering fault to the
/// eye, not a sun. The canvas takes only their light, which has no edge to break. Nothing of a
/// body is drawn below the horizon, so one whose rise is less than its radius is going down.
public struct HorizonBody: Equatable, Sendable {
    public enum Form: Equatable, Sendable {
        /// A disc with a soft rim inside a corona that is gone by a little over three radii.
        case sun(core: String, corona: String)
        /// A moon: a lit face whose trailing part the night has taken back, `lit` the share of
        /// its width still lit at its widest, in a glow that also lights the part in shadow a
        /// little, the way a young moon's dark side is never quite dark.
        case crescent(face: String, glow: String, lit: Double)
        /// A glint hung in the sky beside the others, in a round light of its own.
        case glint(Glint, face: String, glow: String)
        /// A bow of bands, outermost first, each `band` points wide, the outermost `radius` from
        /// a centre `rise` above the horizon: a centre under it stands a bow lower than a half.
        case bow(bands: [String], band: Double)
    }

    public let form: Form
    /// The centre: how many points in from the bar's leading edge, which is the one stretch of
    /// it that holds nothing (the title is centred and everything that comes and goes is packed
    /// at the trailing end), and how many points it stands above the horizon.
    public let x: Double
    public let rise: Double
    public let radius: Double
    public let alpha: Double

    public init(_ form: Form, x: Double, rise: Double, radius: Double, alpha: Double) {
        self.form = form
        self.x = x
        self.rise = rise
        self.radius = radius
        self.alpha = alpha
    }

    /// How far its light reaches from its centre, in points: a sun's corona is gone by 3.4
    /// radii, a moon's or a glint's glow by 2.6, and a bow has no light past its outer band.
    public var reach: Double {
        switch form {
        case .sun: return radius * 3.4
        case .crescent: return radius * 2.6
        case .glint(let glint, _, _): return radius * max(2.6, glint.extent)
        case .bow: return radius
        }
    }

    public var colours: [String] {
        switch form {
        case .sun(let core, let corona): return [core, corona]
        case .crescent(let face, let glow, _): return [face, glow]
        case .glint(_, let face, let glow): return [face, glow]
        case .bow(let bands, _): return bands
        }
    }

    /// A sun's light, from its centre to the end of its reach: where each stop lies as a share of
    /// the reach, which colour it is, and how much of the sun's alpha it carries. A disc with a
    /// soft rim inside a corona that is gone by a little over three radii.
    public func sunStops(core: String, corona: String) -> [(at: Double, color: String, alpha: Double)] {
        let rim = radius / reach
        return [
            (0, core, alpha), (rim * 0.9, core, alpha), (rim * 1.08, corona, alpha * 0.72),
            (rim * 1.8, corona, alpha * 0.26), (1, corona, 0),
        ]
    }

    /// The round light a moon or a glint stands in, as stops from its centre to the end of its
    /// reach: as bright as it will be across a moon's disc, or at a glint's centre, and falling
    /// away as the square of the distance left, so its edge is never seen.
    public var glowStops: [(at: Double, alpha: Double)] {
        let inner: Double
        let peak: Double
        switch form {
        case .crescent:
            inner = radius / reach
            peak = 0.3
        case .glint:
            inner = 0
            peak = 0.42
        case .sun, .bow:
            return []
        }
        let steps = 6
        return [(0, alpha * peak)]
            + (0...steps).map { step in
                let share = Double(step) / Double(steps)
                return (inner + (1 - inner) * share, alpha * peak * pow(1 - share, 2))
            }
    }

    /// The glow's alpha at `distance` points from the centre, which is what `glowStops` samples.
    func glow(at distance: Double) -> Double {
        let stops = glowStops
        guard let first = stops.first, distance < reach else { return 0 }
        let at = distance / reach
        var previous = first
        for stop in stops.dropFirst() {
            if at <= stop.at {
                let span = stop.at - previous.at
                let share = span > 0 ? (at - previous.at) / span : 1
                return previous.alpha + (stop.alpha - previous.alpha) * share
            }
            previous = stop
        }
        return 0
    }

    /// Where a crescent's shadow stands from the moon's centre, in points with y running down:
    /// across by the share of the width still lit, and a little up, so the horns tilt toward the
    /// sky. The shadow is a disc the size of the moon.
    public var shadowOffset: (x: Double, y: Double) {
        guard case .crescent(_, _, let lit) = form else { return (0, 0) }
        let across = 2 * radius * min(max(lit, 0.05), 1)
        return (across * 0.92, -across * 0.38)
    }

    /// From the leading edge of the first body's light to the trailing edge of the last's, in the
    /// bar's own points, for a client that has to make room for them rather than being handed
    /// the bar's whole width.
    public static func span(of bodies: [HorizonBody]) -> ClosedRange<Double> {
        let edges = bodies.flatMap { [$0.x - $0.reach, $0.x + $0.reach] }
        return (edges.min() ?? 0)...(edges.max() ?? 0)
    }

    /// How far above the horizon the highest light stands.
    public static func height(of bodies: [HorizonBody]) -> Double {
        bodies.map { $0.rise + $0.reach }.max() ?? 0
    }

    /// A moon or a glint as a picture of what stands above its horizon, `scale` pixels to the
    /// point, for a client that lays pictures: as wide as its light, as tall as its light stands
    /// above the horizon, the centre `reach` in from the leading edge and `reach` down from the
    /// top. Nil for a sun or a bow, which a stylesheet writes as gradients of its own.
    public func picture(scale: Int) -> SceneryBitmap? {
        let factor = Double(max(scale, 1))
        switch form {
        case .sun, .bow:
            return nil
        case .crescent(let face, let glow, _):
            let shadow = shadowOffset
            return paint(scale: factor, face: face, glow: glow) { x, y in
                let moon = SceneryShader.disc(x: x, y: y, radius: radius, scale: factor)
                let dark = SceneryShader.disc(
                    x: x - shadow.x, y: y - shadow.y, radius: radius, scale: factor)
                return moon * (1 - dark)
            }
        case .glint(let glint, let face, let glow):
            return paint(scale: factor, face: face, glow: glow) { x, y in
                SceneryShader.coverage(of: glint, x: x, y: y, radius: radius, scale: factor)
            }
        }
    }

    private func paint(
        scale: Double, face: String, glow: String, coverage: (Double, Double) -> Double
    ) -> SceneryBitmap? {
        guard let faceInk = Contrast.channels(face), let glowInk = Contrast.channels(glow),
            rise + reach > 0
        else { return nil }
        let width = Int((2 * reach * scale).rounded(.up))
        let height = Int(((rise + reach) * scale).rounded(.up))
        return SceneryShader.paint(width: width, height: height) { column, row in
            let x = (Double(column) + 0.5) / scale - reach
            let y = (Double(row) + 0.5) / scale - reach
            let distance = (x * x + y * y).squareRoot()
            let lit = coverage(x, y) * alpha
            return SceneryShader.over(
                (faceInk, lit), under: (glowInk, self.glow(at: distance)))
        }
    }
}
