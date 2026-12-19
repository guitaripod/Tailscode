import Foundation

/// A company's mark as a line of points around its outline, evenly spaced, about the mark's own
/// centre and inside a circle of radius 1 with `y` down: what a wall draws in motes when a figure
/// is the maker's own mark. Flattening an outline is the costly part, so it is done once per mark,
/// and a count's points once per mark and count.
public struct BrandTrace: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        public let x: Double
        public let y: Double
        /// How far along the whole outline the point stands, `0..<1`.
        public let along: Double
    }

    public let points: [Point]

    /// The points of `mark` about `spacing` apart in figure units, rounded to a multiple of four so
    /// a figure growing by a hair asks for a trace already made, never fewer than `floor` nor more
    /// than `cap`; empty for a mark whose outline holds nothing.
    public static func of(_ mark: BrandMark, spacing: Double, floor: Int = 24, cap: Int = 140) -> BrandTrace {
        let flat = flattened(mark)
        guard flat.length > 0 else { return BrandTrace(points: []) }
        let wanted = Int((flat.length / max(0.01, spacing)).rounded())
        let count = min(cap, max(floor, (wanted + 3) / 4 * 4))
        let key = Key(mark: mark, count: count)
        lock.lock()
        defer { lock.unlock() }
        if let kept = traces[key] { return kept }
        let made = BrandTrace(points: sample(flat.runs, length: flat.length, count: count))
        if traces.count >= 128 { traces.removeAll(keepingCapacity: true) }
        traces[key] = made
        return made
    }

    private struct Key: Hashable {
        let mark: BrandMark
        let count: Int
    }

    /// One closed run of the outline as straight pieces.
    struct Run: Sendable {
        var points: [(x: Double, y: Double)]

        var length: Double {
            zip(points, points.dropFirst()).reduce(0) { sum, pair in
                sum + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
            }
        }
    }

    /// A mark's runs once flattened, with their whole length.
    struct Flat: Sendable {
        let runs: [Run]
        let length: Double
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var traces: [Key: BrandTrace] = [:]
    nonisolated(unsafe) private static var flats: [BrandMark: Flat] = [:]

    /// The outline as straight pieces, centred on the middle of its bounds and scaled so its
    /// farthest point stands at radius 0.98.
    static func flattened(_ mark: BrandMark) -> Flat {
        lock.lock()
        if let kept = flats[mark] {
            lock.unlock()
            return kept
        }
        lock.unlock()
        let made = centred(runs(of: mark.outline))
        lock.lock()
        flats[mark] = made
        lock.unlock()
        return made
    }

    /// Every subpath of `outline` as points, each curve cut into ten straight pieces and each
    /// closed subpath brought back to where it began.
    static func runs(of outline: BrandOutline) -> [Run] {
        var runs: [Run] = []
        var run: [(x: Double, y: Double)] = []
        var start = (x: 0.0, y: 0.0)
        var pen = (x: 0.0, y: 0.0)
        func finish(closing: Bool) {
            if closing, let first = run.first, let last = run.last, first != last { run.append(first) }
            if run.count > 1 { runs.append(Run(points: run)) }
            run = []
        }
        for step in outline.steps {
            switch step {
            case .move(let x, let y):
                finish(closing: false)
                start = (x, y)
                pen = start
                run = [pen]
            case .line(let x, let y):
                if run.isEmpty { run = [pen] }
                pen = (x, y)
                run.append(pen)
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                if run.isEmpty { run = [pen] }
                let from = pen
                for index in 1...10 {
                    let t = Double(index) / 10
                    let u = 1 - t
                    let a = u * u * u
                    let b = 3 * u * u * t
                    let c = 3 * u * t * t
                    let d = t * t * t
                    run.append((a * from.x + b * x1 + c * x2 + d * x, a * from.y + b * y1 + c * y2 + d * y))
                }
                pen = (x, y)
            case .close:
                finish(closing: true)
                pen = start
            }
        }
        finish(closing: false)
        return runs
    }

    private static func centred(_ runs: [Run]) -> Flat {
        let all = runs.flatMap(\.points)
        guard let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(),
            let minY = all.map(\.y).min(), let maxY = all.map(\.y).max()
        else { return Flat(runs: [], length: 0) }
        let cx = (minX + maxX) / 2
        let cy = (minY + maxY) / 2
        let reach = all.map { hypot($0.x - cx, $0.y - cy) }.max() ?? 1
        let scale = 0.98 / max(0.001, reach)
        let made = runs.map { run in Run(points: run.points.map { (($0.x - cx) * scale, ($0.y - cy) * scale) }) }
        return Flat(runs: made, length: made.reduce(0) { $0 + $1.length })
    }

    /// `count` points evenly along every run in turn, so a small run (an eye, a dot) gets its share
    /// by its length and a long one never crowds it out.
    static func sample(_ runs: [Run], length: Double, count: Int) -> [Point] {
        let step = length / Double(count)
        var points: [Point] = []
        points.reserveCapacity(count)
        var walked = 0.0
        var next = step / 2
        for run in runs {
            for (a, b) in zip(run.points, run.points.dropFirst()) {
                let piece = hypot(b.x - a.x, b.y - a.y)
                guard piece > 0 else { continue }
                while next <= walked + piece, points.count < count {
                    let f = (next - walked) / piece
                    points.append(Point(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, along: next / length))
                    next += step
                }
                walked += piece
            }
        }
        return points
    }
}
