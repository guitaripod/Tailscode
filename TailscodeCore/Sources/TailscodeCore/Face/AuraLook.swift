import Foundation

/// A colour that is the aura's own in every theme, `0...1` a channel: gold is gold on any canvas.
public struct FaceRGB: Sendable, Hashable {
    public var red: Double, green: Double, blue: Double

    public init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    func mixed(with other: FaceRGB, _ share: Double) -> FaceRGB {
        let k = min(1, max(0, share))
        return FaceRGB(red + (other.red - red) * k, green + (other.green - green) * k, blue + (other.blue - blue) * k)
    }

    static let white = FaceRGB(1, 1, 1)
}

/// How each form's aura is drawn: how far its flames reach, how many climb each side, whether
/// they are spiked and jump from drawing to drawing as a cel loop does or are soft and lick
/// slowly, its three layers' colours, the glow it throws, and the lightning, embers or glitter
/// that come with it.
struct AuraLook: Sendable {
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
    var edge: (dark: FaceRGB, light: FaceRGB)
    /// Bolts a second, and how many strike at once; none below one a second.
    var bolts: Double
    var boltsAtOnce: Int
    var motes: Motes
    /// How many streaks of light race up through the aura at once.
    var streaks: Int
    /// Whether the blaze gutters now and then, the price of holding it.
    var drains: Bool

    /// How long a drawing of an aura holds before the next at full pace, as an animator's loop on
    /// twos holds each cel: a dozen drawings a second hard at work, fewer the calmer the pose.
    static let cel = 1.0 / 12

    /// The reach of a gold form whose power is `multiplier` times the untransformed: the flames
    /// grow with the power's order of magnitude, so four hundred times reads as the towering blaze
    /// without filling the screen.
    static func goldReach(_ multiplier: Double) -> Double { 11 * log(multiplier) / log(400) }

    static func of(_ form: AuraForm) -> AuraLook {
        switch form {
        case .plain: return plain
        case .gold: return gold
        case .charged: return charged
        case .towering: return towering
        case .crimson: return crimson
        case .azure: return azure
        }
    }

    private static func goldLayers(_ more: Double) -> [Layer] {
        [
            Layer(scale: 1, dark: FaceRGB(1, 0.8, 0.16), light: FaceRGB(1, 0.62, 0), alpha: (0.48 + more, 0.23 + more)),
            Layer(scale: 0.62, dark: FaceRGB(1, 0.87, 0.3), light: FaceRGB(1, 0.78, 0.12), alpha: (0.3 + more, 0.18 + more)),
            Layer(scale: 0.24, dark: FaceRGB(1, 0.97, 0.72), light: FaceRGB(1, 0.93, 0.55), alpha: (0.22 + more, 0.39 + more)),
        ]
    }

    static let plain = AuraLook(
        reach: 5, tongues: 4, spiked: true, rise: 2.2, jitter: 0.3, lean: 1.1,
        layers: [
            Layer(scale: 1, dark: FaceRGB(0.8, 0.9, 1), light: FaceRGB(0.42, 0.58, 0.85), alpha: (0.06, 0.115)),
            Layer(scale: 0.6, dark: FaceRGB(0.92, 0.96, 1), light: FaceRGB(0.6, 0.73, 0.94), alpha: (0.05, 0.09)),
            Layer(scale: 0.3, dark: .white, light: FaceRGB(0.82, 0.9, 1), alpha: (0.08, 0.16)),
        ],
        glow: FaceRGB(0.8, 0.9, 1), glowAlpha: 0.12, edge: (FaceRGB(0.92, 0.96, 1), FaceRGB(0.4, 0.55, 0.82)), bolts: 0, boltsAtOnce: 0, motes: .none, streaks: 3, drains: false)

    static let gold = AuraLook(
        reach: goldReach(50), tongues: 6, spiked: true, rise: 2.6, jitter: 0.32, lean: 1.0,
        layers: goldLayers(0), glow: FaceRGB(1, 0.8, 0.25), glowAlpha: 0.34, edge: (FaceRGB(1, 0.95, 0.62), FaceRGB(0.86, 0.46, 0)), bolts: 0,
        boltsAtOnce: 0, motes: .none, streaks: 5, drains: false)

    static let charged = AuraLook(
        reach: goldReach(100), tongues: 7, spiked: true, rise: 3.1, jitter: 0.4, lean: 1.05,
        layers: goldLayers(0.03), glow: FaceRGB(1, 0.82, 0.28), glowAlpha: 0.38, edge: (FaceRGB(1, 0.95, 0.62), FaceRGB(0.86, 0.46, 0)), bolts: 2.4,
        boltsAtOnce: 1, motes: .none, streaks: 6, drains: false)

    static let towering = AuraLook(
        reach: goldReach(400), tongues: 9, spiked: true, rise: 3.7, jitter: 0.48, lean: 1.1,
        layers: goldLayers(0.06), glow: FaceRGB(1, 0.8, 0.25), glowAlpha: 0.44, edge: (FaceRGB(1, 0.95, 0.62), FaceRGB(0.86, 0.46, 0)), bolts: 5,
        boltsAtOnce: 2, motes: .none, streaks: 8, drains: true)

    static let crimson = AuraLook(
        reach: 8, tongues: 5, spiked: false, rise: 1.25, jitter: 0.18, lean: 1.5,
        layers: [
            Layer(scale: 1, dark: FaceRGB(0.86, 0.06, 0.36), light: FaceRGB(0.82, 0.02, 0.3), alpha: (0.42, 0.28)),
            Layer(scale: 0.64, dark: FaceRGB(1, 0.28, 0.5), light: FaceRGB(0.96, 0.22, 0.45), alpha: (0.3, 0.21)),
            Layer(scale: 0.26, dark: FaceRGB(1, 0.72, 0.8), light: FaceRGB(1, 0.62, 0.72), alpha: (0.22, 0.32)),
        ],
        glow: FaceRGB(1, 0.3, 0.2), glowAlpha: 0.3, edge: (FaceRGB(1, 0.58, 0.48), FaceRGB(0.72, 0.02, 0.1)), bolts: 0, boltsAtOnce: 0, motes: .embers, streaks: 0, drains: false)

    static let azure = AuraLook(
        reach: 9.4, tongues: 6, spiked: false, rise: 1.55, jitter: 0.22, lean: 1.45,
        layers: [
            Layer(scale: 1, dark: FaceRGB(0.1, 0.52, 1), light: FaceRGB(0, 0.4, 0.95), alpha: (0.42, 0.3)),
            Layer(scale: 0.64, dark: FaceRGB(0.35, 0.82, 1), light: FaceRGB(0.1, 0.62, 1), alpha: (0.3, 0.23)),
            Layer(scale: 0.26, dark: FaceRGB(0.88, 0.98, 1), light: FaceRGB(0.55, 0.88, 1), alpha: (0.45, 0.44)),
        ],
        glow: FaceRGB(0.2, 0.6, 1), glowAlpha: 0.34, edge: (FaceRGB(0.62, 0.92, 1), FaceRGB(0, 0.3, 0.8)), bolts: 0, boltsAtOnce: 0, motes: .glitter, streaks: 2, drains: false)

    static let boltOuter = (dark: FaceRGB(0.45, 0.8, 1), light: FaceRGB(0.12, 0.5, 1))
    static let boltCore = (dark: FaceRGB(0.94, 0.99, 1), light: FaceRGB(0.86, 0.95, 1))
    static let ember = (dark: FaceRGB(1, 0.64, 0.3), light: FaceRGB(0.95, 0.36, 0.1))
    static let glitter = (dark: FaceRGB(0.96, 0.99, 1), light: FaceRGB(0.3, 0.7, 1))
}
