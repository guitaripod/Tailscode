import CPicture
import Foundation

/// A character as it was sculpted, cut into the layers its rig moves: each a net of corners pinned to a page
/// of pictures. The page comes small with it and large from `CastStudio`.
final class CastSculpt: Sendable {
    enum Kind: UInt8, Sendable {
        case body = 0, left, right
        /// What the first eye turns into when it is glad, when it failed and when it is shut, moved to the other for
        /// that one.
        case glad, crossed, shut
        /// The light in it: how bright each bit is, and no colour, which is its `SculptGlow`'s to say.
        case vein
    }

    struct Layer: Sendable {
        /// Which run of the flat drawing it moves with.
        let run: Int
        let kind: Kind
        let cells: Range<Int>
        let corners: Range<Int>
    }

    struct Corner: Sendable {
        /// Where it is in the 24-unit box, and how far it stands toward the eye, `1` for the nearest.
        let x: Float, y: Float, z: Float
        /// Where it is pinned, in shares of a page as wide as `CastSculpt.wide` and as tall as `CastSculpt.tall`.
        let u: Float, v: Float
    }

    /// How wide the page of every character is and how tall the tallest of them may be, in pixels of the large one. Each
    /// page is only as tall as its own layers need, so a dragon with two wings costs nobody else anything.
    static let wide = 1024, tall = 1088
    /// Pixels of the large page to a unit of the box.
    static let fineness = 512.0 / 24
    /// How much smaller than the large page the small one is, and how many times it is half of it.
    static let shrink = 4, smallLevel = 2

    let mark: BrandMark
    /// How tall its own page is, in pixels of the large one.
    let height: Int
    let layers: [Layer]
    let corners: [Corner]
    /// Four corners each: left and right above, left and right below.
    let cells: [(UInt16, UInt16, UInt16, UInt16)]
    private let bytes: RaidArtBytes
    private let colour: Range<Int>
    private let cover: Range<Int>

    private static let shelf = Shelf()

    private final class Shelf: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [BrandMark: CastSculpt] = [:]

        /// One that is not there is looked for again: whoever asks before the app has said where the files are must
        /// not be told no for good.
        func of(_ mark: BrandMark) -> CastSculpt? {
            lock.withLock {
                if let known = kept[mark] { return known }
                let read = CastArt.bytes("small/\(mark.rawValue).cast").flatMap { CastSculpt($0, of: mark) }
                kept[mark] = read
                return read
            }
        }
    }

    /// The sculpture of `mark`, or nil where there is none to be had.
    static func of(_ mark: BrandMark) -> CastSculpt? { shelf.of(mark) }

    /// Reads what `scripts/cast/sculpt/pack.py` wrote; nil when it is anything else.
    init?(_ bytes: RaidArtBytes, of mark: BrandMark) {
        let raw = bytes.raw, head = 28
        guard raw.count > head, raw.prefix(4).elementsEqual("CAST".utf8), raw.loadUnaligned(fromByteOffset: 4, as: UInt16.self) == 1 else { return nil }
        func word(_ at: Int) -> Int { Int(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self)) }
        func short(_ at: Int) -> Float { Float(raw.loadUnaligned(fromByteOffset: at, as: Int16.self)) }
        let height = word(6), rows = word(8), corners = word(10), cells = word(12)
        let first = Int(raw.loadUnaligned(fromByteOffset: 20, as: UInt32.self)), second = Int(raw.loadUnaligned(fromByteOffset: 24, as: UInt32.self))
        let atCorners = head + rows * 6, atCells = atCorners + corners * 10, atPictures = atCells + cells * 8
        guard atPictures + first + second == raw.count, height > 0, height <= Self.tall else { return nil }
        self.mark = mark
        self.height = height
        self.bytes = bytes
        colour = atPictures..<atPictures + first
        cover = atPictures + first..<atPictures + first + second
        self.corners = (0..<corners).map {
            let at = atCorners + $0 * 10
            return Corner(
                x: short(at) / 256, y: short(at + 2) / 256, z: short(at + 8) / 4096,
                u: Float(word(at + 4)) / 8 / Float(Self.wide), v: Float(word(at + 6)) / 8 / Float(Self.tall))
        }
        let squares = (0..<cells).map { index -> (UInt16, UInt16, UInt16, UInt16) in
            let at = atCells + index * 8
            return (UInt16(word(at)), UInt16(word(at + 2)), UInt16(word(at + 4)), UInt16(word(at + 6)))
        }
        guard squares.allSatisfy({ max($0.0, $0.1, $0.2, $0.3) < corners }) else { return nil }
        self.cells = squares
        var layers: [Layer] = []
        for index in 0..<rows {
            let at = head + index * 6, from = word(at + 2), count = word(at + 4)
            guard let kind = Kind(rawValue: raw[at + 1]), count > 0, from + count <= cells else { return nil }
            let mine = squares[from..<from + count]
            let low = mine.map { min($0.0, $0.1, $0.2, $0.3) }.min() ?? 0, high = mine.map { max($0.0, $0.1, $0.2, $0.3) }.max() ?? 0
            layers.append(Layer(run: Int(raw[at]), kind: kind, cells: from..<from + count, corners: Int(low)..<Int(high) + 1))
        }
        self.layers = layers
    }

    /// Its small page as it lies in the file, colour beside how much of it covers.
    func smallPage() -> CastPage? {
        let raw = bytes.raw
        return withExtendedLifetime(bytes) {
            CastPage(colour: UnsafeRawBufferPointer(rebasing: raw[colour]), cover: UnsafeRawBufferPointer(rebasing: raw[cover]))
        }
    }

    /// Its large page, or a half or a quarter of one, which takes some milliseconds to read.
    func largePage(halved times: Int) -> CastPage? {
        guard let colour = CastArt.bytes("large/\(mark.rawValue).color.jpg"), let cover = CastArt.bytes("large/\(mark.rawValue).alpha.jpg") else { return nil }
        return withExtendedLifetime((colour, cover)) { CastPage(colour: colour.raw, cover: cover.raw) }?.halved(times)
    }

    /// Which way every pixel of it faces, at half the large page's size or smaller.
    func carving(halved times: Int) -> CastPage? {
        guard let bytes = CastArt.bytes("large/\(mark.rawValue).normal.jpg") else { return nil }
        return withExtendedLifetime(bytes) { CastPage(colour: bytes.raw, cover: nil) }?.halved(times)
    }
}

/// Pixels four bytes each, red first and how much they cover last, in memory of its own.
final class CastPage: @unchecked Sendable {
    private(set) var pixels: UnsafeMutablePointer<UInt8>
    private(set) var width: Int
    private(set) var height: Int

    var count: Int { width * height * 4 }

    fileprivate init?(colour: UnsafeRawBufferPointer, cover: UnsafeRawBufferPointer?) {
        var width: Int32 = 0, height: Int32 = 0
        let bytes = colour.bindMemory(to: UInt8.self)
        guard let pixels = tailscode_pixels_read(bytes.baseAddress, bytes.count, &width, &height) else { return nil }
        if let grey = cover?.bindMemory(to: UInt8.self), tailscode_pixels_alpha(pixels, width, height, grey.baseAddress, grey.count) == 0 {
            tailscode_pixels_free(pixels)
            return nil
        }
        self.pixels = pixels
        self.width = Int(width)
        self.height = Int(height)
    }

    deinit { tailscode_pixels_free(pixels) }

    /// The same at half the size, `times` over.
    func halved(_ times: Int) -> CastPage {
        for _ in 0..<times {
            var wide = Int32(width), tall = Int32(height)
            pixels = tailscode_pixels_halve(pixels, &wide, &tall)
            (width, height) = (Int(wide), Int(tall))
        }
        return self
    }

    /// Weighs its colours by how much they cover and puts blue first, as Cairo and Core Graphics keep theirs.
    func weighed() -> CastPage {
        tailscode_sculpt_weigh(pixels, width * height)
        return self
    }
}
