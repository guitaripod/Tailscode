import Foundation

/// Turns outlines into triangles that fill them when they are counted by the way they turn: a fan from the first point
/// of every contour, or along a line a strip as wide as it is, all of it turned one way, so that it never undoes itself
/// where it crosses.
struct FaceTracer {
    /// How many points the last outline took, and the box round them.
    private(set) var count = 0
    private(set) var low = SIMD2<Float>()
    private(set) var high = SIMD2<Float>()
    private var run: [SIMD2<Float>] = []

    /// How sharply a line has to turn for the gap outside its corner to be filled, as the sine of the angle.
    private static let sharp: Float = 0.2

    mutating func trace(_ outline: BrandOutline, line: Float, map: ColosseumOutliner.Map, into points: inout [SIMD2<Float>]) {
        let start = points.count
        low = SIMD2(repeating: .infinity)
        high = SIMD2(repeating: -.infinity)
        run.removeAll(keepingCapacity: true)
        for step in outline.steps {
            switch step {
            case .move(let x, let y):
                finish(line, isClosed: false, into: &points)
                run.append(map.apply(x, y))
            case .line(let x, let y): run.append(map.apply(x, y))
            case .curve(let x1, let y1, let x2, let y2, let x, let y): curve(map.apply(x1, y1), map.apply(x2, y2), map.apply(x, y))
            case .close: finish(line, isClosed: true, into: &points)
            }
        }
        finish(line, isClosed: false, into: &points)
        count = points.count - start
    }

    private mutating func curve(_ b: SIMD2<Float>, _ c: SIMD2<Float>, _ d: SIMD2<Float>) {
        guard let a = run.last else { return run.append(d) }
        let pieces = ColosseumOutliner.pieces(a, b, c, d)
        for index in 1...pieces {
            let t = Float(index) / Float(pieces), s = 1 - t, near = a * (s * s * s) + b * (3 * s * s * t)
            run.append(near + c * (3 * s * t * t) + d * (t * t * t))
        }
    }

    /// Fills or strokes the contour that is under way.
    private mutating func finish(_ line: Float, isClosed: Bool, into points: inout [SIMD2<Float>]) {
        defer { run.removeAll(keepingCapacity: true) }
        guard run.count > 1 else { return }
        let half = max(0, line / 2)
        for point in run {
            low = SIMD2(min(low.x, point.x), min(low.y, point.y))
            high = SIMD2(max(high.x, point.x), max(high.y, point.y))
        }
        if half > 0 {
            low -= half
            high += half
            stroke(half, isClosed: isClosed, into: &points)
        } else if run.count > 2 {
            for index in 2..<run.count {
                points.append(run[0])
                points.append(run[index - 1])
                points.append(run[index])
            }
        }
    }

    private func stroke(_ half: Float, isClosed: Bool, into points: inout [SIMD2<Float>]) {
        var before: SIMD2<Float>?, first: SIMD2<Float>?
        let last = isClosed ? run.count : run.count - 1
        for index in 0..<last {
            let a = run[index], b = run[(index + 1) % run.count], way = b - a, long = (way * way).sum().squareRoot()
            guard long > 0.001 else { continue }
            let side = SIMD2(-way.y, way.x) * (half / long)
            points.append(a - side)
            points.append(b - side)
            points.append(a + side)
            points.append(a + side)
            points.append(b - side)
            points.append(b + side)
            if let before { bevel(at: a, before, side, half, into: &points) }
            before = side
            if first == nil { first = side }
        }
        if isClosed, let before, let first { bevel(at: run[0], before, first, half, into: &points) }
    }

    /// Fills the gap a turn leaves outside the corner at `point`.
    private func bevel(at point: SIMD2<Float>, _ one: SIMD2<Float>, _ other: SIMD2<Float>, _ half: Float, into points: inout [SIMD2<Float>]) {
        let turn = one.x * other.y - one.y * other.x
        guard abs(turn) > Self.sharp * half * half || (one * other).sum() < 0 else { return }
        points.append(point)
        points.append(turn > 0 ? point - one : point + other)
        points.append(turn > 0 ? point - other : point + one)
    }
}
