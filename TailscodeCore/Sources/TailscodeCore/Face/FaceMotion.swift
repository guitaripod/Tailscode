import Foundation

/// One living face's motion: the pose it is easing into, the clocks that run at each pose's pace,
/// a pop when the face changes who it is, and the light its effort gives off, powering up and down
/// with the pose and transforming the character when the effort climbs (`FaceEvolution`), as the
/// area it stands in wears power (`Power.wear`). A client keeps one per face, asks it for a frame
/// each tick with the time and what the face should be doing, and draws the frame; everything that
/// moves is decided here, so a face acts the same on every desk.
public struct FaceMotion: Sendable {
    private let seed: UInt64
    private let offset: Double
    private var weights = PoseWeights()
    private var last: Double?
    private var beat = 0.0
    private var doneAge = 9.0
    private var who: Who?
    private var poppedAt = -9.0
    private var finishedAgo: Double?
    private var aura = AuraState()
    private var evolution: FaceEvolution?
    /// The level the light in the character stands at, on its way to the tier the face wears.
    private var level = 0.0
    private let room: AuraBounds?
    private let area: PowerArea
    var held: Power?
    /// Whether the aura moves with every frame that is asked for, each drawing running into the next, for a
    /// face held up to be looked at. Any other holds each of its drawings as an animator does, which is what
    /// lets a dozen of them burn at once.
    public var isFluid = false
    /// Whether the character, the one in its corner and what flies around them are all anybody draws of
    /// the face, so its aura is not worked out. It is a fighter's, whose corner is its left one.
    private let isBare: Bool

    /// The aura's own clocks: the tier drawn now, the one giving way to it and when it began to,
    /// how far its flames have climbed, and the power it burns at, which rises faster than it falls.
    private struct AuraState {
        var tier: PowerTier?
        var leaving: PowerTier?
        var changedAt = -9.0
        var rise = 0.0
        var charge = 0.0
        var drawn = FaceAura.none
        var drawnFor: AuraKey?
        var flashes = false
    }

    /// Everything a drawing of the aura is made from but the motion inside one: the drawing's place
    /// on the animator's sheet, what it wears, the tiers, the canvas, the character it burns around,
    /// and for a still face the power, which nothing else moves.
    private struct AuraKey: Hashable {
        var cel: Int
        var wear: PowerWear
        var tier: PowerTier?
        var leaving: PowerTier?
        var dark: Bool
        var still: Bool
        var fluid: Bool
        var power: Int
        var hero: BrandMark?
    }

    private struct Who: Equatable {
        let cast: FaceCast.Kind
        let hero: BrandMark?
        let corner: BrandMark?
    }

    /// A face whose blinks, glances and fidgets are its own, drawn from `seed` (a conversation's
    /// id), so two faces side by side never move in step, its aura kept inside `room`. It wears power
    /// as `area` does, following the person's setting as it changes unless it is given a `power` to
    /// hold. A `bare` one is all of that but the aura, for whoever draws a fire of its own behind
    /// it, with the one in the corner at its left.
    public init(seed: String, room: AuraBounds? = nil, area: PowerArea = .lists, power: Power? = nil, bare: Bool = false) {
        self.room = room
        self.area = area
        held = power
        isBare = bare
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
    /// or a first frame, lands it there at once. Under Reduce Motion the mark and its aura hold
    /// still, the aura still saying the effort. Only a face in `.send` plays a climb as a
    /// transformation, since a power-up is shown once, on the face lifted out for it; every other
    /// face takes the new tier's fire without a show, one on the keyboard with a flash and at once,
    /// since a finger may be past it by the time it lands, and one that has not been drawn for a while
    /// simply wears it. The light in one that has any stands at the tier of `crest`, or at `light` for whoever
    /// draws the fire apart and takes it off the crest. A face that is not `seen` as it is told of a new tier wears
    /// it at once: the picture it is found in when it is back is that one, never the tier it left.
    public mutating func frame(
        at time: Double, pose: FacePose, crest: AgentCrest?, dark: Bool, reduceMotion: Bool = false, light: PowerTier? = nil,
        seen: Bool = true, stands: ((BrandMark) -> Bool)? = nil
    ) -> FaceFrame {
        frame(at: time, pose: pose, cast: .agent(crest), dark: dark, reduceMotion: reduceMotion, light: light, seen: seen, stands: stands)
    }

    /// The frame at `time` for whoever `cast` puts on the face: an agent's crest, or Ironwit. A character that `stands`,
    /// which whoever draws the frame puts up from its sculpture, comes without the outline nobody would look at.
    public mutating func frame(
        at time: Double, pose: FacePose, cast: FaceCast, dark: Bool, reduceMotion: Bool = false, light: PowerTier? = nil,
        seen: Bool = true, stands: ((BrandMark) -> Bool)? = nil
    ) -> FaceFrame {
        let power = held ?? Power.current, wear = power.wear(area), transforms = area == .send
        let crest = cast.crest
        let ironwit = cast == .ironwit
        let time = FaceMotion.steady(time, after: last)
        var dt = last.map { time - $0 } ?? 0
        let landing = last == nil || dt < 0
        let unseen = !seen || dt > FaceMotion.unseen
        if landing {
            weights = PoseWeights(pose)
            beat = 0
            doneAge = finishedAgo ?? 9
            dt = 0
        }
        dt = min(dt, 0.1)
        last = time
        let ease = 1 - exp(-dt / 0.14)
        weights.lean(toward: pose, by: ease)
        let total = weights.total
        doneAge = weights[.done] > 0.5 ? doneAge + dt : 0
        let glee = 1 - FaceScene.smooth((doneAge - FaceScene.celebration) / 0.8)
        beat += dt * blend { FaceMotion.tempo($0, glee: glee) } / total
        let hero = crest?.hero, corner = crest?.corner
        let now = Who(cast: cast.kind, hero: hero, corner: corner)
        if let who, who != now {
            poppedAt = time
            aura.drawnFor = nil
        }
        who = now
        let charge = blend { $0.charge + ($0 == .done ? 0.6 * glee : 0) } / total
        let wanted: PowerTier? = ironwit ? nil : crest?.tier ?? .rest
        evolve(toward: wanted, at: time, landing: landing || reduceMotion || !transforms, power: power)
        let show = evolution.map { wear.instant($0, at: time) }
        stepAura(
            to: show.map { $0.hasLanded ? $0.to : $0.from } ?? wanted, charge: charge, at: time, dt: dt,
            landing: landing || reduceMotion || unseen)
        stepLevel(to: wear.isOn ? Double((light ?? aura.tier ?? .rest).rawValue) : 0, dt: dt, landing: landing || reduceMotion || unseen)
        aura.flashes = transforms || area == .keys
        aura.rise += dt * (blend { $0.pace + ($0 == .done ? 0.6 * glee : 0) } / total + (show.map(wear.style.show.heat) ?? 0))
        let doze = FaceMotion.doze(isDrawnFlat: ironwit || hero == nil)
        let opacity = 1 - doze.face * weights[.asleep] / total
        let heroAlpha = 1 - doze.hero * weights[.asleep] / total
        let heroInk: FaceInk = ironwit ? .iron : .hero
        if reduceMotion {
            let still = FaceScene(t: 0, weights: weights.shares, seed: seed, beat: 0, doneAge: 9, level: level)
            if ironwit {
                return FaceMotion.ironwit(still, start: .identity, rest: true, opacity: opacity, heroAlpha: heroAlpha)
            }
            return FaceFrame(
                hero: hero.map(FaceRigs.rest) ?? [], corner: corner.map(FaceRigs.rest) ?? [], sparks: [],
                sculpt: hero.map { .rest($0, glow: .of(still, still: true)) }, cornerSculpt: corner.map { .rest($0, glow: .of(still, still: true)) },
                aura: auraFrame(
                    body: { AuraBody.of(hero, x: hero.map { MarkAnatomy.of($0).cx } ?? 12, top: hero.map { MarkAnatomy.of($0).minY } ?? 4.5) },
                    scene: still, time: time, dark: dark, hero: hero, wear: wear, show: nil, still: true), opacity: opacity,
                heroAlpha: heroAlpha, heroInk: heroInk)
        }
        let t = time + offset
        let scene = FaceScene(
            t: t, weights: weights.shares, seed: seed, beat: beat, doneAge: doneAge, level: level)
        let pop = pop(age: time - poppedAt)
        var start = FaceAffine.scale(pop, pop, about: 12, 20)
        if ironwit {
            return FaceMotion.ironwit(scene, start: start, rest: false, opacity: opacity, heroAlpha: heroAlpha)
        }
        if let show { start = start.then(wear.hero(show, x: hero.map { MarkAnatomy.of($0).cx } ?? 12)) }
        let isStood = hero.map { stands?($0) ?? false } ?? false
        let posed = hero.map { FaceRigs.pose($0, scene: scene, minor: false, start: start, isStood: isStood) }
        let away = !isBare && (corner != nil || crest?.cornerInitial != nil) ? -1.0 : 1.0
        let sparks =
            show.map(wear.style.show.hidesSparks) == true
            ? [] : FaceSparks.make(scene, hero: hero, top: posed?.top ?? 5, x: posed?.x ?? 12, away: away, isStood: isStood)
        let small = corner.map { mark in
            let other = FaceScene(
                t: t + 3.3, weights: scene.weights, seed: seed ^ 0x5DEE_CE66_D1CE_4E5B, beat: beat,
                doneAge: doneAge, level: level)
            return FaceRigs.pose(mark, scene: other, minor: true, isStood: isStood && stands?(mark) == true)
        }
        var frame = FaceFrame(
            hero: posed?.shapes ?? [], corner: small?.shapes ?? [], sparks: sparks, sculpt: posed?.sculpt, cornerSculpt: small?.sculpt,
            aura: auraFrame(
                body: { AuraBody.of(hero, x: posed?.x ?? 12, top: posed?.top ?? 4.5) }, scene: scene, time: time,
                dark: dark, hero: hero, wear: wear, show: show, still: false), opacity: opacity,
            heroAlpha: heroAlpha, heroInk: heroInk)
        if let show {
            frame.burst = wear.burst(
                show, body: AuraBody.of(hero, x: posed?.x ?? 12, top: posed?.top ?? 4.5), seed: seed, dark: dark)
            frame.flash = hero == nil ? nil : wear.flash(show, dark: dark)
            frame.evolving = true
        }
        return frame
    }

    /// `time`, or the last frame's when it comes a hair before it: a frame drawn at once from the
    /// clock and the display's next tick, stamped when it was due, can disagree by a few
    /// milliseconds, and that is no new start that would land a transformation the moment it began.
    private static func steady(_ time: Double, after last: Double?) -> Double {
        guard let last, time < last, last - time < 0.05 else { return time }
        return last
    }

    /// Starts, steers or ends the show of the face transforming toward `wanted`: a climb past the
    /// tier the face wears or is changing into begins one, a further climb while it still gathers
    /// carries the same gather on to the higher tier, one after the blow starts another from the
    /// tier just reached, and a fall, a first frame, a still face or shows being switched off ends it.
    private mutating func evolve(toward wanted: PowerTier?, at time: Double, landing: Bool, power: Power) {
        if let show = evolution, time >= show.endsAt || time < show.began { evolution = nil }
        guard !landing, power.isOn(.send), let wanted, let worn = evolution?.to ?? aura.tier else {
            evolution = nil
            return
        }
        if wanted < worn {
            evolution = nil
            return
        }
        guard let move = power.moment(from: worn, to: wanted) else { return }
        if var show = evolution, time < show.landsAt {
            show.to = wanted
            show.move = move
            evolution = show
            return
        }
        evolution = FaceEvolution(from: worn, to: wanted, began: time, move: move)
    }

    /// Carries the aura toward `tier` at `charge`: a new tier takes over from the one drawn and
    /// the power eases toward the pose's, climbing in about a quarter of a second and settling in
    /// about half of one. A first frame or a still face lands both at once.
    private mutating func stepAura(to tier: PowerTier?, charge: Double, at time: Double, dt: Double, landing: Bool) {
        if landing || aura.tier == nil {
            aura.tier = tier
            aura.leaving = nil
            aura.charge = charge
            return
        }
        if tier != aura.tier {
            aura.leaving = aura.tier
            aura.tier = tier
            aura.changedAt = evolution.map { $0.to == tier ? min(time, $0.landsAt) : time } ?? time
        }
        let settle = charge > aura.charge ? 0.25 : 0.55
        aura.charge += (charge - aura.charge) * (1 - exp(-dt / settle))
        if time - aura.changedAt > FaceMotion.auraChange { aura.leaving = nil }
    }

    /// Lets the light climb to `target` in about half a second, or sink to it in twice that. A first frame or a still
    /// face has it there at once.
    private mutating func stepLevel(to target: Double, dt: Double, landing: Bool) {
        guard !landing else {
            level = target
            return
        }
        level += (target - level) * (1 - exp(-dt / (target > level ? 0.22 : 0.45)))
        if abs(target - level) < 0.004 { level = target }
    }

    /// How long a face may go undrawn before a change of tier it missed is simply worn when it is
    /// drawn again, rather than played late where nobody asked for it.
    static let unseen = 1.0

    /// The most drawings a second of an aura that moves with every frame, past any display's own rate.
    private static let fluid = 240.0

    /// How long one tier takes to give way to a lesser one, the power ebbing.
    static let auraChange = 0.7
    /// How long a greater tier takes to burst through the one it replaces, under its flash.
    static let auraBurst = 0.25

    /// The drawing of the aura for this instant: the one already drawn while its cel lasts and
    /// nothing it is made from has changed, or a new one.
    private mutating func auraFrame(
        body: () -> AuraBody, scene: FaceScene, time: Double, dark: Bool, hero: BrandMark?, wear: PowerWear,
        show: PowerShowInstant?, still: Bool
    ) -> FaceAura {
        guard !isBare, wear.isOn else { return .none }
        let sheet = still ? 0 : (aura.rise + offset) / PowerAuraInstant.cel, isFluid = isFluid && !still
        let key = AuraKey(
            cel: Int(floor(isFluid ? (time + offset) * FaceMotion.fluid : sheet)), wear: wear, tier: aura.tier,
            leaving: aura.leaving, dark: dark, still: still, fluid: isFluid,
            power: still ? Int((aura.charge * 1000).rounded()) : 0, hero: hero)
        if key == aura.drawnFor { return aura.drawn }
        var drawn = drawAura(
            body: body(), scene: scene, time: time, sheet: sheet, dark: dark, wear: wear, show: show, still: still)
        var hasher = Hasher()
        hasher.combine(seed)
        hasher.combine(key)
        if let room { drawn = drawn.inside(room) }
        drawn.drawing = drawn.isEmpty ? 0 : hasher.finalize()
        aura.drawn = drawn
        aura.drawnFor = key
        return drawn
    }

    /// The aura at this instant: the tier drawn now, and while it takes over, the one it replaces
    /// fading out under it; a tier that climbs flashes white and throws a ring as it arrives.
    private func drawAura(
        body: AuraBody, scene: FaceScene, time: Double, sheet: Double, dark: Bool, wear: PowerWear, show: PowerShowInstant?,
        still: Bool
    ) -> FaceAura {
        guard let tier = aura.tier else { return .none }
        let age = time - aura.changedAt
        let climbed = aura.flashes && aura.leaving.map { tier > $0 } ?? false
        let isQuick = climbed || area == .keys
        let k = aura.leaving == nil ? 1 : FaceScene.smooth(age / (isQuick ? FaceMotion.auraBurst : FaceMotion.auraChange))
        let flash = climbed && age >= 0 ? exp(-age / 0.12) * FaceScene.smooth(age / 0.04) : 0
        let charge = still ? aura.charge : show.map { wear.style.show.power(aura.charge, $0) } ?? aura.charge
        func drawing(_ tier: PowerTier, alpha: Double, flash: Double, flashAge: Double?) -> FaceAura {
            wear.aura(
                PowerAuraInstant(
                    tier: tier, body: body, scene: scene, rise: aura.rise, cel: Int(floor(sheet)),
                    flow: isFluid && !still ? sheet - floor(sheet) : nil, charge: charge, alpha: alpha,
                    flash: flash, flashAge: flashAge, dark: dark, still: still, reach: wear.reach(tier)))
        }
        var drawn = FaceAura.none
        if let leaving = aura.leaving, k < 1 { drawn = drawing(leaving, alpha: 1 - k, flash: 0, flashAge: nil) }
        return drawn + drawing(tier, alpha: k, flash: flash, flashAge: climbed ? age : nil)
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

    /// How often a face in `pose` is worth drawing on a phone as hot as `heat`: a hot one draws a
    /// third as often, so its agents go on living, and nil, for a face that holds still, is only for
    /// one at its limit or saving power.
    public static func frameRate(_ pose: FacePose, heat: ThermalState, savesPower: Bool) -> Double? {
        guard heat < .critical, !savesPower else { return nil }
        return heat == .serious ? ActivityTuning.frameRate / 3 : frameRate(pose)
    }

    /// A face held at `pose` without motion: the marks as they are drawn and the aura its effort
    /// gives off in the pose, held in one drawing, for a picture that is drawn once.
    public static func still(
        _ pose: FacePose, crest: AgentCrest?, dark: Bool, area: PowerArea = .lists, power: Power? = nil
    ) -> FaceFrame {
        still(pose, cast: .agent(crest), dark: dark, area: area, power: power)
    }

    /// Whoever `cast` puts on the face, held at `pose` without motion, its aura kept inside `room`.
    public static func still(
        _ pose: FacePose, cast: FaceCast, dark: Bool, room: AuraBounds? = nil, area: PowerArea = .lists, power: Power? = nil
    ) -> FaceFrame {
        var motion = FaceMotion(seed: "", room: room, area: area, power: power)
        return motion.frame(at: 0, pose: pose, cast: cast, dark: dark, reduceMotion: true)
    }

    /// How far a settled face steps back, whole and its main character besides. A drawing fades by half and is
    /// still a drawing; a body the page shows through is a ghost, so a sculpture only dims, and what says it
    /// sleeps is its closed eyes.
    static func doze(isDrawnFlat: Bool) -> (face: Double, hero: Double) {
        isDrawnFlat ? (0.42, 0.12) : (0.2, 0)
    }

    /// Ironwit posed in `scene`, his fire and the embers up his pipe with him, and what
    /// floats around anyone in the pose; held at his outline when `rest`.
    private static func ironwit(
        _ scene: FaceScene, start: FaceAffine, rest: Bool, opacity: Double, heroAlpha: Double
    ) -> FaceFrame {
        let start = FaceAffine.scale(1.12, 1.12, about: 12, 11.5).then(start)
        var pen = FacePen()
        pen.map = start
        var d = rest ? IronwitRig.Dials() : IronwitRig.dials(scene)
        if rest { d.glow = 0.9 }
        let awake = (1 - scene.w(.asleep)) * (1 - scene.w(.done))
        let open = rest ? d.open : d.open * (1 - scene.blink() * awake)
        IronwitRig.draw(d, open: open, into: &pen)
        var sparks: [FaceSpark] = []
        IronwitRig.glow(d, open: open, scene: scene, start: start, into: &sparks)
        if !rest {
            sparks += FaceSparks.make(
                scene, hero: nil, top: 11.5 + (IronwitRig.top(d) - 11.5) * 1.12, x: 12 + d.x, away: 1,
                thinkingDots: false)
        }
        return FaceFrame(
            hero: pen.shapes, corner: [], sparks: sparks, aura: .none, opacity: opacity, heroAlpha: heroAlpha,
            heroInk: .iron)
    }

    private func blend(_ value: (FacePose) -> Double) -> Double {
        var sum = 0.0
        for index in 0..<FacePose.count {
            guard let pose = FacePose(rawValue: index), weights[pose] != 0 else { continue }
            sum += weights[pose] * value(pose)
        }
        return sum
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

    /// The scale a face that has just changed who it is springs back to full size through, over a
    /// third of a second.
    private func pop(age: Double) -> Double {
        guard age >= 0, age < 0.32 else { return 1 }
        let x = age / 0.32 - 1
        return 0.7 + 0.3 * (1 + 2.7 * x * x * x + 1.7 * x * x)
    }
}

/// Who a face is: an agent wearing its crest, or Ironwit, who is nobody's mark and
/// keeps watch over the board.
public enum FaceCast: Sendable, Equatable {
    case agent(AgentCrest?)
    case ironwit

    var crest: AgentCrest? {
        if case .agent(let crest) = self { return crest }
        return nil
    }

    enum Kind: Equatable { case agent, ironwit }

    var kind: Kind { self == .ironwit ? .ironwit : .agent }

    /// What a screen reader says before an empty board's words: who keeps it.
    public static var keeperSpoken: String { Localized.text("Ironwit keeps watch.") }
}
