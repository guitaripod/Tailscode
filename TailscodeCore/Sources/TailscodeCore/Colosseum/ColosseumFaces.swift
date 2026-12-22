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

    private(set) var points: [SIMD2<Float>] = []
    private(set) var fills: [ColosseumFill] = []
    private var contour: [SIMD2<Float>] = []
    private var low = SIMD2<Float>(repeating: .infinity)
    private var high = SIMD2<Float>(repeating: -.infinity)

    /// How far a flattened curve may stray from the true one, in pixels.
    private static let tolerance: Float = 0.16

    init(points: [SIMD2<Float>] = [], fills: [ColosseumFill] = []) {
        self.points = points
        self.fills = fills
    }

    mutating func clear() {
        points.removeAll(keepingCapacity: true)
        fills.removeAll(keepingCapacity: true)
    }

    /// Paints one shape made of `layers`, each an outline and whether it cuts.
    mutating func paint(_ layers: [FaceShape], map: Map, color: SIMD3<Float>, alpha: Float) {
        guard alpha > 0.004 else { return }
        low = SIMD2(repeating: .infinity)
        high = SIMD2(repeating: -.infinity)
        let simple = layers.count == 1
        var open: [(outline: BrandOutline, evenOdd: Bool, cuts: Bool, first: Int, count: Int)] = []
        for layer in layers {
            let first = points.count
            trace(layer.outline, map: map)
            open.append((layer.outline, layer.evenOdd, layer.role == .cut, first, points.count - first))
        }
        guard high.x > low.x, high.y > low.y else { return }
        let cover = points.count
        box()
        for layer in open where layer.count > 0 {
            fill(layer.evenOdd ? .flip : .wind, layer.first, layer.count)
            if !simple { fill(layer.cuts ? .cut : .add, cover, 6) }
        }
        fill(simple ? .paintCounted : .paintMarked, cover, 6, color: (color.x, color.y, color.z, min(1, alpha)))
    }

    private mutating func fill(_ step: ColosseumFill.Step, _ start: Int, _ count: Int, color: (Float, Float, Float, Float) = (0, 0, 0, 0)) {
        fills.append(ColosseumFill(step: step.rawValue, start: Int32(start), count: Int32(count), color: color))
    }

    private mutating func box() {
        let a = low - 1, b = high + 1
        points += [a, SIMD2(b.x, a.y), SIMD2(a.x, b.y), SIMD2(b.x, a.y), b, SIMD2(a.x, b.y)]
    }

    private mutating func trace(_ outline: BrandOutline, map: Map) {
        contour.removeAll(keepingCapacity: true)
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

    private mutating func push(_ point: SIMD2<Float>) {
        contour.append(point)
        low = simd_min2(low, point)
        high = simd_max2(high, point)
    }

    private mutating func curve(_ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) {
        guard let a = contour.last else { return push(d) }
        let first = a - b * 2 + c, second = b - c * 2 + d
        let bend = max((first * first).sum(), (second * second).sum()).squareRoot()
        let count = max(1, min(24, Int((bend * 0.75 / Self.tolerance).squareRoot().rounded(.up))))
        for index in 1...count {
            let t = Float(index) / Float(count), s = 1 - t
            let near = a * (s * s * s) + b * (3 * s * s * t)
            push(near + c * (3 * s * t * t) + d * (t * t * t))
        }
    }

    private mutating func close() {
        defer { contour.removeAll(keepingCapacity: true) }
        guard contour.count >= 3 else { return }
        for index in 1..<(contour.count - 1) {
            points.append(contour[0])
            points.append(contour[index])
            points.append(contour[index + 1])
        }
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

    init(size: Double, scale: Double, helpers: Int) {
        big = max(24, Int((size * Self.room * scale).rounded(.up)))
        small = max(16, Int((size * ColosseumWar.helperSize * Self.room * scale).rounded(.up)))
        width = big * 3
        let across = max(1, width / small)
        let rows = helpers > 0 ? (helpers + across - 1) / across : 0
        height = big * 2 + small * rows
    }

    init() {}

    /// The pixels a fighter's cell takes: x, y, side.
    func cell(_ slot: Int) -> (x: Int, y: Int, side: Int) {
        (slot % 3 * big, (slot / 3) % 2 * big, big)
    }

    func helper(_ index: Int) -> (x: Int, y: Int, side: Int) {
        let across = max(1, width / small)
        return (index % across * small, big * 2 + index / across * small, small)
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
    /// out, then whatever flies round it.
    mutating func face(_ frame: FaceFrame, in cell: (x: Int, y: Int, side: Int), inks: inout Inks) {
        let side = Double(cell.side)
        let unit = side / ColosseumFaceSheet.room * ColosseumFaceSheet.hero / 24
        let map = Map(
            sx: unit, sy: unit, x: Double(cell.x) + side / 2 - 12 * unit, y: Double(cell.y) + side / 2 - 12 * unit)
        let alpha = Float(frame.opacity * frame.heroAlpha)
        let shapes = frame.hero.isEmpty ? Self.helm : frame.hero
        var ordered = shapes.filter { $0.role == .ink }
        ordered += shapes.filter { $0.role == .cut }
        ordered += shapes.filter { $0.role == .over }
        paint(ordered, map: map, color: inks.color(frame.hero.isEmpty ? .crest : frame.heroInk), alpha: alpha)
        for spark in frame.sparks where spark.alpha > 0.02 {
            paint(
                [FaceShape(outline: spark.outline, role: .ink, evenOdd: false)], map: map, color: inks.color(spark.ink),
                alpha: Float(spark.alpha * frame.opacity))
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
        paint([FaceShape(outline: mark.outline, role: .ink, evenOdd: true)], map: map, color: SIMD3(1, 1, 1), alpha: 1)
    }
}
