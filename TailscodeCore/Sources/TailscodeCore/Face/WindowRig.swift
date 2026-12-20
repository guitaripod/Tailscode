import Foundation

/// opencode's frame, whose window is the face: at rest the window is an eye that glances and
/// blinks, and in a pose it shows what the agent is doing (dots while it thinks, lines scrolling
/// past a cursor while it works, a bouncing `!` while it waits, a tick drawn in once it is done, a
/// cross on a failure), and asleep it shuts to a slit.
enum WindowRig {
    struct Dials: FaceDials {
        var x = 0.0, y = 0.0, rot = 0.0, sx = 1.0, sy = 1.0
        var hx = 0.0, hy = 0.0, hw = 1.0, hh = 1.0, open = 1.0

        static var dials: [WritableKeyPath<Dials, Double>] {
            [\.x, \.y, \.rot, \.sx, \.sy, \.hx, \.hy, \.hw, \.hh, \.open]
        }
    }

    static func dials(_ scene: FaceScene) -> Dials {
        scene.mix { pose in Dials.settled(pose, scene: scene, happy: nil) { one($0, scene) } }
    }

    private static func one(_ pose: FacePose, _ scene: FaceScene) -> Dials {
        let t = scene.t
        let breath = sin(2 * .pi * t / 3.6)
        var d = Dials()
        switch pose {
        case .idle:
            let look = scene.glance(2, every: 1.8)
            d.sx = 1 - 0.01 * breath
            d.sy = 1 + 0.016 * breath
            d.hx = look.x * 1.1
            d.hy = look.y * 1.3
            let e = scene.event(3, every: 7)
            if e.r(0) < 0.5 {
                let h = FaceScene.hop(e.age / 0.75, 1.6)
                d.y = h.y
                d.sx *= h.sx
                d.sy *= h.sy
            } else {
                let k = FaceScene.bump(e.age, 0, 1.1, 0.25)
                d.hw = 1 - 0.25 * k
                d.hh = 1 + 0.06 * k
                d.rot = 0.05 * k * sin(e.age * 2 * .pi * 1.4)
            }
        case .thinking:
            d.sx = 1 - 0.008 * breath
            d.sy = 1 + 0.012 * breath
            d.rot = 0.035 * sin(t * 1.2)
            d.hy = -0.2
        case .working:
            let s = sin(2 * .pi * t * 2.1)
            d.y = -0.35 * abs(s)
            d.sy = 1 + 0.02 * abs(s)
            d.sx = 1 - 0.012 * abs(s)
            d.rot = 0.02 * s
        case .waiting:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.35) / 1.35 / 0.5, 1.2)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.hw = 1.08
            d.hh = 1.04
            d.rot = 0.03 * sin(2 * .pi * t / 1.35)
        case .done:
            let h = FaceScene.hop(t.truncatingRemainder(dividingBy: 1.6) / 1.6 / 0.55, 2.6)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.rot = 0.04 * sin(2 * .pi * t / 1.6)
        case .error:
            let e = scene.event(5, every: 1.9)
            let k = e.age < 0.55 ? 1 - e.age / 0.55 : 0
            d.x = 0.3 * sin(2 * .pi * t * 15) * k
            d.rot = -0.04
            d.hw = 0.9
            d.hh = 0.92
            d.sy = 0.98
        case .asleep:
            let b = sin(2 * .pi * t / 4.6)
            d.sy = 0.96 + 0.025 * b
            d.sx = 1.01 - 0.012 * b
            d.open = 0.09
            d.hy = 0.6
            d.hw = 0.8
        }
        return d
    }

    static func hole(_ d: Dials, open: Double) -> (x: Double, y: Double, w: Double, h: Double) {
        let w = 8 * d.hw, h = max(0.9, 12 * d.hh * open)
        return (12 + d.hx - w / 2, 12 + d.hy - h / 2, w, h)
    }

    static func draw(_ d: Dials, open: Double, scene: FaceScene, into pen: inout FacePen) {
        pen.save()
        pen.apply(FaceRigs.body(pivotX: 12, pivotY: 22, x: d.x, y: d.y, rot: d.rot, sx: d.sx, sy: d.sy))
        pen.rect(4, 2, 16, 20)
        let hole = hole(d, open: open)
        pen.rect(hole.x, hole.y, hole.w, hole.h, .cut)
        if hole.h >= 2 { inside(hole, scene: scene, into: &pen) }
        pen.restore()
    }

    private static func inside(
        _ hole: (x: Double, y: Double, w: Double, h: Double), scene: FaceScene, into pen: inout FacePen
    ) {
        let t = scene.t
        let cx = hole.x + hole.w / 2, cy = hole.y + hole.h / 2
        func clipped(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
            let x0 = max(x, hole.x), y0 = max(y, hole.y)
            let x1 = min(x + w, hole.x + hole.w), y1 = min(y + h, hole.y + hole.h)
            if x1 - x0 > 0.02, y1 - y0 > 0.02 { pen.rect(x0, y0, x1 - x0, y1 - y0, .over) }
        }
        let thinking = scene.w(.thinking)
        if thinking > 0.05 {
            for index in 0..<3 {
                let phase = (t * 1.25 - Double(index) * 0.18).truncatingRemainder(dividingBy: 1)
                let ph = phase < 0 ? phase + 1 : phase
                let k = 0.55 + 0.45 * FaceScene.bump(ph, 0, 0.5, 0.2)
                let s = 1.5 * k * thinking
                clipped(cx + Double(index - 1) * 2.4 - s / 2, cy - s / 2 - 0.6 * FaceScene.bump(ph, 0, 0.5, 0.2), s, s)
            }
        }
        let working = scene.w(.working)
        if working > 0.05 {
            let step = 1.75, speed = 2.4
            let off = (t * speed).truncatingRemainder(dividingBy: step)
            let base = Int(floor(t * speed / step))
            let rows = Int(ceil(hole.h / step)) + 2
            for row in 0..<rows {
                let index = UInt64(bitPattern: Int64(base + row))
                let y = hole.y + hole.h - 1.2 - Double(row) * step + off
                let indent = FaceScene.unit(index, 31, 0) < 0.35 ? 1.2 : 0
                let length = (1.6 + FaceScene.unit(index, 77, 0) * max(0, hole.w - 3.6 - indent)) * working
                if row == 0 {
                    let grow = min(1, off / step * 1.3)
                    clipped(hole.x + 1 + indent, y, length * grow, 0.85)
                    if (t * 2.4).truncatingRemainder(dividingBy: 1) < 0.6 {
                        clipped(hole.x + 1.25 + indent + length * grow, y - 0.35, 0.75 * working, 1.55)
                    }
                } else {
                    clipped(hole.x + 1 + indent, y, length, 0.85)
                }
            }
        }
        let waiting = scene.w(.waiting)
        if waiting > 0.05 {
            let lift = -0.45 * abs(sin(2 * .pi * t / 1.35))
            let w = 1.7 * waiting
            clipped(cx - w / 2, cy - 4 * waiting + lift, w, 5.1 * waiting)
            clipped(cx - w / 2, cy + 2.4 * waiting + lift, w, 1.7 * waiting)
        }
        let done = scene.w(.done)
        if done > 0.05 {
            let k = FaceScene.smooth(scene.doneAge / 0.45)
            let a = (cx - 2.4, cy + 0.2), m = (cx - 0.7, cy + 1.9), z = (cx + 2.5, cy - 2.2)
            var points = [a]
            if k < 0.35 {
                let q = k / 0.35
                points.append((a.0 + (m.0 - a.0) * q, a.1 + (m.1 - a.1) * q))
            } else {
                let q = (k - 0.35) / 0.65
                points.append(m)
                points.append((m.0 + (z.0 - m.0) * q, m.1 + (z.1 - m.1) * q))
            }
            if k > 0.02 { pen.stroke(points, width: 1.55 * done, .over) }
        }
        let error = scene.w(.error)
        if error > 0.05 {
            let r = 2 * error
            pen.stroke([(cx - r, cy - r), (cx + r, cy + r)], width: 1.4, .over)
            pen.stroke([(cx + r, cy - r), (cx - r, cy + r)], width: 1.4, .over)
        }
    }

    static func top(_ d: Dials) -> Double { 2 + d.y }
}
