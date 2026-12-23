import Foundation

/// Ironwit, the one character on the board who is nobody's crest: a pot-bellied iron stove on
/// four stub feet, with two round portholes for eyes, a grate for a mouth, a ring on each flank and
/// a pipe out of the top with a loose cap. What he thinks is his fire. It simmers at rest, sends
/// embers up the pipe and rattles the cap while he thinks, chews and puffs while he works, leans in
/// wide-eyed while he waits, blows the cap off laughing when it is done, gutters on a failure and
/// banks down asleep. At rest every part stands where his outline puts it.
enum IronwitRig {
    struct Dials: FaceDials {
        var x = 0.0, y = 0.0, rot = 0.0, sx = 1.0, sy = 1.0
        var jaw = 0.0, open = 1.0, glow = 0.8, lx = 0.0, ly = 0.0
        var scowl = 0.0, happy = 0.0, cross = 0.0, rings = 0.0, embers = 0.0
        var cap = 0.0, tilt = 0.0
    }

    /// The plate he wears for a crown, for what floats above him.
    static let brow = 4.2
    static let pivot = (x: 12.0, y: 21.4)

    static func dials(_ scene: FaceScene) -> Dials {
        scene.mix { pose in Dials.settled(pose, scene: scene, happy: { $0.happy = 1 }) { one($0, scene) } }
    }

    private static func one(_ pose: FacePose, _ scene: FaceScene) -> Dials {
        let t = scene.t
        let breath = sin(2 * .pi * t / 3.8)
        var d = Dials()
        switch pose {
        case .idle:
            let look = scene.glance(2, every: 2.2)
            d.sy = 1 + 0.016 * breath
            d.sx = 1 - 0.01 * breath
            d.lx = 0.4 * look.x
            d.ly = 0.25 * look.y
            d.glow = 0.78 + 0.1 * sin(2 * .pi * t / 2.6)
            let e = scene.event(3, every: 7)
            switch Int(e.r(0) * 3) {
            case 0:
                let k = FaceScene.bump(e.age, 0, 1.2, 0.15)
                d.jaw = 0.5 * k * abs(sin(2 * .pi * e.age * 3.2))
                d.glow += 0.2 * k
            case 1:
                let k = FaceScene.bump(e.age, 0, 0.9, 0.18)
                d.cap = 0.9 * k * abs(sin(2 * .pi * e.age * 2.2))
                d.tilt = 0.22 * k
                d.rings = 0.3 * k
                d.sy += 0.03 * k
            default:
                let k = FaceScene.bump(e.age, 0, 1.6, 0.3)
                let side = e.r(1) < 0.5 ? 1.0 : -1.0
                d.rot = 0.07 * side * k
                d.lx = 0.7 * side * k + d.lx * (1 - k)
            }
        case .thinking:
            d.rot = 0.045 * sin(2 * .pi * t / 3.1)
            d.scowl = 0.55
            d.lx = 0.55 * sin(t * 0.9)
            d.ly = -0.4
            d.glow = 0.9 + 0.1 * sin(2 * .pi * t * 1.4)
            d.embers = 1
            d.cap = 0.35 + 0.3 * abs(sin(2 * .pi * t * 1.4))
            d.tilt = 0.16 * sin(2 * .pi * t * 1.4)
            d.sy = 1 + 0.01 * breath
        case .working:
            let s = sin(2 * .pi * t * 2.2)
            d.jaw = 0.95 * max(0, s)
            d.y = -0.35 * abs(s)
            d.rot = 0.03 * sin(2 * .pi * t * 1.1)
            d.rings = 0.28 * s
            d.glow = 1
            d.scowl = 0.3
            d.lx = 0.4 * sin(2 * .pi * t * 0.5)
            d.cap = 0.95 * max(0, -s)
            d.tilt = 0.2 * sin(2 * .pi * t * 1.1)
            d.embers = 0.7
            d.sy = 1 + 0.03 * abs(s)
            d.sx = 1 - 0.02 * abs(s)
        case .waiting:
            let pulse = 0.5 + 0.5 * sin(2 * .pi * t * 1.6)
            d.open = 1.22
            d.glow = 1 + 0.15 * pulse
            d.sx = 1.035
            d.sy = 1.035
            d.y = -0.35
            d.rot = 0.07
            d.jaw = 0.25
            d.ly = 0.1
            d.rings = 0.25 + 0.2 * pulse
            d.cap = 0.25 * pulse
        case .done:
            let beat = t.truncatingRemainder(dividingBy: 1.5) / 1.5
            let h = FaceScene.hop(beat / 0.5, 2.4)
            d.y = h.y
            d.sx = h.sx
            d.sy = h.sy
            d.jaw = 0.8 + 0.3 * sin(2 * .pi * t * 5)
            d.happy = 1
            d.glow = 1.1
            d.rings = 0.5
            d.cap = 0.4 + 1.5 * FaceScene.bump(beat, 0.04, 0.6, 0.16)
            d.tilt = 0.4 * sin(2 * .pi * t / 1.5)
            d.rot = 0.04 * sin(2 * .pi * t / 1.5)
        case .error:
            let e = scene.event(5, every: 1.7)
            let k = e.age < 0.5 ? 1 - e.age / 0.5 : 0
            d.x = 0.3 * sin(2 * .pi * t * 16) * k
            let flicker = FaceScene.unit(scene.seed, 21, UInt64(max(0, t * 14)))
            d.glow = flicker < 0.3 ? 0.15 : 0.95
            d.cross = 1
            d.rot = -0.06
            d.jaw = 0.2
            d.y = 0.35
            d.rings = -0.3
            d.tilt = 0.42
        case .asleep:
            let b = sin(2 * .pi * t / 4.8)
            d.open = 0.12
            d.glow = 0.32 + 0.08 * b
            d.rot = -0.05
            d.y = 0.5
            d.sy = 1 + 0.025 * b
            d.sx = 1 - 0.012 * b
            d.ly = 0.45
            d.rings = -0.15
            d.cap = 0.08 + 0.08 * b
        }
        return d
    }

    /// The stove, drawn about the point he stands on; his eyes and the grate are cut so his fire
    /// shows through them.
    static func draw(_ d: Dials, open: Double, into pen: inout FacePen) {
        pen.save()
        pen.apply(FaceRigs.body(pivotX: pivot.x, pivotY: pivot.y, x: d.x, y: d.y, rot: d.rot, sx: d.sx, sy: d.sy))
        for side in [-1.0, 1.0] {
            let x = { (v: Double) in 12 + side * v }
            pen.polygon([(x(6.0), 17.4), (x(2.6), 18.6), (x(4.0), 21.4), (x(6.6), 21.4)])
            ring(&pen, side: side, swing: d.rings)
        }
        chimney(&pen, d)
        pen.outline(belly)
        pen.roundRect(5.0, 5.0, 14, 1.9, radius: 0.95)
        pen.rect(6.9, 6.9, 10.2, 0.45, .cut)
        for side in [-1.0, 1.0] { eye(&pen, side: side, d: d, open: open, radius: socket, role: .cut) }
        for index in 0..<4 { cell(&pen, index, d: d, role: .cut) }
        pen.restore()
    }

    private static let belly: [BrandOutline.Step] = [
        .move(x: 7.0, y: 6.4), .line(x: 17.0, y: 6.4),
        .curve(x1: 21.6, y1: 9.0, x2: 21.4, y2: 15.6, x: 17.2, y: 18.8),
        .line(x: 6.8, y: 18.8),
        .curve(x1: 2.6, y1: 15.6, x2: 2.4, y2: 9.0, x: 7.0, y: 6.4), .close,
    ]

    /// The pipe, off to one side, and the cap that sits loose on it.
    private static func chimney(_ pen: inout FacePen, _ d: Dials) {
        pen.rect(pipe - 1.35, 2.3, 2.7, 3.2)
        pen.save()
        pen.apply(.move(0, -d.cap * 1.5))
        pen.apply(.turn(d.tilt, about: pipe, 1.9))
        pen.polygon([(pipe - 2.3, 1.9), (pipe - 0.7, 0.4), (pipe + 0.7, 0.4), (pipe + 2.3, 1.9)])
        pen.restore()
    }

    private static let pipe = 15.6

    /// The ring on one flank, which swings on its bolt.
    private static func ring(_ pen: inout FacePen, side: Double, swing: Double) {
        let boltX = 12 + side * 7.9, boltY = 10.6
        pen.save()
        pen.apply(.turn(-side * swing, about: boltX, boltY))
        let left = side < 0 ? boltX - 2.5 : boltX - 0.5
        pen.roundRect(left, boltY - 0.7, 3.0, 4.2, radius: 1.5)
        pen.roundRect(left + 0.85, boltY + 0.15, 1.3, 2.5, radius: 0.65, .cut)
        pen.restore()
    }

    /// One pane of the grate he talks through, counted from the left: the panes stretch as his jaw
    /// drops, and the outer two lift with a laugh and hang with a failure.
    private static func cell(_ pen: inout FacePen, _ index: Int, d: Dials, role: FaceShape.Role) {
        let width = 1.6, gap = 0.45
        let x = 12 - 2 * width - 1.5 * gap + Double(index) * (width + gap)
        let outer = index == 0 || index == 3
        let height = 1.7 + 1.2 * max(0, min(1.1, d.jaw)) * (outer ? 0.72 : 1)
        let bend = (outer ? 0.7 : 0.1) * (d.cross - d.happy - 0.4)
        pen.roundRect(x, 14.5 + bend, width, height, radius: 0.45, role)
    }

    private static let socket = 2.2, coal = 1.45

    /// One eye: the porthole itself at the socket's radius, or the coal that rolls about behind it
    /// at its own, the lid coming down toward the middle as far as he frowns. An arc when he
    /// laughs, a cross when something broke.
    private static func eye(
        _ pen: inout FacePen, side: Double, d: Dials, open: Double, radius: Double, role: FaceShape.Role
    ) {
        let k = max(d.happy, d.cross)
        let cx = 12 + side * 3.4, cy = 10.9
        if k < 0.5 {
            let roll = radius < socket ? 1.0 : 0.0
            let points = porthole(side: side, radius: radius, scowl: d.scowl, open: open * (1 - 2 * k))
            pen.polygon(points.map { (cx + roll * d.lx + $0.0, cy + roll * d.ly + $0.1) }, role)
            return
        }
        let s = (k - 0.5) * 2
        pen.save()
        pen.apply(.scale(s, s, about: cx, cy))
        if d.happy >= d.cross {
            pen.stroke(arch.map { (cx + $0.0, cy + $0.1) }, width: 0.95, role)
        } else {
            pen.stroke([(cx - 1.3, cy - 1.3), (cx + 1.3, cy + 1.3)], width: 0.85, role)
            pen.stroke([(cx + 1.3, cy - 1.3), (cx - 1.3, cy + 1.3)], width: 0.85, role)
        }
        pen.restore()
    }

    private static let arch: [(Double, Double)] = (0...10).map { step in
        let turn = Double.pi * (1 + Double(step) / 10)
        return (1.6 * cos(turn), 0.75 + 1.6 * sin(turn))
    }

    private static func porthole(side: Double, radius: Double, scowl: Double, open: Double) -> [(Double, Double)] {
        let height = max(0.16, radius * open)
        return (0..<28).map { step in
            let turn = 2 * Double.pi * Double(step) / 28
            let x = radius * cos(turn)
            let lid = -height + scowl * height * (0.62 - 0.42 * side * x / radius)
            return (x, max(height * sin(turn), lid))
        }
    }

    /// His fire: behind both portholes and every pane of the grate, and the embers that climb the
    /// pipe while he thinks, posed with the stove so they ride on it.
    static func glow(
        _ d: Dials, open: Double, scene: FaceScene, start: FaceAffine, into sparks: inout [FaceSpark]
    ) {
        let lit = max(0, d.glow) * min(1, open * 3 + max(d.happy, d.cross))
        let fire = max(0, min(1, d.glow))
        var body = FacePen()
        body.map = start
        body.apply(FaceRigs.body(pivotX: pivot.x, pivotY: pivot.y, x: d.x, y: d.y, rot: d.rot, sx: d.sx, sy: d.sy))
        var halo = body
        var grate = body
        for side in [-1.0, 1.0] {
            eye(&halo, side: side, d: d, open: open, radius: socket, role: .ink)
            eye(&body, side: side, d: d, open: open, radius: coal, role: .ink)
        }
        for index in 0..<4 { cell(&grate, index, d: d, role: .ink) }
        FaceSparks.add(halo, .ember, 0.3 * min(1, lit), into: &sparks)
        FaceSparks.add(body, .ember, min(1, lit), into: &sparks)
        FaceSparks.add(grate, .ember, 0.8 * fire, into: &sparks)
        guard d.embers > 0.02 else { return }
        for index in 0..<3 {
            let rise = (scene.t * 0.7 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
            var bead = FacePen()
            bead.map = body.map
            let size = 1.0 - 0.45 * rise
            let drift = 0.9 * sin(2 * .pi * (rise * 1.2 + Double(index) * 0.37)) * rise
            bead.roundRect(pipe + 1.6 * rise + drift - size / 2, 1.6 - 4.6 * rise - size / 2, size, size, radius: size / 2)
            FaceSparks.add(bead, .ember, FaceScene.bump(rise, 0, 1, 0.22) * d.embers, into: &sparks)
        }
    }

    /// The top of his plate once posed, for what floats above it.
    static func top(_ d: Dials) -> Double { brow + d.y }
}
