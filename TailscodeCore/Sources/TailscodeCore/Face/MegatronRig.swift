import Foundation

/// Megatron's own head, the one character on the board who is nobody's mark: a gunmetal warlord's
/// helm with a crest, swept horns, a visor of two red slits and a fanged jaw. He glowers and grinds
/// his jaw at rest, narrows his eyes and lights his crest while he thinks, chomps while he works,
/// leans in wide-eyed while he waits, laughs when it is done, flickers on a failure and lets his
/// visor go dark asleep. At rest every part stands where his outline puts it.
enum MegatronRig {
    struct Dials: FaceDials {
        var x = 0.0, y = 0.0, rot = 0.0, sx = 1.0, sy = 1.0
        var jaw = 0.0, open = 1.0, glow = 0.8, lx = 0.0, ly = 0.0
        var scowl = 0.5, happy = 0.0, cross = 0.0, horn = 0.0, crest = 0.0

        static var dials: [WritableKeyPath<Dials, Double>] {
            [\.x, \.y, \.rot, \.sx, \.sy, \.jaw, \.open, \.glow, \.lx, \.ly, \.scowl, \.happy, \.cross, \.horn, \.crest]
        }
    }

    /// The top of his brow, under the crest, for what floats above him.
    static let brow = 4.6
    static let pivot = (x: 12.0, y: 21.0)

    static func dials(_ scene: FaceScene) -> Dials {
        scene.mix { pose in Dials.settled(pose, scene: scene, happy: \.happy) { one($0, scene) } }
    }

    private static func one(_ pose: FacePose, _ scene: FaceScene) -> Dials {
        let t = scene.t
        let breath = sin(2 * .pi * t / 3.8)
        var d = Dials()
        switch pose {
        case .idle:
            let look = scene.glance(2, every: 2.2)
            d.sy = 1 + 0.014 * breath
            d.sx = 1 - 0.008 * breath
            d.lx = 0.32 * look.x
            d.ly = 0.18 * look.y
            d.glow = 0.78 + 0.1 * sin(2 * .pi * t / 2.6)
            let e = scene.event(3, every: 7)
            switch Int(e.r(0) * 3) {
            case 0:
                let k = FaceScene.bump(e.age, 0, 1.2, 0.15)
                d.jaw = 0.42 * k * abs(sin(2 * .pi * e.age * 3.2))
                d.scowl += 0.3 * k
            case 1:
                let k = FaceScene.bump(e.age, 0, 0.9, 0.18)
                d.glow += 0.45 * k
                d.horn = 0.1 * k
                d.open = 1 + 0.15 * k
                d.sy += 0.02 * k
            default:
                let k = FaceScene.bump(e.age, 0, 1.6, 0.3)
                let side = e.r(1) < 0.5 ? 1.0 : -1.0
                d.rot = 0.07 * side * k
                d.lx = 0.4 * side * k + d.lx * (1 - k)
            }
        case .thinking:
            d.rot = 0.045 * sin(2 * .pi * t / 3.1)
            d.open = 0.62
            d.scowl = 0.85
            d.lx = 0.35 * sin(t * 0.9)
            d.ly = -0.25
            d.glow = 0.85 + 0.1 * sin(2 * .pi * t * 1.4)
            d.crest = 1
            d.sy = 1 + 0.01 * breath
        case .working:
            let s = sin(2 * .pi * t * 2.2)
            d.jaw = 0.95 * max(0, s)
            d.y = -0.35 * abs(s)
            d.rot = 0.025 * sin(2 * .pi * t * 1.1)
            d.horn = 0.05 * s
            d.glow = 1
            d.scowl = 0.65
            d.lx = 0.3 * sin(2 * .pi * t * 0.5)
            d.sy = 1 + 0.02 * abs(s)
            d.sx = 1 - 0.012 * abs(s)
        case .waiting:
            let pulse = 0.5 + 0.5 * sin(2 * .pi * t * 1.6)
            d.open = 1.28
            d.scowl = 0
            d.glow = 1 + 0.15 * pulse
            d.sx = 1.035
            d.sy = 1.035
            d.y = -0.35
            d.rot = 0.07
            d.jaw = 0.32
            d.ly = 0.1
        case .done:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.5) / 1.5 / 0.5, 2.4)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.jaw = 0.95 + 0.35 * sin(2 * .pi * t * 5)
            d.happy = 1
            d.glow = 1.1
            d.horn = 0.12
            d.scowl = 0
            d.rot = 0.035 * sin(2 * .pi * t / 1.5)
        case .error:
            let e = scene.event(5, every: 1.7)
            let k = e.age < 0.5 ? 1 - e.age / 0.5 : 0
            d.x = 0.3 * sin(2 * .pi * t * 16) * k
            let flicker = FaceScene.unit(scene.seed, 21, UInt64(max(0, t * 14)))
            d.glow = flicker < 0.3 ? 0.15 : 0.95
            d.cross = 1
            d.rot = -0.06
            d.jaw = 0.55
            d.y = 0.35
            d.horn = -0.06
        case .asleep:
            let b = sin(2 * .pi * t / 4.8)
            d.open = 0.14
            d.glow = 0.32 + 0.08 * b
            d.scowl = 0.2
            d.rot = -0.05
            d.y = 0.85
            d.sy = 1 + 0.025 * b
            d.sx = 1 - 0.012 * b
            d.jaw = 0.22 + 0.06 * b
            d.ly = 0.25
        }
        return d
    }

    /// The head, drawn about the point he stands on; the visor's slits are cut so his glow shows
    /// through them.
    static func draw(_ d: Dials, open: Double, into pen: inout FacePen) {
        pen.save()
        pen.apply(FaceRigs.body(pivotX: pivot.x, pivotY: pivot.y, x: d.x, y: d.y, rot: d.rot, sx: d.sx, sy: d.sy))
        pen.polygon([(12, 1.2), (13.7, 5.2), (13.2, 8.6), (10.8, 8.6), (10.3, 5.2)])
        pen.polygon([(4.6, 9.6), (6.2, 6.0), (9.6, 4.6), (14.4, 4.6), (17.8, 6.0), (19.4, 9.6), (17.6, 10.9), (6.4, 10.9)])
        horn(&pen, side: -1, flare: d.horn)
        horn(&pen, side: 1, flare: d.horn)
        pen.polygon([(6.4, 10.4), (17.6, 10.4), (17.0, 15.0), (15.2, 17.4), (8.8, 17.4), (7.0, 15.0)])
        let drop = d.jaw * 1.5
        pen.polygon([(8.5, 16.3 + drop), (15.5, 16.3 + drop), (15.0, 19.6 + drop), (12, 21 + drop), (9.0, 19.6 + drop)])
        mouth(&pen, drop: drop)
        pen.polygon([(6.7, 10.5), (12, 11.7), (17.3, 10.5), (17.2, 11.0), (12, 12.25), (6.8, 11.0)], .cut)
        for side in [-1.0, 1.0] {
            let x = { (v: Double) in 12 + side * (12 - v) }
            pen.stroke([(x(7.7), 14.7), (x(9.0), 15.9)], width: 0.42, .cut)
            eyeShape(&pen, side: side, d: d, open: open, role: .cut)
        }
        pen.restore()
    }

    private static func horn(_ pen: inout FacePen, side: Double, flare: Double) {
        pen.save()
        let baseX = 12 + side * 6.8, baseY = 9.6
        pen.apply(.move(baseX, baseY))
        pen.apply(.turn(side * flare))
        pen.apply(.move(-baseX, -baseY))
        let x = { (v: Double) in 12 + side * (12 - v) }
        pen.polygon([(x(5.6), 7.4), (x(1.6), 3.0), (x(2.6), 8.4), (x(4.8), 11.8)])
        pen.restore()
    }

    /// The gap between the plate and the jaw, with two fangs over it from above and two from
    /// below, which only show once the jaw drops.
    private static func mouth(_ pen: inout FacePen, drop: Double) {
        let gap = max(0.4, drop + 0.25)
        let top = 16.85, bottom = top + gap
        pen.polygon([(9.3, top), (14.7, top), (14.4, bottom), (9.6, bottom)], .cut)
        let fang = min(1.05, gap * 0.8)
        for x in [10.3, 13.7] { pen.polygon([(x - 0.55, top - 0.05), (x + 0.55, top - 0.05), (x, top + fang)], .over) }
        for x in [11.2, 12.8] { pen.polygon([(x - 0.45, bottom + 0.05), (x + 0.45, bottom + 0.05), (x, bottom - fang * 0.8)], .over) }
    }

    /// One slit of the visor, angled down toward the middle as far as he scowls: a slit, an arc
    /// when he laughs, a cross when something broke.
    static func eyeShape(_ pen: inout FacePen, side: Double, d: Dials, open: Double, role: FaceShape.Role) {
        let x = { (v: Double) in 12 + side * (12 - v) }
        let cx = x(9.0) + d.lx, cy = 13.0 + d.ly
        let k = max(d.happy, d.cross)
        if k < 0.5 {
            let s = 1 - 2 * k
            let h = max(0.18, 1.3 * open * s)
            let dip = 0.35 + 0.65 * d.scowl
            pen.save()
            pen.apply(.move(cx, cy))
            pen.apply(.scale(1, h / 1.3))
            pen.apply(.move(-cx, -cy))
            let outer = x(6.9) + d.lx, inner = x(10.9) + d.lx
            pen.polygon(
                [(outer, cy - 0.7 - 0.2 * dip), (inner, cy - 0.7 + 0.6 * dip), (inner, cy + 0.6 + 0.35 * dip),
                    (outer, cy + 0.6)],
                role)
            pen.restore()
            return
        }
        let s = (k - 0.5) * 2
        pen.save()
        pen.apply(.move(cx, cy))
        pen.apply(.scale(s, s))
        if d.happy >= d.cross {
            pen.stroke([(-1.5, 0.55), (0, -0.55), (1.5, 0.55)], width: 0.7, role)
        } else {
            pen.stroke([(-1.0, -0.75), (1.0, 0.75)], width: 0.6, role)
            pen.stroke([(1.0, -0.75), (-1.0, 0.75)], width: 0.6, role)
        }
        pen.restore()
    }

    /// The light behind his visor and the neurons along his crest while he thinks, posed with the
    /// head so they ride on it.
    static func glow(
        _ d: Dials, open: Double, scene: FaceScene, start: FaceAffine, into sparks: inout [FaceSpark]
    ) {
        let lit = max(0, d.glow) * min(1, open * 3 + max(d.happy, d.cross))
        var body = FacePen()
        body.map = start
        body.apply(FaceRigs.body(pivotX: pivot.x, pivotY: pivot.y, x: d.x, y: d.y, rot: d.rot, sx: d.sx, sy: d.sy))
        var halo = body
        for side in [-1.0, 1.0] {
            let cx = 12 + side * 3.0 + d.lx, cy = 13.0 + d.ly
            halo.save()
            halo.apply(.move(cx, cy))
            halo.apply(.scale(1.55, 2.2))
            halo.apply(.move(-cx, -cy))
            eyeShape(&halo, side: side, d: d, open: max(open, 0.5), role: .ink)
            halo.restore()
            eyeShape(&body, side: side, d: d, open: open, role: .ink)
        }
        FaceSparks.add(halo, .visor, 0.26 * min(1, lit), into: &sparks)
        FaceSparks.add(body, .visor, min(1, lit), into: &sparks)
        guard d.crest > 0.02 else { return }
        let phase = (scene.t * 1.4).truncatingRemainder(dividingBy: 1)
        for (index, y) in [7.2, 5.2, 3.3].enumerated() {
            var dot = FacePen()
            dot.map = body.map
            dot.rect(11.45, y - 0.55, 1.1, 1.1)
            let alpha = FaceScene.bump(phase, Double(index) * 0.22, Double(index) * 0.22 + 0.5, 0.12) * d.crest
            FaceSparks.add(dot, .accentDim, alpha, into: &sparks)
        }
    }

    /// The head's top under its crest once posed, for what floats above it.
    static func top(_ d: Dials) -> Double { brow + d.y }
}
