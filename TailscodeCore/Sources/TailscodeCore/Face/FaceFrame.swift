import Foundation

/// One instant of a living face, in the 24-unit box the marks are drawn in, y down: the main
/// character, the agent in its corner, the bits that fly around it, and the aura its effort gives
/// off. A client fills these with its own toolkit and does no motion of its own.
public struct FaceFrame: Sendable, Equatable {
    /// The main character, drawn in `FaceInk.hero` over its aura.
    public var hero: [FaceShape]
    /// The corner mark, drawn in `FaceInk.corner` in the disc cut out of the face's upper corner.
    public var corner: [FaceShape]
    /// What flies around the character (thinking dots, sparks, confetti, sweat, z's), in the
    /// hero's box, drawn over it.
    public var sparks: [FaceSpark]
    /// How the main character stands as a sculpture, and the one in its corner; nil for Ironwit and for nobody.
    /// `SculptStudio` draws them where they are large enough to be seen, instead of the flat shapes.
    public var sculpt: SculptPose?
    public var cornerSculpt: SculptPose?
    /// The power the agent gives off at its chat's effort, behind and over the character.
    public var aura: FaceAura
    /// The whole face's opacity: a settled face steps back.
    public var opacity: Double
    /// The main character's own opacity under the face's: a sleeper fades a little further.
    public var heroAlpha: Double
    /// The ink the main character is drawn in: an agent's `hero`, Ironwit's `iron`.
    public var heroInk: FaceInk = .hero
    /// A transformation's light round the character while one plays, drawn with the character on
    /// every frame rather than with the aura: its glows and what stands behind before the
    /// character, the rest over it.
    public var burst: FaceAura = .none
    /// The light the character's whole silhouette is lit with over its own inks, eyes and windows
    /// too, while a transformation strobes it and on the blow.
    public var flash: FaceFlash?
    /// Whether a transformation is playing, for a client that draws it at the display's own rate
    /// and widens what it paints the character on to the aura's reach meanwhile.
    public var evolving = false

    /// How often a face is worth drawing while it transforms: a shaking and a strobe this quick
    /// stutter at the tempo the rest of the app moves at.
    public static let evolutionFrameRate = 60.0
}

extension FaceFrame {
    /// Whether the character, its corner and what flies round it look the way they do in `other` to
    /// an eye that cannot tell a point moved less than `units` of the 24-unit box: a face that only
    /// breathes moves a fraction of a pixel a frame, and painting it again shows nothing new. The
    /// aura is not asked about, since it says itself when it changes; a transformation never looks
    /// the same.
    public func looksLike(_ other: FaceFrame, within units: Double) -> Bool {
        guard !evolving, !other.evolving, heroInk == other.heroInk, FaceFrame.near(opacity, other.opacity),
            FaceFrame.near(heroAlpha, other.heroAlpha), hero.count == other.hero.count,
            corner.count == other.corner.count, sparks.count == other.sparks.count, FaceFrame.turnsLike(sculpt, other.sculpt, within: units),
            FaceFrame.turnsLike(cornerSculpt, other.cornerSculpt, within: units)
        else { return false }
        return zip(hero, other.hero).allSatisfy { $0.looksLike($1, within: units) }
            && zip(corner, other.corner).allSatisfy { $0.looksLike($1, within: units) }
            && zip(sparks, other.sparks).allSatisfy {
                $0.ink == $1.ink && FaceFrame.near($0.alpha, $1.alpha) && $0.isNear($1, within: units)
            }
    }

    /// Whether two sculptures look the same way and burn alike, which their outlines do not say.
    private static func turnsLike(_ a: SculptPose?, _ b: SculptPose?, within units: Double) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return a.turnsLike(b, within: units)
    }

    /// Two strengths of the same ink nobody can tell apart.
    private static func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.02 }
}

extension FaceShape {
    fileprivate func looksLike(_ other: FaceShape, within units: Double) -> Bool {
        role == other.role && evenOdd == other.evenOdd && outline.isNear(other.outline, within: units)
    }
}

/// A colour a whole silhouette is lit with, at `alpha`.
public struct FaceFlash: Sendable, Equatable {
    public var color: FaceRGB
    public var alpha: Double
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
    /// Where the middle of a round one is and how far it reaches, in place of its outline, for whoever draws it from that.
    var round: SIMD3<Double>?

    fileprivate func isNear(_ other: FaceSpark, within units: Double) -> Bool {
        guard let round, let theirs = other.round else { return round == nil && other.round == nil && outline.isNear(other.outline, within: units) }
        return abs(round.x - theirs.x) < units && abs(round.y - theirs.y) < units && abs(round.z - theirs.z) < units
    }
}

/// An aura at one instant, in the hero's 24-unit box: the glow it throws, its layers of flame
/// behind the character, outermost first, and the lightning, embers or glitter over it. Its
/// colours are its own in every theme, filled with the winding rule.
public struct FaceAura: Sendable, Equatable {
    public var glows: [FaceGlow]
    public var behind: [FaceLight]
    public var front: [FaceLight]
    /// Which drawing this is. An aura is drawn the way an animator draws one, a dozen drawings a
    /// second at work and fewer the calmer the pose however often the character moves, so a client
    /// that paints it on a layer of its own paints again only when this changes. No aura is
    /// drawing `0`.
    public var drawing = 0

    public static let none = FaceAura(glows: [], behind: [], front: [])

    public var isEmpty: Bool { glows.isEmpty && behind.isEmpty && front.isEmpty }

    static func + (lhs: FaceAura, rhs: FaceAura) -> FaceAura {
        FaceAura(glows: lhs.glows + rhs.glows, behind: lhs.behind + rhs.behind, front: lhs.front + rhs.front)
    }
}

/// An outline in a colour of the aura's own, faded by `alpha`: filled, or for a `line` above
/// zero, traced that many units wide.
public struct FaceLight: Sendable, Equatable {
    public var outline: BrandOutline
    public var color: FaceRGB
    public var alpha: Double
    public var line: Double = 0
    /// The circle its outline is, when it is one: a renderer with a circle of its own draws that in
    /// place of a path, which it would have to paint into a picture as wide as the circle first.
    public var circle: Circle?

    public struct Circle: Sendable, Equatable {
        public let x: Double, y: Double, radius: Double
    }
}

/// A soft round light, `alpha` at its middle and gone at `radius`.
public struct FaceGlow: Sendable, Equatable {
    public var x: Double, y: Double, radius: Double
    public var color: FaceRGB
    public var alpha: Double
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
        let a = map.apply(x, y), b = map.apply(x + w, y), c = map.apply(x + w, y + h), d = map.apply(x, y + h)
        let steps: [BrandOutline.Step] = [
            .move(x: a.x, y: a.y), .line(x: b.x, y: b.y), .line(x: c.x, y: c.y), .line(x: d.x, y: d.y), .close,
        ]
        shapes.append(FaceShape(outline: BrandOutline(steps: steps), role: role, evenOdd: false))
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
        steps.reserveCapacity(10)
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
