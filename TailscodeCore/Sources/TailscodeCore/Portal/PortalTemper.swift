/// The character of one summoning. It is drawn from the render's own seed, so a render keeps its
/// character for as long as it is watched, and no two in a row open, turn or give up their picture alike.
public struct PortalTemper: Sendable, Equatable {
    /// What the edge of the opening is made of.
    public enum Edge: Int, Sendable, CaseIterable {
        case flame
        case threads
        case petals
        case storm
        case film
    }

    /// What is seen down the opening while nothing has come out of it yet.
    public enum Depth: Int, Sendable, CaseIterable {
        case tunnel
        case whirl
        case nebula
        case mandala
    }

    /// How the finished picture is given up.
    public enum Birth: Int, Sendable, CaseIterable {
        case iris
        case spiral
        case petals
        case ink
        case shatter
    }

    public var edge: Edge
    public var depth: Depth
    public var birth: Birth
    /// Which way it turns: 1 or -1.
    public var spin: Double
    /// How many streams wind into it.
    public var arms: Int
    /// How tightly they wind.
    public var twist: Double
    /// How far its inks lie from the theme's own, in turns of the colour circle.
    public var hue: Double
    /// Where in the noise it stands, so even two of one kind never show the same clouds.
    public var place: Double

    /// The character of the render with `seed`. `previous` is the one before it, which it never repeats
    /// in what is seen first: the edge, the depth and the way the picture arrives.
    public init(seed: UInt64, after previous: PortalTemper? = nil) {
        var dice = PortalDice(seed: seed)
        edge = dice.pick(Edge.allCases, but: previous?.edge)
        depth = dice.pick(Depth.allCases, but: previous?.depth)
        birth = dice.pick(Birth.allCases, but: previous?.birth)
        spin = dice.roll() < 0.5 ? -1 : 1
        arms = 2 + Int(dice.roll() * 6)
        twist = 0.8 + dice.roll() * 2.2
        hue = (dice.roll() - 0.5) * 0.24
        place = dice.roll() * 64
    }

    /// The seed of the render called `name`, the same wherever and whenever it is asked for.
    public static func seed(of name: String) -> UInt64 {
        name.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }
}

/// The same throws for the same seed on every machine.
struct PortalDice: Sendable {
    private var state: UInt64

    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }

    /// The next throw, from 0 up to 1.
    mutating func roll() -> Double {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return Double(mixed >> 11) / Double(UInt64(1) << 53)
    }

    mutating func pick<Side: Equatable>(_ sides: [Side], but taken: Side?) -> Side {
        let open = sides.filter { $0 != taken }
        return open[min(Int(roll() * Double(open.count)), open.count - 1)]
    }
}
