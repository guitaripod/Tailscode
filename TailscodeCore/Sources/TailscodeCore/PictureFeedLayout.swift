import Foundation

/// Where the feed's tiles stand: even squares across the whole width, as many as keep each one wide
/// enough to tell two versions of one screen apart.
///
/// A feed is hundreds of pictures long, so a client builds the tiles near what is on screen and no
/// others, which is why this answers for a stretch of the page as well as for one tile.
public struct PictureFeedLayout: Sendable, Equatable {
    public static let gap = 6.0
    public static let radius = 8.0
    /// The narrowest a tile gets on a desk, and on a phone.
    public static let desk = 168.0
    public static let phone = 108.0
    /// How far past the edges of what is on screen tiles are built, in tiles.
    public static let reach = 1.5

    public let columns: Int
    public let side: Double
    public let count: Int

    public init(count: Int, width: Double, minimum: Double = desk) {
        self.count = max(0, count)
        columns = max(1, Int((width + Self.gap) / (minimum + Self.gap)))
        side = max(1, ((width - Double(columns - 1) * Self.gap) / Double(columns)).rounded(.down))
    }

    init(count: Int, columns: Int, side: Double) {
        self.count = max(0, count)
        self.columns = max(1, columns)
        self.side = side
    }

    public var width: Double { Double(columns) * (side + Self.gap) - Self.gap }

    public var rows: Int { (count + columns - 1) / columns }
    public var height: Double { rows == 0 ? 0 : Double(rows) * (side + Self.gap) - Self.gap }

    public func origin(of index: Int) -> (x: Double, y: Double) {
        (Double(index % columns) * (side + Self.gap), Double(index / columns) * (side + Self.gap))
    }

    /// The tiles that stand between two heights of the grid.
    public func tiles(from top: Double, to bottom: Double) -> Range<Int> {
        guard count > 0, bottom > 0, top < height else { return 0..<0 }
        let step = side + Self.gap
        let first = max(0, Int(top / step)) * columns
        let last = min(count, (Int(bottom / step) + 1) * columns)
        return first < last ? first..<last : 0..<0
    }
}

/// How the stretches of a feed share the width: an agent that looks at one picture between two
/// sentences makes a feed of single tiles, and a stretch to a row leaves a desk's window empty. Where
/// there is room for it, short stretches stand side by side, still read left to right and down, every
/// tile of the feed one size.
public struct PictureFeedFlow: Sendable, Equatable {
    /// Between two stretches of one row, wide enough that the tiles of one are not read into the next.
    public static let gutter = 24.0
    /// The fewest columns a stretch takes, so what the agent said has room to be read.
    static let least = 2
    /// Below this many columns each stretch has the width to itself.
    static let shared = 4

    public struct Block: Sendable, Equatable {
        public let section: Int
        public let layout: PictureFeedLayout
        public let width: Double
    }

    public let rows: [[Block]]

    /// `counts` are the pictures of each stretch, in the order they are read.
    public init(counts: [Int], width: Double, minimum: Double = PictureFeedLayout.desk) {
        let whole = PictureFeedLayout(count: 0, width: width, minimum: minimum)
        let sharing = whole.columns >= Self.shared
        var rows: [[Block]] = []
        var used = Double.infinity
        for (section, count) in counts.enumerated() {
            let tiles = sharing ? min(whole.columns, max(count, 1)) : whole.columns
            let layout = PictureFeedLayout(count: count, columns: tiles, side: whole.side)
            let room = sharing ? max(tiles, Self.least) : tiles
            let wide = PictureFeedLayout(count: 0, columns: room, side: whole.side).width
            if used + Self.gutter + wide <= width {
                rows[rows.count - 1].append(Block(section: section, layout: layout, width: wide))
                used += Self.gutter + wide
            } else {
                rows.append([Block(section: section, layout: layout, width: wide)])
                used = wide
            }
        }
        self.rows = rows
    }
}
