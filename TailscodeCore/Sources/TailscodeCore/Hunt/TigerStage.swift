import Foundation

/// Reads the tiger's pictures a few ahead of when they are wanted, on a thread of its own.
final class TigerReader: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: Set<TigerShot> = []
    private var read: [TigerShot: TigerPixels] = [:]
    private var isSmall = false
    private let queue = DispatchQueue(label: "colosseum.tiger", qos: .userInitiated)
    /// Whether one that is asked for is read at once by whoever asks, for a picture made with nobody waiting.
    let isPatient: Bool

    init(isPatient: Bool) { self.isPatient = isPatient }

    /// The picture if it has been read, and its being read if it has not.
    func take(_ shot: TigerShot, from reels: TigerReels) -> TigerPixels? {
        if isPatient { return reels.pixels(of: shot, isSmall: isSmall) }
        let (pixels, reads) = lock.withLock { () -> (TigerPixels?, Bool) in
            if let pixels = read.removeValue(forKey: shot) {
                asked.remove(shot)
                return (pixels, false)
            }
            return (nil, asked.insert(shot).inserted)
        }
        guard reads else { return pixels }
        queue.async { [weak self] in
            guard let self, let isSmall = lock.withLock({ asked.contains(shot) ? self.isSmall : nil }) else { return }
            let pixels = reels.pixels(of: shot, isSmall: isSmall)
            lock.withLock { if asked.contains(shot), self.isSmall == isSmall { read[shot] = pixels } }
        }
        return nil
    }

    /// Lets go of everything, and reads what comes for how large it is seen.
    func fit(isSmall: Bool) {
        lock.withLock {
            guard self.isSmall != isSmall else { return }
            self.isSmall = isSmall
            (asked, read) = ([], [:])
        }
    }

    /// Lets go of whatever was read, or is about to be, for anything but these.
    func keep(_ shots: [TigerShot]) {
        guard !isPatient else { return }
        lock.withLock {
            guard !asked.allSatisfy(shots.contains) else { return }
            asked = asked.filter(shots.contains)
            read = read.filter { shots.contains($0.key) }
        }
    }
}

/// The tiger's pictures as far as they are on the GPU: a sheet with room for every film that goes round, where each lies as
/// large as it is until its place is needed for another and it was not wanted for the longest. A stride is read once and
/// sent once, however often it goes round. It belongs to whoever draws.
final class TigerStage {
    /// How the tiger is drawn from what is there: from the first of two pictures to the second.
    struct Showing: Equatable {
        /// One picture, as large as the films' canvas would have it.
        struct Picture: Equatable {
            /// How many pixels a height of the tiger is in it, and which way it is turned there.
            var grain: Double
            var facing: Double
            /// Where it lies on the canvas, and on the sheet.
            var box: TigerBox
            var place: SIMD2<Int>
            /// Whether it is out of a film for a small window, whose canvas is half as large each way.
            var isSmall: Bool
        }

        /// How much of the second is seen, `0...1`, the rest being the first.
        var share: Double
        /// Whether every bit goes from the first to the second, rather than one giving way to the other.
        var follows: Bool
        /// How many pixels of the canvas the strongest movement between them is.
        var reach: Double
        var from: Picture
        var to: Picture
        var sheet: SIMD2<Int>
    }

    private let reader: TigerReader
    private var shelves: ColosseumShelves
    private var held: [TigerShot: (place: SIMD2<Int>, used: Int)] = [:]
    private var turn = 0
    private var last: (view: TigerView, showing: Showing)?
    /// What was asked for and has not come yet. It is seen even if the tiger has gone on by then, so that one who reads
    /// slower than it moves still sees it move.
    private var awaited: TigerView?
    /// How many pictures are read before they are wanted.
    private static let ahead = 4

    init(isPatient: Bool = false) {
        reader = TigerReader(isPatient: isPatient)
        shelves = Self.sheet(isSmall: false)
    }

    /// Room for the stride, the gallop and the breath of a tiger that is awake, all at once, and in a small window for every
    /// picture there is, because such a window stands on a screen all day: each is read once there and never again.
    static func sheet(isSmall: Bool) -> ColosseumShelves { isSmall ? ColosseumShelves(width: 2048, height: 4096) : ColosseumShelves(width: 4096, height: 2560) }

    /// Whether it is seen so small that a quarter of every picture is enough.
    var isSmall = false {
        didSet {
            guard isSmall != oldValue else { return }
            reader.fit(isSmall: isSmall)
            lose()
        }
    }

    /// The GPU lost everything.
    func lose() {
        shelves = Self.sheet(isSmall: isSmall)
        held = [:]
        last = nil
        awaited = nil
    }

    /// Sees to it that both pictures of `view` are there, and answers how it is drawn from them: from what was seen last
    /// for as long as one of them is still being read, or from what was asked for before once that is there. Nil while
    /// there is nothing to draw it from.
    func send(_ view: TigerView, of reels: TigerReels, coming: [TigerShot], into frame: inout ColosseumFrame) -> Showing? {
        turn += 1
        var wanted = [view.from, view.to]
        if let awaited { wanted += [awaited.from, awaited.to] }
        let next = coming.prefix(Self.ahead)
        reader.keep(wanted + next)
        for shot in wanted { bring(shot, of: reels, into: &frame) }
        let sent = frame.pictures.count
        for shot in next where frame.pictures.count == sent { bring(shot, of: reels, into: &frame) }
        let seen = isHere(view) ? view : awaited.flatMap { isHere($0) ? $0 : nil }
        awaited = seen == view ? nil : (seen == nil ? awaited : nil) ?? view
        if let seen { last = (seen, showing(seen, of: reels)) }
        return last?.showing
    }

    private func isHere(_ view: TigerView) -> Bool { held[view.from] != nil && held[view.to] != nil }

    private func showing(_ view: TigerView, of reels: TigerReels) -> Showing {
        func picture(_ shot: TigerShot, _ facing: Double) -> Showing.Picture {
            Showing.Picture(grain: reels.grain(of: shot) * (isSmall ? 0.5 : 1), facing: facing, box: reels.box(of: shot, isSmall: isSmall), place: held[shot]!.place, isSmall: isSmall)
        }
        return Showing(
            share: view.from == view.to ? 0 : view.share, follows: view.follows, reach: reels.reach(of: view) * (isSmall ? 0.5 : 1),
            from: picture(view.from, view.facing.from), to: picture(view.to, view.facing.to), sheet: SIMD2(shelves.width, shelves.height))
    }

    /// Has a picture on the sheet, or on its way there.
    private func bring(_ shot: TigerShot, of reels: TigerReels, into frame: inout ColosseumFrame) {
        guard held[shot] == nil else { return held[shot]!.used = turn }
        guard let pixels = reader.take(shot, from: reels), let place = clear(pixels.width, pixels.height) else { return }
        held[shot] = (place, turn)
        func lay(_ texture: ColosseumTexture, _ part: ColosseumBytes, over less: Int, under rows: Int = 0) {
            let isWhole = texture == .tiger
            frame.pictures.append(
                ColosseumPicture(
                    texture: texture, width: shelves.width / (isWhole ? 1 : 2), height: isWhole ? shelves.height : shelves.height * 3 / 4, row: rows + place.y / less,
                    rows: pixels.height / less, pixels: part, ends: true, part: (place.x / less, pixels.width / less), depth: isWhole ? 2 : 4))
        }
        lay(.tiger, pixels.skin, over: 1)
        lay(.pelt, pixels.pelt, over: 2)
        lay(.pelt, pixels.ways, over: 4, under: shelves.height / 2)
    }

    /// A place of that size, made where there is none by letting go of whatever was not wanted for the longest and is not
    /// seen now.
    private func clear(_ width: Int, _ height: Int) -> SIMD2<Int>? {
        while true {
            if let spot = shelves.spot(width, height) { return SIMD2(spot.x, spot.y) }
            guard let oldest = held.filter({ $0.value.used < turn && $0.key != last?.view.from && $0.key != last?.view.to }).min(by: { $0.value.used < $1.value.used })
            else { return nil }
            held[oldest.key] = nil
            shelves.release(x: oldest.value.place.x, y: oldest.value.place.y)
        }
    }
}
