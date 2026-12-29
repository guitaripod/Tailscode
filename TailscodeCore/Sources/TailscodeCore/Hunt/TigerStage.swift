import Foundation

/// Reads the tiger's pictures a few ahead of when they are wanted, on a thread of its own, and keeps the latest of them: a
/// stride and a breath go round and round, and are read once.
final class TigerReader: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: Set<TigerShot> = []
    private var read: [TigerShot: TigerPixels] = [:]
    private var shelf: [TigerShot: (pixels: TigerPixels, used: Int)] = [:]
    private var uses = 0
    private var isSmall = false
    private let queue = DispatchQueue(label: "colosseum.tiger", qos: .userInitiated)
    /// Whether one that is asked for is read at once by whoever asks, for a picture made with nobody waiting.
    let isPatient: Bool

    init(isPatient: Bool) { self.isPatient = isPatient }

    /// The picture if it has been read, and its being read if it has not.
    func take(_ shot: TigerShot, from reels: TigerReels) -> TigerPixels? {
        if isPatient { return reels.pixels(of: shot, isSmall: isSmall) }
        expect(shot, from: reels)
        return lock.withLock {
            guard let pixels = read.removeValue(forKey: shot) else { return nil }
            asked.remove(shot)
            shelve(pixels, of: shot)
            return pixels
        }
    }

    /// Every film that goes round, at as many pictures a second as it is shown with.
    private static func room(isSmall: Bool) -> Int { isSmall ? 20 << 20 : 56 << 20 }

    /// Keeps a picture for the next time round, in place of whatever was not wanted for the longest.
    private func shelve(_ pixels: TigerPixels, of shot: TigerShot) {
        guard shot.clip.isRound else { return }
        uses += 1
        shelf[shot] = (pixels, uses)
        let room = Self.room(isSmall: isSmall) / pixels.bytes.count
        while shelf.count > room, let oldest = shelf.min(by: { $0.value.used < $1.value.used })?.key { shelf[oldest] = nil }
    }

    /// Lets go of everything, and reads what comes for how large it is seen.
    func fit(isSmall: Bool) {
        lock.withLock {
            guard self.isSmall != isSmall else { return }
            self.isSmall = isSmall
            (asked, read, shelf) = ([], [:], [:])
        }
    }

    /// Whether a picture can be had now.
    func has(_ shot: TigerShot) -> Bool { isPatient || lock.withLock { read[shot] != nil } }

    /// Has a picture read before it is wanted.
    func expect(_ shot: TigerShot, from reels: TigerReels) {
        guard !isPatient else { return }
        let reads = lock.withLock { () -> Bool in
            guard asked.insert(shot).inserted else { return false }
            guard let known = shelf[shot] else { return true }
            read[shot] = known.pixels
            return false
        }
        guard reads else { return }
        queue.async { [weak self] in
            guard let self, let isSmall = lock.withLock({ asked.contains(shot) ? self.isSmall : nil }) else { return }
            let pixels = reels.pixels(of: shot, isSmall: isSmall)
            lock.withLock { if asked.contains(shot), self.isSmall == isSmall { read[shot] = pixels } }
        }
    }

    /// Lets go of whatever was read, or is about to be, for anything but these.
    func keep(_ shots: Set<TigerShot>) {
        guard !isPatient else { return }
        lock.withLock {
            guard !asked.isSubset(of: shots) else { return }
            asked.formIntersection(shots)
            read = read.filter { shots.contains($0.key) }
        }
    }
}

/// The two pictures the tiger is seen between, as far as they are on the GPU: a texture with room for two, of which the
/// one that is no longer wanted is written over. Each comes over once, however many frames are drawn from it. It belongs
/// to whoever draws.
final class TigerStage {
    /// How the tiger is drawn from what is there.
    struct Showing: Equatable {
        /// How much of the picture in the second place is seen, `0...1`, the rest being the one in the first.
        var share: Double
        /// `1` where every bit goes from the first to the second, `-1` the other way round, `0` where one gives way to the
        /// other.
        var follows: Double
        /// How many pixels the strongest movement between them is.
        var reach: Double
        /// How many pixels a height of the tiger is in each, and which way it is turned there.
        var grain: SIMD2<Double>
        var facing: SIMD2<Double>
    }

    private let reader: TigerReader
    private var places: (TigerShot?, TigerShot?) = (nil, nil)
    private var last: Showing?
    /// What was asked for and has not come yet. It is seen even if the tiger has gone on by then, so that one who reads
    /// slower than it moves still sees it move.
    private var awaited: TigerView?
    /// How many pictures are read before they are wanted.
    private static let ahead = 4

    init(isPatient: Bool = false) { reader = TigerReader(isPatient: isPatient) }

    /// Whether it is seen no larger than a fingertip, for which a quarter of every picture is enough.
    var isSmall = false {
        didSet {
            guard isSmall != oldValue else { return }
            reader.fit(isSmall: isSmall)
            lose()
        }
    }

    /// The GPU lost everything.
    func lose() {
        places = (nil, nil)
        last = nil
        awaited = nil
    }

    /// Sees to it that both pictures of `view` are there, and answers how it is drawn from them: from what was seen last
    /// for as long as one of them is still being read, or from what was asked for before once that is there. Nil while
    /// there is nothing to draw it from.
    func send(_ view: TigerView, of reels: TigerReels, coming: [TigerShot], into frame: inout ColosseumFrame) -> Showing? {
        let coming = coming.prefix(Self.ahead), wanted = [view] + (awaited.map { [$0] } ?? [])
        reader.keep(Set(coming + wanted.flatMap { [$0.from, $0.to] }))
        let seen = wanted.first { bring($0, of: reels, into: &frame) }
        for shot in coming where shot != places.0 && shot != places.1 { reader.expect(shot, from: reels) }
        awaited = seen == view ? nil : (seen == nil ? awaited : nil) ?? view
        if let seen { last = showing(seen, of: reels) }
        return last
    }

    private func showing(_ view: TigerView, of reels: TigerReels) -> Showing {
        let isTurned = places.0 != view.from, share = view.from == view.to ? 0 : view.share
        return Showing(
            share: isTurned ? 1 - share : share, follows: view.follows ? (isTurned ? -1 : 1) : 0, reach: reels.reach(of: view),
            grain: isTurned ? SIMD2(reels.grain(of: view.to), reels.grain(of: view.from)) : SIMD2(reels.grain(of: view.from), reels.grain(of: view.to)),
            facing: isTurned ? SIMD2(view.facing.to, view.facing.from) : SIMD2(view.facing.from, view.facing.to))
    }

    private func bring(_ view: TigerView, of reels: TigerReels, into frame: inout ColosseumFrame) -> Bool {
        let hasFrom = places.0 == view.from || places.1 == view.from, hasTo = places.0 == view.to || places.1 == view.to
        if hasFrom, hasTo { return true }
        if view.from == view.to {
            guard let pixels = reader.take(view.from, from: reels) else { return false }
            put(pixels, of: view.from, second: false, into: &frame)
            return true
        }
        if hasFrom || hasTo {
            let kept = hasFrom ? view.from : view.to, wanted = hasFrom ? view.to : view.from
            guard let pixels = reader.take(wanted, from: reels) else { return false }
            put(pixels, of: wanted, second: places.0 == kept, into: &frame)
            return true
        }
        reader.expect(view.from, from: reels)
        reader.expect(view.to, from: reels)
        guard reader.has(view.from), reader.has(view.to), let first = reader.take(view.from, from: reels), let second = reader.take(view.to, from: reels) else { return false }
        put(first, of: view.from, second: false, into: &frame)
        put(second, of: view.to, second: true, into: &frame)
        return true
    }

    private func put(_ pixels: TigerPixels, of shot: TigerShot, second: Bool, into frame: inout ColosseumFrame) {
        if second { places.1 = shot } else { places.0 = shot }
        let wide = pixels.width, tall = pixels.height, all = pixels.bytes, colours = wide * tall * 4
        func lay(_ part: ColosseumBytes, row: Int, rows: Int, ends: Bool) {
            frame.pictures.append(ColosseumPicture(texture: .tiger, width: wide, height: tall * 3, row: row, rows: rows, pixels: part, ends: ends))
        }
        lay(all.part(0, colours), row: second ? tall : 0, rows: tall, ends: false)
        lay(all.part(colours, colours / 2), row: tall * 2 + (second ? tall / 2 : 0), rows: tall / 2, ends: true)
    }
}
