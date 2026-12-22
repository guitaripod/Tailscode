import Foundation

/// A place in the Colosseum, in points, y down.
public struct ColosseumPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    func offset(_ dx: Double, _ dy: Double) -> ColosseumPoint { ColosseumPoint(x: x + dx, y: y + dy) }

    func distance(to other: ColosseumPoint) -> Double { hypot(other.x - x, other.y - y) }

    static func mix(_ a: ColosseumPoint, _ b: ColosseumPoint, _ k: Double) -> ColosseumPoint {
        ColosseumPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }
}

/// A rectangle of the Colosseum, in points.
public struct ColosseumRect: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let zero = ColosseumRect(x: 0, y: 0, width: 0, height: 0)

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var center: ColosseumPoint { ColosseumPoint(x: midX, y: midY) }
    public var isEmpty: Bool { width <= 0 || height <= 0 }

    public func contains(_ point: ColosseumPoint) -> Bool {
        point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }

    public func intersects(_ other: ColosseumRect) -> Bool {
        x < other.maxX - 0.01 && other.x < maxX - 0.01 && y < other.maxY - 0.01 && other.y < maxY - 0.01
    }

    func contains(_ other: ColosseumRect, slack: Double = 0.01) -> Bool {
        other.x >= x - slack && other.y >= y - slack && other.maxX <= maxX + slack && other.maxY <= maxY + slack
    }

    func inset(_ dx: Double, _ dy: Double) -> ColosseumRect {
        ColosseumRect(x: x + dx, y: y + dy, width: width - dx * 2, height: height - dy * 2)
    }

    func shifted(_ dx: Double, _ dy: Double) -> ColosseumRect {
        ColosseumRect(x: x + dx, y: y + dy, width: width, height: height)
    }

    /// What is left of it once `holes` are taken out, as rectangles that meet at their edges and never
    /// lie over one another.
    func without(_ holes: [ColosseumRect]) -> [ColosseumRect] {
        let holes = holes.filter { $0.intersects(self) }.sorted { $0.x < $1.x }
        guard !holes.isEmpty else { return [self] }
        let cuts = ([y, maxY] + holes.flatMap { [max(y, $0.y), min(maxY, $0.maxY)] }).sorted()
        var parts: [ColosseumRect] = []
        for (top, bottom) in zip(cuts, cuts.dropFirst()) where bottom > top {
            var from = x
            for hole in holes where hole.y <= top && hole.maxY >= bottom {
                if hole.x > from { parts.append(ColosseumRect(x: from, y: top, width: hole.x - from, height: bottom - top)) }
                from = max(from, hole.maxX)
            }
            if from < maxX { parts.append(ColosseumRect(x: from, y: top, width: maxX - from, height: bottom - top)) }
        }
        return parts
    }

    static func mix(_ a: ColosseumRect, _ b: ColosseumRect, _ k: Double) -> ColosseumRect {
        ColosseumRect(
            x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k, width: a.width + (b.width - a.width) * k,
            height: a.height + (b.height - a.height) * k)
    }
}

/// The curves and the chance everything in the Colosseum moves by. Nothing here keeps a state, so
/// the same moment looks the same however often it is asked for.
enum ColosseumMath {
    static func clamp(_ x: Double, _ low: Double, _ high: Double) -> Double { min(max(x, low), high) }

    static func unit(_ x: Double) -> Double { min(1, max(0, x)) }

    static func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

    static func smooth(_ x: Double) -> Double {
        let v = unit(x)
        return v * v * (3 - 2 * v)
    }

    static func easeOut(_ x: Double) -> Double { 1 - pow(1 - unit(x), 3) }

    /// Out past the end and back to it, for a thing that lands.
    static func spring(_ x: Double, over: Double = 1.4) -> Double {
        let v = unit(x) - 1
        return 1 + (over + 1) * v * v * v + over * v * v
    }

    /// Up and down once between `a` and `b`, nothing outside them.
    static func bump(_ x: Double, _ a: Double, _ b: Double) -> Double {
        guard x > a, x < b else { return 0 }
        return sin((x - a) / (b - a) * .pi)
    }

    /// `1` at `start`, falling to `0` over `length`, and `0` before it.
    static func fade(_ t: Double, from start: Double, over length: Double) -> Double {
        guard t >= start else { return 0 }
        return max(0, 1 - (t - start) / length)
    }

    static func chance(_ seed: UInt64, _ key: UInt64) -> Double { FaceScene.unit(seed, key, 0xC010_55E0) }

    static func seed(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}
