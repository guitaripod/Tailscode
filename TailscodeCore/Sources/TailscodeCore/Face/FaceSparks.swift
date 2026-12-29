import Foundation

/// What flies around a living face, in its pose's own colour: thinking dots gathering above it,
/// sparks rising off work, a `!` while it waits, confetti when it is done, a bead of sweat on a
/// failure and z's drifting up asleep; a kettle steams, a diver bubbles and stars twinkle round a
/// wizard. They rise on the side away from the corner mark, so the corner never covers them.
enum FaceSparks {
    /// The hero's posed top and middle, and `away`, the side free of a corner mark: `1` right, `-1`
    /// left. Round ones round a character that `isStood` come without an outline.
    static func make(
        _ scene: FaceScene, hero: BrandMark?, top: Double, x cx: Double, away: Double, thinkingDots: Bool = true, isStood: Bool = false
    ) -> [FaceSpark] {
        var sparks: [FaceSpark] = []
        sparks.reserveCapacity(12)
        if thinkingDots { thinking(scene, top: top, x: cx, away: away, isStood: isStood, into: &sparks) }
        working(scene, top: top, isStood: isStood, into: &sparks)
        waiting(scene, top: top, away: away, into: &sparks)
        done(scene, top: top, x: cx, into: &sparks)
        error(scene, top: top, away: away, into: &sparks)
        asleep(scene, top: top, away: away, into: &sparks)
        if let hero {
            let character = MarkCharacter.of(hero)
            if let spout = character.spout {
                puffing(scene, from: spout, lift: top - MarkAnatomy.of(hero).minY, isStood: isStood, into: &sparks)
            }
            if character.twinkle { twinkling(scene, into: &sparks) }
        }
        return sparks
    }

    private static let nothing = BrandOutline(steps: [])

    /// A round bead `s` across.
    private static func bead(
        _ x: Double, _ y: Double, _ s: Double, _ ink: FaceInk, _ alpha: Double, isStood: Bool, into sparks: inout [FaceSpark]
    ) {
        guard alpha > 0.01, s > 0.01 else { return }
        guard !isStood else {
            return sparks.append(FaceSpark(outline: nothing, ink: ink, alpha: min(1, alpha), round: SIMD3(x, y, s / 2)))
        }
        var pen = FacePen()
        pen.roundRect(x - s / 2, y - s / 2, s, s, radius: s / 2)
        add(pen, ink, alpha, into: &sparks)
    }

    static func add(_ pen: FacePen, _ ink: FaceInk, _ alpha: Double, into sparks: inout [FaceSpark]) {
        guard alpha > 0.01 else { return }
        for drawn in pen.shapes { sparks.append(FaceSpark(outline: drawn.outline, ink: ink, alpha: min(1, alpha))) }
    }

    /// Three beads gathering over the head on the side it looks to, or away from what stands in its corner.
    private static func thinking(
        _ scene: FaceScene, top: Double, x cx: Double, away: Double, isStood: Bool, into sparks: inout [FaceSpark]
    ) {
        let weight = scene.w(.thinking)
        guard weight > 0.02 else { return }
        let side = away > 0 ? MarkRig.thinkingSide(scene) : away
        let t = scene.t
        let phase = (t * 0.62).truncatingRemainder(dividingBy: 1)
        for (index, dot) in [(3.4, -1.3, 0.95), (5.7, -3.0, 1.3), (8.4, -5.0, 1.75)].enumerated() {
            let alpha = FaceScene.bump(phase, Double(index) * 0.16, 0.92, 0.1) * weight
            let y = top + dot.1 - 0.25 * sin(2 * .pi * t * 0.8 + Double(index))
            bead(cx + side * dot.0, y, dot.2, .accentDim, alpha, isStood: isStood, into: &sparks)
        }
    }

    private static func working(_ scene: FaceScene, top: Double, isStood: Bool, into sparks: inout [FaceSpark]) {
        let weight = scene.w(.working)
        guard weight > 0.02 else { return }
        for k in 0..<6 {
            let q = scene.t * 1.3 + Double(k) / 6
            let n = floor(q), phase = q - n
            let index = UInt64(bitPattern: Int64(n)) &+ UInt64(k) &* 17
            let x = 5 + FaceScene.unit(scene.seed, 11, index) * 14
            let drift = (FaceScene.unit(scene.seed, 12, index) - 0.5) * 3
            let alpha = (1 - phase) * FaceScene.smooth(phase / 0.12) * weight
            bead(x + drift * phase, top - 0.8 - phase * 6.5, 1.15 * (1 - phase * 0.45), .accent, alpha, isStood: isStood, into: &sparks)
        }
    }

    /// A bouncing `!` beside the head.
    private static func waiting(
        _ scene: FaceScene, top: Double, away: Double, into sparks: inout [FaceSpark]
    ) {
        let weight = scene.w(.waiting)
        guard weight > 0.02 else { return }
        let lift = abs(sin(2 * .pi * scene.t / 1.35 * 2)) * 0.7
        let x = 12 + away * 9.6, y = top - 4.2 - lift
        var pen = FacePen()
        pen.rect(x - 0.6, y, 1.2, 2.5)
        pen.rect(x - 0.6, y + 3.1, 1.2, 1.2)
        add(pen, .warn, weight, into: &sparks)
    }

    private static func done(_ scene: FaceScene, top: Double, x cx: Double, into sparks: inout [FaceSpark]) {
        let weight = scene.w(.done) * scene.glee
        guard weight > 0.02 else { return }
        let t = scene.t
        let age = t.truncatingRemainder(dividingBy: 1.6) - 0.32
        guard age > 0 else { return }
        let burst = UInt64(bitPattern: Int64(floor(t / 1.6)))
        let inks: [FaceInk] = [.accent, .crest, .warn, .info, .special]
        let alpha = (1 - min(1, age / 1.15)) * weight
        guard alpha > 0.01 else { return }
        for k in 0..<10 {
            let index = burst &* 31 &+ UInt64(k)
            let angle = -Double.pi / 2 + (Double(k) / 9 - 0.5) * 2.6 + (FaceScene.unit(scene.seed, 13, index) - 0.5) * 0.3
            let speed = 9 + FaceScene.unit(scene.seed, 14, index) * 6
            let x = cx + cos(angle) * speed * age, y = top - 1 + sin(angle) * speed * age + 14 * age * age
            var pen = FacePen()
            pen.apply(FaceAffine.turn(age * Double(4 + k)).then(.move(x, y)))
            pen.rect(-0.75, -0.45, 1.5, 0.9)
            add(pen, inks[k % inks.count], alpha, into: &sparks)
        }
    }

    /// A bead of sweat rolling down beside the head.
    private static func error(_ scene: FaceScene, top: Double, away: Double, into sparks: inout [FaceSpark]) {
        let weight = scene.w(.error)
        guard weight > 0.02 else { return }
        let q = scene.t.truncatingRemainder(dividingBy: 1.7) / 1.7
        let alpha = FaceScene.bump(q, 0.05, 0.95, 0.15) * weight
        guard alpha > 0.01 else { return }
        let bead = drop(x: 12 + away * 9.6, y: top + 1.2 + 4 * q * q, size: 1.6)
        sparks.append(FaceSpark(outline: bead, ink: .sweat, alpha: alpha))
    }

    /// A drop, pointed at the top and round at the bottom, as two curves.
    static func drop(x: Double, y: Double, size d: Double) -> BrandOutline {
        let tip = (x, y - 1.1 * d), bottom = (x, y + 0.75 * d)
        let right = (x + 0.85 * d, y + 0.15 * d), left = (x - 0.85 * d, y + 0.15 * d)
        func toward(_ a: (Double, Double), _ q: (Double, Double)) -> (Double, Double) {
            (a.0 + (q.0 - a.0) * 2 / 3, a.1 + (q.1 - a.1) * 2 / 3)
        }
        let a1 = toward(tip, right), a2 = toward(bottom, right)
        let b1 = toward(bottom, left), b2 = toward(tip, left)
        return BrandOutline(steps: [
            .move(x: tip.0, y: tip.1),
            .curve(x1: a1.0, y1: a1.1, x2: a2.0, y2: a2.1, x: bottom.0, y: bottom.1),
            .curve(x1: b1.0, y1: b1.1, x2: b2.0, y2: b2.1, x: tip.0, y: tip.1),
            .close,
        ])
    }

    /// Two z's drifting up now and then, never all the time, so a list of settled chats dozes
    /// rather than snores.
    private static func asleep(_ scene: FaceScene, top: Double, away: Double, into sparks: inout [FaceSpark]) {
        let weight = scene.w(.asleep)
        guard weight > 0.02 else { return }
        let puff = scene.event(8, every: 8)
        for k in 0..<2 {
            let q = (puff.age - Double(k) * 1.4) / 2.8
            guard q >= 0, q < 1 else { continue }
            let s = 1.3 + q * 1.3
            var pen = FacePen()
            pen.apply(FaceAffine.scale(s, s).then(.move(12 + away * (6.5 + q * 4.2), top - 0.8 - q * 6.5)))
            pen.stroke([(-0.5, -0.5), (0.5, -0.5), (-0.5, 0.5), (0.5, 0.5)], width: 0.32)
            add(pen, .textDim, FaceScene.bump(q, 0, 1, 0.2) * weight, into: &sparks)
        }
    }

    /// Steam, bubbles or embers puffed up from a point of the character's own: beads that swell as
    /// they rise and sway, while it works, when it is done, and now and then at rest.
    private static func puffing(
        _ scene: FaceScene, from spout: MarkCharacter.Spout, lift: Double, isStood: Bool, into sparks: inout [FaceSpark]
    ) {
        let now = FaceScene.bump(scene.event(7, every: 5).age, 0, 1.2, 0.2)
        let weight = max(scene.w(.working), scene.w(.done) * scene.glee, (scene.w(.idle) + scene.w(.done)) * now)
        guard weight > 0.02 else { return }
        for k in 0..<5 {
            let q = (scene.t * 0.8 + Double(k) / 5).truncatingRemainder(dividingBy: 1)
            let x = spout.x + (Double(k % 3) - 1) * 1.3 * q + 0.5 * sin(6 * q + Double(k))
            bead(x, spout.y + lift - 6.5 * q, 0.7 + 0.9 * q, spout.ink, (1 - q) * weight * 0.85, isStood: isStood, into: &sparks)
        }
    }

    /// Little five-pointed stars coming and going in a ring round the character.
    private static func twinkling(_ scene: FaceScene, into sparks: inout [FaceSpark]) {
        let weight = max(
            scene.w(.working), scene.w(.done) * (0.35 + 0.65 * scene.glee), scene.w(.thinking) * 0.7,
            scene.w(.waiting) * 0.5, scene.w(.idle) * 0.35)
        guard weight > 0.02 else { return }
        for k in 0..<3 {
            let run = scene.t * 0.7 + Double(k) / 3
            let q = run - floor(run)
            let index = UInt64(bitPattern: Int64(floor(run))) &* 3 &+ UInt64(k)
            let angle = FaceScene.unit(scene.seed, 15, index) * 2 * .pi
            let radius = 11.5 + FaceScene.unit(scene.seed, 16, index) * 2.5
            let x = 12 + cos(angle) * radius, y = 12 + sin(angle) * radius
            let s = 1.5 * sin(.pi * q)
            guard s > 0.05 else { continue }
            var pen = FacePen()
            pen.polygon((0..<10).map { point in
                let turn = Double(point) * .pi / 5 - .pi / 2 + q, reach = point.isMultiple(of: 2) ? s : s * 0.46
                return (x + cos(turn) * reach, y + sin(turn) * reach)
            })
            add(pen, .crest, weight * sin(.pi * q), into: &sparks)
        }
    }
}
