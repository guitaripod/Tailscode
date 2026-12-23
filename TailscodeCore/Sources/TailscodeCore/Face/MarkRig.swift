import Foundation

/// Any company's mark brought to life by its `MarkCharacter`: the whole mark breathes, hops, leans
/// and shivers by pose, its eyes blink and glance, its pieces move the way its character says,
/// and its drawing bends. At rest it is the outline exactly.
enum MarkRig {
    struct Dials: FaceDials {
        var x = 0.0, y = 0.0, rot = 0.0, sx = 1.0, sy = 1.0
        var lx = 0.0, ly = 0.0, open = 1.0, wide = 1.0, happy = 0.0, cross = 0.0
        var energy = 0.0, bend = 0.0, twitch = 0.0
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
                d.energy += 0.9 * FaceScene.bump(e.age, 0, 1.6, 0.3)
            }
        case .thinking:
            d.sx = 1 - 0.008 * breath
            d.sy = 1 + 0.012 * breath
            d.rot = 0.035 * sin(t * 1.2)
            d.lx = 0.6 * sin(t * 0.6)
            d.ly = -0.9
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
            d.energy = 0.35
            d.bend = 0.5
        case .done:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.6) / 1.6 / 0.55, 2.6)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.rot = 0.04 * sin(2 * .pi * t / 1.6)
            d.happy = 1
            d.energy = 0.85
            d.bend = 0.9
        case .error:
            let e = scene.event(5, every: 1.9)
            let k = e.age < 0.55 ? 1 - e.age / 0.55 : 0
            d.x = 0.3 * sin(2 * .pi * t * 15) * k
            d.rot = -0.04
            d.cross = 1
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

    /// Lays `mark` down posed by `d`, a corner mark at half the swing, and answers where its top
    /// stands, for what floats above it.
    static func draw(
        _ mark: BrandMark, _ d: Dials, open: Double, scene: FaceScene, minor: Bool, into pen: inout FacePen
    ) -> Double {
        let anatomy = MarkAnatomy.of(mark)
        let character = MarkCharacter.of(mark)
        let scale = minor ? 0.5 : 1
        let energy = d.energy * scale
        let beat = 2 * .pi * scene.beat
        let cx = anatomy.cx, cy = anatomy.cy
        let pieceMaps = pieces(character.pieces, anatomy: anatomy, energy: energy, beat: beat, spin: scene.spin)
        var local: [FaceAffine?] = Array(repeating: nil, count: anatomy.parts.count)
        for group in character.eyes {
            let members = group.filter { anatomy.parts.indices.contains($0) }
            guard !members.isEmpty else { continue }
            let gx = members.map { anatomy.parts[$0].cx }.reduce(0, +) / Double(members.count)
            let gy = members.map { anatomy.parts[$0].cy }.reduce(0, +) / Double(members.count)
            let shut = max(0.1, open * d.wide * (1 - 0.55 * d.happy) * (1 - 0.5 * d.cross))
            let map = FaceAffine.scale(d.wide * (1 + 0.1 * d.cross), shut, about: gx, gy)
                .then(.move(d.lx * character.reach, d.ly * character.reach - 0.15 * d.happy))
            for member in members { local[member] = map }
        }
        if let prompt = character.prompt {
            let awake = 1 - scene.w(.asleep)
            let step = floor((scene.beat * 2.5).truncatingRemainder(dividingBy: 3))
            if local.indices.contains(prompt.chevron) { local[prompt.chevron] = .move(step * 0.3 * scene.w(.working) * scale, 0) }
            if anatomy.parts.indices.contains(prompt.cursor) {
                let part = anatomy.parts[prompt.cursor]
                let on = scene.t.truncatingRemainder(dividingBy: 1 / 1.4) * 1.4 < 0.55 ? 1.0 : 0.05
                let typing = 0.4 + 0.6 * abs(sin(beat * 1.3))
                let shown = (on * (1 - scene.w(.working)) + typing * scene.w(.working)) * awake + 0.05 * (1 - awake)
                local[prompt.cursor] = .scale(max(0.05, shown), 1, about: part.minX, part.cy)
            }
        }
        let spin = FaceAffine.turn(scene.spin * character.spin, about: cx, cy)
        let warp = bend(character.warp, anatomy: anatomy, amount: d.bend * scale, twitch: d.twitch * scale, beat: beat)
        let body = FaceRigs.body(
            pivotX: cx, pivotY: anatomy.maxY, x: d.x * scale, y: d.y * scale, rot: d.rot * scale,
            sx: 1 + (d.sx - 1) * scale, sy: 1 + (d.sy - 1) * scale
        ).then(pen.map)
        var steps: [BrandOutline.Step] = []
        steps.reserveCapacity(anatomy.steps)
        for (index, part) in anatomy.parts.enumerated() {
            var map = local[index] ?? .identity
            if let piece = pieceMaps[part.root] { map = map.then(piece) }
            if let own = pieceMaps[index], index != part.root { map = map.then(own) }
            map = map.then(spin)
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
        pen.shapes.append(FaceShape(outline: BrandOutline(steps: steps), role: .ink, evenOdd: true))
        if !minor, let spot = character.spot(on: anatomy) {
            let kept = pen.map
            pen.map = body
            drawnEyes(spot, d, open: open, into: &pen)
            pen.map = kept
        }
        return anatomy.minY + d.y * scale
    }

    /// A pair of eyes for a mark whose drawing has none: each a ball of the mark's own ink, ringed
    /// off from the body behind it by a thin cut so it reads on a solid shape and on an open one
    /// alike, with a pupil cut through it that glances inside the ball, shuts to a slit to blink,
    /// squints into an arch when glad and crosses on a failure, the way the critter's eyes do.
    private static func drawnEyes(_ spot: MarkCharacter.EyeSpot, _ d: Dials, open: Double, into pen: inout FacePen) {
        let r = spot.size * (0.94 + 0.06 * d.wide)
        let shut = max(0.14, open * (1 - 0.5 * d.happy) * (1 - 0.35 * d.cross))
        let gap = 0.42
        let drift = (x: 0.18 * d.lx, y: 0.14 * d.ly - 0.2 * d.happy)
        for side in [-1.0, 1.0] {
            let ex = spot.x + side * spot.gap / 2 + drift.x, ey = spot.y + drift.y
            pen.outline(
                ellipse(ex, ey, r + gap, (r + gap) * shut) + ellipse(ex, ey, r, r * shut), .cut, evenOdd: true)
            pen.outline(ellipse(ex, ey, r, r * shut), .ink, evenOdd: false)
            pupil(at: ex, ey, radius: r, shut: shut, d, into: &pen)
        }
    }

    /// The pupil cut through one drawn eye: a dot that follows the glance while the eye is plain,
    /// turning into an arch as gladness rises or a cross as a failure does.
    private static func pupil(
        at ex: Double, _ ey: Double, radius r: Double, shut: Double, _ d: Dials, into pen: inout FacePen
    ) {
        let k = max(d.happy, d.cross)
        if k < 0.5 {
            let s = 1 - 2 * k
            let p = 0.52 * r * s
            let px = ex + 0.38 * r * max(-1, min(1, d.lx)), py = ey + 0.3 * r * shut * max(-1, min(1, d.ly))
            pen.outline(ellipse(px, py, p, p * shut), .cut, evenOdd: false)
            return
        }
        let s = (k - 0.5) * 2 * r * 0.62
        if d.happy >= d.cross {
            pen.stroke([(ex - s, ey + 0.45 * s), (ex, ey - 0.45 * s), (ex + s, ey + 0.45 * s)], width: 0.34 * r, .cut)
        } else {
            pen.stroke([(ex - 0.8 * s, ey - 0.8 * s), (ex + 0.8 * s, ey + 0.8 * s)], width: 0.3 * r, .cut)
            pen.stroke([(ex + 0.8 * s, ey - 0.8 * s), (ex - 0.8 * s, ey + 0.8 * s)], width: 0.3 * r, .cut)
        }
    }

    /// An ellipse about (`x`, `y`) as four quarter curves, ready to lay under the pen's map.
    private static func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> [BrandOutline.Step] {
        let k = 0.5523, ox = rx * k, oy = ry * k
        return [
            .move(x: x + rx, y: y),
            .curve(x1: x + rx, y1: y + oy, x2: x + ox, y2: y + ry, x: x, y: y + ry),
            .curve(x1: x - ox, y1: y + ry, x2: x - rx, y2: y + oy, x: x - rx, y: y),
            .curve(x1: x - rx, y1: y - oy, x2: x - ox, y2: y - ry, x: x, y: y - ry),
            .curve(x1: x + ox, y1: y - ry, x2: x + rx, y2: y - oy, x: x + rx, y: y),
            .close,
        ]
    }

    private static func pieces(
        _ motion: MarkCharacter.Pieces, anatomy: MarkAnatomy, energy: Double, beat: Double, spin: Double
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
        case .slide(let list):
            let order = chosen(list).sorted { anatomy.parts[$0].cy < anatomy.parts[$1].cy }
            for (rank, index) in order.enumerated() {
                maps[index] = .move(0.7 * energy * sin(beat - Double(rank) * 0.7), 0)
            }
        case .levels(let list):
            for (rank, index) in byX(list).enumerated() where anatomy.parts.indices.contains(index) {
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
        case .spinEach(let list):
            for (rank, index) in chosen(list).enumerated() {
                let rate = (0.5 + 0.35 * Double(rank)) * (rank.isMultiple(of: 2) ? 1 : -1)
                maps[index] = .turn(spin * rate * min(1, energy * 2), about: anatomy.cx, anatomy.cy)
            }
        case .orbit(let index):
            guard anatomy.parts.indices.contains(index) else { break }
            let r = 0.9 * max(energy, 0.3)
            maps[index] = .move(r * cos(beat), r * sin(beat))
        case .wave(let list):
            for (rank, index) in list.enumerated() where anatomy.parts.indices.contains(index) {
                let part = anatomy.parts[index]
                let px = min(max(anatomy.cx, part.minX), part.maxX), py = min(max(anatomy.cy, part.minY), part.maxY)
                let angle = 0.35 * energy * sin(beat * 1.3 + Double(rank) * .pi)
                maps[index] = .turn(angle, about: px, py)
            }
        }
        return maps
    }

    /// What bends a mark's drawing at one moment, asked for every point of it.
    private struct Bend {
        enum Kind { case rays, tail, flow, wave, jelly, ears, swayDown, swayUp }

        var kind: Kind
        /// Where it turns or swells about, and where else for one that has two of those.
        var x: Double
        var y: Double
        var pivot = (0.0, 0.0)
        var other = (0.0, 0.0)
        /// How many, how far or along what; what that is for each kind is said where it is made.
        var n = 0.0
        var reach = 1.0
        var amount = 0.0
        var beat = 0.0

        func apply(_ px: Double, _ py: Double) -> (Double, Double) {
            switch kind {
            case .rays:
                let dx = px - x, dy = py - y
                let k = 1 + amount * sin(n * atan2(dy, dx) - beat) * FaceScene.smooth(hypot(dx, dy) / reach)
                return (x + dx * k, y + dy * k)
            case .tail:
                let k = FaceScene.smooth(((px - pivot.0) * other.0 + (py - pivot.1) * other.1) / reach)
                return k > 0 ? turned(px, py, about: pivot, amount * k) : (px, py)
            case .flow: return (px, py + amount * sin(n * px - beat))
            case .wave: return (px, y + (py - y) * (1 + amount * sin(n * px - beat)))
            case .jelly:
                let dx = px - x, dy = py - y
                let k = 1 + amount * sin(n * atan2(dy, dx) - beat)
                return (x + dx * k, y + dy * k)
            case .ears:
                guard py < reach else { return (px, py) }
                let k = FaceScene.smooth((reach - py) / 3)
                return turned(px, py, about: px < x ? pivot : other, (px < x ? -amount : amount) * k)
            case .swayDown: return (px + amount * sin(beat + py * 0.6) * FaceScene.smooth((py - reach) / 6), py)
            case .swayUp:
                let k = FaceScene.smooth((reach - py) / 10)
                return (px + amount * k * k, py)
            }
        }

        private func turned(_ px: Double, _ py: Double, about pivot: (Double, Double), _ angle: Double) -> (Double, Double) {
            let c = cos(angle), s = sin(angle), dx = px - pivot.0, dy = py - pivot.1
            return (pivot.0 + dx * c - dy * s, pivot.1 + dx * s + dy * c)
        }
    }

    private static func bend(_ warp: MarkCharacter.Warp, anatomy: MarkAnatomy, amount: Double, twitch: Double, beat: Double) -> Bend? {
        guard amount > 0.001 || twitch > 0.001 else { return nil }
        let cx = anatomy.cx, cy = anatomy.cy
        func made(_ kind: Bend.Kind, _ amount: Double, n: Double = 0, reach: Double = 1, pivot: (Double, Double) = (0, 0), other: (Double, Double) = (0, 0)) -> Bend {
            Bend(kind: kind, x: cx, y: cy, pivot: pivot, other: other, n: n, reach: reach, amount: amount, beat: beat)
        }
        switch warp {
        case .none: return nil
        case .rays(let count):
            let radius = max(1, hypot(anatomy.maxX - anatomy.minX, anatomy.maxY - anatomy.minY) / 2)
            return made(.rays, 0.13 * amount, n: Double(count), reach: 0.45 * radius)
        case .tail(let pivot, let toward, let span, let reach): return made(.tail, reach * amount * sin(beat * 0.8), reach: span, pivot: pivot, other: toward)
        case .flow(let k): return made(.flow, 0.6 * amount, n: k)
        case .wave(let k): return made(.wave, 0.25 * amount, n: k)
        case .jelly(let count): return made(.jelly, 0.06 * amount, n: Double(count))
        case .ears(let left, let right, let above): return made(.ears, 0.16 * amount * sin(beat * 1.3) + 0.3 * twitch, reach: above, pivot: left, other: right)
        case .sway(let from, let down): return down ? made(.swayDown, 0.7 * amount, reach: from) : made(.swayUp, 0.5 * amount * sin(beat * 0.7), reach: from)
        }
    }
}
