import Foundation

/// A character brought to life by its `MarkCharacter`: all of it breathes, hops, leans and shivers by
/// pose, its eyes blink, glance, arch and cross, its hands wave and its feet march, its pieces move
/// the way its character says, and its drawing bends. At rest it is the outline exactly.
enum MarkRig {
    struct Dials: FaceDials {
        var x = 0.0, y = 0.0, rot = 0.0, sx = 1.0, sy = 1.0
        var lx = 0.0, ly = 0.0, open = 1.0, wide = 1.0, happy = 0.0, cross = 0.0
        var energy = 0.0, bend = 0.0, twitch = 0.0
        /// How far each hand is raised, a turn about its shoulder, and how high each foot is off the ground.
        var aL = 0.0, aR = 0.0, stepL = 0.0, stepR = 0.0
    }

    static func dials(_ scene: FaceScene) -> Dials {
        scene.mix { pose in Dials.settled(pose, scene: scene, happy: { $0.happy = 1 }) { one($0, scene) } }
    }

    private static func one(_ pose: FacePose, _ scene: FaceScene) -> Dials {
        let t = scene.t
        let breath = sin(2 * .pi * t / 3.5)
        var d = Dials()
        switch pose {
        case .idle:
            let look = scene.glance()
            d.sx = 1 - 0.01 * breath
            d.sy = 1 + 0.014 * breath
            d.lx = look.x
            d.ly = look.y
            d.energy = 0.12
            d.bend = 0.3
            d.twitch = FaceScene.bump(scene.event(6, every: 4.5).age, 0, 0.35, 0.1)
            d.aL = 0.05 + 0.05 * sin(2 * .pi * t / 3.5 + 0.5)
            d.aR = 0.05 + 0.05 * sin(2 * .pi * t / 3.5 + 1.9)
            let e = scene.event(3, every: 6.5)
            let kind = e.r(0)
            if kind < 0.4 {
                let h = FaceScene.hop(e.age / 0.75, 1.6)
                d.y = h.y
                d.sx *= h.sx
                d.sy *= h.sy
            } else if kind < 0.7 {
                let k = FaceScene.bump(e.age, 0, 1.1, 0.25)
                d.rot = 0.06 * k * sin(e.age * 2 * .pi * 1.4)
            } else {
                let k = FaceScene.bump(e.age, 0, 1.6, 0.35)
                d.energy += 0.9 * k
                d.aL += 2 * k
                d.aR += 2 * k
                d.open = 1 - 0.8 * k
            }
        case .thinking:
            let side = thinkingSide(scene)
            let tap = 0.16 * sin(2 * .pi * t * 1.7) * FaceScene.bump(t.truncatingRemainder(dividingBy: 2.4), 0.4, 1.6, 0.2)
            d.sx = 1 - 0.008 * breath
            d.sy = 1 + 0.012 * breath
            d.rot = 0.035 * side + 0.015 * sin(t * 1.2)
            d.lx = 0.85 * side + 0.12 * sin(t * 0.9)
            d.ly = -0.95 + 0.1 * sin(t * 1.3)
            d.aL = max(0, -side) * (1.5 + tap)
            d.aR = max(0, side) * (1.5 + tap)
            d.open = 0.88
            d.energy = 0.4
            d.bend = 0.55
        case .working:
            let s = sin(2 * .pi * t * 2.1)
            d.y = -0.35 * abs(s)
            d.sy = 1 + 0.02 * abs(s)
            d.sx = 1 - 0.012 * abs(s)
            d.rot = 0.02 * s
            d.lx = 0.8 * sin(2 * .pi * t * 0.55)
            d.ly = 0.25
            d.aL = 0.6 * max(0, s)
            d.aR = 0.6 * max(0, -s)
            d.stepL = max(0, s)
            d.stepR = max(0, -s)
            d.energy = 1
            d.bend = 1
        case .waiting:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.35) / 1.35 / 0.5, 1.2)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.rot = 0.03 * sin(2 * .pi * t / 1.35)
            d.wide = 1.15
            d.ly = -0.1
            d.aR = 1.95 + 0.38 * sin(2 * .pi * t * 2.6)
            d.aL = 0.06 + 0.06 * sin(2 * .pi * t * 1.3)
            d.energy = 0.35
            d.bend = 0.5
        case .done:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.6) / 1.6 / 0.55, 2.6)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.rot = 0.04 * sin(2 * .pi * t / 1.6)
            d.happy = 1
            d.aL = 2 + 0.3 * sin(2 * .pi * t * 3)
            d.aR = 2 - 0.3 * sin(2 * .pi * t * 3)
            d.energy = 0.85
            d.bend = 0.9
        case .error:
            let e = scene.event(5, every: 1.9)
            let k = e.age < 0.55 ? 1 - e.age / 0.55 : 0
            d.x = 0.3 * sin(2 * .pi * t * 15) * k
            d.rot = -0.04
            d.cross = 1
            d.aL = 0.05 + 0.05 * sin(2 * .pi * t * 15) * k
            d.aR = 0.05 - 0.05 * sin(2 * .pi * t * 15) * k
            d.sy = 0.98
            d.energy = 0.08
            d.bend = 0.12
        case .asleep:
            let b = sin(2 * .pi * t / 4.6)
            d.sy = 0.96 + 0.025 * b
            d.sx = 1.01 - 0.012 * b
            d.open = 0.1
            d.ly = 0.3
            d.bend = 0.04
        }
        return d
    }

    /// Which side a thinking character looks to and raises its hand on, swapping now and then.
    static func thinkingSide(_ scene: FaceScene) -> Double {
        let e = scene.event(4, every: 3.7)
        let side = e.r(0) < 0.5 ? 1.0 : -1.0, was = e.previous(0) < 0.5 ? 1.0 : -1.0
        return was + (side - was) * FaceScene.smooth(e.age / 0.35)
    }

    /// Lays `mark` down posed by `d`, a corner mark at half the swing, and answers where its top
    /// stands, for what floats above it, and how a sculpture of it stands the same way. One that `isStood` is drawn from
    /// its sculpture alone, so its outline is left out.
    static func draw(
        _ mark: BrandMark, _ d: Dials, open: Double, scene: FaceScene, minor: Bool, isStood: Bool = false, into pen: inout FacePen
    ) -> (top: Double, sculpt: SculptPose) {
        let anatomy = MarkAnatomy.of(mark)
        let character = MarkCharacter.of(mark)
        let scale = minor ? 0.5 : 1
        let energy = d.energy * scale
        let beat = 2 * .pi * scene.beat
        let cx = anatomy.cx, cy = anatomy.cy
        var joints = pieces(character.pieces, anatomy: anatomy, energy: energy, beat: beat)
        for limb in character.limbs {
            let map = moved(limb, d, scene: scene, energy: energy, scale: scale, beat: beat, middle: cx)
            for run in anatomy.carried(by: limb.runs) { joints[run] = joints[run]?.then(map) ?? map }
        }
        let eyes = anatomy.eyes
        let mood = max(d.happy, d.cross)
        let shut = max(0.1, open * d.wide * (1 - 0.6 * min(1, mood * 2)))
        let look = FaceAffine.move(d.lx * character.reach, d.ly * character.reach)
        let warp = bend(character.warp, anatomy: anatomy, amount: d.bend * scale, twitch: d.twitch * scale, beat: beat)
        let body = FaceRigs.body(
            pivotX: cx, pivotY: anatomy.maxY, x: d.x * scale, y: d.y * scale, rot: d.rot * scale,
            sx: 1 + (d.sx - 1) * scale * character.give, sy: 1 + (d.sy - 1) * scale * character.give
        ).then(pen.map)
        var steps: [BrandOutline.Step] = []
        if !isStood { steps.reserveCapacity(anatomy.steps) }
        var sculpt = SculptPose(mark: mark, runs: [], bend: warp, body: body)
        sculpt.turn = SIMD2(Float(d.lx * character.reach), Float(d.ly * character.reach))
        if character.light != nil { sculpt.glow = SculptGlow.of(scene) }
        sculpt.runs.reserveCapacity(anatomy.parts.count)
        for (index, part) in anatomy.parts.enumerated() {
            var map = FaceAffine.identity
            if eyes.contains(index) { map = FaceAffine.scale(d.wide, shut, about: part.cx, part.cy).then(look) }
            if let own = joints[index] { map = map.then(own) }
            if part.root != index, let held = joints[part.root] { map = map.then(held) }
            sculpt.runs.append(map)
            if isStood || (mood >= 0.5 && eyes.contains(index)) { continue }
            func at(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
                let p = map.apply(x, y)
                let w = warp?.apply(p.x, p.y) ?? (p.x, p.y)
                return body.apply(w.0, w.1)
            }
            for step in part.steps {
                switch step {
                case .move(let x, let y):
                    let p = at(x, y)
                    steps.append(.move(x: p.x, y: p.y))
                case .line(let x, let y):
                    let p = at(x, y)
                    steps.append(.line(x: p.x, y: p.y))
                case .curve(let x1, let y1, let x2, let y2, let x, let y):
                    let a = at(x1, y1), b = at(x2, y2), p = at(x, y)
                    steps.append(.curve(x1: a.x, y1: a.y, x2: b.x, y2: b.y, x: p.x, y: p.y))
                case .close:
                    steps.append(.close)
                }
            }
        }
        if !isStood { pen.shapes.append(FaceShape(outline: BrandOutline(steps: steps), role: .ink, evenOdd: true)) }
        if mood >= 0.5 {
            let kept = pen.map
            pen.map = body
            for index in eyes {
                let part = anatomy.parts[index]
                let held = joints[part.root] ?? .identity
                let at = held.apply(part.cx + d.lx * character.reach, part.cy + d.ly * character.reach)
                let r = max(part.width, part.height) / 2 * (mood - 0.5) * 2
                if !isStood { feeling(d, x: at.x, y: at.y, radius: r, role: anatomy.isHole(index) ? .cut : .over, into: &pen) }
                sculpt.moods.append(turned(anatomy, index, to: at, by: (mood - 0.5) * 2))
            }
            sculpt.mood = d.cross > d.happy ? .crossed : .glad
            pen.map = kept
        } else if shut < lidded {
            for index in eyes {
                let part = anatomy.parts[index], held = joints[part.root] ?? .identity
                sculpt.moods.append(turned(anatomy, index, to: held.apply(part.cx + d.lx * character.reach, part.cy + d.ly * character.reach), by: 1))
            }
            sculpt.mood = .shut
        }
        return (anatomy.minY + d.y * scale, sculpt)
    }

    /// How little of an eye may be open before a sculpture's is drawn as its lid.
    private static let lidded = 0.34

    /// Moves what the first eye of a sculpture turns into to the eye at `index`, as large as that one is times
    /// `size`.
    private static func turned(_ anatomy: MarkAnatomy, _ index: Int, to at: (x: Double, y: Double), by size: Double) -> FaceAffine {
        let first = anatomy.parts[anatomy.eyes.lowerBound], part = anatomy.parts[index]
        let share = max(part.width, part.height) / max(0.01, max(first.width, first.height)) * size
        return FaceAffine.scale(share, share, about: first.cx, first.cy).then(.move(at.x - first.cx, at.y - first.cy))
    }

    /// What an eye turns into: an arch when it is glad, a cross on a failure, as wide as the eye was.
    private static func feeling(
        _ d: Dials, x: Double, y: Double, radius r: Double, role: FaceShape.Role, into pen: inout FacePen
    ) {
        if d.happy >= d.cross {
            pen.stroke([(x - r, y + 0.5 * r), (x, y - 0.6 * r), (x + r, y + 0.5 * r)], width: 0.72 * r, role)
        } else {
            let s = 0.8 * r
            pen.stroke([(x - s, y - s), (x + s, y + s)], width: 0.6 * r, role)
            pen.stroke([(x + s, y - s), (x - s, y + s)], width: 0.6 * r, role)
        }
    }

    /// Where a limb is at one moment: the map that moves it about its joint.
    private static func moved(
        _ limb: MarkCharacter.Limb, _ d: Dials, scene: FaceScene, energy: Double, scale: Double, beat: Double, middle: Double
    ) -> FaceAffine {
        let x = limb.x, y = limb.y
        switch limb.kind {
        case .arm:
            let isLeft = x < middle
            let raised = (isLeft ? d.aL : d.aR) * limb.reach * scale
            let out = 1.4 * min(1, max(0, raised) / 1.5)
            return FaceAffine.turn(isLeft ? raised : -raised, about: x, y).then(.move(isLeft ? -out : out, 0))
        case .foot:
            return .move(0, -1.3 * (limb.order == 0 ? d.stepL : d.stepR) * scale * limb.reach)
        case .wing:
            let fold = 1 - 0.42 * energy * limb.reach * (0.5 - 0.5 * cos(beat * 1.6))
            return .scale(fold, 1, about: x, y)
        case .sway:
            return .turn(0.24 * limb.reach * d.bend * scale * sin(beat * 0.8 - limb.order) + 0.14 * d.twitch * scale, about: x, y)
        case .lid:
            let jump = energy * limb.reach * abs(sin(beat * 0.9))
            return FaceAffine.turn(0.09 * jump * sin(beat * 0.45), about: x, y).then(.move(0, -1.5 * jump))
        case .swing:
            return .turn(0.36 * limb.reach * (0.15 * d.bend * scale + energy) * sin(beat), about: x, y)
        case .hover:
            let up = (1 - scene.w(.asleep)) * (1 - 0.8 * scene.w(.error))
            let drift = (0.10 + 0.16 * d.energy) * sin(beat * 0.45 - limb.order)
            let away = max(0, 0.24 + 0.76 * min(1, scene.level / 5) + drift) * up * scale
            return FaceAffine.turn(limb.lean * scene.w(.error) * scale, about: x, y).then(.move(limb.way.x * away, limb.way.y * away))
        case .unfold:
            let beating = (0.10 + 0.34 * d.energy) * sin(beat * 0.6 - limb.order)
            let open = (0.12 + 0.88 * min(1, scene.level / 5) + beating) * (1 - scene.w(.asleep)) - 0.5 * scene.w(.error)
            return .turn(limb.lean * open * scale, about: x, y)
        }
    }

    private static func pieces(
        _ motion: MarkCharacter.Pieces, anatomy: MarkAnatomy, energy: Double, beat: Double
    ) -> [FaceAffine?] {
        func chosen(_ list: [Int]?) -> [Int] {
            (list ?? anatomy.pieces).filter { anatomy.parts.indices.contains($0) }
        }
        func byX(_ list: [Int]?) -> [Int] {
            list ?? chosen(nil).sorted { anatomy.parts[$0].cx < anatomy.parts[$1].cx }
        }
        var maps: [FaceAffine?] = Array(repeating: nil, count: anatomy.parts.count)
        guard energy > 0.001 else { return maps }
        switch motion {
        case .none:
            break
        case .hop(let list):
            for (order, index) in byX(list).enumerated() where anatomy.parts.indices.contains(index) {
                maps[index] = .move(0, -1.3 * energy * max(0, sin(beat - Double(order) * 0.9)))
            }
        case .levels(let list):
            for (rank, index) in list.enumerated() where anatomy.parts.indices.contains(index) {
                let part = anatomy.parts[index]
                let f = 1 + 0.37 * Double(rank)
                let level = 1 - 0.45 * energy * (0.5 + 0.5 * sin(beat * f + Double(rank) * 1.7))
                maps[index] = .scale(1, level, about: part.cx, part.maxY)
            }
        case .ripple(let list):
            for index in chosen(list) {
                let part = anatomy.parts[index]
                let reach = hypot(part.cx - anatomy.cx, part.cy - anatomy.cy)
                let k = 1 + 0.22 * energy * sin(beat - reach * 0.35)
                maps[index] = .scale(k, k, about: part.cx, part.cy)
            }
        case .breathe(let list):
            for (rank, index) in chosen(list).enumerated() {
                let part = anatomy.parts[index]
                let k = 1 + 0.08 * energy * sin(beat + Double(rank) * 2.1)
                maps[index] = .scale(k, k, about: part.cx, part.cy)
            }
        case .spread(let list):
            for index in chosen(list) {
                let part = anatomy.parts[index]
                let dx = part.cx - anatomy.cx, dy = part.cy - anatomy.cy
                let length = max(0.001, hypot(dx, dy))
                let out = 1.0 * energy * (0.5 + 0.5 * sin(beat))
                maps[index] = .move(dx / length * out, dy / length * out)
            }
        }
        return maps
    }

    /// What bends a mark's drawing at one moment, asked for every point of it.
    struct Bend: Sendable, Equatable {
        enum Kind { case rays, tail, flow, wave, jelly, ears, swayDown, swayUp }

        var kind: Kind
        /// Where it turns or swells about, and where else for one that has two of those.
        var x: Double
        var y: Double
        var pivot = SIMD2<Double>()
        var other = SIMD2<Double>()
        /// How many, how far or along what; what that is for each kind is said where it is made.
        var n = 0.0
        var reach = 1.0
        var amount = 0.0
        var beat = 0.0

        func apply(_ px: Double, _ py: Double) -> (Double, Double) {
            switch kind {
            case .rays:
                let dx = px - x, dy = py - y
                let k = 1 + amount * sin(n * atan2(dy, dx) - beat) * FaceScene.smooth(hypot(dx, dy) / reach - 1)
                return (x + dx * k, y + dy * k)
            case .tail:
                let k = FaceScene.smooth(((px - pivot.x) * other.x + (py - pivot.y) * other.y) / reach)
                return k > 0 ? turned(px, py, about: pivot, amount * k) : (px, py)
            case .flow: return (px, py + amount * sin(n * px - beat))
            case .wave: return (px, y + (py - y) * (1 + amount * sin(n * px - beat)))
            case .jelly:
                let dx = px - x, dy = py - y
                let k = 1 + amount * sin(n * atan2(dy, dx) - beat)
                return (x + dx * k, y + dy * k)
            case .ears:
                guard py < reach else { return (px, py) }
                let k = FaceScene.smooth((reach - py) / 3) * FaceScene.smooth((abs(px - x) - 1) / 2)
                return turned(px, py, about: px < x ? pivot : other, (px < x ? -amount : amount) * k)
            case .swayDown: return (px + amount * sin(beat + py * 0.6) * FaceScene.smooth((py - reach) / 6), py)
            case .swayUp:
                let k = FaceScene.smooth((reach - py) / 10)
                return (px + amount * k * k, py)
            }
        }

        private func turned(_ px: Double, _ py: Double, about pivot: SIMD2<Double>, _ angle: Double) -> (Double, Double) {
            let c = cos(angle), s = sin(angle), dx = px - pivot.x, dy = py - pivot.y
            return (pivot.x + dx * c - dy * s, pivot.y + dx * s + dy * c)
        }
    }

    private static func bend(_ warp: MarkCharacter.Warp, anatomy: MarkAnatomy, amount: Double, twitch: Double, beat: Double) -> Bend? {
        guard amount > 0.001 || twitch > 0.001 else { return nil }
        let cx = anatomy.cx, cy = anatomy.cy
        func made(_ kind: Bend.Kind, _ amount: Double, n: Double = 0, reach: Double = 1, pivot: (Double, Double) = (0, 0), other: (Double, Double) = (0, 0)) -> Bend {
            Bend(kind: kind, x: cx, y: cy, pivot: SIMD2(pivot.0, pivot.1), other: SIMD2(other.0, other.1), n: n, reach: reach, amount: amount, beat: beat)
        }
        switch warp {
        case .none: return nil
        case .rays(let count):
            let radius = max(1, hypot(anatomy.maxX - anatomy.minX, anatomy.maxY - anatomy.minY) / 2)
            return made(.rays, 0.13 * amount, n: Double(count), reach: 0.42 * radius)
        case .tail(let pivot, let toward, let span, let reach): return made(.tail, reach * amount * sin(beat * 0.8), reach: span, pivot: pivot, other: toward)
        case .flow(let k): return made(.flow, 0.6 * amount, n: k)
        case .wave(let k): return made(.wave, 0.25 * amount, n: k)
        case .jelly(let count): return made(.jelly, 0.06 * amount, n: Double(count))
        case .ears(let left, let right, let above): return made(.ears, 0.16 * amount * sin(beat * 1.3) + 0.3 * twitch, reach: above, pivot: left, other: right)
        case .sway(let from, let down): return down ? made(.swayDown, 0.7 * amount, reach: from) : made(.swayUp, 0.5 * amount * sin(beat * 0.7), reach: from)
        }
    }
}
