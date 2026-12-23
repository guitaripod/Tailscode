import Foundation

/// A colour that is a design's own in every theme, `0...1` a channel: gold is gold on any canvas.
public struct FaceRGB: Sendable, Hashable {
    public var red: Double, green: Double, blue: Double

    public init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public func mixed(with other: FaceRGB, _ share: Double) -> FaceRGB {
        let k = min(1, max(0, share))
        return FaceRGB(red + (other.red - red) * k, green + (other.green - green) * k, blue + (other.blue - blue) * k)
    }

    static let white = FaceRGB(1, 1, 1)
}

/// How an aura of flames is drawn (`AuraFlames`): how far they reach, how many climb each side,
/// whether they are spiked and jump from drawing to drawing as a cel loop does or are soft and lick
/// slowly, its layers' colours, the glow it throws, and the lightning, embers or glitter that come
/// with it.
struct FlameLook: Sendable {
    struct Layer: Sendable {
        var scale: Double
        var dark: FaceRGB
        var light: FaceRGB
        /// How opaque the layer is on a dark canvas and on a light one: gold over black needs
        /// more of itself to read as light and not as brass.
        var alpha: (dark: Double, light: Double)
    }

    enum Motes: Sendable {
        case none, embers, glitter
    }

    var reach: Double
    var tongues: Int
    var spiked: Bool
    /// Tongues climbed each side a second, at full pace.
    var rise: Double
    /// How far a tongue's length strays from its share, either way.
    var jitter: Double
    /// How strongly the flames lean up rather than out.
    var lean: Double
    var layers: [Layer]
    var glow: FaceRGB
    var glowAlpha: Double
    /// The line traced round the outermost flame, as a manga inks an aura's edge.
    var edge: FaceTint
    /// Bolts a second, and how many strike at once; none below one a second.
    var bolts: Double
    var boltsAtOnce: Int
    var motes: Motes
    /// How many streaks of light race up through the aura at once.
    var streaks: Int
    /// Whether the blaze gutters now and then, the price of holding it.
    var drains: Bool

    static let boltOuter = FaceTint(FaceRGB(0.45, 0.8, 1), FaceRGB(0.12, 0.5, 1))
    static let boltCore = FaceTint(FaceRGB(0.94, 0.99, 1), FaceRGB(0.86, 0.95, 1))
    static let ember = FaceTint(FaceRGB(1, 0.64, 0.3), FaceRGB(0.95, 0.36, 0.1))
    static let glitter = FaceTint(FaceRGB(0.96, 0.99, 1), FaceRGB(0.3, 0.7, 1))

    /// What flies off the flames, or off their edge where nothing does.
    var spark: FaceTint {
        switch motes {
        case .embers: return FlameLook.ember
        case .glitter: return FlameLook.glitter
        case .none: return edge
        }
    }
}
