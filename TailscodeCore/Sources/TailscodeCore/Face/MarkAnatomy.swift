import Foundation

/// A character taken apart into the runs its outline is drawn as: each run's own steps and bounds, the
/// run it sits inside (an eye in a face, a nose in a snout), and the pieces that stand on their
/// own, so a rig can move a piece and carry what sits in it. Worked out once per mark, all marks at once.
final class MarkAnatomy: Sendable {
    struct Part: Sendable {
        let steps: [BrandOutline.Step]
        let minX: Double, minY: Double, maxX: Double, maxY: Double
        let parent: Int?
        let root: Int
        var cx: Double { (minX + maxX) / 2 }
        var cy: Double { (minY + maxY) / 2 }
        var width: Double { maxX - minX }
        var height: Double { maxY - minY }
    }

    let parts: [Part]
    /// The runs nothing else holds, in the order they are drawn.
    let pieces: [Int]
    /// The runs that are its eyes: the last ones, two of them, one for a character in profile, or none
    /// for one with no face.
    let eyes: Range<Int>
    /// How many steps all of it is drawn in.
    let steps: Int
    let minX: Double, minY: Double, maxX: Double, maxY: Double
    var cx: Double { (minX + maxX) / 2 }
    var cy: Double { (minY + maxY) / 2 }
    /// How far the mark reaches from its middle at each of `rimBins` headings, clockwise from
    /// straight up, its notches filled and eased over its neighbours: the silhouette an aura
    /// burns around, which wraps a body and not each of its legs.
    let rim: [Double]

    static let rimBins = 72

    static func of(_ mark: BrandMark) -> MarkAnatomy { table[mark] ?? MarkAnatomy(BrandOutline(steps: [])) }
    /// Works them all out now, for a thread that has the time before one that has a frame to draw asks for any.
    static func ready() { _ = table.count }

    private static let table: [BrandMark: MarkAnatomy] = Dictionary(
        uniqueKeysWithValues: BrandMark.allCases.map { mark in
            (mark, MarkAnatomy(mark.outline, eyes: BrandMark.faceless.contains(mark) ? 0 : BrandMark.inProfile.contains(mark) ? 1 : 2))
        })

    /// Whether a run clears what holds it, as the even-odd rule fills an outline.
    func isHole(_ index: Int) -> Bool {
        var at = index, depth = 0
        while let up = parts[at].parent, depth < parts.count {
            at = up
            depth += 1
        }
        return !depth.isMultiple(of: 2)
    }

    /// Those of `runs` that move by themselves: a run whose holder is also named goes where that goes.
    func carried(by runs: [Int]) -> [Int] {
        runs.filter { parts.indices.contains($0) && (parts[$0].root == $0 || !runs.contains(parts[$0].root)) }
    }

    init(_ outline: BrandOutline, eyes count: Int = 0) {
        var runs: [[BrandOutline.Step]] = []
        for step in outline.steps {
            if case .move = step { runs.append([]) }
            if runs.isEmpty { runs.append([]) }
            runs[runs.count - 1].append(step)
        }
        let flats = runs.map(MarkAnatomy.flatten)
        let boxes = flats.map { points -> (Double, Double, Double, Double) in
            let xs = points.map(\.0), ys = points.map(\.1)
            return (xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0)
        }
        var parents: [Int?] = Array(repeating: nil, count: runs.count)
        for child in runs.indices {
            let box = boxes[child]
            var best: (index: Int, area: Double)?
            for holder in runs.indices where holder != child {
                let outer = boxes[holder]
                let area = (outer.2 - outer.0) * (outer.3 - outer.1)
                let inner = (box.2 - box.0) * (box.3 - box.1)
                guard area > inner,
                    outer.0 <= box.0 + 0.01, outer.1 <= box.1 + 0.01, outer.2 >= box.2 - 0.01,
                    outer.3 >= box.3 - 0.01,
                    let probe = flats[child].first, MarkAnatomy.contains(flats[holder], probe)
                else { continue }
                if best == nil || area < best!.area { best = (holder, area) }
            }
            parents[child] = best?.index
        }
        func root(_ index: Int) -> Int {
            var at = index
            var hops = 0
            while let up = parents[at], hops < runs.count {
                at = up
                hops += 1
            }
            return at
        }
        parts = runs.indices.map { index in
            let box = boxes[index]
            return Part(
                steps: runs[index], minX: box.0, minY: box.1, maxX: box.2, maxY: box.3, parent: parents[index],
                root: root(index))
        }
        pieces = runs.indices.filter { parents[$0] == nil }
        eyes = max(0, runs.count - count)..<runs.count
        steps = outline.steps.count
        minX = boxes.map(\.0).min() ?? 0
        minY = boxes.map(\.1).min() ?? 0
        maxX = boxes.map(\.2).max() ?? 24
        maxY = boxes.map(\.3).max() ?? 24
        rim = MarkAnatomy.rim(flats, cx: (minX + maxX) / 2, cy: (minY + maxY) / 2)
    }

    /// The silhouette's reach at each heading, walked along every edge of every run so a long
    /// straight side counts as much as a curve, with each heading taking the farthest within a
    /// ninth of a turn and then the mean of its neighbours, so a thin limb widens into the flames
    /// instead of a spike and the gap between two legs is filled.
    private static func rim(_ runs: [[(Double, Double)]], cx: Double, cy: Double) -> [Double] {
        var reach = Array(repeating: 0.0, count: rimBins)
        func note(_ x: Double, _ y: Double) {
            let dx = x - cx, dy = y - cy
            var heading = atan2(dx, -dy)
            if heading < 0 { heading += 2 * .pi }
            let bin = min(rimBins - 1, Int(heading / (2 * .pi) * Double(rimBins)))
            reach[bin] = max(reach[bin], (dx * dx + dy * dy).squareRoot())
        }
        for run in runs where run.count > 1 {
            for index in run.indices {
                let a = run[index], b = run[(index + 1) % run.count]
                let length = ((b.0 - a.0) * (b.0 - a.0) + (b.1 - a.1) * (b.1 - a.1)).squareRoot()
                let steps = max(1, Int(length / 0.2))
                for step in 0..<steps {
                    let t = Double(step) / Double(steps)
                    note(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
                }
            }
        }
        let floor = (reach.max() ?? 0) * 0.35
        let widened = reach.indices.map { bin in
            (-8...8).map { reach[(bin + $0 + rimBins) % rimBins] }.max() ?? 0
        }
        return widened.indices.map { bin in
            max(floor, (-4...4).map { widened[(bin + $0 + rimBins) % rimBins] }.reduce(0, +) / 9)
        }
    }

    static func flatten(_ steps: [BrandOutline.Step]) -> [(Double, Double)] {
        var points: [(Double, Double)] = []
        var pen = (0.0, 0.0)
        for step in steps {
            switch step {
            case .move(let x, let y), .line(let x, let y):
                pen = (x, y)
                points.append(pen)
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                for index in 1...6 {
                    let t = Double(index) / 6, u = 1 - t
                    points.append(
                        (
                            u * u * u * pen.0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t * x,
                            u * u * u * pen.1 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y
                        ))
                }
                pen = (x, y)
            case .close:
                break
            }
        }
        return points
    }

    private static func contains(_ polygon: [(Double, Double)], _ point: (Double, Double)) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.1 > point.1) != (b.1 > point.1),
                point.0 < (b.0 - a.0) * (point.1 - a.1) / (b.1 - a.1) + a.0
            {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}
