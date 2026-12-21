import Foundation

/// One instant of a living face, in the 24-unit box the marks are drawn in, y down: the main
/// character, the agent in its corner, the bits that fly around it, and how its tile is lit. A
/// client fills these with its own toolkit and does no motion of its own.
public struct FaceFrame: Sendable, Equatable {
    /// The main character, drawn in `FaceInk.hero` inside the tile.
    public var hero: [FaceShape]
    /// The corner mark, drawn in `FaceInk.corner` on the disc cut out of the tile's upper corner.
    public var corner: [FaceShape]
    /// What flies around the character (thinking dots, sparks, confetti, sweat, z's), in the
    /// hero's box, drawn over it and clipped to the tile.
    public var sparks: [FaceSpark]
    public var tile: FaceTile
    /// The main character's own opacity under the tile's: a sleeper fades a little further.
    public var heroAlpha: Double
    /// The ink the main character is drawn in: an agent's `hero`, Megatron's `steel`.
    public var heroInk: FaceInk = .hero
}

/// A filled outline of a face, and what it does to the layer it is drawn into: ink adds, a cut
/// clears what the ink drew (an eye, a window), and over is drawn after the cuts (what shows
/// through the window).
public struct FaceShape: Sendable, Equatable {
    public enum Role: Sendable, Equatable {
        case ink, cut, over
    }

    public var outline: BrandOutline
    public var role: Role
    public var evenOdd: Bool

    public init(outline: BrandOutline, role: Role, evenOdd: Bool) {
        self.outline = outline
        self.role = role
        self.evenOdd = evenOdd
    }
}

/// A small filled shape in a colour of its own, faded by `alpha`.
public struct FaceSpark: Sendable, Equatable {
    public var outline: BrandOutline
    public var ink: FaceInk
    public var alpha: Double
}

/// How a face's tile is lit: its tint as weights of the palette's colours, how far the tint is
/// mixed into the canvas at the top and at the bottom, its border, the light that sweeps the
/// border while work is in flight, and how far a settled face steps back.
public struct FaceTile: Sendable, Equatable {
    /// Each colour's share of the tint, summing to one.
    public var tint: [FaceInk: Double]
    /// How much tint is mixed into the canvas at the tile's top and bottom.
    public var top: Double
    public var bottom: Double
    /// The border's opacity in the tint, and its width against a one-point line.
    public var edge: Double
    public var edgeWidth: Double
    /// The sweeping light's strength, `0` for none, and where it stands around the border in
    /// turns from the top, clockwise.
    public var sweep: Double
    public var sweepAt: Double
    /// The whole face's opacity: a settled face steps back.
    public var opacity: Double

    /// The border's width for a tile `side` points across.
    public func edgeLine(side: Double) -> Double { max(1, side / 70) * edgeWidth }

    /// The sweeping light as short runs along the border of a tile `side` across with corners of
    /// `radius`, inset by `inset`: a bright head at `sweepAt` and a tail fading out behind it, each
    /// run with its own opacity. Empty while nothing sweeps.
    public func comet(side: Double, radius: Double, inset: Double, runs: Int = 24) -> [FaceGlint] {
        guard sweep > 0.01, runs > 0 else { return [] }
        let border = FaceBorder(side: side - 2 * inset, radius: max(0, radius - inset), origin: inset)
        let head = sweepAt - floor(sweepAt), from = head - 0.3, to = head + 0.03
        var glints: [FaceGlint] = []
        glints.reserveCapacity(runs)
        var last = border.point(from)
        for index in 1...runs {
            let u = from + (to - from) * Double(index) / Double(runs)
            let middle = u - (to - from) / Double(runs) / 2
            let alpha = middle <= head ? sweep * (middle - from) / 0.3 : sweep * (1 - (middle - head) / 0.03)
            let next = border.point(u)
            if alpha > 0.005 { glints.append(FaceGlint(x0: last.x, y0: last.y, x1: next.x, y1: next.y, alpha: alpha)) }
            last = next
        }
        return glints
    }
}

/// One short run of the sweeping light, from one point to the next on the border, in the tile's
/// own points.
public struct FaceGlint: Sendable, Equatable {
    public var x0: Double, y0: Double, x1: Double, y1: Double
    public var alpha: Double
}

/// A rounded square walked by the share of its length, from the middle of its top edge clockwise.
struct FaceBorder: Sendable {
    let side: Double
    let radius: Double
    let origin: Double

    private var straight: Double { max(0, side - 2 * radius) }
    private var arc: Double { .pi / 2 * radius }
    private var length: Double { 4 * straight + 4 * arc }

    func point(_ share: Double) -> (x: Double, y: Double) {
        guard length > 0 else { return (origin, origin) }
        var along = (share - floor(share)) * length
        let half = straight / 2
        let corners: [(cx: Double, cy: Double, start: Double)] = [
            (side - radius, radius, -.pi / 2), (side - radius, side - radius, 0),
            (radius, side - radius, .pi / 2), (radius, radius, .pi),
        ]
        let edges: [(x: Double, y: Double, dx: Double, dy: Double)] = [
            (side / 2, 0, 1, 0), (side, radius, 0, 1), (side - radius, side, -1, 0), (0, side - radius, 0, -1),
        ]
        for quarter in 0..<4 {
            let run = quarter == 0 ? half : straight
            let edge = edges[quarter]
            if along <= run { return (origin + edge.x + edge.dx * along, origin + edge.y + edge.dy * along) }
            along -= run
            if radius > 0, along <= arc {
                let corner = corners[quarter]
                let angle = corner.start + along / radius
                return (origin + corner.cx + radius * cos(angle), origin + corner.cy + radius * sin(angle))
            }
            along -= arc
        }
        along = min(along, half)
        return (origin + radius + along, origin)
    }
}

/// An affine map of the plane, y down, so a positive turn is clockwise on screen.
struct FaceAffine: Sendable, Equatable {
    var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0

    static let identity = FaceAffine()

    func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        (a * x + c * y + tx, b * x + d * y + ty)
    }

    /// This map, then `other`.
    func then(_ other: FaceAffine) -> FaceAffine {
        FaceAffine(
            a: other.a * a + other.c * b, b: other.b * a + other.d * b,
            c: other.a * c + other.c * d, d: other.b * c + other.d * d,
            tx: other.a * tx + other.c * ty + other.tx, ty: other.b * tx + other.d * ty + other.ty)
    }

    static func move(_ x: Double, _ y: Double) -> FaceAffine { FaceAffine(tx: x, ty: y) }

    static func turn(_ angle: Double, about x: Double = 0, _ y: Double = 0) -> FaceAffine {
        let cosine = Foundation.cos(angle), sine = Foundation.sin(angle)
        return move(-x, -y).then(FaceAffine(a: cosine, b: sine, c: -sine, d: cosine)).then(move(x, y))
    }

    static func scale(_ sx: Double, _ sy: Double, about x: Double = 0, _ y: Double = 0) -> FaceAffine {
        move(-x, -y).then(FaceAffine(a: sx, d: sy)).then(move(x, y))
    }
}

/// Lays a face's shapes down under a current map, the way a drawing context would, so a rig is
/// written as parts placed and turned rather than as points worked out by hand.
struct FacePen {
    var shapes: [FaceShape] = []
    var map = FaceAffine.identity
    private var kept: [FaceAffine] = []

    mutating func save() { kept.append(map) }
    mutating func restore() { map = kept.popLast() ?? .identity }
    mutating func apply(_ step: FaceAffine) { map = step.then(map) }

    mutating func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ role: FaceShape.Role = .ink) {
        polygon([(x, y), (x + w, y), (x + w, y + h), (x, y + h)], role)
    }

    mutating func polygon(_ points: [(Double, Double)], _ role: FaceShape.Role = .ink) {
        guard let first = points.first else { return }
        var steps: [BrandOutline.Step] = []
        steps.reserveCapacity(points.count + 1)
        let start = map.apply(first.0, first.1)
        steps.append(.move(x: start.x, y: start.y))
        for point in points.dropFirst() {
            let p = map.apply(point.0, point.1)
            steps.append(.line(x: p.x, y: p.y))
        }
        steps.append(.close)
        shapes.append(FaceShape(outline: BrandOutline(steps: steps), role: role, evenOdd: false))
    }

    mutating func roundRect(
        _ x: Double, _ y: Double, _ w: Double, _ h: Double, radius: Double, _ role: FaceShape.Role = .ink
    ) {
        let r = max(0, min(radius, w / 2, h / 2))
        guard r > 0.001 else { return rect(x, y, w, h, role) }
        let k = r * 0.5523
        var steps: [BrandOutline.Step] = []
        func at(_ px: Double, _ py: Double) -> (x: Double, y: Double) { map.apply(px, py) }
        func line(_ px: Double, _ py: Double) {
            let p = at(px, py)
            steps.append(.line(x: p.x, y: p.y))
        }
        func curve(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ px: Double, _ py: Double) {
            let a = at(x1, y1), b = at(x2, y2), p = at(px, py)
            steps.append(.curve(x1: a.x, y1: a.y, x2: b.x, y2: b.y, x: p.x, y: p.y))
        }
        let start = at(x + r, y)
        steps.append(.move(x: start.x, y: start.y))
        line(x + w - r, y)
        curve(x + w - r + k, y, x + w, y + r - k, x + w, y + r)
        line(x + w, y + h - r)
        curve(x + w, y + h - r + k, x + w - r + k, y + h, x + w - r, y + h)
        line(x + r, y + h)
        curve(x + r - k, y + h, x, y + h - r + k, x, y + h - r)
        line(x, y + r)
        curve(x, y + r - k, x + r - k, y, x + r, y)
        steps.append(.close)
        shapes.append(FaceShape(outline: BrandOutline(steps: steps), role: role, evenOdd: false))
    }

    /// An open line `width` thick through `points`, its corners mitred and its ends cut square at
    /// the end points, as one outline.
    mutating func stroke(_ points: [(Double, Double)], width: Double, _ role: FaceShape.Role = .ink) {
        polygon(FacePen.ribbon(points, width: width), role)
    }

    static func ribbon(_ points: [(Double, Double)], width: Double) -> [(Double, Double)] {
        guard points.count > 1 else { return [] }
        let half = width / 2
        var left: [(Double, Double)] = []
        var right: [(Double, Double)] = []
        func normal(_ a: (Double, Double), _ b: (Double, Double)) -> (Double, Double) {
            let dx = b.0 - a.0, dy = b.1 - a.1
            let length = max(1e-9, (dx * dx + dy * dy).squareRoot())
            return (-dy / length, dx / length)
        }
        for index in points.indices {
            let p = points[index]
            let n: (Double, Double)
            var reach = half
            if index == 0 {
                n = normal(p, points[1])
            } else if index == points.count - 1 {
                n = normal(points[index - 1], p)
            } else {
                let n1 = normal(points[index - 1], p), n2 = normal(p, points[index + 1])
                let sx = n1.0 + n2.0, sy = n1.1 + n2.1
                let length = max(1e-9, (sx * sx + sy * sy).squareRoot())
                n = (sx / length, sy / length)
                let cosine = max(0.25, n.0 * n1.0 + n.1 * n1.1)
                reach = half / cosine
            }
            left.append((p.0 + n.0 * reach, p.1 + n.1 * reach))
            right.append((p.0 - n.0 * reach, p.1 - n.1 * reach))
        }
        return left + right.reversed()
    }

    /// `outline` laid under the current map, each point first moved by `warp`.
    mutating func outline(
        _ steps: [BrandOutline.Step], warp: ((Double, Double) -> (Double, Double))? = nil,
        _ role: FaceShape.Role = .ink, evenOdd: Bool = true
    ) {
        shapes.append(
            FaceShape(outline: BrandOutline(steps: FacePen.place(steps, map: map, warp: warp)), role: role, evenOdd: evenOdd))
    }

    static func place(
        _ steps: [BrandOutline.Step], map: FaceAffine, warp: ((Double, Double) -> (Double, Double))?
    ) -> [BrandOutline.Step] {
        func at(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            guard let warp else { return map.apply(x, y) }
            let w = warp(x, y)
            return map.apply(w.0, w.1)
        }
        return steps.map { step in
            switch step {
            case .move(let x, let y):
                let p = at(x, y)
                return .move(x: p.x, y: p.y)
            case .line(let x, let y):
                let p = at(x, y)
                return .line(x: p.x, y: p.y)
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                let a = at(x1, y1), b = at(x2, y2), p = at(x, y)
                return .curve(x1: a.x, y1: a.y, x2: b.x, y2: b.y, x: p.x, y: p.y)
            case .close:
                return .close
            }
        }
    }
}
