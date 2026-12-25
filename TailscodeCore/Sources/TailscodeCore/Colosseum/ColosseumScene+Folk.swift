import CodingAgentKit
import Foundation

/// A fighter as it stands at one moment: where its move puts it, bent further by how it stands, and
/// how much of it is there.
struct ColosseumBody {
    var place: ColosseumPlace
    var size: Double
    var alpha = 1.0
    /// How drained of colour it is.
    var ghost = 0.0
    var flash = 0.0
    /// Off the ground beyond what its move lifts it, in points.
    var up = 0.0
    var ground: Double

    var feet: ColosseumPoint { place.point.offset(0, -up) }

    /// A point `x` ahead and `y` up of its feet, in its own sizes, turned as it is turned.
    func at(_ x: Double, _ y: Double) -> ColosseumPoint {
        let dx = x * place.facing * size * place.wide, dy = -y * size * place.tall
        let s = sin(place.tilt), c = cos(place.tilt)
        return feet.offset(dx * c - dy * s, dx * s + dy * c)
    }

    var middle: ColosseumPoint { at(0, 0.5) }
}

/// How a thing is held: where its grip is, in fighter sizes ahead of and above the feet, how it is
/// turned, and how it shines.
struct ColosseumGrip {
    var x: Double
    var y: Double
    var turn: Double
    var glow = 1.0
    var isBehind = false

    static func mix(_ a: ColosseumGrip, _ b: ColosseumGrip, _ k: Double) -> ColosseumGrip {
        ColosseumGrip(
            x: ColosseumMath.mix(a.x, b.x, k), y: ColosseumMath.mix(a.y, b.y, k), turn: ColosseumMath.mix(a.turn, b.turn, k),
            glow: ColosseumMath.mix(a.glow, b.glow, k), isBehind: k < 0.5 ? a.isBehind : b.isBehind)
    }
}

extension ColosseumScene {
    /// One agent with its helpers: the shadow, the fire its effort gives off, the thing it works
    /// with, its face and whatever its state wraps it in.
    mutating func fighter(_ index: Int) {
        let fighter = war.fighters[index]
        guard let isle = stands[fighter.slot]?.live(at: time) ?? war.isle(fighter.slot), time >= fighter.act.start || fighter.act.move != .arrive
        else { return }
        let body = body(of: fighter, on: isle)
        guard body.alpha > 0.004 else { return }
        helpers(of: index, fighter, on: isle)
        shadow(body)
        aura(fighter, body)
        if fighter.act.move.isCall { hold(fighter, body, on: isle) }
        rush(fighter, body)
        if let gear = fighter.gear { tool(gear, fighter, body) }
        face(sheet.cell(fighter.slot), body, bevel: 1)
        let warmth = fighter.stance == .knockout ? 0.12 : 0.42
        if !body.place.behind {
            canvas.lamp(
                body.middle.x, body.middle.y, body.size * 4.4, body.size * 3.6, tint: fighter.guise.glow, gain: warmth * body.alpha * (1 - body.ghost))
        }
        if fighter.stance == .frozen { crystal(fighter, body, on: isle) }
    }

    func body(of fighter: ColosseumFighter, on isle: ColosseumLayout.Isle) -> ColosseumBody {
        var body = ColosseumBody(place: fighter.act.place(at: time), size: isle.size, ground: isle.home.y)
        let phase = Double(fighter.seed % 628) / 100
        let since = time - fighter.stanceSince
        let come = ColosseumMath.smooth(since / 0.5)
        let rests = fighter.act.move == .rest
        let size = isle.size
        let live = isStill ? 0.0 : 1.0
        func breathe(_ rate: Double, _ deep: Double) {
            let breath = sin(time * rate + phase) * deep * live
            body.place.tall *= 1 + breath
            body.place.wide *= 1 - breath * 0.7
        }
        switch fighter.stance {
        case .fighting, .tending:
            if rests {
                breathe(2.6, 0.020)
                body.place.tilt += 0.035 * sin(time * 1.4 + phase) * live
            }
        case .meditating:
            let floats = come * ColosseumMath.smooth((time - fighter.act.start) / 0.5)
            if rests { body.up = size * (0.15 + 0.035 * sin(time * 1.5 + phase) * live) * floats }
            breathe(1.5, 0.012)
        case .frozen:
            if fighter.tile.state == .needsYou(.overdue) { body.place.tilt += 0.02 * sin(time * 31) * max(0, sin(time * 1.3)) * live }
        case .dazed:
            body.place.tilt += 0.11 * sin(time * 1.9 + phase) * come * live
            body.place.point.x += size * 0.03 * sin(time * 1.1 + phase) * come * live
        case .quiet:
            body.place.tall *= 1 - 0.05 * come
            body.place.wide *= 1 + 0.03 * come
            breathe(1.0, 0.016)
            body.ghost = 0.22 * come
        case .victory:
            let hop = max(0, 1 - since / 3.4)
            body.up = size * 0.30 * abs(sin(since * 5.4)) * hop.squareRoot() * live
            body.place.tilt += 0.12 * sin(since * 5.4) * hop * live
            breathe(2.2, 0.018)
        case .knockout:
            let k = ColosseumMath.unit(since / 0.42)
            let fall = k * k
            body.place.tilt = -body.place.facing * 1.42 * fall
            body.place.point.x += body.place.facing * size * 0.30 * fall
            body.up = size * (0.34 * fall + 0.42 * ColosseumMath.bump(since, 0, 0.42) + 0.05 * ColosseumMath.bump(since, 0.42, 0.62)) * (isStill ? 0 : 1)
            if isStill { body.up = size * 0.34 }
            body.ghost = 0.62 * come
        case .bowing:
            body.place.tilt += body.place.facing * 0.30 * come
            body.ghost = 0.30 * come
        case .ghost:
            body.up = size * (0.09 + 0.025 * sin(time * 0.9 + phase) * live) * come
            body.alpha = 1 - 0.58 * come
            body.ghost = come
        }
        for blow in war.blows where blow.slot == fighter.slot {
            let age = time - blow.time
            guard age >= 0, age < 0.34 else { continue }
            let side: Double = blow.from.x < body.place.point.x ? 1 : -1
            let push = blow.strength * ColosseumMath.bump(age, -0.04, 0.34) * 0.075
            body.place.point.x += side * push * size
            body.place.tilt += side * push * 0.9
            body.flash = max(body.flash, 0.30 * blow.strength * (1 - age / 0.34))
        }
        if let stand = stands[fighter.slot] {
            body.up -= stand.shift(at: time) * fighter.act.carried(at: time)
            if fighter.act.move != .leap, fighter.act.move != .arrive {
                let (alive, drop) = stand.presence(at: time)
                body.up -= drop
                body.alpha *= alive
            }
        }
        if isStill { body.alpha *= ColosseumMath.smooth((time - fighter.joined) / 0.5) }
        if let leaving = fighter.leaving {
            let k = ColosseumMath.unit((time - leaving) / 0.8)
            body.up += size * 0.7 * k * k * live
            body.alpha *= 1 - ColosseumMath.smooth(k)
            body.flash = max(body.flash, 0.7 * k)
        }
        return body
    }

    private mutating func face(_ cell: (x: Int, y: Int, side: Int), _ body: ColosseumBody, bevel: Double) {
        let side = body.size * ColosseumFaceSheet.room
        let at = body.middle
        let flipped = body.place.facing < 0, share = casting.share(in: cell)
        canvas.put(
            body.place.behind ? .farFace : .face, at.x, at.y, side * body.place.wide, side * body.place.tall, turn: body.place.tilt, seed: Double(share ?? 1),
            color: Four(1, 1, 1, Float(body.alpha)), a: sheet.region(cell, flipped: flipped),
            b: Four(share == nil ? Float(max(0.6, body.size * screen.scale / 150) * bevel) : -1, flipped ? -1 : 1, Float(body.ghost), Float(body.flash)))
    }

    private mutating func shadow(_ body: ColosseumBody) {
        guard !body.place.behind else { return }
        let high = max(0, body.ground - body.feet.y) / body.size
        let near = max(0, 1 - high * 0.62)
        guard near > 0.02, let under = ground(under: body.feet.x, near: body.ground) else { return }
        canvas.put(
            .shade, body.feet.x, under, body.size * (0.95 - 0.30 * min(1, high)), body.size * 0.15, color: Four(0, 0, 0, Float(0.58 * near * body.alpha)))
    }

    /// The ground at `x`, if there is an island under it in the row whose ground is near `y`.
    private func ground(under x: Double, near y: Double) -> Double? {
        for stand in stands.values where x > stand.isle.cell.x && x < stand.isle.cell.maxX && abs(stand.isle.home.y - y) < stand.isle.size * 0.7 {
            return stand.isle.home.y + stand.lift(at: time).drop
        }
        return nil
    }

    /// The fire of an agent's effort, burning higher while it fights and thinks.
    private mutating func aura(_ fighter: ColosseumFighter, _ body: ColosseumBody) {
        guard let aura = fighter.guise.aura else { return }
        let share: Double
        switch fighter.stance {
        case .fighting: share = fighter.act.move == .rest ? 0.80 : 1
        case .meditating, .victory: share = 1.05
        case .tending: share = 0.6
        case .frozen, .quiet: share = 0.42
        case .dazed: share = 0.34
        case .knockout, .bowing, .ghost: share = 0
        }
        let come = ColosseumMath.smooth((time - fighter.stanceSince) / 0.6)
        let start = ColosseumMath.smooth((time - fighter.joined - 0.4) / 0.5)
        let alpha = Double(aura.alpha) * share * (0.3 + 0.7 * come) * start * body.alpha
        guard alpha > 0.01 else { return }
        let foot = body.feet
        let room = war.isle(fighter.slot).map { (foot.y - $0.stage.y) / body.size } ?? 2
        let tall = body.size * ColosseumMath.clamp(room + 0.40, 1.74, 1.86 + 0.22 * Double(aura.reach))
        let wide = body.size * ColosseumFireSheet.wide * body.place.wide
        canvas.put(
            body.place.behind ? .farAura : .aura, foot.x + sin(body.place.tilt) * body.size * 0.4, foot.y + body.size * 0.16 - tall / 2, wide, tall,
            turn: body.place.tilt * 0.4, color: Four(1, 1, 1, Float(alpha)), a: hearth.region(fighter.slot))
        fires.append(
            hearth.quad(
                fighter.slot, on: screen, seed: Double(fighter.seed % 97) / 9, color: Four(aura.outer, 1),
                a: Four(aura.spiked, isStill ? 0.05 : aura.speed, min(1.25, 0.72 + 0.34 * aura.reach), Float(tall / body.size)),
                b: Four(aura.core, Float(wide / body.size))))
        guard aura.bolts > 0, !isStill, !body.place.behind, share > 0.4 else { return }
        let beat = floor(time * 3.1 + Double(fighter.seed % 10))
        let on = (time * 3.1 + Double(fighter.seed % 10) - beat) < 0.45
        guard on, ColosseumMath.chance(fighter.seed, UInt64(max(0, beat))) < 0.35 + 0.5 * aura.bolts else { return }
        for n in 0..<2 {
            let turn = ColosseumMath.chance(fighter.seed &+ UInt64(max(0, beat)), UInt64(n + 3)) * 6.28
            let reach = body.size * (0.42 + 0.20 * ColosseumMath.chance(fighter.seed &+ UInt64(max(0, beat)), UInt64(n + 9)))
            canvas.light(
                .light, .bolt, body.middle.x + cos(turn) * reach, body.middle.y + sin(turn) * reach, body.size * 0.62, body.size * 0.24, turn: turn + 1.3,
                seed: beat + Double(n) * 7, tint: aura.outer, alpha: 0.9 * body.alpha)
        }
    }

    /// Lines of light behind one that flies, and where it was a moment ago.
    private mutating func rush(_ fighter: ColosseumFighter, _ body: ColosseumBody) {
        guard body.place.rush > 0.05, !isStill else { return }
        let glow = fighter.guise.glow
        let shelf: ColosseumShelf = body.place.behind ? .farLight : .backLight
        let course = body.place.course
        let long = body.size * (0.8 + 1.2 * body.place.rush)
        for n in 0..<3 {
            let off = (Double(n) - 1) * body.size * 0.22
            let at = body.middle.offset(-cos(course) * long * 0.52 - sin(course) * off, -sin(course) * long * 0.52 + cos(course) * off)
            canvas.light(
                shelf, .streak, at.x, at.y, long * (n == 1 ? 1.2 : 0.8), body.size * (n == 1 ? 0.62 : 0.24), turn: course, tint: glow,
                alpha: (n == 1 ? 0.34 : 0.55) * body.place.rush * body.alpha)
        }
    }

    /// The helpers behind their agent: smaller, with their own faces, coming through the gate and
    /// going back through it.
    private mutating func helpers(of index: Int, _ fighter: ColosseumFighter, on isle: ColosseumLayout.Isle) {
        guard !fighter.helpers.isEmpty else { return }
        let first = war.fighters[..<index].reduce(0) { $0 + $1.helpers.count }
        let gate = ColosseumWar.gate(isle)
        let drop = stands[fighter.slot]?.presence(at: time) ?? (alive: 1, drop: 0)
        for (n, helper) in fighter.helpers.enumerated() {
            let post = ColosseumWar.post(helper.place, on: isle)
            let there = helper.presence(at: time) * drop.alive * (fighter.leaving == nil ? 1 : 0)
            guard there > 0.01, time >= helper.since else { continue }
            let small = isle.size * ColosseumWar.helperSize
            let step = helper.leaving == nil ? ColosseumMath.easeOut((time - helper.since) / 0.45) : there
            let beat = isStill ? 0 : time * (helper.worker.state == .working ? 5.2 : 1.6) + Double(helper.seed % 628) / 100
            let hop = helper.worker.state == .working ? abs(sin(beat * 0.5)) * small * 0.10 : 0
            let lunge = isStill ? 0 : ColosseumMath.bump(time - helper.stirred, 0, 0.42)
            var place = ColosseumPlace(ColosseumPoint(x: ColosseumMath.mix(gate.x, post.x, step), y: post.y), facing: isle.facing)
            place.point.x += isle.facing * lunge * small * 0.45
            place.tilt = isle.facing * (0.25 * lunge + 0.05 * sin(beat))
            var body = ColosseumBody(place: place, size: small * (0.55 + 0.45 * ColosseumMath.spring(step)), ground: post.y)
            body.up = hop + lunge * small * 0.25 - drop.drop
            body.alpha = ColosseumMath.unit(there * 1.6)
            body.ghost = helper.isAwake ? 0 : 0.55
            shadow(body)
            face(sheet.helper(first + n), body, bevel: 0.8)
        }
    }
}

extension ColosseumHelper {
    /// Whether anything has come from it lately.
    var isAwake: Bool {
        if case .quiet = worker.state { return false }
        return true
    }
}

extension ColosseumScene {
    /// The thing it works with: out in its hands while it works, a while longer after, away while it
    /// thinks, held high when it has won.
    private mutating func tool(_ gear: ColosseumGear, _ fighter: ColosseumFighter, _ body: ColosseumBody) {
        let working = fighter.act.move.gear == gear
        let age = time - fighter.gearAt
        var share = working ? 1 : 1 - ColosseumMath.smooth((age - 7) / 0.5)
        switch fighter.stance {
        case .fighting, .tending, .frozen, .victory: break
        case .meditating, .quiet: if !working { share *= 1 - ColosseumMath.smooth((time - fighter.stanceSince) / 0.4) }
        case .dazed, .knockout, .bowing, .ghost: share *= 1 - ColosseumMath.smooth((time - fighter.stanceSince) / 0.3)
        }
        guard share > 0.01 else { return }
        var grip = grip(gear, fighter.act)
        if fighter.stance == .victory {
            grip = ColosseumGrip.mix(
                grip, ColosseumGrip(x: 0.30, y: 0.86, turn: 0.12, glow: 1.8), ColosseumMath.smooth((time - fighter.stanceSince) / 0.35))
        }
        let pop = isStill ? 1 : ColosseumMath.spring(age / 0.22)
        let scale = body.size * (0.92 + 0.07 * Double(fighter.guise.heft)) * (0.4 + 0.6 * pop)
        let wide = gear.size.width * scale, tall = gear.size.height * scale
        let hand = body.at(grip.x, grip.y)
        let turn = (grip.turn + body.place.tilt * body.place.facing) * body.place.facing
        let rise = (0.5 - gear.grip) * tall
        let shelf: ColosseumShelf = body.place.behind ? .farGear : (grip.isBehind ? .backGear : .gear)
        canvas.put(
            shelf, hand.x + sin(turn) * rise, hand.y - cos(turn) * rise, wide * body.place.facing, tall, turn: turn, kind: gear.rawValue,
            color: Four(fighter.guise.hue, Float(share * body.alpha)), a: Four(fighter.guise.heft, Float(grip.glow * (1 - body.ghost)), 0, 0))
    }

    /// Where a thing is held and how it is turned at this moment of the move it is for.
    private func grip(_ gear: ColosseumGear, _ act: ColosseumAct) -> ColosseumGrip {
        let rest = Self.rest(gear)
        guard act.move.gear == gear else { return rest }
        let smooth = ColosseumMath.smooth
        switch (gear, act.phase(at: time)) {
        case (.sword, .windup(let k)): return .mix(rest, Self.drawn, smooth(k))
        case (.sword, .hold(let h)):
            var held = Self.drawn
            held.turn += 0.05 * sin(h * 7)
            held.glow = 1.6 + 0.5 * sin(h * 5)
            return held
        case (.sword, .finish(let f)): return cut(act, f, rest: rest)
        case (.staff, .windup(let k)):
            return .mix(rest, ColosseumGrip(x: 0.36, y: 0.50, turn: -0.30, glow: 1.6), smooth(k))
        case (.staff, .hold(let h)):
            return ColosseumGrip(x: 0.36, y: 0.52 + 0.02 * sin(h * 2.6), turn: 0.08 + 0.05 * sin(h * 1.7), glow: 1.8 + 0.6 * sin(h * 6))
        case (.staff, .finish(let f)):
            let aimed = ColosseumGrip(x: 0.46, y: 0.66 - 0.20 * min(1, act.slant / 1.3), turn: act.slant, glow: 2.8)
            let out = smooth(f / 0.12), home = smooth((f - 0.72) / 0.28)
            return .mix(.mix(ColosseumGrip(x: 0.36, y: 0.52, turn: -0.10, glow: 2), aimed, out), rest, home)
        case (.hammer, .windup(let k)): return .mix(rest, ColosseumGrip(x: 0.02, y: 0.66, turn: -1.0), smooth(k))
        case (.hammer, .hold(let h)): return ColosseumGrip(x: 0.02, y: 0.66 + 0.02 * sin(h * 4), turn: -1.0 + 0.05 * sin(h * 3), glow: 1.6)
        case (.hammer, .finish(let f)):
            let down = ColosseumMath.unit((f - 0.26) / 0.18)
            let through = ColosseumGrip.mix(
                ColosseumGrip(x: 0.02, y: 0.70, turn: -1.3, glow: 2), ColosseumGrip(x: 0.42, y: 0.34, turn: 1.75, glow: 2.4), down * down)
            return .mix(through, rest, smooth((f - 0.72) / 0.28))
        case (.lens, .windup(let k)): return .mix(rest, ColosseumGrip(x: 0.50, y: 0.46, turn: 0.55, glow: 1.6), smooth(k))
        case (.lens, .hold(let h)):
            return ColosseumGrip(x: 0.50 + 0.04 * sin(h * 1.1), y: 0.46, turn: 0.55 + 0.20 * sin(h * 1.9), glow: 1.8)
        case (.lens, .finish(let f)):
            return .mix(ColosseumGrip(x: 0.50, y: 0.50, turn: 0.4, glow: 2.6), rest, smooth((f - 0.3) / 0.5))
        case (.horn, .windup(let k)): return .mix(rest, ColosseumGrip(x: 0.40, y: 0.62, turn: 0.20, glow: 1.6), smooth(k))
        case (.horn, .hold(let h)): return ColosseumGrip(x: 0.40, y: 0.62, turn: 0.20 + 0.05 * sin(h * 9), glow: 1.7 + 0.5 * sin(h * 7))
        case (.horn, .finish(let f)): return .mix(ColosseumGrip(x: 0.40, y: 0.66, turn: 0.0, glow: 2.4), rest, smooth((f - 0.45) / 0.4))
        case (.tome, .windup(let k)): return .mix(rest, ColosseumGrip(x: 0.44, y: 0.52, turn: 0.10, glow: 1.6), smooth(k))
        case (.tome, .hold(let h)): return ColosseumGrip(x: 0.44, y: 0.52 + 0.03 * sin(h * 2.2), turn: 0.10, glow: 1.6 + 0.5 * sin(h * 3.4))
        case (.tome, .finish): return ColosseumGrip(x: 0.44, y: 0.54, turn: 0.10, glow: 2.2)
        case (.globe, .windup(let k)): return .mix(rest, ColosseumGrip(x: 0.42, y: 0.84, turn: 0, glow: 1.8), smooth(k))
        case (.globe, .hold(let h)): return ColosseumGrip(x: 0.42, y: 0.84 + 0.03 * sin(h * 2.4), turn: 0, glow: 1.9 + 0.6 * sin(h * 4))
        case (.globe, .finish(let f)):
            return .mix(ColosseumGrip(x: 0.34, y: 1.02, turn: 0, glow: 3), rest, smooth((f - 0.6) / 0.5))
        case (.glove, .windup(let k)): return .mix(rest, ColosseumGrip(x: 0.10, y: 0.44, turn: 0, glow: 1.4), smooth(k))
        case (.glove, .hold(let h)): return ColosseumGrip(x: 0.10, y: 0.44 + 0.02 * sin(h * 9), turn: 0, glow: 1.6)
        case (.glove, .finish(let f)):
            let hit = act.hits.reduce(0) { max($0, ColosseumMath.bump(f, $1 - 0.09, $1 + 0.12)) }
            return ColosseumGrip(x: 0.34 + 0.30 * hit, y: 0.46, turn: 0, glow: 1 + 2 * hit)
        }
    }

    private static let drawn = ColosseumGrip(x: 0.02, y: 0.58, turn: -0.85, glow: 1.4)

    private static func rest(_ gear: ColosseumGear) -> ColosseumGrip {
        switch gear {
        case .sword: return ColosseumGrip(x: 0.40, y: 0.36, turn: 0.42)
        case .staff: return ColosseumGrip(x: 0.42, y: 0.32, turn: 0.06)
        case .hammer: return ColosseumGrip(x: 0.42, y: 0.36, turn: 0.50)
        case .lens: return ColosseumGrip(x: 0.46, y: 0.36, turn: 0.30)
        case .horn: return ColosseumGrip(x: 0.42, y: 0.36, turn: 0.75)
        case .tome: return ColosseumGrip(x: 0.46, y: 0.36, turn: 0.14)
        case .globe: return ColosseumGrip(x: 0.50, y: 0.44, turn: 0)
        case .glove: return ColosseumGrip(x: 0.42, y: 0.34, turn: 0)
        }
    }

    /// A blade on its way out, through each cut from one side and then the other, and home.
    private func cut(_ act: ColosseumAct, _ f: Double, rest: ColosseumGrip) -> ColosseumGrip {
        let high = ColosseumGrip(x: 0.06, y: 0.66, turn: -1.15, glow: 2.2)
        let low = ColosseumGrip(x: 0.44, y: 0.36, turn: 1.95, glow: 2.4)
        if let (index, share) = act.swing(at: f) {
            let k = ColosseumMath.easeOut(share)
            return index % 2 == 0 ? .mix(high, low, k) : .mix(low, high, k)
        }
        if f < act.flightTime { return .mix(Self.drawn, high, ColosseumMath.smooth(f / act.flightTime)) }
        let left = act.flightTime + ColosseumAct.blow * Double(act.blows) + 0.10
        return .mix(act.blows % 2 == 0 ? high : low, rest, ColosseumMath.smooth((f - left) / 0.3))
    }

    /// What an agent that waits on the person is held in, more cracked the longer it has waited.
    private mutating func crystal(_ fighter: ColosseumFighter, _ body: ColosseumBody, on isle: ColosseumLayout.Isle) {
        let size = body.size
        let grow = isStill ? 1 : ColosseumMath.spring((time - fighter.stanceSince) / 0.38)
        guard time >= fighter.stanceSince else { return }
        let tint = Self.glow(palette.ink(for: fighter.tile.state))
        let waited: Double
        let hurry: Double
        switch fighter.tile.state {
        case .needsYou(.overdue): (waited, hurry) = (1, 4.4)
        case .needsYou(.waiting): (waited, hurry) = (0.45, 2.8)
        default: (waited, hurry) = (0.08, 1.7)
        }
        let wide = size * 1.16 * (0.6 + 0.4 * grow), tall = size * 1.46 * grow
        let seed = Double(fighter.seed % 97) / 31
        canvas.put(
            .crystal, body.feet.x, body.feet.y + size * 0.03 - tall / 2, wide, tall, seed: seed, color: Four(tint, Float(body.alpha)),
            a: Four(Float(screen.scale * max(0.7, isle.unit)), Float(waited), Float(isStill ? 0 : hurry), 0))
        for (n, side) in [-1.0, 1.0].enumerated() {
            let high = tall * (n == 0 ? 0.40 : 0.30)
            canvas.put(
                .crystal, body.feet.x + side * wide * 0.50, body.feet.y + size * 0.05 - high / 2, high * 0.46, high, turn: side * 0.30, seed: seed + Double(n) + 1,
                color: Four(tint, Float(body.alpha * 0.95)), a: Four(Float(screen.scale * max(0.6, isle.unit) * 0.7), 0, Float(isStill ? 0 : hurry), 0))
        }
    }
}
