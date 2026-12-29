import Foundation

/// The beads, stars, drops and marks that fly round a sculpted head, each cut into slices from its middle and drawn with
/// a soft rim of its own: they go on the sheet the character stands on, and the one that has to be filled by counting,
/// with four samples a pixel, is left alone.
struct ColosseumMotes {
    /// The slices, in pixels of the sheet until they are scaled to it.
    private(set) var quads: [ColosseumQuad] = []
    /// The rim of the outline that is being cut, once round.
    private var rim: [SIMD2<Float>] = []
    /// How far each point of it is from its middle.
    private var far: [Float] = []

    /// How a program tells a slice and a bead from a part of somebody.
    private static let slice: Float = 2, bead: Float = 3
    /// How many straight pieces a curve is cut into for each pixel it is long, and at most.
    private static let pieces: Float = 0.7, most = 12

    mutating func clear() { quads.removeAll(keepingCapacity: true) }

    /// Cuts `outline` up, or takes nothing of it and says so where its rim cannot all be seen from its middle.
    mutating func take(_ outline: BrandOutline, map: ColosseumOutliner.Map, color: SIMD3<Float>, alpha: Float, on size: SIMD2<Float>) -> Bool {
        guard alpha > 0.004 else { return true }
        guard walk(outline, map: map), rim.count > 2 else { return false }
        let middle = Self.middle(of: rim), ink = SIMD4(color.x, color.y, color.z, min(1, alpha))
        var reach: Float = 0, near = Float.infinity
        far.removeAll(keepingCapacity: true)
        for point in rim {
            let long = Self.length(point - middle)
            far.append(long)
            reach = max(reach, long)
            near = min(near, long)
        }
        guard near > 0.01 else { return false }
        if rim.count > 8, reach - near < reach * 0.04 { return round(middle, (reach + near) / 2, ink, on: size) }
        var turns: SIMD2<Int> = .zero
        for index in rim.indices {
            let turn = Self.cross(rim[index] - middle, rim[(index + 1) % rim.count] - middle)
            if turn > 0 { turns.x += 1 }
            if turn < 0 { turns.y += 1 }
        }
        guard min(turns.x, turns.y) == 0 else { return false }
        for index in rim.indices {
            let next = (index + 1) % rim.count
            let a = middle + (rim[index] - middle) * (1 + 0.5 / far[index]), b = middle + (rim[next] - middle) * (1 + 0.5 / far[next])
            let deep = abs(Self.cross(a - middle, b - middle)) / max(0.01, Self.length(b - a))
            put(middle, middle, a, b, ink, SIMD4(Self.slice, deep, 0, 0), on: size)
        }
        return true
    }

    /// Lays a round one, whose middle and reach are in the units of whom it flies round.
    mutating func take(_ bead: SIMD3<Double>, map: ColosseumOutliner.Map, color: SIMD3<Float>, alpha: Float, on size: SIMD2<Float>) -> Bool {
        guard alpha > 0.004 else { return true }
        return round(map.apply(bead.x, bead.y), Float(bead.z * map.sx), SIMD4(color.x, color.y, color.z, min(1, alpha)), on: size)
    }

    private mutating func round(_ middle: SIMD2<Float>, _ radius: Float, _ ink: SIMD4<Float>, on size: SIMD2<Float>) -> Bool {
        let reach = radius + 1
        put(middle - reach, middle + SIMD2(reach, -reach), middle + SIMD2(-reach, reach), middle + reach, ink, SIMD4(Self.bead, reach, radius + 0.5, 0), on: size)
        return true
    }

    private mutating func put(
        _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>, _ ink: SIMD4<Float>, _ kind: SIMD4<Float>, on size: SIMD2<Float>
    ) {
        let a = a / size, b = b / size, c = c / size, d = d / size
        quads.append(ColosseumQuad(rect: SIMD4(0, 0, 1, 1), m: SIMD4(a.x, a.y, b.x, b.y), color: ink, a: SIMD4(c.x, c.y, d.x, d.y), b: kind))
    }

    /// Goes once round `outline`, with its curves in straight pieces; false where it is more than one contour.
    private mutating func walk(_ outline: BrandOutline, map: ColosseumOutliner.Map) -> Bool {
        rim.removeAll(keepingCapacity: true)
        var hasClosed = false
        for step in outline.steps {
            switch step {
            case .move(let x, let y):
                guard rim.isEmpty else { return false }
                rim.append(map.apply(x, y))
            case .line(let x, let y): go(to: map.apply(x, y))
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                guard let a = rim.last else { return false }
                let b = map.apply(x1, y1), c = map.apply(x2, y2), d = map.apply(x, y)
                let long = Self.length(b - a) + Self.length(c - b) + Self.length(d - c)
                let count = max(2, min(Self.most, Int((long * Self.pieces).rounded(.up))))
                for n in 1...count {
                    let t = Float(n) / Float(count), s = 1 - t, near = a * (s * s * s) + b * (3 * s * s * t)
                    go(to: near + c * (3 * s * t * t) + d * (t * t * t))
                }
            case .close:
                guard !hasClosed else { return false }
                hasClosed = true
            }
        }
        if let first = rim.first, let last = rim.last, rim.count > 1, Self.length(last - first) < 0.01 { rim.removeLast() }
        return true
    }

    private mutating func go(to point: SIMD2<Float>) {
        if let last = rim.last, Self.length(point - last) < 0.01 { return }
        rim.append(point)
    }

    private static func middle(of rim: [SIMD2<Float>]) -> SIMD2<Float> {
        var sum = SIMD2<Float>()
        for point in rim { sum += point }
        return sum / Float(rim.count)
    }

    private static func length(_ v: SIMD2<Float>) -> Float { (v * v).sum().squareRoot() }
    private static func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
}
