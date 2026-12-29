import Foundation

/// Bytes somebody else keeps, handed to a renderer without being copied: art that is part of the
/// program, or a picture that was just read.
public struct ColosseumBytes: @unchecked Sendable {
    public let base: UnsafeRawPointer
    public let count: Int
    private let keeper: AnyObject?

    /// `keeper` is held for as long as these are; nil for bytes that never go away.
    public init(base: UnsafeRawPointer, count: Int, keeper: AnyObject? = nil) {
        self.base = base
        self.count = count
        self.keeper = keeper
    }

    /// A copy of `data` that lives as long as whoever holds this.
    public init(_ data: Data) {
        let shelf = Shelf(count: max(1, data.count))
        data.withUnsafeBytes { if let from = $0.baseAddress { shelf.base.copyMemory(from: from, byteCount: data.count) } }
        self.init(base: UnsafeRawPointer(shelf.base), count: data.count, keeper: shelf)
    }

    /// The part that starts `offset` bytes in.
    public func part(_ offset: Int, _ length: Int) -> ColosseumBytes {
        precondition(offset >= 0 && length >= 0 && offset + length <= count)
        return ColosseumBytes(base: base + offset, count: length, keeper: keeper)
    }

    private final class Shelf {
        let base: UnsafeMutableRawPointer
        init(count: Int) { base = .allocate(byteCount: count, alignment: 16) }
        deinit { base.deallocate() }
    }
}

/// Some rows of a picture on their way to a texture, four bytes a pixel and no gaps. A large one
/// comes a few rows a frame, so no frame waits for it.
public struct ColosseumPicture: Sendable {
    public var texture: ColosseumTexture
    public var width: Int
    public var height: Int
    public var row: Int
    public var rows: Int
    public var pixels: ColosseumBytes
    /// Whether it is whole with these, so the smaller copies it is seen from afar through can be made.
    public var ends: Bool
    /// Where in its rows it begins and how many pixels of them it is, for one of many pictures on a sheet, which is
    /// seen as it is and has no smaller copies.
    public var part: (column: Int, columns: Int)?
    /// How many bytes a pixel has: four, or two where only a pair of numbers is told of each.
    public var depth: Int

    /// How many pixels across what is laid is.
    public var across: Int { part?.columns ?? width }
    /// How many bytes it is.
    public var length: Int { across * rows * depth }

    public init(
        texture: ColosseumTexture, width: Int, height: Int, row: Int, rows: Int, pixels: ColosseumBytes, ends: Bool, part: (column: Int, columns: Int)? = nil, depth: Int = 4
    ) {
        self.texture = texture
        self.width = width
        self.height = height
        self.row = row
        self.rows = rows
        self.pixels = pixels
        self.ends = ends
        self.part = part
        self.depth = depth
    }
}

/// A figure's skin on its way to the GPU: corners of `stride` bytes each, and which three make every
/// triangle.
public struct ColosseumMold: Sendable {
    /// Eight bytes of place, four of the way it faces, four of where its paint is, four bones and how
    /// much each of them holds it.
    public static let stride = 24
    /// Where the bones of a corner begin among its bytes.
    static let bones = 16
    /// How many figures can be kept at once: the one that is seen, and the next.
    public static let slots = 4

    public var slot: Int
    public var corners: ColosseumBytes
    /// Two bytes an index.
    public var triangles: ColosseumBytes

    public init(slot: Int, corners: ColosseumBytes, triangles: ColosseumBytes) {
        self.slot = slot
        self.corners = corners
        self.triangles = triangles
    }
}

/// One figure drawn once, laid out as `TailscodeColosseumDraw`.
public struct ColosseumDraw: Sendable, Equatable {
    public var program: Int32
    /// Which mold.
    public var mold: Int32
    public var first: Int32
    public var count: Int32
    /// Where its bones begin among the frame's, in rows.
    public var bones: Int32
    public var texture0: Int32
    public var texture1: Int32
    public var texture2: Int32
    public var color: SIMD4<Float>
    public var m: SIMD4<Float>
    public var a: SIMD4<Float>
    public var b: SIMD4<Float>

    init(
        _ program: ColosseumProgram, mold: Int, first: Int = 0, count: Int, bones: Int,
        textures: (ColosseumTexture, ColosseumTexture, ColosseumTexture) = (.frame, .frame, .frame), color: SIMD4<Float> = SIMD4(),
        m: SIMD4<Float> = SIMD4(), a: SIMD4<Float> = SIMD4(1, 1, 0, 0), b: SIMD4<Float> = SIMD4()
    ) {
        self.program = program.rawValue
        self.mold = Int32(mold)
        self.first = Int32(first)
        self.count = Int32(count)
        self.bones = Int32(bones)
        texture0 = textures.0.rawValue
        texture1 = textures.1.rawValue
        texture2 = textures.2.rawValue
        self.color = color
        self.m = m
        self.m.x = Float(bones)
        self.a = a
        self.b = b
    }
}

extension ColosseumPass {
    /// Figures drawn into a texture that is wiped first, the near ones hiding the far ones, at four samples
    /// a pixel. `part` is how much of the texture, from its first corner, there is anything in: the rest is left as
    /// it was, and is nothing to anybody.
    init(figures target: ColosseumTexture, first: Int, count: Int, part: (width: Int, height: Int) = (0, 0)) {
        self.init(
            target: target.rawValue, kind: 2, clears: 1, first: Int32(first), count: Int32(count), color: (0, 0, 0, 0), scissor: (0, 0, Int32(part.width), Int32(part.height)))
    }

    /// Figures laid flat into a texture that is wiped first, as a shadow is.
    init(flat target: ColosseumTexture, first: Int, count: Int) {
        self.init(
            target: target.rawValue, kind: 3, clears: 1, first: Int32(first), count: Int32(count), color: (0, 0, 0, 0), scissor: (0, 0, 0, 0))
    }

    /// The smaller copies of a texture made anew from what is in it now.
    init(shrinking target: ColosseumTexture) {
        self.init(target: target.rawValue, kind: 4, clears: 0, first: 0, count: 0, color: (0, 0, 0, 0), scissor: (0, 0, 0, 0))
    }
}
