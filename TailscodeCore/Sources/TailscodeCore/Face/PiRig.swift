import Foundation

/// Oh My Pi's bar on two legs, the right one ending in a little head with two eyes: the head
/// swings on its leg and looks about, it walks on the spot while it works, the head swings out to
/// wave while it waits, and everything hangs still asleep.
enum PiRig {
    struct Dials: FaceDials {
        var x = 0.0, y = 0.0, rot = 0.0, sx = 1.0, sy = 1.0
        var bar = 0.0, barY = 0.0, liftL = 0.0, swing = 0.0, ext = 0.0
        var lx = 0.0, ly = 0.0, open = 1.0, ew = 1.0, eh = 1.0, happy = 0.0, cross = 0.0

        static var dials: [WritableKeyPath<Dials, Double>] {
            [
                \.x, \.y, \.rot, \.sx, \.sy, \.bar, \.barY, \.liftL, \.swing, \.ext, \.lx, \.ly, \.open, \.ew, \.eh,
                \.happy, \.cross,
            ]
        }
    }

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
            d.sx = 1 - 0.01 * breath
            d.sy = 1 + 0.016 * breath
            d.swing = 0.09 * sin(2 * .pi * t / 2.8)
            d.bar = 0.012 * sin(2 * .pi * t / 3.9)
            d.lx = look.x * 0.42
            d.ly = look.y * 0.35
            let e = scene.event(3, every: 6.5)
            if e.r(0) < 0.5 {
                let h = FaceScene.hop(e.age / 0.75, 1.6)
                d.y = h.y
                d.sx *= h.sx
                d.sy *= h.sy
                d.swing += 0.25 * FaceScene.bump(e.age, 0.15, 0.8, 0.2)
            } else {
                let k = FaceScene.bump(e.age, 0, 1.4, 0.3)
                d.swing += -0.7 * k * (1 + 0.2 * sin(e.age * 2 * .pi * 2))
                d.ly += -0.3 * k
            }
        case .thinking:
            d.sx = 1 - 0.008 * breath
            d.sy = 1 + 0.012 * breath
            d.swing = 0.16 * sin(2 * .pi * t / 3.6)
            d.bar = 0.05 + 0.015 * sin(t * 1.1)
            d.lx = 0.25 * sin(t * 0.7)
            d.ly = -0.38
            d.open = 0.85
        case .working:
            let s = sin(2 * .pi * t * 2.1)
            d.liftL = max(0, s) * 1.3
            d.ext = -max(0, -s) * 1.1
            d.y = -0.35 * abs(s)
            d.swing = 0.22 * s
            d.bar = 0.025 * s
            d.lx = 0.3 * sin(2 * .pi * t * 0.55)
            d.ly = 0.1
            d.open = 0.9
        case .waiting:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.35) / 1.35 / 0.5, 0.9)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.swing = -0.62 - 0.32 * sin(2 * .pi * t * 2.4)
            d.ext = -0.6
            d.ew = 1.15
            d.eh = 1.1
            d.bar = -0.03
        case .done:
            let c = t.truncatingRemainder(dividingBy: 1.6) / 1.6
            let h = FaceScene.hop(c / 0.55, 2.8)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.swing = -0.5 * sin(.pi * min(1, c / 0.55))
            d.happy = 1
            d.bar = 0.04 * sin(2 * .pi * t / 1.6)
        case .error:
            let e = scene.event(5, every: 1.9)
            let k = e.age < 0.55 ? 1 - e.age / 0.55 : 0
            d.x = 0.3 * sin(2 * .pi * t * 15) * k
            d.swing = 0.14
            d.bar = -0.07
            d.cross = 1
            d.ly = 0.25
            d.ext = 0.3
        case .asleep:
            let b = sin(2 * .pi * t / 4.6)
            d.sy = 0.985 + 0.02 * b
            d.barY = 0.3 + 0.2 * b
            d.swing = 0.05
            d.open = 0.08
            d.ly = 0.3
        }
        return d
    }

    private static func attach(_ d: Dials, along: Double) -> (x: Double, y: Double) {
        let c = cos(d.bar), s = sin(d.bar)
        return (12 + along * c - 1.2 * s, 5.8 + d.barY + along * s + 1.2 * c)
    }

    static func draw(_ d: Dials, open: Double, into pen: inout FacePen) {
        pen.save()
        pen.apply(FaceRigs.body(pivotX: 12, pivotY: 19.4, x: d.x, y: d.y, rot: d.rot, sx: d.sx, sy: d.sy))
        pen.save()
        pen.apply(FaceAffine.turn(d.bar).then(.move(12, 5.8 + d.barY)))
        pen.roundRect(-10, -1.2, 20, 2.4, radius: 0.4)
        pen.restore()
        let left = attach(d, along: -5.8), right = attach(d, along: 4.2)
        let lap = min(0.6, 2.4 * abs(tan(d.bar)) + 0.02)
        pen.roundRect(left.x - 1.2, left.y - lap, 2.4, 19.4 - d.liftL - left.y + lap, radius: 0.4)
        pen.save()
        pen.apply(FaceAffine.turn(d.swing).then(.move(right.x, right.y)))
        pen.rect(-1.2, -0.6, 2.4, 7.6 + d.ext)
        pen.roundRect(-2, 7 + d.ext, 4, 3.2, radius: 0.6)
        let y = 8.6 + d.ext
        let k = max(d.happy, d.cross)
        for ex in [-0.7, 0.5] {
            if k < 0.5 {
                let s = 1 - 2 * k
                let w = 0.6 * d.ew, h = max(0.2, 1.6 * d.eh * open * s)
                pen.roundRect(ex + d.lx - w / 2, y + d.ly - h / 2, w, h, radius: min(0.2, w / 2, h / 2), .cut)
            } else {
                let s = (k - 0.5) * 2 * 0.48
                pen.save()
                pen.apply(FaceAffine.scale(s, s).then(.move(ex + d.lx + (ex < 0 ? -0.15 : 0.15), y + d.ly)))
                if d.happy >= d.cross {
                    pen.stroke([(-1.1, 0.7), (0, -0.6), (1.1, 0.7)], width: 0.9, .cut)
                } else {
                    pen.stroke([(-0.9, -0.9), (0.9, 0.9)], width: 0.8, .cut)
                    pen.stroke([(0.9, -0.9), (-0.9, 0.9)], width: 0.8, .cut)
                }
                pen.restore()
            }
        }
        pen.restore()
        pen.restore()
    }

    static func top(_ d: Dials) -> Double { 4.6 + d.barY + d.y }
}
