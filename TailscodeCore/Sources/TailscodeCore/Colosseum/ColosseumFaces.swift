import Foundation

/// Outlines turned into triangles a GPU can fill by counting them: every shape is counted into the
/// stencil a layer at a time, each layer added to it or cut out of it, and painted once, so a face
/// with its eyes cut out is one piece and its own overlaps never darken.
struct ColosseumOutliner {
    /// A map from an outline's own box to pixels: scaled by `sx`, `sy` and moved.
    struct Map {
        var sx: Double
        var sy: Double
        var x: Double
        var y: Double

        func apply(_ px: Double, _ py: Double) -> SIMD2<Float> { SIMD2(Float(px * sx + x), Float(py * sy + y)) }
    }

    /// What is counted together: outlines that all add or all cut, and that no count of one can undo
    /// in another.
    private struct Run {
        var cuts: Bool
        var evenOdd: Bool
        var first: Int
        var count: Int
        var turn: Turn
        var low: SIMD2<Float>
        var high: SIMD2<Float>
    }

    /// Which way round an outline's triangles go, when they all go one way: laid on one another they
    /// then only ever count up, or only down, and never back to nothing.
    private enum Turn {
        case unknown, left, right, mixed

        func with(_ other: Turn) -> Turn { self == .unknown || self == other ? other : (other == .unknown ? self : .mixed) }
    }

    private(set) var points: [SIMD2<Float>] = []
    private(set) var fills: [ColosseumFill] = []
    /// The first point of the contour that is under way, how the first triangle leaves it, the point before the next
    /// one, and how many there have been.
    private var hub = SIMD2<Float>()
    private var edge = SIMD2<Float>()
    private var last = SIMD2<Float>()
    private var count = 0
    private var contours = 0
    private var turn = Turn.unknown
    /// Whether no two of the triangles traced last can lie on one another.
    private var isFan = true
    private var low = SIMD2<Float>(repeating: .infinity)
    private var high = SIMD2<Float>(repeating: -.infinity)
    private var runs: [Run] = []

    /// How far a flattened curve may stray from the true one, in pixels.
    private static let tolerance: Float = 0.16
    /// The order a shape's layers are laid in: what it is made of, what is cut out of that, and what
    /// shows through the cuts.
    private static let roles: [FaceShape.Role] = [.ink, .cut, .over]

    init(points: [SIMD2<Float>] = [], fills: [ColosseumFill] = []) {
        self.points = points
        self.fills = fills
    }

    mutating func clear() {
        points.removeAll(keepingCapacity: true)
        fills.removeAll(keepingCapacity: true)
    }

    /// Paints one shape made of `layers`, whatever order they come in, with `hole` cut through all of them.
    mutating func paint(_ layers: [FaceShape], hole: FaceShape? = nil, map: Map, color: SIMD3<Float>, alpha: Float) {
        guard alpha > 0.004 else { return }
        guard layers.count > 1 || hole != nil else {
            if let only = layers.first { paint(only.outline, evenOdd: only.evenOdd, map: map, color: color, alpha: alpha) }
            return
        }
        runs.removeAll(keepingCapacity: true)
        for role in Self.roles {
            for layer in layers where layer.role == role { lay(layer, map: map) }
        }
        if let hole { lay(hole, map: map) }
        guard let first = runs.first else { return }
        let box = runs.dropFirst().reduce((low: first.low, high: first.high)) { (simd_min2($0.low, $1.low), simd_max2($0.high, $1.high)) }
        guard box.high.x > box.low.x, box.high.y > box.low.y else { return }
        let cover = points.count
        frame(from: box.low, to: box.high)
        for run in runs {
            fill(run.evenOdd ? .flip : .wind, run.first, run.count)
            fill(run.cuts ? .cut : .add, cover, 6)
        }
        fill(.paintMarked, cover, 6, color: color, alpha: alpha)
    }

    /// Paints one outline alone, without counting it when no two of its triangles can lie on one another.
    mutating func paint(_ outline: BrandOutline, evenOdd: Bool = false, map: Map, color: SIMD3<Float>, alpha: Float) {
        guard alpha > 0.004 else { return }
        let first = points.count
        trace(outline, map: map)
        let count = points.count - first
        guard count > 0, high.x > low.x, high.y > low.y else { return }
        guard contours > 1 || turn == .mixed || !isFan else { return fill(.paint, first, count, color: color, alpha: alpha) }
        let cover = points.count
        frame(from: low, to: high)
        fill(evenOdd ? .flip : .wind, first, count)
        fill(.paintCounted, cover, 6, color: color, alpha: alpha)
    }

    /// Traces a layer and counts it with the last one where that comes to the same.
    private mutating func lay(_ layer: FaceShape, map: Map) {
        let first = points.count
        trace(layer.outline, map: map)
        let count = points.count - first
        guard count > 0 else { return }
        let cuts = layer.role == .cut
        if let last = runs.last, last.cuts == cuts, last.evenOdd == layer.evenOdd {
            let apart = low.x > last.high.x + 1 || high.x < last.low.x - 1 || low.y > last.high.y + 1 || high.y < last.low.y - 1
            let turn = last.turn.with(turn)
            if apart || (!layer.evenOdd && turn != .mixed) {
                runs[runs.count - 1].count += count
                runs[runs.count - 1].turn = turn
                runs[runs.count - 1].low = simd_min2(last.low, low)
                runs[runs.count - 1].high = simd_max2(last.high, high)
                return
            }
        }
        runs.append(Run(cuts: cuts, evenOdd: layer.evenOdd, first: first, count: count, turn: turn, low: low, high: high))
    }

    private mutating func fill(_ step: ColosseumFill.Step, _ start: Int, _ count: Int, color: SIMD3<Float> = SIMD3(), alpha: Float = 0) {
        fills.append(
            ColosseumFill(step: step.rawValue, start: Int32(start), count: Int32(count), color: (color.x, color.y, color.z, min(1, alpha))))
    }

    private mutating func frame(from low: SIMD2<Float>, to high: SIMD2<Float>) {
        let a = low - 1, b = high + 1
        points.append(a)
        points.append(SIMD2(b.x, a.y))
        points.append(SIMD2(a.x, b.y))
        points.append(SIMD2(b.x, a.y))
        points.append(b)
        points.append(SIMD2(a.x, b.y))
    }

    private mutating func trace(_ outline: BrandOutline, map: Map) {
        count = 0
        contours = 0
        turn = .unknown
        isFan = true
        low = SIMD2(repeating: .infinity)
        high = SIMD2(repeating: -.infinity)
        for step in outline.steps {
            switch step {
            case .move(let x, let y):
                close()
                push(map.apply(x, y))
            case .line(let x, let y):
                push(map.apply(x, y))
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                curve(map.apply(x1, y1), map.apply(x2, y2), map.apply(x, y))
            case .close:
                close()
            }
        }
        close()
    }

    /// Goes on to `point`, with a triangle between it, the point before it and the first one.
    private mutating func push(_ point: SIMD2<Float>) {
        low = simd_min2(low, point)
        high = simd_max2(high, point)
        defer {
            last = point
            count += 1
        }
        switch count {
        case 0: hub = point
        case 1: edge = point - hub
        default:
            points.append(hub)
            points.append(last)
            points.append(point)
            let a = last - hub, b = point - hub
            let area = a.x * b.y - a.y * b.x, swing = edge.x * b.y - edge.y * b.x
            if area != 0 { turn = turn.with(area > 0 ? .left : .right) }
            if area * swing < 0 { isFan = false }
        }
    }

    /// How many straight pieces a curve is drawn in.
    static func pieces(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) -> Int {
        let first = a - b * 2 + c, second = b - c * 2 + d
        let bend = max((first * first).sum(), (second * second).sum()).squareRoot()
        return max(1, min(24, Int((bend * 0.75 / tolerance).squareRoot().rounded(.up))))
    }

    private mutating func curve(_ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) {
        guard count > 0 else { return push(d) }
        let a = last, pieces = Self.pieces(a, b, c, d)
        for index in 1...pieces {
            let t = Float(index) / Float(pieces), s = 1 - t
            let near = a * (s * s * s) + b * (3 * s * s * t)
            push(near + c * (3 * s * t * t) + d * (t * t * t))
        }
    }

    private mutating func close() {
        if count >= 3 { contours += 1 }
        count = 0
    }
}

private func simd_min2(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { SIMD2(min(a.x, b.x), min(a.y, b.y)) }
private func simd_max2(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { SIMD2(max(a.x, b.x), max(a.y, b.y)) }

/// Where every face is drawn before it is stood in the world: one texture of cells, a large one for
/// each fighter and small ones for the helpers.
struct ColosseumFaceSheet: Sendable, Equatable {
    /// How much larger than the fighter its cell is, for what flies round its head.
    static let room = 1.44
    /// How much of the fighter's height its character takes.
    static let hero = 0.84
    static let fighters = 6

    var big = 0
    var small = 0
    var width = 1
    var height = 1
    /// How many large cells stand beside one another, and how many rows of them there are.
    private var across = 1
    private var rows = 1

    /// A sheet for `seats` fighters, of an even width and no larger than that takes: one agent's face is drawn larger than
    /// six of them are, and room for six that size is more than the screen itself.
    init(size: Double, scale: Double, seats: Int, helpers: Int) {
        big = max(24, Int((size * Self.room * scale / 2).rounded(.up)) * 2)
        small = max(16, Int((size * ColosseumWar.helperSize * Self.room * scale).rounded(.up)))
        let seats = min(Self.fighters, max(1, seats))
        across = min(3, seats)
        rows = (seats + across - 1) / across
        width = big * across
        let beside = max(1, width / small)
        height = big * rows + small * ((helpers + beside - 1) / beside)
    }

    init() {}

    /// The pixels a fighter's cell takes: x, y, side.
    func cell(_ slot: Int) -> (x: Int, y: Int, side: Int) {
        (slot % across * big, (slot / across) % rows * big, big)
    }

    func helper(_ index: Int) -> (x: Int, y: Int, side: Int) {
        let beside = max(1, width / small)
        return (index % beside * small, big * rows + index / beside * small, small)
    }

    /// The cell as a shader takes it, turned over for one that faces left.
    func region(_ cell: (x: Int, y: Int, side: Int), flipped: Bool) -> SIMD4<Float> {
        let w = Float(width), h = Float(height), side = Float(cell.side)
        let x = Float(cell.x) / w, y = Float(cell.y) / h
        return flipped
            ? SIMD4(x + side / w, y, -side / w, side / h)
            : SIMD4(x, y, side / w, side / h)
    }
}

/// Where every agent's fire is painted before it is stood in the world: a cell for each fighter, with
/// fewer pixels to it than the screen has there, since a flame has no edge that would show it. A fire
/// is the dearest thing there is to paint, and is painted no oftener than the face in it.
struct ColosseumFireSheet: Sendable, Equatable {
    /// How wide and how tall a fire is at most, in its fighter's own size.
    static let wide = 2.1
    static let tall = 2.3
    /// Pixels for each point of a fire, where the screen has as many.
    static let fineness = 1.5

    private(set) var width = 1
    private(set) var height = 1
    private var cell = (width: 1, height: 1)
    private var across = 1

    init() {}

    init(size: Double, scale: Double, seats: Int) {
        let fine = size * min(scale, Self.fineness)
        cell = (max(16, Int((fine * Self.wide).rounded(.up))), max(16, Int((fine * Self.tall).rounded(.up))))
        let seats = min(ColosseumFaceSheet.fighters, max(1, seats))
        across = min(3, seats)
        width = cell.width * across
        height = cell.height * ((seats + across - 1) / across)
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.width == rhs.width && lhs.height == rhs.height && lhs.cell == rhs.cell }

    private func place(_ slot: Int) -> (x: Int, y: Int) { (slot % across * cell.width, slot / across % max(1, height / cell.height) * cell.height) }

    /// A fighter's cell as a shader takes it, half a pixel in from its edges so no fire is lit by the next.
    func region(_ slot: Int) -> SIMD4<Float> {
        let (x, y) = place(slot), w = Float(width), h = Float(height)
        return SIMD4((Float(x) + 0.5) / w, (Float(y) + 0.5) / h, Float(cell.width - 1) / w, Float(cell.height - 1) / h)
    }

    /// The quad that paints a fire over the whole of its cell. Every quad says where it is in the
    /// screen's own pixels, whatever it is drawn on.
    func quad(_ slot: Int, on screen: ColosseumScreen, seed: Double, color: SIMD4<Float>, a: SIMD4<Float>, b: SIMD4<Float>) -> ColosseumQuad {
        let (x, y) = place(slot), across = Float(screen.pixelWidth) / Float(width), down = Float(screen.pixelHeight) / Float(height)
        let wide = Float(cell.width) * across, tall = Float(cell.height) * down
        return ColosseumQuad(
            rect: SIMD4(Float(x) * across + wide / 2, Float(y) * down + tall / 2, wide, tall), m: SIMD4(0, 0, Float(seed), 0), color: color, a: a, b: b)
    }
}

extension ColosseumOutliner {
    /// The inks a face is painted in, from the crest it wears on a dark ground.
    struct Inks: Sendable {
        var crest: AgentCrest?
        var palette: Palette
        private var kept: [FaceInk: SIMD3<Float>] = [:]

        init(crest: AgentCrest?, palette: Palette) {
            self.crest = crest
            self.palette = palette
        }

        mutating func color(_ ink: FaceInk) -> SIMD3<Float> {
            if let color = kept[ink] { return color }
            let made = WallInk(hex: ink.hex(in: palette, crest: crest))
            let color = SIMD3(Float(made.red), Float(made.green), Float(made.blue))
            kept[ink] = color
            return color
        }
    }

    /// A living face in the middle of a cell, standing on its foot: the character with its eyes cut
    /// out, the smaller one at its upper corner in a round cut out of it, then whatever flies round it. Whoever of the two is
    /// sculpted stands in `casting` in place of their outline, with whatever flies round them.
    mutating func face(_ frame: FaceFrame, in cell: (x: Int, y: Int, side: Int), inks: inout Inks, casting: inout ColosseumCasting, from cast: ColosseumCast) {
        let side = Double(cell.side)
        let unit = side / ColosseumFaceSheet.room * ColosseumFaceSheet.hero / 24
        let map = Map(
            sx: unit, sy: unit, x: Double(cell.x) + side / 2 - 12 * unit, y: Double(cell.y) + side / 2 - 12 * unit)
        let alpha = Float(frame.opacity * frame.heroAlpha), stood = casting.add(frame, in: cell, map: map, from: cast)
        if !stood.hero {
            paint(
                frame.hero.isEmpty ? Self.helm : frame.hero, hole: frame.corner.isEmpty ? nil : Corner.hole, map: map, color: inks.color(frame.hero.isEmpty ? .crest : frame.heroInk),
                alpha: alpha)
        }
        if !frame.corner.isEmpty, !stood.corner {
            paint(frame.corner, map: Corner.map(in: map), color: inks.color(.corner), alpha: Float(frame.opacity))
        }
        for spark in frame.sparks where spark.alpha > 0.02 {
            let color = inks.color(spark.ink), alpha = Float(spark.alpha * frame.opacity)
            if stood.hero, casting.add(spark, map: map, color: color, alpha: alpha) { continue }
            paint(spark.outline, map: map, color: color, alpha: alpha)
        }
    }

    /// Where the smaller character stands, in the units of the larger one's box: at the shoulder it
    /// turns away from its rivals, since its weapon is in the other hand.
    enum Corner {
        static let x = 2.4
        static let y = 2.4
        static let round = 6.9
        /// How large it is beside the character it stands by.
        static let share = 0.44

        static let hole: FaceShape? = {
            var pen = FacePen()
            pen.roundRect(x - round, y - round, round * 2, round * 2, radius: round, .cut)
            return pen.shapes.first
        }()

        static func map(in map: Map) -> Map {
            let corner = Map(sx: map.sx * share, sy: map.sy * share, x: 0, y: 0)
            return Map(
                sx: corner.sx, sy: corner.sy, x: map.x + x * map.sx - 12 * corner.sx, y: map.y + y * map.sy - 12 * corner.sy)
        }
    }

    /// A gladiator's helm, for an agent whose maker nobody here can place.
    static let helm: [FaceShape] = {
        var pen = FacePen()
        pen.roundRect(4.5, 4.5, 15, 15.5, radius: 6.5)
        pen.polygon([(9.5, 5.5), (12, 0.8), (14.5, 5.5)])
        pen.roundRect(6.6, 10.2, 10.8, 2.2, radius: 1.1, .cut)
        pen.rect(11.2, 12, 1.6, 7, .cut)
        pen.roundRect(8.2, 10.6, 1.9, 1.4, radius: 0.7, .over)
        pen.roundRect(13.9, 10.6, 1.9, 1.4, radius: 0.7, .over)
        return pen.shapes
    }()

    /// A maker's mark in a square of the sheet of marks, white, for a banner to be dyed through.
    mutating func mark(_ mark: BrandMark, in cell: (x: Int, y: Int, side: Int)) {
        let unit = Double(cell.side) * 0.84 / 24
        let map = Map(
            sx: unit, sy: unit, x: Double(cell.x) + Double(cell.side) * 0.08, y: Double(cell.y) + Double(cell.side) * 0.08)
        paint(mark.outline, evenOdd: true, map: map, color: SIMD3(1, 1, 1), alpha: 1)
    }
}
