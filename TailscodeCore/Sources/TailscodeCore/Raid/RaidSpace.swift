import Foundation

/// A place or a way in a raid's world: x to the right, y up, z toward the army, one unit to the height of
/// two soldiers.
typealias RaidPlace = SIMD3<Float>

extension SIMD3 where Scalar == Float {
    func dot(_ other: Self) -> Float { x * other.x + y * other.y + z * other.z }

    func cross(_ other: Self) -> Self {
        Self(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)
    }

    var long: Float { dot(self).squareRoot() }

    /// The same way, one unit long; itself when it goes nowhere.
    var way: Self {
        let long = long
        return long > 0.000_01 ? self / long : self
    }

    static func mix(_ a: Self, _ b: Self, _ k: Float) -> Self { a + (b - a) * k }
}

/// A turn in space.
struct RaidTurn: Sendable, Equatable {
    /// x, y, z and then w.
    var four: SIMD4<Float>

    static let none = RaidTurn(four: SIMD4(0, 0, 0, 1))

    init(four: SIMD4<Float>) { self.four = four }

    /// By `angle` round an axis that is one unit long.
    init(_ axis: RaidPlace, _ angle: Float) {
        four = SIMD4(axis * sin(angle / 2), cos(angle / 2))
    }

    /// First round z, then x, then y: a lean to the side, a nod and a look about, as a joint is told.
    init(x: Float, y: Float, z: Float) {
        self = RaidTurn(RaidPlace(0, 1, 0), y) * RaidTurn(RaidPlace(1, 0, 0), x) * RaidTurn(RaidPlace(0, 0, 1), z)
    }

    /// The other one first, then this.
    static func * (a: RaidTurn, b: RaidTurn) -> RaidTurn {
        let p = RaidPlace(a.four.x, a.four.y, a.four.z), q = RaidPlace(b.four.x, b.four.y, b.four.z)
        let v = q * a.four.w + p * b.four.w + p.cross(q)
        return RaidTurn(four: SIMD4(v, a.four.w * b.four.w - p.dot(q)))
    }

    func apply(_ v: RaidPlace) -> RaidPlace {
        let q = RaidPlace(four.x, four.y, four.z), t = q.cross(v) * 2
        return v + t * four.w + q.cross(t)
    }

    /// Between two turns the short way round.
    static func mix(_ a: RaidTurn, _ b: RaidTurn, _ k: Float) -> RaidTurn {
        let same = (a.four * b.four).sum() >= 0
        let v = a.four + ((same ? b.four : -b.four) - a.four) * k
        let long = (v * v).sum().squareRoot()
        return RaidTurn(four: long > 0.000_01 ? v / long : b.four)
    }
}

/// A turn, a size and a place at once: what a bone does to everything that hangs on it, by rows.
struct RaidFrame: Sendable, Equatable {
    var x: SIMD4<Float>
    var y: SIMD4<Float>
    var z: SIMD4<Float>

    static let none = RaidFrame(x: SIMD4(1, 0, 0, 0), y: SIMD4(0, 1, 0, 0), z: SIMD4(0, 0, 1, 0))

    init(x: SIMD4<Float>, y: SIMD4<Float>, z: SIMD4<Float>) {
        self.x = x
        self.y = y
        self.z = z
    }

    init(_ turn: RaidTurn, scale: RaidPlace = RaidPlace(1, 1, 1), at place: RaidPlace) {
        let a = turn.apply(RaidPlace(scale.x, 0, 0)), b = turn.apply(RaidPlace(0, scale.y, 0)), c = turn.apply(RaidPlace(0, 0, scale.z))
        x = SIMD4(a.x, b.x, c.x, place.x)
        y = SIMD4(a.y, b.y, c.y, place.y)
        z = SIMD4(a.z, b.z, c.z, place.z)
    }

    /// The other one first, then this.
    static func * (a: RaidFrame, b: RaidFrame) -> RaidFrame {
        func row(_ r: SIMD4<Float>) -> SIMD4<Float> { b.x * r.x + b.y * r.y + b.z * r.z + SIMD4(0, 0, 0, r.w) }
        return RaidFrame(x: row(a.x), y: row(a.y), z: row(a.z))
    }

    func apply(_ p: RaidPlace) -> RaidPlace {
        let whole = SIMD4(p, 1)
        return RaidPlace((x * whole).sum(), (y * whole).sum(), (z * whole).sum())
    }

    var place: RaidPlace { RaidPlace(x.w, y.w, z.w) }
}

/// Where a raid is seen from. The eye always looks level and the picture is shifted up or down instead of
/// tilted, so what stands straight is seen straight however tall the screen is.
struct RaidCamera: Sendable, Equatable {
    var eye = RaidPlace(0, 3.3, 13.3)
    /// How far it is turned from looking into the bowl, to its left.
    var yaw: Float = 0 {
        didSet {
            let s = sin(yaw), c = cos(yaw)
            forward = RaidPlace(-s, 0, -c)
            right = RaidPlace(c, 0, -s)
        }
    }
    /// The way it looks, and the way to its right.
    private(set) var forward = RaidPlace(0, 0, -1)
    private(set) var right = RaidPlace(1, 0, 0)
    /// Pixels to a unit at one unit away.
    var focal: Float = 1000
    /// Where what is as high as the eye and right ahead of it is seen, in pixels.
    var center = SIMD2<Float>(0, 0)
    var size = SIMD2<Float>(1, 1)

    static let near: Float = 0.5
    private static let far: Float = 60

    /// A place as it is seen: across and down in pixels, and how many of them a unit is there.
    func sees(_ at: RaidPlace) -> (x: Float, y: Float, unit: Float) {
        let to = at - eye
        let deep = max(Self.near, to.dot(forward)), unit = focal / deep
        return (center.x + to.dot(right) * unit, center.y - to.y * unit, unit)
    }

    func depth(_ at: RaidPlace) -> Float { (at - eye).dot(forward) }

    /// The place on the ground that is seen at a pixel; nil for one above the horizon.
    func ground(_ x: Float, _ y: Float) -> RaidPlace? {
        guard y > center.y + 1 else { return nil }
        let deep = eye.y * focal / (y - center.y)
        return eye + forward * deep + right * ((x - center.x) / focal * deep) - RaidPlace(0, eye.y, 0)
    }

    func apply(to uniforms: inout ColosseumUniforms) {
        let r = right, f = forward, up = RaidPlace(0, 1, 0)
        func row(_ v: RaidPlace) -> SIMD4<Float> { SIMD4(v, -v.dot(eye)) }
        let across = row(r), deep = row(f), high = row(up)
        let a = Self.far / (Self.far - Self.near)
        uniforms.eye = SIMD4(eye, 0)
        uniforms.view = (
            across * (2 * focal / size.x) + deep * (2 * center.x / size.x - 1), high * (2 * focal / size.y) + deep * (1 - 2 * center.y / size.y),
            deep * a + SIMD4(0, 0, 0, -a * Self.near), deep
        )
        uniforms.ray = (
            SIMD4(f - r * (center.x / focal) + up * (center.y / focal), focal), SIMD4(r / focal, 0), SIMD4(up * (-1 / focal), 0)
        )
    }
}
