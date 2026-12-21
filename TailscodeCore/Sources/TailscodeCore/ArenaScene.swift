import Foundation

/// A run of points in `ArenaScene.points`, one closed outline.
public struct ArenaContour: Sendable, Equatable {
    /// The first point's index, counting pairs.
    public var start: Int32
    public var count: Int32
}

/// Outlines filled together under one rule, which either add to the shape they belong to or cut a
/// hole in what is there so far (an eye, a window).
public struct ArenaLayer: Sendable, Equatable {
    public enum Rule: Sendable, Equatable { case nonZero, evenOdd }
    public enum Operation: Sendable, Equatable { case add, cut }

    public var contourStart: Int32
    public var contourCount: Int32
    public var rule: Rule
    public var operation: Operation
}

/// One shape in one colour: its layers, in order, make one coverage, which is then filled once, so a
/// shape fades as one piece and its own overlaps never darken.
public struct ArenaFill: Sendable, Equatable {
    public var layerStart: Int32
    public var layerCount: Int32
    /// Straight, not premultiplied.
    public var red: Float, green: Float, blue: Float, alpha: Float
    /// The pixels the shape can reach.
    public var minX: Float, minY: Float, maxX: Float, maxY: Float

    /// Whether the shape is one layer that adds, which a renderer fills in a single step.
    public var isSimple: Bool { layerCount == 1 }
}

/// A round light, dot or ring, drawn as one quad by the GPU.
public struct ArenaSprite: Sendable, Equatable {
    public enum Kind: UInt8, Sendable { case glow = 0, dot = 1, ring = 2 }

    public var x: Float, y: Float
    public var radius: Float
    /// A ring's width; nothing for the others.
    public var width: Float
    public var red: Float, green: Float, blue: Float, alpha: Float
    public var kind: Kind
}

/// Words to draw, in pixels.
public struct ArenaText: Sendable, Equatable {
    public var text: String
    public var x: Float, y: Float
    public var size: Float
    public var red: Float, green: Float, blue: Float, alpha: Float
    public var heavy: Bool
    public var tilt: Float
}

/// The order things are drawn in: a shape, or a run of sprites.
public enum ArenaItem: Sendable, Equatable {
    case fill(ArenaFill)
    case sprites(start: Int32, count: Int32)
}

/// The colours the backdrop is lit with.
public struct ArenaBackdrop: Sendable, Equatable {
    public var top: WallInk
    public var bottom: WallInk
    /// The spotlights' colour, the wall's mood.
    public var light: WallInk
    /// How hard the spotlights burn, `0...1`: brighter while something waits on the person.
    public var heat: Double
}

/// One arena frame as a GPU draws it: flattened outlines in pixels, the stencil layers that make
/// each shape, round sprites, and words, in draw order. Built from an `ArenaFrame` by the same code
/// on every client and reused frame to frame, so a steady frame allocates nothing new.
public struct ArenaScene: Sendable {
    /// x, y pairs, in pixels of the drawable, y down.
    public private(set) var points: [Float] = []
    public private(set) var contours: [ArenaContour] = []
    public private(set) var layers: [ArenaLayer] = []
    public private(set) var items: [ArenaItem] = []
    public private(set) var sprites: [ArenaSprite] = []
    public private(set) var texts: [ArenaText] = []
    public private(set) var backdrop = ArenaBackdrop(top: .black, bottom: .black, light: .white, heat: 0)
    public private(set) var pixelWidth = 1.0
    public private(set) var pixelHeight = 1.0
    /// Pixels a point.
    public private(set) var scale = 1.0

    /// How far a flattened curve may stray from the true one, in pixels.
    static let tolerance = 0.2

    private var bounds = (minX: Float.infinity, minY: Float.infinity, maxX: -Float.infinity, maxY: -Float.infinity)
    private var layerOpen: (start: Int32, rule: ArenaLayer.Rule, operation: ArenaLayer.Operation)?
    private var fillStart: Int32 = 0

    public init() {}

    /// Lays out `frame` for a drawable `scale` pixels a point, faces in `palette`'s inks and the
    /// rest in `wall`'s.
    public mutating func build(_ frame: ArenaFrame, palette: Palette, wall: WallPalette, scale: Double) {
        points.removeAll(keepingCapacity: true)
        contours.removeAll(keepingCapacity: true)
        layers.removeAll(keepingCapacity: true)
        items.removeAll(keepingCapacity: true)
        sprites.removeAll(keepingCapacity: true)
        texts.removeAll(keepingCapacity: true)
        self.scale = scale
        pixelWidth = frame.stage.width * scale
        pixelHeight = frame.stage.height * scale
        let waiting = frame.roster.contains(where: \.needsYou)
        backdrop = ArenaBackdrop(
            top: wall.deep, bottom: wall.ground, light: waiting ? wall.needs : wall.working,
            heat: waiting ? 0.8 : (frame.fighters.isEmpty ? 0.2 : 0.5))
        let shift = ArenaAffine(a: scale, b: 0, c: 0, d: scale, tx: frame.shakeX * scale, ty: frame.shakeY * scale)
        for paint in frame.ground { add(paint, through: shift) }
        for paint in frame.behind { add(paint, through: shift) }
        for fighter in frame.fighters.sorted(by: { $0.y < $1.y }) {
            for minion in fighter.minions {
                face(minion.face, crest: fighter.crest?.wearing(.plain), feetX: minion.x, feetY: minion.y,
                    size: minion.size, facing: minion.facing, scaleX: 1, scaleY: 1, tilt: 0, alpha: minion.alpha,
                    palette: palette, through: shift)
            }
            face(fighter.face, crest: fighter.crest, feetX: fighter.x, feetY: fighter.y, size: fighter.size,
                facing: fighter.facing, scaleX: fighter.scaleX, scaleY: fighter.scaleY, tilt: fighter.tilt,
                alpha: fighter.alpha, palette: palette, through: shift)
        }
        for paint in frame.front { add(paint, through: shift) }
        for line in frame.callouts where line.alpha > 0.004 {
            let at = shift.apply(line.x, line.y)
            texts.append(ArenaText(
                text: line.text, x: Float(at.x), y: Float(at.y), size: Float(line.size * scale),
                red: Float(line.ink.red), green: Float(line.ink.green), blue: Float(line.ink.blue),
                alpha: Float(line.alpha), heavy: line.weight == .slam, tilt: Float(line.tilt)))
        }
    }

    /// One of the arena's own paints: a shape filled or traced, or a sprite.
    private mutating func add(_ paint: ArenaPaint, through map: ArenaAffine) {
        let ink = paint.ink
        switch paint.shape {
        case .fill(let outline):
            beginFill()
            openLayer(.nonZero, .add)
            polygon(outline, through: map)
            closeLayer()
            endFill(ink, alpha: paint.alpha)
        case .stroke(let line, let width):
            beginFill()
            openLayer(.nonZero, .add)
            stroke(line, width: width * scale, through: map)
            closeLayer()
            endFill(ink, alpha: paint.alpha)
        case .bloom(let x, let y, let radius):
            sprite(.glow, x: x, y: y, radius: radius, width: 0, ink: ink, alpha: paint.alpha, through: map)
        case .dot(let x, let y, let size):
            sprite(.dot, x: x, y: y, radius: size / 2, width: 0, ink: ink, alpha: paint.alpha, through: map)
        case .ring(let x, let y, let radius, let width):
            sprite(.ring, x: x, y: y, radius: radius, width: width, ink: ink, alpha: paint.alpha, through: map)
        }
    }

    mutating func sprite(
        _ kind: ArenaSprite.Kind, x: Double, y: Double, radius: Double, width: Double, ink: WallInk, alpha: Double,
        through map: ArenaAffine
    ) {
        guard alpha > 0.004, radius > 0 else { return }
        let at = map.apply(x, y)
        let unit = map.unit
        sprites.append(ArenaSprite(
            x: Float(at.x), y: Float(at.y), radius: Float(radius * unit), width: Float(width * unit),
            red: Float(ink.red), green: Float(ink.green), blue: Float(ink.blue), alpha: Float(min(1, alpha)),
            kind: kind))
        if case .sprites(let start, let count)? = items.last, start + count == Int32(sprites.count - 1) {
            items[items.count - 1] = .sprites(start: start, count: count + 1)
        } else {
            items.append(.sprites(start: Int32(sprites.count - 1), count: 1))
        }
    }

    mutating func text(_ text: String, x: Double, y: Double, size: Double, ink: WallInk, alpha: Double) {
        texts.append(ArenaText(
            text: text, x: Float(x), y: Float(y), size: Float(size), red: Float(ink.red), green: Float(ink.green),
            blue: Float(ink.blue), alpha: Float(alpha), heavy: true, tilt: 0))
    }

    mutating func beginFill() {
        fillStart = Int32(layers.count)
        bounds = (.infinity, .infinity, -.infinity, -.infinity)
    }

    mutating func openLayer(_ rule: ArenaLayer.Rule, _ operation: ArenaLayer.Operation) {
        layerOpen = (Int32(contours.count), rule, operation)
    }

    mutating func closeLayer() {
        guard let open = layerOpen else { return }
        layerOpen = nil
        let count = Int32(contours.count) - open.start
        guard count > 0 else { return }
        layers.append(ArenaLayer(contourStart: open.start, contourCount: count, rule: open.rule, operation: open.operation))
    }

    mutating func endFill(_ ink: WallInk, alpha: Double) {
        let count = Int32(layers.count) - fillStart
        guard count > 0, alpha > 0.004, bounds.maxX > bounds.minX, bounds.maxY > bounds.minY,
            layers[Int(fillStart)].operation == .add
        else {
            discard(from: fillStart)
            return
        }
        items.append(.fill(ArenaFill(
            layerStart: fillStart, layerCount: count, red: Float(ink.red), green: Float(ink.green),
            blue: Float(ink.blue), alpha: Float(min(1, alpha)), minX: bounds.minX - 1, minY: bounds.minY - 1,
            maxX: bounds.maxX + 1, maxY: bounds.maxY + 1)))
    }

    /// Drops layers made for a shape that will not be drawn, and the outlines and points under them.
    private mutating func discard(from layer: Int32) {
        guard Int(layer) < layers.count else { return }
        let contour = Int(layers[Int(layer)].contourStart)
        if contour < contours.count { points.removeSubrange(Int(contours[contour].start) * 2..<points.count) }
        contours.removeSubrange(min(contour, contours.count)..<contours.count)
        layers.removeSubrange(Int(layer)..<layers.count)
    }

    mutating func polygon(_ outline: [ArenaPoint], through map: ArenaAffine) {
        guard outline.count >= 3 else { return }
        let start = Int32(points.count / 2)
        for point in outline { push(map.apply(point.x, point.y)) }
        contours.append(ArenaContour(start: start, count: Int32(outline.count)))
    }

    /// A line `width` pixels wide as one quad a segment, each pushed out half a width at both ends
    /// so the corners between them close.
    mutating func stroke(_ line: [ArenaPoint], width: Double, through map: ArenaAffine) {
        guard line.count >= 2, width > 0 else { return }
        let half = width / 2
        var previous = map.apply(line[0].x, line[0].y)
        for point in line.dropFirst() {
            let next = map.apply(point.x, point.y)
            segment(previous, next, half: half)
            previous = next
        }
    }

    mutating func segment(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double), half: Double) {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 0.01 else { return }
        let ux = dx / length * half, uy = dy / length * half
        let nx = -uy, ny = ux
        let start = Int32(points.count / 2)
        push((a.x - ux + nx, a.y - uy + ny))
        push((b.x + ux + nx, b.y + uy + ny))
        push((b.x + ux - nx, b.y + uy - ny))
        push((a.x - ux - nx, a.y - uy - ny))
        contours.append(ArenaContour(start: start, count: 4))
    }

    /// A face outline's steps, curves flattened to within `tolerance`, as closed contours.
    mutating func outline(_ outline: BrandOutline, through map: ArenaAffine) {
        var start = Int32(points.count / 2)
        var pen = (x: 0.0, y: 0.0)
        var first = (x: 0.0, y: 0.0)
        func close(_ scene: inout ArenaScene) {
            let count = Int32(scene.points.count / 2) - start
            if count >= 3 {
                scene.contours.append(ArenaContour(start: start, count: count))
            } else if count > 0 {
                scene.points.removeSubrange(Int(start) * 2..<scene.points.count)
            }
            start = Int32(scene.points.count / 2)
        }
        for step in outline.steps {
            switch step {
            case .move(let x, let y):
                close(&self)
                pen = map.apply(x, y)
                first = pen
                push(pen)
            case .line(let x, let y):
                pen = map.apply(x, y)
                push(pen)
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                let c1 = map.apply(x1, y1), c2 = map.apply(x2, y2), end = map.apply(x, y)
                let ddx = max(abs(pen.x - 2 * c1.x + c2.x), abs(c1.x - 2 * c2.x + end.x))
                let ddy = max(abs(pen.y - 2 * c1.y + c2.y), abs(c1.y - 2 * c2.y + end.y))
                let n = max(1, min(24, Int(ceil(sqrt(hypot(ddx, ddy) * 0.75 / ArenaScene.tolerance)))))
                for i in 1...n {
                    let t = Double(i) / Double(n), m = 1 - t
                    let a = m * m * m, b = 3 * m * m * t, c = 3 * m * t * t, d = t * t * t
                    push((
                        a * pen.x + b * c1.x + c * c2.x + d * end.x,
                        a * pen.y + b * c1.y + c * c2.y + d * end.y))
                }
                pen = end
            case .close:
                pen = first
                close(&self)
            }
        }
        close(&self)
    }

    /// An outline traced `width` pixels wide instead of filled.
    mutating func traced(_ outline: BrandOutline, width: Double, through map: ArenaAffine) {
        let before = contours.count
        let mark = points.count
        self.outline(outline, through: map)
        let made = contours[before...].map { ($0.start, $0.count) }
        contours.removeSubrange(before...)
        let flat = Array(points[mark...])
        points.removeSubrange(mark...)
        let half = width / 2
        for (start, count) in made {
            let base = (Int(start) * 2) - mark
            var previous = (x: Double(flat[base]), y: Double(flat[base + 1]))
            for i in 1...Int(count) {
                let j = base + (i % Int(count)) * 2
                let next = (x: Double(flat[j]), y: Double(flat[j + 1]))
                segment(previous, next, half: half)
                previous = next
            }
        }
    }

    private mutating func push(_ p: (x: Double, y: Double)) {
        let x = Float(p.x), y = Float(p.y)
        points.append(x)
        points.append(y)
        if x < bounds.minX { bounds.minX = x }
        if x > bounds.maxX { bounds.maxX = x }
        if y < bounds.minY { bounds.minY = y }
        if y > bounds.maxY { bounds.maxY = y }
    }
}

/// An affine map from points (or a face's 24-unit box) to pixels.
struct ArenaAffine: Sendable {
    var a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double

    func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        (a * x + c * y + tx, b * x + d * y + ty)
    }

    /// How long a unit becomes, for radii.
    var unit: Double { sqrt(abs(a * d - b * c)) }
}
