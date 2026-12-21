import Foundation

/// One living face's motion: the pose it is easing into, the clocks that run at each pose's pace,
/// and a pop when the face changes who it is. A client keeps one per face, asks it for a frame each
/// tick with the time and what the face should be doing, and draws the frame; everything that
/// moves is decided here, so a face acts the same on every desk.
public struct FaceMotion: Sendable {
    private let seed: UInt64
    private let offset: Double
    private var weights: [Double] = Array(repeating: 0, count: FacePose.allCases.count)
    private var last: Double?
    private var spin = 0.0
    private var beat = 0.0
    private var sweepAt = 0.0
    private var doneAge = 9.0
    private var who: Who?
    private var poppedAt = -9.0
    private var finishedAgo: Double?

    private struct Who: Equatable {
        let cast: FaceCast.Kind
        let hero: BrandMark?
        let corner: BrandMark?
    }

    /// A face whose blinks, glances and fidgets are its own, drawn from `seed` (a conversation's
    /// id), so two faces side by side never move in step.
    public init(seed: String) {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in seed.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        self.seed = hash
        offset = FaceScene.unit(hash, 99, 0) * 997
    }

    /// The frame at `time` seconds on any steady clock for a face that should be doing `pose`.
    /// The face eases into a new pose over about a fifth of a second; a clock that runs backwards,
    /// or a first frame, lands it there at once. Under Reduce Motion the mark holds still and only
    /// the tile says the pose.
    public mutating func frame(
        at time: Double, pose: FacePose, crest: AgentCrest?, dark: Bool, reduceMotion: Bool = false
    ) -> FaceFrame {
        frame(at: time, pose: pose, cast: .agent(crest), dark: dark, reduceMotion: reduceMotion)
    }

    /// The frame at `time` for whoever `cast` puts on the tile: an agent's crest, or Megatron.
    public mutating func frame(
        at time: Double, pose: FacePose, cast: FaceCast, dark: Bool, reduceMotion: Bool = false
    ) -> FaceFrame {
        let crest = cast.crest
        let megatron = cast == .megatron
        var dt = last.map { time - $0 } ?? 0
        if last == nil || dt < 0 {
            weights = FacePose.allCases.map { $0 == pose ? 1 : 0 }
            spin = 0
            beat = 0
            sweepAt = 0
            doneAge = finishedAgo ?? 9
            dt = 0
        }
        dt = min(dt, 0.1)
        last = time
        let ease = 1 - exp(-dt / 0.14)
        for index in weights.indices {
            weights[index] += ((index == pose.rawValue ? 1 : 0) - weights[index]) * ease
        }
        let total = weights.reduce(0, +)
        doneAge = weights[FacePose.done.rawValue] > 0.5 ? doneAge + dt : 0
        let glee = 1 - FaceScene.smooth((doneAge - FaceScene.celebration) / 0.8)
        beat += dt * blend { FaceMotion.tempo($0, glee: glee) } / total
        spin += dt * blend { FaceMotion.spinRate($0, glee: glee) } / total
        sweepAt += dt * blend { $0.sweeps } / total
        let hero = crest?.hero, corner = crest?.corner
        let now = Who(cast: cast.kind, hero: hero, corner: corner)
        if let who, who != now { poppedAt = time }
        who = now
        let tile = tile(dark: dark, total: total, still: reduceMotion, own: megatron ? .steel : .crest)
        let heroAlpha = 1 - 0.12 * weights[FacePose.asleep.rawValue] / total
        let heroInk: FaceInk = megatron ? .steel : .hero
        if reduceMotion {
            if megatron {
                let still = FaceScene(t: 0, weights: weights.map { $0 / total }, seed: seed, spin: 0, beat: 0, doneAge: 9)
                return FaceMotion.megatron(still, start: .identity, rest: true, tile: tile, heroAlpha: heroAlpha)
            }
            return FaceFrame(
                hero: hero.map(FaceRigs.rest) ?? [], corner: corner.map(FaceRigs.rest) ?? [], sparks: [], tile: tile,
                heroAlpha: heroAlpha, heroInk: heroInk)
        }
        let t = time + offset
        let scene = FaceScene(
            t: t, weights: weights.map { $0 / total }, seed: seed, spin: spin, beat: beat, doneAge: doneAge)
        let pop = pop(age: time - poppedAt)
        let start = FaceAffine.scale(pop, pop, about: 12, 20)
        if megatron { return FaceMotion.megatron(scene, start: start, rest: false, tile: tile, heroAlpha: heroAlpha) }
        let posed = hero.map { FaceRigs.pose($0, scene: scene, minor: false, start: start) }
        let away = corner != nil || crest?.cornerInitial != nil ? -1.0 : 1.0
        let sparks = FaceSparks.make(scene, hero: hero, top: posed?.top ?? 5, x: posed?.x ?? 12, away: away)
        let cornerShapes = corner.map { mark in
            let other = FaceScene(
                t: t + 3.3, weights: scene.weights, seed: seed ^ 0x5DEE_CE66_D1CE_4E5B, spin: spin * 0.8, beat: beat,
                doneAge: doneAge)
            return FaceRigs.pose(mark, scene: other, minor: true).shapes
        }
        return FaceFrame(
            hero: posed?.shapes ?? [], corner: cornerShapes ?? [], sparks: sparks, tile: tile, heroAlpha: heroAlpha,
            heroInk: heroInk)
    }

    /// Tells a face first shown done how long ago its agent finished, so one that finished a
    /// moment ago still celebrates and one that finished long since rests content. A face that
    /// sees the agent finish while it is on screen celebrates without being told.
    public mutating func finished(ago seconds: Double) {
        finishedAgo = max(0, seconds)
        if last == nil { doneAge = finishedAgo ?? 9 }
    }

    /// How often a face in `pose` is worth drawing: the one tempo every mark moves at, and a third
    /// of it for a sleeper, whose slow breath no eye can tell from thirty frames.
    public static func frameRate(_ pose: FacePose) -> Double {
        pose == .asleep ? ActivityTuning.frameRate / 3 : ActivityTuning.frameRate
    }

    /// A face held at `pose` without motion: the marks as they are drawn and the tile lit for the
    /// pose, for a picture that is drawn once.
    public static func still(_ pose: FacePose, crest: AgentCrest?, dark: Bool) -> FaceFrame {
        still(pose, cast: .agent(crest), dark: dark)
    }

    /// Whoever `cast` puts on the tile, held at `pose` without motion.
    public static func still(_ pose: FacePose, cast: FaceCast, dark: Bool) -> FaceFrame {
        var motion = FaceMotion(seed: "")
        return motion.frame(at: 0, pose: pose, cast: cast, dark: dark, reduceMotion: true)
    }

    /// Megatron posed in `scene`, his visor's light and his crest's neurons with him, and what
    /// floats around anyone in the pose; held at his outline when `rest`.
    private static func megatron(
        _ scene: FaceScene, start: FaceAffine, rest: Bool, tile: FaceTile, heroAlpha: Double
    ) -> FaceFrame {
        let start = FaceAffine.scale(1.12, 1.12, about: 12, 11.5).then(start)
        var pen = FacePen()
        pen.map = start
        var d = rest ? MegatronRig.Dials() : MegatronRig.dials(scene)
        if rest { d.glow = 0.9 }
        let awake = (1 - scene.w(.asleep)) * (1 - scene.w(.done))
        let open = rest ? d.open : d.open * (1 - scene.blink() * awake)
        MegatronRig.draw(d, open: open, into: &pen)
        var sparks: [FaceSpark] = []
        MegatronRig.glow(d, open: open, scene: scene, start: start, into: &sparks)
        if !rest {
            sparks += FaceSparks.make(
                scene, hero: nil, top: 11.5 + (MegatronRig.top(d) - 11.5) * 1.12, x: 12 + d.x, away: 1,
                thinkingDots: false)
        }
        return FaceFrame(hero: pen.shapes, corner: [], sparks: sparks, tile: tile, heroAlpha: heroAlpha, heroInk: .steel)
    }

    private func blend(_ value: (FacePose) -> Double) -> Double {
        FacePose.allCases.reduce(0) { $0 + weights[$1.rawValue] * value($1) }
    }

    /// The beats a second the pose moves its pieces and warps to.
    private static func tempo(_ pose: FacePose, glee: Double) -> Double {
        switch pose {
        case .idle: return 0.5
        case .thinking: return 0.6
        case .working: return 1.6
        case .waiting: return 1.0
        case .done: return 0.5 + 1.3 * glee
        case .error: return 0.4
        case .asleep: return 0.2
        }
    }

    /// The turns a second a mark that spins turns at in the pose.
    private static func spinRate(_ pose: FacePose, glee: Double) -> Double {
        switch pose {
        case .idle: return 0.05
        case .thinking: return 0.6
        case .working: return 2.0
        case .waiting: return 0.25
        case .done: return 0.05 + 2.95 * glee
        case .error, .asleep: return 0
        }
    }

    /// The scale a face that has just changed who it is springs back to full size through, over a
    /// third of a second.
    private func pop(age: Double) -> Double {
        guard age >= 0, age < 0.32 else { return 1 }
        let x = age / 0.32 - 1
        return 0.7 + 0.3 * (1 + 2.7 * x * x * x + 1.7 * x * x)
    }

    private func tile(dark: Bool, total: Double, still: Bool, own: FaceInk) -> FaceTile {
        var tint: [FaceInk: Double] = [:]
        var top = 0.0, bottom = 0.0, edge = 0.0, width = 0.0, sweep = 0.0
        for pose in FacePose.allCases {
            let w = weights[pose.rawValue] / total
            guard w > 0.002 else { continue }
            tint[pose.tint == .crest ? own : pose.tint, default: 0] += w
            let quiet = pose == .asleep
            top += w * (quiet ? (dark ? 0.14 : 0.08) : (dark ? 0.28 : 0.17))
            bottom += w * (quiet ? (dark ? 0.08 : 0.05) : (dark ? 0.17 : 0.1))
            edge += w * (quiet ? 0.32 : pose.holds ? 0.9 : (dark ? 0.5 : 0.42))
            width += w * (pose.holds ? 2 : 1)
            sweep += w * (pose.sweeps > 0 ? 1 : 0)
        }
        let shown = tint.values.reduce(0, +)
        if shown > 0 { for key in tint.keys { tint[key] = (tint[key] ?? 0) / shown } }
        return FaceTile(
            tint: tint, top: top, bottom: bottom, edge: edge, edgeWidth: width, sweep: still ? 0 : sweep * 0.95,
            sweepAt: sweepAt, opacity: 1 - 0.42 * weights[FacePose.asleep.rawValue] / total)
    }
}

/// Who stands on a face's tile: an agent wearing its crest, or Megatron, who is nobody's mark and
/// keeps watch over the board.
public enum FaceCast: Sendable, Equatable {
    case agent(AgentCrest?)
    case megatron

    var crest: AgentCrest? {
        if case .agent(let crest) = self { return crest }
        return nil
    }

    enum Kind: Equatable { case agent, megatron }

    var kind: Kind { self == .megatron ? .megatron : .agent }

    /// What a screen reader says before an empty board's words: who keeps it.
    public static var keeperSpoken: String { Localized.text("Megatron keeps watch.") }
}
