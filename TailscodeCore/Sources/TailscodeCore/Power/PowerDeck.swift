import Foundation

/// The row of levels that stands on a phone's or a tablet's keyboard as though it had come with it: a
/// key for every level the model takes, cold to hot, and the agent standing on the one its next message
/// goes out at. Only the words and which key is lit are here; where the keys stand is
/// `PowerDeckLayout`'s and the light under them the style's (`PowerBacklight`).
public struct PowerDeck: Sendable, Equatable {
    public struct Key: Sendable, Equatable, Identifiable {
        /// The level as the model spells it, which is what is asked for.
        public let level: String
        /// What the key says.
        public let word: String
        public let tier: PowerTier
        /// What a screen reader says of it after its level: the form's name and what the level means.
        public let meaning: String

        public var id: String { level }
    }

    public let keys: [Key]
    /// The key the agent stands on, or nil while nobody has said and the server decides.
    public let lit: Int?

    /// The most keys a row holds before a word no longer fits on one.
    static let most = 8

    /// The deck for a model that takes `options`, standing at `effort`, or at the power while the words in
    /// the box have `summoned` it, since that is what the message goes out at. Nil where there is nothing to
    /// choose between or too much to stand in one row.
    public static func read(options: [String], effort: String?, summoned: Bool = false) -> PowerDeck? {
        let levels = ModelDial.ascending(options: options)
        guard (2...most).contains(levels.count) else { return nil }
        let worn = ModelEffort.surviving(effort, options: options)
        let chosen = worn.flatMap { worn in levels.firstIndex { EffortVocabulary.same($0, worn) } }
        return PowerDeck(
            keys: levels.map { level in
                Key(level: level, word: word(level), tier: PowerTier.read(effort: level), meaning: ModelDial.caption(level))
            }, lit: summoned ? levels.firstIndex(where: ModelDial.isPower) ?? chosen : chosen)
    }

    /// The deck of the Power page's stage, standing at `tier`.
    public static func stage(at tier: PowerTier) -> PowerDeck? {
        read(
            options: PowerBoard.levels.map(\.effort), effort: PowerBoard.levels.first { $0.tier == tier }?.effort)
    }

    /// A level cut to what a key has room for: the power, the one long word there is, by its first half.
    private static func word(_ level: String) -> String { ModelDial.isPower(level) ? "ultra" : level }

    /// How long a finger rests on a key before the level is taken under it, with the agent still held up. The
    /// key it comes down on waits for longer than a tap lasts, so a tap lands the agent on it from the air, and
    /// one it slides to only until it is plain that the finger is not just passing over.
    public static func rest(isFirst: Bool) -> Double { isFirst ? 0.17 : 0.05 }

    /// The tier the deck stands at.
    public var tier: PowerTier { lit.map { keys[$0].tier } ?? .rest }
}

/// Where the deck's keys stand and what a finger on them means. They stand as the keyboard's own do, by
/// its margins, its gaps and its corners, so the row reads as one more of its rows and not as a bar laid
/// on top of it.
public struct PowerDeckLayout: Sendable, Equatable {
    /// How the keyboard under the deck is built, in points.
    public struct Build: Sendable, Equatable {
        /// The deck's whole height, and its keys', which stand `top` down from its edge.
        public let height: Double
        public let key: Double
        public let top: Double
        /// The room beside the outermost keys, and between two of them.
        public let margin: Double
        public let gap: Double
        /// How round the keyboard's own upper corners are, and its keys'.
        public let corner: Double
        public let keyCorner: Double

        public init(
            height: Double, key: Double, top: Double, margin: Double, gap: Double, corner: Double, keyCorner: Double
        ) {
            self.height = height
            self.key = key
            self.top = top
            self.margin = margin
            self.gap = gap
            self.corner = corner
            self.keyCorner = keyCorner
        }
    }

    public struct Rect: Sendable, Equatable {
        public let x: Double, y: Double, width: Double, height: Double

        public var midX: Double { x + width / 2 }
        public var midY: Double { y + height / 2 }
        public var maxX: Double { x + width }
        public var maxY: Double { y + height }
    }

    public let build: Build
    public let width: Double
    /// Every key, in the order the levels climb, which runs from the right where words do.
    public let keys: [Rect]

    public init(width: Double, count: Int, build: Build, rightToLeft: Bool = false) {
        self.build = build
        self.width = width
        let room = width - 2 * build.margin - build.gap * Double(max(0, count - 1))
        let each = count > 0 ? max(0, room / Double(count)) : 0
        let keys = (0..<max(0, count)).map { index in
            Rect(x: build.margin + Double(index) * (each + build.gap), y: build.top, width: each, height: build.key)
        }
        self.keys = rightToLeft ? keys.reversed() : keys
    }

    /// How round each corner of the key at `index` is, clockwise from its upper left: as the keyboard's
    /// keys are, and concentric with the deck's own where a key stands in one.
    public func corners(_ index: Int) -> (Double, Double, Double, Double) {
        let plain = build.keyCorner, nested = max(plain, build.corner - build.margin), key = keys[index]
        let isFirst = key.x <= build.margin + 0.5, isLast = key.maxX >= width - build.margin - 0.5
        return (isFirst ? nested : plain, isLast ? nested : plain, plain, plain)
    }

    /// The key a finger at `x` is on, the one it `held` kept until the finger is clearly nearer to
    /// another, as on the effort rail.
    public func key(at x: Double, held: Int?) -> Int? {
        guard let first = keys.first, let last = keys.last, first.x > last.x else {
            return EffortRail.target(current: held, centers: keys.map(\.midX), y: x)
        }
        return EffortRail.target(current: held, centers: keys.map { width - $0.midX }, y: width - x)
    }

    /// Whether a finger at `y`, counted down from the deck's top, has left the row far enough to have
    /// chosen nothing.
    public func isLeft(at y: Double) -> Bool {
        EffortRail.cancels(horizontalDistance: max(-y, y - build.height, 0))
    }

    /// How big the balloon over a pressed key is, and how far its foot stands above the key.
    public static let balloon = (width: 140.0, height: 104.0, neck: 13.0)
    /// The least room between a balloon and the end of the keyboard.
    static let edge = 3.0

    /// Where the balloon over the key at `index` stands: over its middle, and in from the keyboard's
    /// end where it would run off it.
    public func balloon(_ index: Int) -> Rect {
        let key = keys[index], size = PowerDeckLayout.balloon
        let wide = min(width - 2 * PowerDeckLayout.edge, max(size.width, key.width + 2 * build.keyCorner))
        let x = min(width - PowerDeckLayout.edge - wide, max(PowerDeckLayout.edge, key.midX - wide / 2))
        return Rect(x: x, y: key.y - size.neck - size.height, width: wide, height: size.height)
    }
}
