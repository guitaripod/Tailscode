import Foundation

/// The tiger's picture at one moment: the two it is seen between.
struct TigerView: Sendable, Equatable {
    var from: TigerShot
    var to: TigerShot
    /// How much of the way from one to the other has gone.
    var share: Double
    /// Whether they are neighbours in one film, so that every bit goes the way it is known to go, rather than one picture
    /// giving way to another.
    var follows: Bool
    var facing: (from: Double, to: Double)

    static func == (a: TigerView, b: TigerView) -> Bool { a.from == b.from && a.to == b.to && a.share == b.share && a.follows == b.follows && a.facing == b.facing }
}

/// Which film of the tiger is on and how far into it, run at whatever rate its feet ask for, with the last picture of one
/// giving way to the first of the next.
struct TigerPlay: Sendable, Equatable {
    private(set) var clip = TigerClip.doze
    /// How far into the film it is, in seconds of it.
    private(set) var moment = 0.0
    private(set) var facing = 1.0
    /// What was seen last before this film, which way that looked, and how much of it has given way.
    private var before: TigerShot?
    private var beforeFacing = 1.0
    private var given = 1.0

    /// How many pictures of a film a second are worth having where it is seen.
    var most = 72.0

    /// How long the last picture of one film takes to become the first of the next.
    static let joint = 0.10

    /// Begins `clip`, `skips` seconds in.
    mutating func begin(_ clip: TigerClip, facing: Double, skips: Double = 0, of reels: TigerReels, cuts: Bool = false) {
        before = cuts ? nil : seen(of: reels)
        beforeFacing = self.facing
        given = cuts ? 1 : 0
        self.clip = clip
        self.facing = facing
        moment = min(max(0, skips), reels[clip].length)
    }

    /// Goes on by `passed` seconds, at `rate` times the film's own pace.
    mutating func go(_ passed: Double, rate: Double, of reels: TigerReels) {
        let length = reels[clip].length
        moment += passed * rate
        if clip.isRound { moment = moment.truncatingRemainder(dividingBy: length) } else { moment = min(moment, length) }
        guard given < 1 else { return }
        given = min(1, given + passed / Self.joint)
        if given >= 1 { before = nil }
    }

    func isOver(of reels: TigerReels) -> Bool { !clip.isRound && moment >= reels[clip].length }

    /// The picture that is nearest to what is seen.
    private func seen(of reels: TigerReels) -> TigerShot {
        if let before, given < 0.5 { return before }
        return nearest(reels[clip])
    }

    private func nearest(_ reel: TigerReel) -> TigerShot {
        let (index, next, share) = reel.place(at: moment, step: reel.step(most: most))
        return TigerShot(clip: clip, index: share > 0.5 ? next : index)
    }

    func view(of reels: TigerReels) -> TigerView {
        if let before {
            return TigerView(
                from: before, to: nearest(reels[clip]), share: ColosseumMath.smooth(given), follows: false, facing: (beforeFacing, facing))
        }
        let (index, next, share) = reels[clip].place(at: moment, step: reels[clip].step(most: most))
        return TigerView(from: TigerShot(clip: clip, index: index), to: TigerShot(clip: clip, index: next), share: share, follows: true, facing: (facing, facing))
    }

    /// The next few pictures there will be.
    func coming(_ count: Int, of reels: TigerReels) -> [TigerShot] {
        let last = reels[clip].frames.count - 1, step = reels[clip].step(most: most), index = reels[clip].place(at: moment, step: step).index
        return (1...count).compactMap { on in
            let next = index + step * on
            if next < last + step { return TigerShot(clip: clip, index: min(last, next)) }
            return clip.isRound ? TigerShot(clip: clip, index: min(last, (next - last - step) / step * step)) : nil
        }
    }
}
