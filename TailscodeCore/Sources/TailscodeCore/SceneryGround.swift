import Foundation

/// Something standing on the canvas's lower edge, seen as a silhouette a shade off the canvas
/// with a line of light along its top. Its fill is one flat tint, because a slope shaded by a
/// gradient this faint shows its steps, and words cross it, so it may only ever be a shade.
public enum Ridge: Equatable, Sendable {
    case dune(Dune)
    case clouds(CloudBank)

    public var color: String {
        switch self {
        case .dune(let dune): return dune.color
        case .clouds(let bank): return bank.color
        }
    }

    public var alpha: Double {
        switch self {
        case .dune(let dune): return dune.alpha
        case .clouds(let bank): return bank.alpha
        }
    }

    public var crest: String {
        switch self {
        case .dune(let dune): return dune.crest
        case .clouds(let bank): return bank.crest
        }
    }

    public var colours: [String] { [color, crest] }

    /// The most a ridge may shade the canvas under words set on it.
    public static let alphaCeiling = 0.1
    /// The line of light along a crest: how much of the crest's colour it carries, and how wide
    /// it is in points.
    public static let crestAlpha = 0.55
    public static let crestWidth = 1.25
}

/// A dune: the upper arc of a wide ellipse resting on the canvas's lower edge. Where its crest
/// stands as a share of the canvas's width, how far its foot reaches to either side as a share
/// of that width, and how many points it rises.
public struct Dune: Equatable, Sendable {
    public let x: Double
    public let reach: Double
    public let height: Double
    public let color: String
    public let alpha: Double
    public let crest: String

    public init(
        x: Double, reach: Double, height: Double, color: String, alpha: Double, crest: String
    ) {
        self.x = x
        self.reach = reach
        self.height = height
        self.color = color
        self.alpha = alpha
        self.crest = crest
    }
}

/// A bank of cloud: billows of different sizes shouldered together on a flat base, the way a
/// child draws a cloud and the way one looks from above it.
///
/// A bank is a seamless strip as a star layer is a seamless tile: it repeats every `tile` points,
/// so it runs under a window of any width, and two banks whose strips share no factor never
/// line up. Its billows are placed by a seeded generator, so it is the same bank everywhere.
public struct CloudBank: Equatable, Sendable {
    /// One billow: where its centre stands along the strip, how far above the base, and its
    /// radius, all in points.
    public struct Billow: Equatable, Sendable {
        public let x: Double
        public let lift: Double
        public let radius: Double
    }

    public let tile: Int
    public let billows: Int
    public let radius: ClosedRange<Double>
    /// How high the bank's flat base stands above the canvas's lower edge, in points.
    public let base: Double
    public let seed: UInt64
    public let color: String
    public let alpha: Double
    public let crest: String

    public init(
        tile: Int, billows: Int, radius: ClosedRange<Double>, base: Double, seed: UInt64,
        color: String, alpha: Double, crest: String
    ) {
        self.tile = tile
        self.billows = billows
        self.radius = radius
        self.base = base
        self.seed = seed
        self.color = color
        self.alpha = alpha
        self.crest = crest
    }

    /// The billows of one strip, evenly spaced give or take a quarter of the spacing, each
    /// lifted or sunk by up to a fifth of its own radius.
    public var puffs: [Billow] {
        var generator = SceneryGenerator(seed: seed)
        let spacing = Double(tile) / Double(max(billows, 1))
        return (0..<max(billows, 1)).map { index in
            let x = (Double(index) + 0.5 + (generator.unit() - 0.5) * 0.5) * spacing
            let size =
                radius.lowerBound + (radius.upperBound - radius.lowerBound) * generator.unit()
            let lift = (generator.unit() - 0.5) * 0.4 * size
            return Billow(x: x, lift: lift, radius: size)
        }
    }

    /// How high the bank's top stands above the canvas's lower edge `x` points along it.
    public func top(at x: Double, puffs: [Billow]) -> Double {
        let side = Double(tile)
        var highest = base
        for puff in puffs {
            let across = Self.across(x - puff.x, side: side)
            guard across < puff.radius else { continue }
            let height =
                base + puff.lift + (puff.radius * puff.radius - across * across).squareRoot()
            highest = max(highest, height)
        }
        return highest
    }

    /// The highest the bank ever stands.
    public var peak: Double {
        puffs.map { base + $0.lift + $0.radius }.max() ?? base
    }

    /// How far a point, `x` along the strip and `up` above the canvas's lower edge, is from the
    /// bank's edge in points: negative inside.
    func distance(x: Double, up: Double, puffs: [Billow]) -> Double {
        let side = Double(tile)
        var nearest = up - base
        for puff in puffs {
            let across = Self.across(x - puff.x, side: side)
            let rise = up - (base + puff.lift)
            nearest = min(nearest, (across * across + rise * rise).squareRoot() - puff.radius)
        }
        return nearest
    }

    /// One strip as a picture, `scale` pixels to the point, for a client that lays pictures: as
    /// wide as the strip and as tall as the bank stands, its lower edge the canvas's.
    public func picture(scale: Int) -> SceneryBitmap? {
        guard let fill = Contrast.channels(color), let light = Contrast.channels(crest) else {
            return nil
        }
        let factor = Double(max(scale, 1))
        let puffs = puffs
        let width = tile * max(scale, 1)
        let height = Int(((peak + Ridge.crestWidth) * factor).rounded(.up))
        let half = Ridge.crestWidth / 2
        return SceneryShader.paint(width: width, height: height) { column, row in
            let x = (Double(column) + 0.5) / factor
            let up = (Double(height - row) - 0.5) / factor
            let distance = distance(x: x, up: up, puffs: puffs)
            let inside = min(max(0.5 - distance * factor, 0), 1)
            let edge = min(max((half - abs(distance)) * factor + 0.5, 0), 1)
            return SceneryShader.over(
                (light, edge * Ridge.crestAlpha), under: (fill, inside * alpha))
        }
    }

    /// The shortest way across a strip that repeats every `side` points.
    private static func across(_ offset: Double, side: Double) -> Double {
        let wrapped = offset - (offset / side).rounded() * side
        return abs(wrapped)
    }
}
