import Foundation

/// A model read from its file and laid out for a graphics card, all of it away from the main thread:
/// what is left for the thread that draws is handing it over.
///
/// Every client draws from this one, so an object, its place and its name mean the same everywhere.
public struct Model3DCargo: Sendable {
    /// One surface of one object: a figure that bends has corners of its own, so each object holds its.
    public struct Piece: Sendable {
        public let node: Int
        public let surface: GLBModel.Surface
        /// ``Model3DCargo/stride`` words a corner: where it is, which way it faces, its place on the
        /// pictures, and its own colour as four bytes.
        public let corners: [UInt32]
        /// The middle of it, for drawing clear things from the far one to the near one.
        public let middle: SIMD3<Float>
    }

    /// Where a piece is at a moment of the animation, and its corners when its bones have moved them.
    public struct Pose: Sendable {
        public let piece: Int
        /// The index of its name in ``names``, or nil for a thing nobody can press.
        public let part: Int?
        public let place: GLBModel.Matrix
        public let corners: [UInt32]?
    }

    public let model: GLBModel
    public let pieces: [Piece]
    public let parts: Model3DParts
    public let names: [String]
    /// The pictures that are colours, which a card reads as sRGB; every other one is plain numbers.
    public let colourPictures: Set<Int>
    private let isBending: Bool
    private let numbers: [String: Int]

    public static let stride = 9
    /// Figures of more corners than this stand still while the rest of a model moves.
    static let mostBent = 150_000

    public init(_ file: URL, moment: Double) throws {
        try self.init(GLBModel(Data(contentsOf: file, options: .mappedIfSafe)), moment: moment)
    }

    public init(_ model: GLBModel, moment: Double) {
        self.model = model
        let poses = model.poses(at: moment)
        var pieces: [Piece] = []
        var bent = 0
        for (index, node) in model.nodes.enumerated() {
            for surface in node.mesh.map({ model.meshes[$0] }) ?? [] {
                let moved = model.bent(surface, by: index, poses)
                if moved != nil { bent += surface.points.count }
                let points = moved?.points ?? surface.points
                pieces.append(
                    Piece(
                        node: index, surface: surface,
                        corners: Self.corners(surface, points: points, normals: moved?.normals ?? surface.normals),
                        middle: Self.middle(points)))
            }
        }
        self.pieces = pieces
        isBending = bent <= Self.mostBent
        parts = model.parts(at: moment)
        names = parts.parts.map(\.name)
        numbers = Dictionary(names.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        colourPictures = Set(model.materials.flatMap { [$0.colourPicture, $0.glowPicture].compactMap { $0 } })
    }

    /// Everything where it is at a moment of the animation.
    public func poses(at moment: Double) -> [Pose] {
        let places = model.poses(at: moment)
        return pieces.enumerated().map { index, piece in
            let node = model.nodes[piece.node]
            let moved = node.isBoned && isBending ? model.bent(piece.surface, by: piece.node, places) : nil
            return Pose(
                piece: index, part: numbers[node.name], place: node.isBoned ? .identity : places[piece.node],
                corners: moved.map { Self.corners(piece.surface, points: $0.points, normals: $0.normals) })
        }
    }

    private static func middle(_ points: [SIMD3<Float>]) -> SIMD3<Float> {
        guard var low = points.first else { return .zero }
        var high = low
        for point in points {
            low = pointwiseMin(low, point)
            high = pointwiseMax(high, point)
        }
        return (low + high) / 2
    }

    private static func corners(
        _ surface: GLBModel.Surface, points: [SIMD3<Float>], normals: [SIMD3<Float>]
    ) -> [UInt32] {
        var words = [UInt32]()
        words.reserveCapacity(points.count * stride)
        for index in points.indices {
            let (point, normal) = (points[index], normals[index])
            let place = surface.places.isEmpty ? SIMD2<Float>(0, 0) : surface.places[index]
            words.append(point.x.bitPattern)
            words.append(point.y.bitPattern)
            words.append(point.z.bitPattern)
            words.append(normal.x.bitPattern)
            words.append(normal.y.bitPattern)
            words.append(normal.z.bitPattern)
            words.append(place.x.bitPattern)
            words.append(place.y.bitPattern)
            words.append(surface.colours.isEmpty ? .max : colour(surface.colours[index]))
        }
        return words
    }

    private static func colour(_ colour: SIMD4<Float>) -> UInt32 {
        func byte(_ share: Float) -> UInt32 { UInt32(min(max(share, 0), 1) * 255 + 0.5) }
        return (byte(colour.x) | byte(colour.y) << 8 | byte(colour.z) << 16 | byte(colour.w) << 24).littleEndian
    }
}
