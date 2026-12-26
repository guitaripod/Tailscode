import Foundation

/// Where one tile of a shelf is, and how much of it shows.
public struct StudioTile: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var side: Double
    public var alpha: Double
    /// It was in sight in the row, so it goes over the ones that come up around it.
    public var leads: Bool

    public init(x: Double, y: Double, side: Double, alpha: Double = 1, leads: Bool = false) {
        self.x = x
        self.y = y
        self.side = side
        self.alpha = alpha
        self.leads = leads
    }
}

/// How a shelf's square tiles are laid out in a width: one row that scrolls sideways, or columns that
/// scroll down. All of it is arithmetic on a tile's number, so a shelf of a thousand costs what one of ten
/// does.
public struct StudioTiles: Sendable, Equatable {
    public enum Form: Sendable, Equatable {
        case row(side: Double)
        case columns(Int)
    }

    public var form: Form
    public var width: Double
    public var gap: Double
    public var margin: Double
    public var top: Double
    public var bottom: Double

    public init(
        _ form: Form, width: Double, gap: Double, margin: Double, top: Double = 1, bottom: Double = 1
    ) {
        self.form = form
        self.width = width
        self.gap = gap
        self.margin = margin
        self.top = top
        self.bottom = bottom
    }

    public var isRow: Bool {
        if case .row = form { return true }
        return false
    }

    /// Whole points in columns, so that no tile's edge is drawn soft.
    public var side: Double {
        switch form {
        case .row(let side): return side
        case .columns(let count):
            let across = Double(max(count, 1))
            return max(1, ((width - 2 * margin - gap * (across - 1)) / across).rounded(.down))
        }
    }

    private var pitch: Double { side + gap }

    public func tile(_ index: Int) -> StudioTile {
        switch form {
        case .row: return StudioTile(x: margin + Double(index) * pitch, y: top, side: side)
        case .columns(let count):
            let across = max(count, 1)
            return StudioTile(
                x: margin + Double(index % across) * pitch, y: top + Double(index / across) * pitch, side: side)
        }
    }

    /// How far `count` tiles go the way this scrolls.
    public func length(of count: Int) -> Double {
        switch form {
        case .row: return 2 * margin + Double(max(count, 1)) * pitch - gap
        case .columns(let columns):
            let across = max(columns, 1)
            let rows = (max(count, 1) + across - 1) / across
            return top + Double(rows) * pitch - gap + bottom
        }
    }

    /// The tiles with any of themselves in the `length` that begins at `offset`.
    public func indexes(from offset: Double, length: Double, count: Int) -> Range<Int> {
        guard count > 0, length > 0 else { return 0..<0 }
        let lead = isRow ? margin : top
        let first = Int(((offset - lead + gap) / pitch).rounded(.down))
        let last = Int(((offset + length - lead) / pitch).rounded(.up))
        let across: Int
        if case .columns(let columns) = form { across = max(columns, 1) } else { across = 1 }
        let lower = min(max(first, 0) * across, count)
        return lower..<min(max(last * across, lower), count)
    }

    /// The offset nearest to the one asked for that leaves no room past an end.
    public func clamped(_ offset: Double, room: Double, count: Int) -> Double {
        min(max(offset, 0), max(0, length(of: count) - room))
    }

    /// The offset that has a tile's middle at `spot` of the room, as near as the ends allow.
    public func offset(holding index: Int, at spot: Double, room: Double, count: Int) -> Double {
        let tile = tile(index)
        return clamped((isRow ? tile.x : tile.y) + tile.side / 2 - spot, room: room, count: count)
    }
}

/// A shelf on its way from one layout to another, each scrolled to where it begins and ends, seen from the
/// screen: where every tile is when it is `progress` of the way.
///
/// Between two sets of columns every tile walks to its new place. Between the row and the gallery only the
/// ones the row had in sight do: they are what the finger took hold of. The rest stand where the gallery has
/// them and come up as it opens, because a hundred tiles flying in from the side is a flock, not a drawer.
public struct StudioTileBlend: Sendable, Equatable {
    public struct Pose: Sendable, Equatable {
        public var tiles: StudioTiles
        public var offset: Double
        /// How much of its length is in sight.
        public var room: Double

        public init(_ tiles: StudioTiles, offset: Double, room: Double) {
            self.tiles = tiles
            self.offset = offset
            self.room = room
        }

        func indexes(of count: Int) -> Range<Int> { tiles.indexes(from: offset, length: room, count: count) }

        func seen(_ index: Int) -> StudioTile {
            var tile = tiles.tile(index)
            if tiles.isRow { tile.x -= offset } else { tile.y -= offset }
            return tile
        }
    }

    public var from: Pose
    public var to: Pose
    public var progress: Double

    public init(from: Pose, to: Pose, progress: Double) {
        self.from = from
        self.to = to
        self.progress = progress
    }

    private var isOpening: Bool { from.tiles.isRow != to.tiles.isRow }

    /// Every tile that is in sight at either end, in order.
    public func indexes(of count: Int) -> [Int] {
        let (first, last) = (from.indexes(of: count), to.indexes(of: count))
        guard !first.isEmpty else { return Array(last) }
        guard !last.isEmpty else { return Array(first) }
        if first.overlaps(last) {
            return Array(min(first.lowerBound, last.lowerBound)..<max(first.upperBound, last.upperBound))
        }
        return first.lowerBound < last.lowerBound ? Array(first) + Array(last) : Array(last) + Array(first)
    }

    public func tile(_ index: Int, of count: Int) -> StudioTile {
        let (start, end) = (from.seen(index), to.seen(index))
        guard isOpening else { return Self.between(start, end, progress) }
        let row = from.tiles.isRow ? from : to
        guard row.indexes(of: count).contains(index) else {
            return arriving(from.tiles.isRow ? end : start, shown: from.tiles.isRow ? progress : 1 - progress)
        }
        var tile = Self.between(start, end, progress)
        tile.leads = true
        return tile
    }

    /// A tile the row did not show, in its own place in the gallery and not quite there yet.
    private func arriving(_ tile: StudioTile, shown: Double) -> StudioTile {
        let share = Self.eased((shown - 0.08) / 0.5)
        let side = tile.side * (0.86 + 0.14 * share)
        return StudioTile(
            x: tile.x + (tile.side - side) / 2, y: tile.y + (tile.side - side) / 2, side: side, alpha: share)
    }

    private static func between(_ start: StudioTile, _ end: StudioTile, _ share: Double) -> StudioTile {
        StudioTile(
            x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share,
            side: start.side + (end.side - start.side) * share)
    }

    private static func eased(_ share: Double) -> Double {
        let held = min(max(share, 0), 1)
        return held * held * (3 - 2 * held)
    }
}

/// How many tiles stand side by side in the gallery: what the width asks for, and what two fingers made
/// of it. The choice is kept as so many more or fewer than the width asks for, so it means the same on a
/// phone and on a tablet and through a turn of either.
public enum StudioDensity {
    public static let range = 3...10

    public static func usual(in width: Double) -> Int { hold(Int((width / 96).rounded(.down))) }

    public static func columns(in width: Double, choice: Int) -> Int { hold(usual(in: width) + choice) }

    /// The choice that makes it `columns` in this width.
    public static func choice(of columns: Int, in width: Double) -> Int { hold(columns) - usual(in: width) }

    private static func hold(_ columns: Int) -> Int { min(max(columns, range.lowerBound), range.upperBound) }

    /// What two fingers `scale` apart from where they began ask of `columns`: the count they are going to,
    /// and how much of the way. Spreading them makes tiles larger, so there are fewer. At either end of the
    /// range there is nowhere to go.
    public static func pinch(_ scale: Double, from columns: Int) -> (columns: Int, progress: Double)? {
        guard scale > 0, scale != 1 else { return nil }
        let next = scale > 1 ? columns - 1 : columns + 1
        guard range.contains(next) else { return nil }
        return (next, min(max(log(scale) / log(Double(columns) / Double(next)), 0), 1))
    }
}
