import CPicture
import Foundation

/// A character as it was carved: its skin, the places it bends at, and nothing about how it moves.
struct RaidFigure: Sendable {
    struct Joint: Sendable, Equatable {
        var name: String
        var parent: Int
        /// Where it is at rest, in units, with the feet at nothing.
        var place: RaidPlace
    }

    let joints: [Joint]
    /// How far its skin reaches from its feet at most, which is what a corner's numbers are parts of.
    let extent: Float
    let height: Float
    let corners: ColosseumBytes
    let triangles: ColosseumBytes
    let count: Int
    /// How far the skin on each joint reaches.
    let reaches: [RaidSpan?]

    /// How many joints there may be: a figure's bones have to fit where a renderer keeps them.
    static let mostJoints = 96

    private static let head = 32
    private static let joint = 32

    /// Reads a file of the shelf; nil for one that is cut short or says anything its own size cannot hold.
    init?(_ bytes: ColosseumBytes) {
        guard bytes.count >= Self.head, bytes.base.loadUnaligned(as: UInt32.self) == 0x314D_4252 else { return nil }
        func number(_ offset: Int) -> Int { Int(bytes.base.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        func real(_ offset: Int) -> Float { bytes.base.loadUnaligned(fromByteOffset: offset, as: Float.self) }
        let corners = number(4), indices = number(8), joints = number(12)
        guard corners > 0, corners < 65536, indices > 0, indices % 3 == 0, indices < 1 << 20, joints > 0, joints <= Self.mostJoints else { return nil }
        let skin = Self.head + joints * Self.joint, folds = skin + corners * ColosseumMold.stride
        guard bytes.count >= folds + indices * 2 else { return nil }
        var made: [Joint] = []
        for index in 0..<joints {
            let at = Self.head + index * Self.joint
            let parent = Int(bytes.base.loadUnaligned(fromByteOffset: at, as: Int32.self))
            guard parent < index, parent >= -1 else { return nil }
            let letters = (0..<16).map { bytes.base.load(fromByteOffset: at + 16 + $0, as: UInt8.self) }.prefix { $0 != 0 }
            made.append(
                Joint(name: String(decoding: letters, as: UTF8.self), parent: parent, place: RaidPlace(real(at + 4), real(at + 8), real(at + 12))))
        }
        self.joints = made
        extent = real(16)
        height = real(20)
        guard extent > 0, extent < 100, height > 0, height < 100 else { return nil }
        self.corners = bytes.part(skin, corners * ColosseumMold.stride)
        triangles = bytes.part(folds, indices * 2)
        count = indices
        let last = UInt8(clamping: joints - 1)
        for corner in 0..<corners {
            for bone in 0..<4 where self.corners.base.load(fromByteOffset: corner * ColosseumMold.stride + ColosseumMold.bones + bone, as: UInt8.self) > last { return nil }
        }
        for index in 0..<indices where triangles.base.load(fromByteOffset: index * 2, as: UInt16.self) >= corners { return nil }
        reaches = RaidSpan.of(self.corners, joints: made, extent: extent)
    }

    func joint(_ name: String) -> Int? { joints.firstIndex { $0.name == name } }
}

/// Pictures read off the shelf of art, whole, on whatever thread asks.
enum RaidPictures {
    struct Sheet: Sendable {
        var width: Int
        var height: Int
        var pixels: ColosseumBytes
    }

    private final class Kept {
        let pixels: UnsafeMutablePointer<UInt8>
        init(_ pixels: UnsafeMutablePointer<UInt8>) { self.pixels = pixels }
        deinit { tailscode_pixels_free(pixels) }
    }

    /// The most a picture may be on a side.
    static let most = 4096

    /// The picture called `name` with no more pixels than `width` by `height`.
    static func read(_ name: String, width: Int, height: Int, of shelf: (String) -> RaidArtBytes?) -> Sheet? {
        guard let sheet = shelf(name).flatMap(pixels) else { return nil }
        var (wide, tall) = (sheet.width, sheet.height)
        let pixels = tailscode_pixels_fit(sheet.pixels, &wide, &tall, min(wide, Int32(clamping: width)), min(tall, Int32(clamping: height)))
        return pixels.flatMap { Self.sheet($0, wide, tall) }
    }

    private static func pixels(of bytes: RaidArtBytes) -> (pixels: UnsafeMutablePointer<UInt8>, width: Int32, height: Int32)? {
        var width: Int32 = 0, height: Int32 = 0
        let raw = bytes.raw.bindMemory(to: UInt8.self)
        return withExtendedLifetime(bytes) { tailscode_pixels_read(raw.baseAddress, raw.count, &width, &height) }.map { ($0, width, height) }
    }

    private static func sheet(_ pixels: UnsafeMutablePointer<UInt8>, _ width: Int32, _ height: Int32) -> Sheet? {
        let kept = Kept(pixels), wide = Int(width), tall = Int(height)
        guard wide > 0, tall > 0, wide <= most, tall <= most else { return nil }
        return Sheet(width: wide, height: tall, pixels: ColosseumBytes(base: UnsafeRawPointer(pixels), count: wide * tall * 4, keeper: kept))
    }

    /// The picture called `name`, with the grey one called `alpha` for what it lets through or glows by, halved until
    /// it is no more than `side` on a side.
    static func read(_ name: String, alpha: String? = nil, side: Int = most, of shelf: (String) -> RaidArtBytes? = RaidArt.bytes) -> Sheet? {
        guard var (pixels, width, height) = shelf(name).flatMap(pixels) else { return nil }
        while max(width, height) > side, min(width, height) > 1 { pixels = tailscode_pixels_halve(pixels, &width, &height) }
        guard let sheet = sheet(pixels, width, height) else { return nil }
        if let alpha {
            guard let grey = shelf(alpha) else { return nil }
            let raw = grey.raw.bindMemory(to: UInt8.self)
            guard withExtendedLifetime(grey, { tailscode_pixels_alpha(pixels, width, height, raw.baseAddress, raw.count) }) != 0 else { return nil }
        }
        return sheet
    }
}

/// Everything one boss is drawn from, read and ready to be handed to a renderer.
struct RaidModel: Sendable {
    let name: String
    let figure: RaidFigure
    let coat: RaidPictures.Sheet
    let carving: RaidPictures.Sheet
    let stuff: RaidPictures.Sheet

    /// The most a coat is on a side where the fight is drawn small, which shows no more of it.
    private static let small = 1024

    /// Reads `name` off the shelf, which takes some tens of milliseconds; nil when any of it is missing.
    static func read(_ name: String, isSmall: Bool = false) -> RaidModel? {
        guard let bytes = RaidArt.bytes("boss/\(name).rbm"), let base = bytes.raw.baseAddress,
            let figure = RaidFigure(ColosseumBytes(base: base, count: bytes.raw.count, keeper: bytes)),
            let coat = RaidPictures.read("boss/\(name).coat.jpg", side: isSmall ? small : RaidPictures.most), let carving = RaidPictures.read("boss/\(name).carving.jpg"),
            let stuff = RaidPictures.read("boss/\(name).stuff.jpg", alpha: "boss/\(name).glow.jpg")
        else { return nil }
        return RaidModel(name: name, figure: figure, coat: coat, carving: carving, stuff: stuff)
    }
}
