import CPicture
import Foundation

/// The films of the tiger cub. All but the two it goes round in begin and end with it standing, or asleep, so any that
/// begins where another ended can follow it.
enum TigerClip: String, CaseIterable, Sendable {
    /// Standing and staring: it breathes and lashes its tail.
    case ready
    /// One round of steps, and one stride of its gallop, each as often as it likes.
    case stalk, gallop
    /// Down on its elbows, off the ground and on to its front paws.
    case leap
    /// Up on its hind legs with both paws out.
    case swat
    /// Thrown back on to its haunches.
    case hurt
    case roar
    /// Round to face the other way.
    case turn
    /// Lying down to sleep, asleep, and up again.
    case down, doze, wake

    /// Whether it goes on from its end to its beginning for as long as it is wanted.
    var isRound: Bool { self == .ready || self == .stalk || self == .gallop || self == .doze }

    /// Whether it moves so far between two frames that more than sixty of them a second are seen.
    var isSwift: Bool { self == .gallop || self == .leap || self == .swat || self == .hurt || self == .turn }
}

/// A rectangle in pixels.
struct TigerBox: Sendable, Equatable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
}

/// One picture of one film.
struct TigerShot: Hashable, Sendable {
    var clip: TigerClip
    var index: Int
}

/// One film as `scripts/hunt/pack.py` wrote it: pictures of the tiger cut out of whatever it was filmed in front of, all on
/// a canvas of one size with its place on the ground at one point, each with the way its fur faces, the way every bit of
/// it goes on to the next picture, and how far the tiger itself has come. They are as close together in time as the movement
/// between them asks, and drawn along that movement at whatever rate the screen has.
final class TigerReel: Sendable {
    /// Lengths are in the height of the tiger as it stands.
    struct Frame: Sendable, Equatable {
        /// When it is, in seconds from the first.
        var time: Double
        /// How far ahead of where it began the tiger is, and how high over the ground.
        var x: Double
        var lift: Double
        /// How much of its flight lies behind it, `0...1`.
        var air: Double
        /// How unlike the first picture it is.
        var strays: Double
        /// How many pixels the strongest movement to the next one is.
        var reach: Double
        /// The rectangle of its canvas it takes, in its own pixels: all around it there is nothing.
        var box: TigerBox
        fileprivate var colour: Range<Int>
        fileprivate var cover: Range<Int>
    }

    /// The size of every canvas, and where on it the tiger's place on the ground is.
    static let width = 640, height = 400
    static let anchor = (x: 320.0, y: 384.0)

    let clip: TigerClip
    /// The size its own pictures have, which is half of that each way in a film for a small window. Everything that is
    /// said about a picture is in the measure of the canvas all the same.
    let size: (width: Int, height: Int)
    /// How many pixels tall the tiger is as it stands.
    let grain: Double
    /// When it leaves the ground and when it is back; nil for one that stays on it.
    let flight: ClosedRange<Double>?
    let frames: [Frame]
    private let bytes: RaidArtBytes

    var length: Double { frames[frames.count - 1].time }
    /// How fast it goes in the film itself, in its own heights a second.
    var pace: Double { frames[frames.count - 1].x / length }

    private static let head = 32, row = 48

    init?(_ bytes: RaidArtBytes, of clip: TigerClip) {
        let raw = bytes.raw
        func word(_ at: Int) -> Int { Int(raw.loadUnaligned(fromByteOffset: at, as: UInt16.self)) }
        func long(_ at: Int) -> Int { Int(raw.loadUnaligned(fromByteOffset: at, as: UInt32.self)) }
        func real(_ at: Int) -> Double { Double(raw.loadUnaligned(fromByteOffset: at, as: Float32.self)) }
        guard raw.count > Self.head, raw.prefix(4).elementsEqual("TIGR".utf8), word(4) == 2, word(10) * Self.width == word(8) * Self.height, [Self.width, Self.width / 2].contains(word(8)) else { return nil }
        let count = word(6)
        guard count > 1, raw.count >= Self.head + count * Self.row else { return nil }
        let grain = real(12), leaves = real(16), lands = real(20)
        let frames = (0..<count).map { index -> Frame in
            let at = Self.head + index * Self.row, colour = long(at + 24), cover = long(at + 32)
            return Frame(
                time: real(at), x: real(at + 4), lift: real(at + 8), air: real(at + 12), strays: real(at + 16), reach: real(at + 20),
                box: TigerBox(x: word(at + 40), y: word(at + 42), width: word(at + 44), height: word(at + 46)),
                colour: colour..<colour + long(at + 28), cover: cover..<cover + long(at + 36))
        }
        guard grain > 1, frames.allSatisfy({ $0.colour.upperBound <= raw.count && $0.cover.upperBound <= raw.count }),
            zip(frames, frames.dropFirst()).allSatisfy({ $0.time < $1.time }),
            frames.allSatisfy({ $0.box.width > 0 && $0.box.height > 0 && $0.box.x + $0.box.width <= word(8) && $0.box.y + $0.box.height <= word(10) })
        else { return nil }
        self.clip = clip
        self.grain = grain
        size = (word(8), word(10))
        self.frames = frames
        self.bytes = bytes
        flight = lands > leaves ? leaves...lands : nil
    }

    /// Which picture is up `time` seconds in, and how much of the way to the next one has gone.
    func place(at time: Double) -> (index: Int, share: Double) {
        var low = 0, high = frames.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if frames[middle].time <= time { low = middle } else { high = middle }
        }
        return (low, ColosseumMath.unit((time - frames[low].time) / (frames[low + 1].time - frames[low].time)))
    }

    /// How many pictures on from one the next is taken, where `most` of them a second are worth having: a gallop is filmed
    /// finer than any screen shows it.
    func step(most: Double) -> Int { max(1, Int((Double(frames.count - 1) / length / max(1, most)).rounded())) }

    /// The same as `place(at:)` with only every `step`th picture to be had, and which one comes after it.
    func place(at time: Double, step: Int) -> (index: Int, next: Int, share: Double) {
        let index = place(at: time).index / step * step, next = min(frames.count - 1, index + step)
        return (index, next, ColosseumMath.unit((time - frames[index].time) / (frames[next].time - frames[index].time)))
    }

    /// Where the tiger is `time` seconds in.
    func track(at time: Double) -> (x: Double, lift: Double, air: Double) {
        let (index, share) = place(at: time), a = frames[index], b = frames[index + 1]
        return (ColosseumMath.mix(a.x, b.x, share), ColosseumMath.mix(a.lift, b.lift, share), ColosseumMath.mix(a.air, b.air, share))
    }

    /// A picture's pixels as the textures take them.
    func pixels(of index: Int) -> TigerPixels? {
        guard frames.indices.contains(index) else { return nil }
        return withExtendedLifetime(bytes) {
            TigerPixels(
                colour: UnsafeRawBufferPointer(rebasing: bytes.raw[frames[index].colour]), cover: UnsafeRawBufferPointer(rebasing: bytes.raw[frames[index].cover]),
                box: frames[index].box)
        }
    }
}

/// One picture's rectangle: how bright each pixel is and how much it covers, half as large each way the way the fur faces and
/// its colour, and a quarter as large where it goes next.
final class TigerPixels: Sendable {
    private let bytes: ColosseumBytes
    let width: Int
    let height: Int

    var skin: ColosseumBytes { bytes.part(0, width * height * 2) }
    var pelt: ColosseumBytes { bytes.part(width * height * 2, width * height) }
    var ways: ColosseumBytes { bytes.part(width * height * 3, width * height / 4) }

    fileprivate init?(colour: UnsafeRawBufferPointer, cover: UnsafeRawBufferPointer, box: TigerBox) {
        let first = colour.bindMemory(to: UInt8.self), second = cover.bindMemory(to: UInt8.self)
        guard let pixels = tailscode_pixels_reel(first.baseAddress, first.count, second.baseAddress, second.count, Int32(box.width), Int32(box.height))
        else { return nil }
        (width, height) = (box.width, box.height)
        bytes = ColosseumBytes(base: UnsafeRawPointer(pixels), count: width * height * 13 / 4, keeper: Keeper(pixels))
    }

    private final class Keeper {
        let pixels: UnsafeMutablePointer<UInt8>
        init(_ pixels: UnsafeMutablePointer<UInt8>) { self.pixels = pixels }
        deinit { tailscode_pixels_free(pixels) }
    }
}

/// All the films, read once from where the sculpted characters are: `tiger/leap.reel` beside `small/claude.cast`, and
/// `tiger/small/leap.reel` for a small window. There is no tiger at all unless every one of them is there.
struct TigerReels: Sendable {
    private let reels: [TigerClip: TigerReel]
    private let small: [TigerClip: TigerReel]

    subscript(_ clip: TigerClip) -> TigerReel { reels[clip]! }

    private init?() {
        func films(in folder: String) -> [TigerClip: TigerReel] {
            TigerClip.allCases.reduce(into: [:]) { reels, clip in
                reels[clip] = CastArt.bytes("\(folder)/\(clip.rawValue).reel").flatMap { TigerReel($0, of: clip) }
            }
        }
        (reels, small) = (films(in: "tiger"), films(in: "tiger/small"))
        guard TigerClip.allCases.allSatisfy({ reels[$0] != nil && small[$0]?.frames.count == reels[$0]?.frames.count }) else { return nil }
    }

    private static let shelf = Shelf()

    private final class Shelf: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: TigerReels?

        /// Looked for again until they are found, because an app says where they are after Core has been asked.
        func take() -> TigerReels? {
            lock.withLock {
                if kept == nil { kept = TigerReels() }
                return kept
            }
        }
    }

    static var shared: TigerReels? { shelf.take() }

    func pixels(of shot: TigerShot, isSmall: Bool) -> TigerPixels? { (isSmall ? small : reels)[shot.clip]?.pixels(of: shot.index) }
    /// How many pixels the strongest movement is between the two pictures of `view`.
    func reach(of view: TigerView) -> Double {
        guard view.follows, view.from.index < view.to.index else { return 0 }
        return self[view.from.clip].frames[view.from.index..<view.to.index].reduce(0) { $0 + $1.reach }
    }
    func grain(of shot: TigerShot) -> Double { self[shot.clip].grain }
    /// Where a picture lies on its canvas, in the pixels it was filmed in or in half as many each way.
    func box(of shot: TigerShot, isSmall: Bool) -> TigerBox { (isSmall ? small : reels)[shot.clip]!.frames[shot.index].box }
}
