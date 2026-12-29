import Foundation

/// The surface of a model on a screen, one object of Blender's at a time, for finding which one a
/// finger or a pointer is on.
///
/// Every triangle is in the model's own space as it is drawn. A part is turned away by its box first,
/// then by the boxes of its runs of triangles, so a pointer moving over a model of a million triangles
/// is answered well inside a frame.
public struct Model3DParts: Sendable {
    public struct Part: Sendable {
        public let name: String
        fileprivate let corners: [SIMD3<Float>]
        fileprivate let runs: [Box]
        fileprivate let box: Box
        public var low: SIMD3<Float> { box.low }
        public var high: SIMD3<Float> { box.high }
    }

    struct Box: Sendable {
        var low = SIMD3<Float>(repeating: .infinity)
        var high = SIMD3<Float>(repeating: -.infinity)

        mutating func take(_ point: SIMD3<Float>) {
            low = pointwiseMin(low, point)
            high = pointwiseMax(high, point)
        }

        mutating func take(_ box: Box) {
            low = pointwiseMin(low, box.low)
            high = pointwiseMax(high, box.high)
        }

        /// Whether a line enters the box before it has gone `far`.
        func isMet(from: SIMD3<Float>, over: SIMD3<Float>, before far: Float) -> Bool {
            let one = (low - from) * over
            let two = (high - from) * over
            let enters = pointwiseMin(one, two).max()
            let leaves = pointwiseMax(one, two).min()
            return leaves >= max(enters, 0) && enters < far
        }
    }

    public private(set) var parts: [Part] = []
    /// The triangles in one run.
    static let run = 64

    public init() {}

    public var isEmpty: Bool { parts.isEmpty }

    /// Adds a surface that belongs to the object of this name: every three indices are a triangle.
    /// Surfaces of one name are one part, wherever in the model they are.
    public mutating func add(_ name: String, points: [SIMD3<Float>], indices: [UInt32]) {
        var corners: [SIMD3<Float>] = []
        corners.reserveCapacity(indices.count)
        for start in stride(from: 0, to: indices.count - indices.count % 3, by: 3) {
            let three = (Int(indices[start]), Int(indices[start + 1]), Int(indices[start + 2]))
            guard three.0 < points.count, three.1 < points.count, three.2 < points.count else { continue }
            corners.append(points[three.0])
            corners.append(points[three.1])
            corners.append(points[three.2])
        }
        guard !corners.isEmpty else { return }
        let known = parts.firstIndex { $0.name == name }
        if let known { corners = parts[known].corners + corners }
        var whole = Box()
        var runs: [Box] = []
        runs.reserveCapacity(corners.count / (Self.run * 3) + 1)
        for start in stride(from: 0, to: corners.count, by: Self.run * 3) {
            var box = Box()
            for corner in corners[start..<min(start + Self.run * 3, corners.count)] { box.take(corner) }
            runs.append(box)
            whole.take(box)
        }
        let part = Part(name: name, corners: corners, runs: runs, box: whole)
        if let known { parts[known] = part } else { parts.append(part) }
    }

    /// The name of the first object a line meets, from either side of its surface.
    public func hit(_ ray: Model3DRay) -> String? {
        let from = SIMD3<Float>(ray.from)
        let along = SIMD3<Float>(ray.along)
        let over = SIMD3<Float>(repeating: 1) / along
        var nearest = Float.infinity
        var name: String?
        for part in parts where part.box.isMet(from: from, over: over, before: nearest) {
            part.corners.withUnsafeBufferPointer { corners in
                for (index, box) in part.runs.enumerated() where box.isMet(from: from, over: over, before: nearest) {
                    let start = index * Self.run * 3
                    for corner in stride(from: start, to: min(start + Self.run * 3, corners.count), by: 3) {
                        guard
                            let met = Self.meets(
                                corners[corner], corners[corner + 1], corners[corner + 2], from: from, along: along),
                            met < nearest
                        else { continue }
                        nearest = met
                        name = part.name
                    }
                }
            }
        }
        return name
    }

    /// How far along a line it meets a triangle (Möller and Trumbore), or nil when it does not.
    private static func meets(
        _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, from: SIMD3<Float>, along: SIMD3<Float>
    ) -> Float? {
        let one = b - a
        let two = c - a
        let p = cross(along, two)
        let facing = (one * p).sum()
        guard abs(facing) > .leastNormalMagnitude else { return nil }
        let off = from - a
        let u = (off * p).sum() / facing
        guard u >= 0, u <= 1 else { return nil }
        let q = cross(off, one)
        let v = (along * q).sum() / facing
        guard v >= 0, u + v <= 1 else { return nil }
        let far = (two * q).sum() / facing
        return far > 0 ? far : nil
    }

    static func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
}

/// The name of an object a person touched, as it stands in what they are writing.
///
/// Touching it puts the name there and touching it again takes it out, so a touch that was not meant
/// costs nothing. It is written in code marks: a name like `Handle_L` keeps its underscore, and the
/// agent reads it as the name of a thing.
public enum Model3DMention {
    public static func mark(_ name: String) -> String {
        "`" + name.replacingOccurrences(of: "`", with: "'").replacingOccurrences(of: "\n", with: " ") + "`"
    }

    public static func isIn(_ draft: String, _ name: String) -> Bool { draft.contains(mark(name)) }

    /// What goes in where the caret stands, after `before`, ready for the next word.
    public static func insertion(of name: String, after before: Character?) -> String {
        let isApart = before.map { $0.isWhitespace || $0 == "(" } ?? true
        return (isApart ? "" : " ") + mark(name) + " "
    }

    /// The draft with the name at its end.
    public static func adding(_ name: String, to draft: String) -> String {
        draft + insertion(of: name, after: draft.last)
    }

    /// The last mention of the name with the space it brought, for a box that deletes it in place.
    public static func range(of name: String, in draft: String) -> Range<String.Index>? {
        guard let found = draft.range(of: mark(name), options: .backwards) else { return nil }
        var end = found.upperBound
        if end < draft.endIndex, draft[end] == " " { end = draft.index(after: end) }
        var start = found.lowerBound
        if end == draft.endIndex, start > draft.startIndex, draft[draft.index(before: start)] == " " {
            start = draft.index(before: start)
        }
        return start..<end
    }

    /// The draft without it.
    public static func removing(_ name: String, from draft: String) -> String {
        guard let range = range(of: name, in: draft) else { return draft }
        return draft.replacingCharacters(in: range, with: "")
    }
}
