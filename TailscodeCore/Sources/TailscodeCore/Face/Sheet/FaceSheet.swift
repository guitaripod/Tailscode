import Foundation

/// Where a face stands in the picture it is drawn into, in that picture's own pixels, and what is cut out of it.
public struct FaceSeat: Sendable, Equatable {
    public struct Round: Sendable, Equatable {
        public var x: Double, y: Double, radius: Double

        public init(x: Double, y: Double, radius: Double) {
            self.x = x
            self.y = y
            self.radius = radius
        }
    }

    /// How large the picture is.
    public var width: Int, height: Int
    /// The face's square in it, and how much of that its character is drawn across.
    public var x: Double, y: Double, side: Double
    public var heroShare: Double
    /// The disc its corner mark stands in, and the others that are cut out of it.
    public var disc: Round?
    public var notches: [Round]

    public init(width: Int, height: Int, x: Double, y: Double, side: Double, heroShare: Double, disc: Round? = nil, notches: [Round] = []) {
        self.width = width
        self.height = height
        self.x = x
        self.y = y
        self.side = side
        self.heroShare = heroShare
        self.disc = disc
        self.notches = notches
    }

    /// How many pixels a unit of the 24-unit box is across: the main character's, and the one's in the corner as a
    /// sculpture and as a flat mark.
    var unit: Double { side * heroShare / 24 }
    static let cornerShare = (sculpt: 0.84, flat: 0.66)

    /// Whether `mark` is large enough here to be drawn as it was sculpted.
    func stands(_ mark: BrandMark, inCorner: Bool) -> Bool {
        SculptStudio.shows(mark, pixels: inCorner ? (disc?.radius ?? 0) * 2 * Self.cornerShare.sculpt : unit * 24)
    }

    var heroMap: ColosseumOutliner.Map {
        ColosseumOutliner.Map(sx: unit, sy: unit, x: x + side / 2 - 12 * unit, y: y + side / 2 - 12 * unit)
    }

    func cornerMap(share: Double) -> ColosseumOutliner.Map? {
        guard let disc else { return nil }
        let unit = disc.radius * 2 * share / 24
        return ColosseumOutliner.Map(sx: unit, sy: unit, x: disc.x - 12 * unit, y: disc.y - 12 * unit)
    }
}

/// One corner of what is painted on the sheet, laid out as `FaceSheetShaders` reads it.
public struct FaceSheetCorner: Sendable, Equatable {
    /// Where on the sheet it is, in pixels, and what of its page or of its round is pinned there.
    public var at: SIMD2<Float>
    public var pin: SIMD2<Float>
    /// Its colour and how much of it there is.
    public var ink: SIMD4<Float>
    /// What it is a corner of (`FaceSheetFrame.Stuff`), and up to three numbers that mean what that says they do.
    public var stuff: SIMD4<Float>
}

/// One step of drawing the sheet.
public struct FaceSheetStep: Sendable, Equatable {
    public enum Kind: Int32, Sendable {
        /// Outlines counted into the stencil by the way they turn, or as odd and even.
        case wind, flip
        /// What was counted added to a shape, or cut out of it.
        case add, cut
        /// The shape painted, as marked or as counted.
        case paintMarked, paintCounted
        /// Painted as it lies: over what is there, taking it away, or behind all of it.
        case lay, clear, under
    }

    public var kind: Kind
    /// The first of the points it counts, or of the indices it paints, and how many.
    public var start: Int
    public var count: Int
    /// The page it is cut from, an index into `FaceSheetFrame.pages`, or none.
    public var page = -1
}

/// A page of a sculpted character as a GPU keeps it: blue first, each colour weighed by how much it covers.
public struct FaceSheetPage: Sendable {
    public struct Key: Hashable, Sendable {
        let mark: BrandMark
        let level: Int
    }

    public let key: Key
    public let width: Int
    public let height: Int
    private let page: CastPage

    init(key: Key, page: CastPage) {
        self.key = key
        self.page = page
        width = page.width
        height = page.height
    }

    /// Lends its rows to `body`, `width * 4` bytes each.
    public func withPixels(_ body: (UnsafeRawPointer) -> Void) { withExtendedLifetime(page) { body(UnsafeRawPointer(page.pixels)) } }
}

/// Every face that changed, laid out on one sheet for a GPU to draw in one go: what to count, what to paint, in which
/// order, and where each of them is then to be cut out.
public struct FaceSheetFrame: Sendable {
    /// What a corner belongs to.
    enum Stuff: Float {
        /// One colour all over.
        case plain = 0
        /// Cut from a page.
        case page
        /// The light in a sculpture, read off a page: how strongly it burns, how much more of it covers, and whether a
        /// lamp throws it.
        case light
        /// A round with a soft rim, as wide as its second number says, pinned in pixels from its middle.
        case round
        /// A glow, full in its middle and gone at its edge.
        case glow
    }

    public struct Cell: Sendable, Equatable {
        /// Which of the faces that were asked about it is.
        public var face: Int
        public var x: Int, y: Int, width: Int, height: Int
    }

    public internal(set) var width = 0
    public internal(set) var height = 0
    public internal(set) var cells: [Cell] = []
    public internal(set) var points: [SIMD2<Float>] = []
    public internal(set) var corners: [FaceSheetCorner] = []
    public internal(set) var indices: [UInt32] = []
    public internal(set) var steps: [FaceSheetStep] = []
    public internal(set) var pages: [FaceSheetPage] = []

    public init() {}

    mutating func clear() {
        width = 0
        height = 0
        cells.removeAll(keepingCapacity: true)
        points.removeAll(keepingCapacity: true)
        corners.removeAll(keepingCapacity: true)
        indices.removeAll(keepingCapacity: true)
        steps.removeAll(keepingCapacity: true)
        pages.removeAll(keepingCapacity: true)
    }
}
