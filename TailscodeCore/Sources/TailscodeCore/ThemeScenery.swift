import Foundation

/// What a theme draws besides its colours.
///
/// A palette says what every meaning looks like; scenery says where the window is. It is the one
/// part of a theme allowed to mean nothing, and it pays for that by staying out of the way: the
/// sky sits behind the transcript and never on a surface that is read, it holds perfectly still,
/// and nothing in it wears a signal colour, because a star in the accent would be saying that
/// something is running. The two things that do take a signal's colour take it for the signal's
/// own meaning: a lit blade is the rule that was already the accent, and the pattern laid over a
/// delegated card is in the colour that card's edge already wears.
///
/// A place is made of the same few parts whichever place it is: points of light behind the
/// transcript, faint washes of light across it, what stands on the horizon (the lower edge of the
/// bar over the conversation), and what stands on the ground (the canvas's lower edge). Outer
/// Rim's night is a field and two washes; its day is a sun and a moon on the horizon and two dunes on the
/// ground; Cloud Nine's night has all four.
///
/// A theme with scenery is only whole where its scenery is drawn, so it joins `AppTheme.all` when
/// every client draws it and not before.
public struct Scenery: Equatable, Sendable {
    /// Points of light behind the transcript, or nil for a sky that holds none.
    public let field: StarField?
    /// Wide, faint lights across the canvas, drawn first.
    public let washes: [SkyWash]
    /// What stands on the horizon, which is the lower edge of the bar over the conversation.
    public let horizon: [HorizonBody]
    /// What stands on the canvas's lower edge, farthest first, so a nearer ridge is drawn over
    /// the one behind it.
    public let ground: [Ridge]
    /// How far, in points, a signal drawn as a bar spills its light: the rule beside a prompt, the
    /// edge of the chosen chat, the edge of the box being typed in. Zero keeps them ink, which is
    /// what a blade is in daylight.
    public let bladeGlow: Double
    /// How what the agent delegated is dressed, or nil for a face that leaves its cards plain.
    public let projection: Projection?
    /// The share of the text colour the chrome casts onto the canvas as a hard, unblurred shadow,
    /// which is what a wall does under a high sun. Zero casts none.
    public let castShadow: Double

    public init(
        field: StarField? = nil, washes: [SkyWash] = [], horizon: [HorizonBody] = [],
        ground: [Ridge] = [], bladeGlow: Double, projection: Projection? = nil,
        castShadow: Double
    ) {
        self.field = field
        self.washes = washes
        self.horizon = horizon
        self.ground = ground
        self.bladeGlow = bladeGlow
        self.projection = projection
        self.castShadow = castShadow
    }

    /// Every colour the place itself wears, which is what is held to wearing no signal's.
    public var colours: [String] {
        var worn: [String] = []
        if let field {
            for layer in field.layers { worn += field.tints(of: layer) }
        }
        worn += washes.map(\.color)
        worn += horizon.flatMap(\.colours)
        worn += ground.flatMap(\.colours)
        return worn
    }

    /// The most a single star may add to the canvas, and the most of a tile that may be lit at
    /// all. Scenery is behind words: a star brighter or a sky denser than this starts to read as
    /// punctuation, which is the one thing it must never be mistaken for.
    public static let starAlphaCeiling = 0.72
    public static let litShareCeiling = 0.0015
}

/// What the agent delegated is work happening somewhere else, shown here. Its card is dressed in
/// the colour its own edge already wears, with a light in the corner that edge starts from, in a
/// pattern that says how the work arrived.
public struct Projection: Equatable, Sendable {
    public enum Pattern: String, Equatable, Sendable {
        /// A line a point tall every three: a hologram of somewhere else, projected.
        case scanLines
        /// A staggered grid of small dots: the paper a present comes wrapped in.
        case polkaDots
    }

    public let pattern: Pattern
    /// The share of the edge's colour the pattern is laid in; the corner's light is a little over
    /// twice it.
    public let share: Double

    public init(_ pattern: Pattern, share: Double) {
        self.pattern = pattern
        self.share = share
    }

    /// The corner's light, as a share of the edge's colour.
    public var lamp: Double { share * 2.2 }

    /// The spacing of the pattern, in points: a scan line every `pitch`, a dot every `pitch`
    /// along a row and the next row's dots between them.
    public var pitch: Double {
        switch pattern {
        case .scanLines: return 3
        case .polkaDots: return 8
        }
    }

    /// A polka dot's radius, in points.
    public static let dotRadius = 1.3
}

/// The shape a point of light takes. A disc is a star; a sparkle is the four-pointed glint
/// light makes off something polished; a heart is a heart.
public enum Glint: String, Equatable, Sendable, CaseIterable {
    case disc
    case sparkle
    case heart

    /// A point of the outline, at unit radius around the glint's centre, with y running down.
    public struct Point: Equatable, Sendable {
        public let x: Double
        public let y: Double
    }

    /// The outline at unit radius around its centre with y running down, or nil for a disc, which
    /// every client draws as its own primitive. One outline is what every client fills, so a
    /// heart is the same heart on the phone, the Mac and the desk.
    public var outline: [Point]? {
        switch self {
        case .disc: return nil
        case .sparkle: return Self.sparkleOutline
        case .heart: return Self.heartOutline
        }
    }

    /// Four points joined by inward curves, a little fuller than an astroid so the glint has a
    /// body at the size it is drawn.
    private static let sparkleOutline: [Point] = (0..<64).map { step in
        let angle = Double(step) / 64 * 2 * .pi
        func lobe(_ value: Double) -> Double {
            (value < 0 ? -1 : 1) * pow(abs(value), 2.5)
        }
        return Point(x: lobe(cos(angle)), y: lobe(sin(angle)))
    }

    /// The classic parametric heart, centred on its own box and scaled so its widest reach is
    /// one.
    private static let heartOutline: [Point] = (0..<72).map { step in
        let angle = Double(step) / 72 * 2 * .pi
        let x = 16 * pow(sin(angle), 3)
        let up = 13 * cos(angle) - 5 * cos(2 * angle) - 2 * cos(3 * angle) - cos(4 * angle)
        return Point(x: x / 16, y: -(up + 2.7) / 16)
    }

    /// How far the outline reaches from its centre, in radii: a heart's lobes stand a little
    /// past the circle its width fits.
    public var extent: Double {
        outline.map { points in points.map { ($0.x * $0.x + $0.y * $0.y).squareRoot() }.max() ?? 1 }
            ?? 1
    }

    /// Whether a point, in unit radii from the glint's centre, is inside its outline.
    public func contains(x: Double, y: Double) -> Bool {
        guard let outline else { return x * x + y * y <= 1 }
        var inside = false
        var previous = outline[outline.count - 1]
        for point in outline {
            if (point.y > y) != (previous.y > y),
                x < (previous.x - point.x) * (y - point.y) / (previous.y - point.y) + point.x
            {
                inside.toggle()
            }
            previous = point
        }
        return inside
    }
}

/// A night sky as data: a few layers of stars, each a seamless tile of its own size.
///
/// The tile sizes share no factor, so the layers drift out of step with each other and the eye
/// never finds the seam: three small pictures repeat as one sky that does not. Every star is
/// placed by a seeded generator rather than a clock or a random source, so the sky over a
/// conversation is the same sky tomorrow, on another machine, and in a test.
public struct StarField: Equatable, Sendable {
    public struct Layer: Equatable, Sendable {
        /// The side of the square tile, in points.
        public let tile: Int
        public let count: Int
        public let radius: ClosedRange<Double>
        public let alpha: ClosedRange<Double>
        /// The share of a star's own light it spills as a halo; zero is a hard point.
        public let halo: Double
        public let seed: UInt64
        /// The shape every star of the layer takes.
        public let glint: Glint
        /// The colours this layer's stars may be, in place of the field's, for a layer that is
        /// not the colour of the rest of the sky.
        public let tints: [String]?

        public init(
            tile: Int, count: Int, radius: ClosedRange<Double>, alpha: ClosedRange<Double>,
            halo: Double, seed: UInt64, glint: Glint = .disc, tints: [String]? = nil
        ) {
            self.tile = tile
            self.count = count
            self.radius = radius
            self.alpha = alpha
            self.halo = halo
            self.seed = seed
            self.glint = glint
            self.tints = tints
        }

        /// How many device pixels a point is in the layer's picture. A disc is a point of light
        /// and reads at one; a shape needs the pixels to be a shape.
        public var pictureScale: Int { glint == .disc ? 1 : 2 }
    }

    public struct Star: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public let radius: Double
        public let alpha: Double
        public let tint: String
    }

    public let layers: [Layer]
    /// What colour a star may be. Most of a sky is the first one; the rest are the few that are
    /// not, drawn in proportion to how often they are listed.
    public let tints: [String]

    public init(layers: [Layer], tints: [String]) {
        self.layers = layers
        self.tints = tints
    }

    /// The colours one layer's stars are drawn from.
    public func tints(of layer: Layer) -> [String] {
        layer.tints ?? tints
    }

    /// The stars of one layer, in the order they are drawn. Faint ones are common and bright ones
    /// rare, which is the only thing that makes scattered points read as a sky.
    public func stars(in layer: Layer) -> [Star] {
        var generator = SceneryGenerator(seed: layer.seed)
        let side = Double(layer.tile)
        let tints = tints(of: layer)
        return (0..<layer.count).map { _ in
            let x = generator.unit() * side
            let y = generator.unit() * side
            let brightness = pow(generator.unit(), 2.2)
            let radius =
                layer.radius.lowerBound
                + (layer.radius.upperBound - layer.radius.lowerBound) * brightness
            let alpha =
                layer.alpha.lowerBound
                + (layer.alpha.upperBound - layer.alpha.lowerBound) * brightness
            let pick = Int(generator.unit() * Double(tints.count))
            let tint = tints.isEmpty ? "#ffffff" : tints[min(pick, tints.count - 1)]
            return Star(
                x: x, y: y, radius: radius, alpha: min(alpha, Scenery.starAlphaCeiling), tint: tint)
        }
    }

    /// How far a star of this layer reaches from its centre, halo and all, in points.
    public static func reach(of layer: Layer) -> Double {
        layer.radius.upperBound * max(layer.halo > 0 ? 3.2 : 1, layer.glint.extent) + 1
    }

    /// One layer as a picture a client lays as a repeating background, `scale` pixels to the
    /// point. A star that crosses the tile's edge is drawn again on the far side, so the tile
    /// meets itself without a seam. A client that draws for itself takes `stars(in:)` instead and
    /// lights each one as its own shape, which needs no picture kept and is sharp at any density.
    public func bitmap(_ layer: Layer, scale: Int = 1) -> SceneryBitmap {
        var canvas = SceneryCanvas(side: layer.tile * max(scale, 1))
        let factor = Double(max(scale, 1))
        for star in stars(in: layer) {
            canvas.light(
                Star(
                    x: star.x * factor, y: star.y * factor, radius: star.radius * factor,
                    alpha: star.alpha, tint: star.tint),
                halo: layer.halo, glint: layer.glint)
        }
        return canvas.bitmap
    }
}

/// A wide, faint light on the canvas: where its centre sits as shares of the canvas, how far it
/// reaches as a share of the canvas's diagonal, and how much of its colour is there at most.
public struct SkyWash: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let reach: Double
    public let color: String
    public let alpha: Double

    public init(x: Double, y: Double, reach: Double, color: String, alpha: Double) {
        self.x = x
        self.y = y
        self.reach = reach
        self.color = color
        self.alpha = alpha
    }

    /// The most a wash may lay over a night canvas: past it the sky is a colour, not a light.
    public static let nightAlphaCeiling = 0.12
}
