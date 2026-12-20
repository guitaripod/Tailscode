import Foundation

/// Claude Code's own critter, cut from its outline into a body, two arms, four legs and two eyes:
/// it breathes, blinks and glances; thinks with a hand raised; marches while it works; waves while
/// it waits; jumps with both arms up when it is done; shivers with its eyes crossed on a failure;
/// and sinks down with its eyes shut asleep. At rest every part is where the outline puts it.
enum CritterRig {
    struct Dials: FaceDials {
        var x = 0.0, y = 0.0, rot = 0.0, sx = 1.0, sy = 1.0, bob = 0.0
        var aL = 0.0, aR = 0.0, tL = 0.0, tR = 0.0, oL = 0.0, oR = 0.0
        var l0 = 0.0, l1 = 0.0, l2 = 0.0, l3 = 0.0
        var lx = 0.0, ly = 0.0, open = 1.0, ew = 1.0, eh = 1.0, happy = 0.0, cross = 0.0

        static var dials: [WritableKeyPath<Dials, Double>] {
            [
                \.x, \.y, \.rot, \.sx, \.sy, \.bob, \.aL, \.aR, \.tL, \.tR, \.oL, \.oR, \.l0, \.l1, \.l2, \.l3,
                \.lx, \.ly, \.open, \.ew, \.eh, \.happy, \.cross,
            ]
        }
    }

    static let legs = [4.49, 7.49, 15.0, 18.0]

    static func dials(_ scene: FaceScene) -> Dials {
        scene.mix { pose in Dials.settled(pose, scene: scene, happy: \.happy) { one($0, scene) } }
    }

    private static func one(_ pose: FacePose, _ scene: FaceScene) -> Dials {
        let t = scene.t
        let breath = sin(2 * .pi * t / 3.4)
        var d = Dials()
        switch pose {
        case .idle:
            let look = scene.glance()
            d.sx = 1 - 0.012 * breath
            d.sy = 1 + 0.02 * breath
            d.lx = look.x
            d.ly = look.y
            d.aL = 0.18 * sin(2 * .pi * t / 3.4 + 0.5)
            d.aR = 0.18 * sin(2 * .pi * t / 3.4 + 1.9)
            let e = scene.event(3, every: 6.5)
            switch Int(e.r(0) * 3) {
            case 0:
                let h = FaceScene.hop(e.age / 0.75, 1.8)
                d.y = h.y
                d.sx *= h.sx
                d.sy *= h.sy
            case 1:
                let k = FaceScene.bump(e.age, 0, 1.5, 0.35)
                d.aL = 5.4 * k
                d.aR = 5.4 * k
                d.tL = 0.22 * k
                d.tR = 0.22 * k
                d.oL = 0.4 * k
                d.oR = 0.4 * k
                d.sy += 0.05 * k
                d.sx -= 0.03 * k
                d.open = 1 - 0.85 * k
            default:
                let k = e.age < 1.1 ? max(0, sin(e.age * 2 * .pi * 2.7)) : 0
                let glance = 1.1 * FaceScene.bump(e.age, 0, 1.3, 0.12)
                d.l3 = k
                d.lx = glance
                d.ly = glance
                d.rot = -0.02 * k
            }
        case .thinking:
            let side = thinkingSide(scene)
            let e = scene.event(4, every: 3.7)
            let tap = max(0, sin(2 * .pi * t * 1.7)) * FaceScene.bump(e.age.truncatingRemainder(dividingBy: 2.4), 0.4, 1.6, 0.2)
            d.sx = 1 - 0.008 * breath
            d.sy = 1 + 0.014 * breath
            d.lx = 1.05 * side + 0.12 * sin(t * 0.9)
            d.ly = -1.45 + 0.12 * sin(t * 1.3)
            d.aR = side > 0 ? 3.3 + 0.6 * tap : -0.4
            d.aL = side < 0 ? 3.3 + 0.6 * tap : -0.4
            d.tR = side > 0 ? -0.18 : 0
            d.tL = side < 0 ? -0.18 : 0
            d.rot = 0.035 * side + 0.015 * sin(t * 1.1)
            d.open = 0.86
            d.bob = 0.25
        case .working:
            let s = sin(2 * .pi * t * 2.1)
            let up = max(0, s) * 1.25, down = max(0, -s) * 1.25
            d.l0 = up
            d.l2 = up
            d.l1 = down
            d.l3 = down
            d.y = -0.45 * abs(s)
            d.bob = 0.15
            d.aL = 1.5 * s
            d.aR = -1.5 * s
            d.tL = 0.12 * s
            d.tR = -0.12 * s
            d.rot = 0.03 * s
            d.lx = 1.05 * sin(2 * .pi * t * 0.55)
            d.ly = 0.35
            d.open = 0.92
            d.sy = 1 + 0.025 * abs(s)
            d.sx = 1 - 0.015 * abs(s)
        case .waiting:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.35) / 1.35 / 0.5, 1.1)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.aR = 4.4 + 0.9 * sin(2 * .pi * t * 2.6)
            d.tR = 0.34 * sin(2 * .pi * t * 2.6 + 0.9)
            d.oR = 0.5
            d.aL = 0.25 + 0.15 * sin(2 * .pi * t * 1.3)
            d.ly = -0.15
            d.ew = 1.12
            d.eh = 1.12
            d.rot = 0.03 * sin(2 * .pi * t / 1.35)
        case .done:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.6) / 1.6 / 0.55, 3.2)
            let wiggle = 0.16 * sin(2 * .pi * t * 3)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.aL = 5.3 + 3 * wiggle
            d.aR = 5.3 - 3 * wiggle
            d.tL = 0.22 + wiggle
            d.tR = 0.22 - wiggle
            d.oL = 0.45
            d.oR = 0.45
            d.happy = 1
            d.ly = -0.3
            d.rot = 0.03 * sin(2 * .pi * t / 1.6)
        case .error:
            let e = scene.event(5, every: 1.9)
            let k = e.age < 0.55 ? 1 - e.age / 0.55 : 0
            let shiver = sin(2 * .pi * t * 15) * k
            d.x = 0.32 * shiver
            d.aL = -2.1 + 0.3 * shiver
            d.aR = -2.1 - 0.3 * shiver
            d.tL = -0.12
            d.tR = -0.12
            d.cross = 1
            d.rot = -0.04
            d.sy = 0.975
            d.sx = 1.01
            d.bob = 0.45
            d.ly = 0.2
        case .asleep:
            let b = sin(2 * .pi * t / 4.6)
            d.bob = 1.9
            d.sy = 1 + 0.03 * b
            d.sx = 1 - 0.018 * b
            d.aL = -1.3
            d.aR = -1.3
            d.open = 0.06
            d.ly = 0.8
            d.ew = 1.15
        }
        return d
    }

    /// Which side a thinking critter raises its hand on and looks to, swapping now and then.
    static func thinkingSide(_ scene: FaceScene) -> Double {
        let e = scene.event(4, every: 3.7)
        let side = e.r(0) < 0.5 ? 1.0 : -1.0, was = e.previous(0) < 0.5 ? 1.0 : -1.0
        return was + (side - was) * FaceScene.smooth(e.age / 0.35)
    }

    static func draw(_ d: Dials, open: Double, into pen: inout FacePen) {
        pen.save()
        pen.apply(FaceRigs.body(pivotX: 12, pivotY: 20, x: d.x, y: d.y, rot: d.rot, sx: d.sx, sy: d.sy))
        let b = d.bob
        pen.rect(3, 5 + b, 18, 12.08)
        arm(&pen, x: 3.4, y: 12.5 + b, lift: min(d.aL, 5.95), tilt: d.tL, out: d.oL, side: -1)
        arm(&pen, x: 20.6, y: 12.5 + b, lift: min(d.aR, 5.95), tilt: d.tR, out: d.oR, side: 1)
        for (index, x) in legs.enumerated() {
            let lift = [d.l0, d.l1, d.l2, d.l3][index]
            let top = 17.08 + b - 0.6, bottom = 20 - lift
            if bottom - top > 0.05 { pen.rect(x, top, 1.51, bottom - top) }
        }
        eye(&pen, cx: 6.745, cy: 9.525 + b, d: d, open: open)
        eye(&pen, cx: 17.255, cy: 9.525 + b, d: d, open: open)
        pen.restore()
    }

    private static func arm(
        _ pen: inout FacePen, x: Double, y: Double, lift: Double, tilt: Double, out: Double, side: Double
    ) {
        pen.save()
        pen.apply(.move(x + side * out, y - lift))
        pen.apply(.turn(side < 0 ? tilt : -tilt))
        pen.rect(side < 0 ? -3.4 : -1.6, -1.55, 5, 3.1)
        pen.restore()
    }

    private static func eye(_ pen: inout FacePen, cx: Double, cy: Double, d: Dials, open: Double) {
        let x = cx + d.lx, y = cy + d.ly
        let k = max(d.happy, d.cross)
        if k < 0.5 {
            let s = 1 - 2 * k
            let w = 1.49 * d.ew, h = max(0.28, 2.85 * d.eh * open * s)
            pen.rect(x - w / 2, y - h / 2 + (2.85 * d.eh - h) * 0.18, w, h, .cut)
            return
        }
        let s = (k - 0.5) * 2
        pen.save()
        pen.apply(.move(x, y))
        pen.apply(.scale(s, s))
        if d.happy >= d.cross {
            pen.stroke([(-1.15, 0.75), (0, -0.55), (1.15, 0.75)], width: 0.78, .cut)
        } else {
            pen.stroke([(-0.85, -0.95), (0.85, 0.95)], width: 0.62, .cut)
            pen.stroke([(0.85, -0.95), (-0.85, 0.95)], width: 0.62, .cut)
        }
        pen.restore()
    }

    /// The top of the critter's body, for what floats above it.
    static func top(_ d: Dials) -> Double { 5 + d.bob + d.y }
}
