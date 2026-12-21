import Foundation

/// What flies around a living face, in its pose's own colour: thinking dots gathering above it,
/// sparks rising off work, a `!` while it waits, confetti when it is done, a bead of sweat on a
/// failure and z's drifting up asleep; a whale spouts and a star twinkles. They rise on the side
/// away from the corner mark, so the corner never covers them.
enum FaceSparks {
    /// The hero's posed top and middle, and `away`, the side free of a corner mark: `1` right, `-1`
    /// left.
    static func make(
        _ scene: FaceScene, hero: BrandMark?, top: Double, x cx: Double, away: Double, thinkingDots: Bool = true
    ) -> [FaceSpark] {
        var sparks: [FaceSpark] = []
        if thinkingDots { thinking(scene, hero: hero, top: top, x: cx, away: away, into: &sparks) }
        working(scene, top: top, into: &sparks)
        waiting(scene, hero: hero, top: top, away: away, into: &sparks)
        done(scene, top: top, x: cx, into: &sparks)
        error(scene, top: top, away: away, into: &sparks)
        asleep(scene, top: top, away: away, into: &sparks)
        if let hero {
            let character = MarkCharacter.of(hero)
            if let spout = character.spout {
                spouting(scene, from: spout, lift: top - MarkAnatomy.of(hero).minY, into: &sparks)
            }
            if character.twinkle { twinkling(scene, into: &sparks) }
        }
        return sparks
    }

    private static func square(
        _ x: Double, _ y: Double, _ s: Double, _ ink: FaceInk, _ alpha: Double, into sparks: inout [FaceSpark]
    ) {
        guard alpha > 0.01, s > 0.01 else { return }
        var pen = FacePen()
        pen.rect(x - s / 2, y - s / 2, s, s)
        add(pen, ink, alpha, into: &sparks)
    }

    static func add(_ pen: FacePen, _ ink: FaceInk, _ alpha: Double, into sparks: inout [FaceSpark]) {
        guard alpha > 0.01 else { return }
        for drawn in pen.shapes { sparks.append(FaceSpark(outline: drawn.outline, ink: ink, alpha: min(1, alpha))) }
    }

    /// Three dots gathering over the head on the side it looks to, the critter's own side when
    /// nothing stands in its corner; opencode thinks inside its window instead.
    private static func thinking(
        _ scene: FaceScene, hero: BrandMark?, top: Double, x cx: Double, away: Double,
        into sparks: inout [FaceSpark]
    ) {
        let weight = scene.w(.thinking)
        guard weight > 0.02, hero != .openCode else { return }
        let side = hero == .claudeCode && away > 0 ? CritterRig.thinkingSide(scene) : away
        let t = scene.t
        let phase = (t * 0.62).truncatingRemainder(dividingBy: 1)
        for (index, dot) in [(3.4, -1.3, 0.95), (5.7, -3.0, 1.3), (8.4, -5.0, 1.75)].enumerated() {
            let alpha = FaceScene.bump(phase, Double(index) * 0.16, 0.92, 0.1) * weight
            let y = top + dot.1 - 0.25 * sin(2 * .pi * t * 0.8 + Double(index))
            square(cx + side * dot.0, y, dot.2, .accentDim, alpha, into: &sparks)
        }
    }

    private static func working(_ scene: FaceScene, top: Double, into sparks: inout [FaceSpark]) {
        let weight = scene.w(.working)
        guard weight > 0.02 else { return }
        for k in 0..<6 {
            let q = scene.t * 1.3 + Double(k) / 6
            let n = floor(q), phase = q - n
            let index = UInt64(bitPattern: Int64(n)) &+ UInt64(k) &* 17
            let x = 5 + FaceScene.unit(scene.seed, 11, index) * 14
            let drift = (FaceScene.unit(scene.seed, 12, index) - 0.5) * 3
            let alpha = (1 - phase) * FaceScene.smooth(phase / 0.12) * weight
            square(x + drift * phase, top - 0.8 - phase * 6.5, 1.15 * (1 - phase * 0.45), .accent, alpha, into: &sparks)
        }
    }

    /// A bouncing `!` beside the head; opencode shows its own in the window.
    private static func waiting(
        _ scene: FaceScene, hero: BrandMark?, top: Double, away: Double, into sparks: inout [FaceSpark]
    ) {
        let weight = scene.w(.waiting)
        guard weight > 0.02, hero != .openCode else { return }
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

    /// A whale's spout: drops thrown up from its blowhole and falling back, while it works, when
    /// it is done, and now and then at rest.
    private static func spouting(
        _ scene: FaceScene, from spout: (Double, Double), lift: Double, into sparks: inout [FaceSpark]
    ) {
        let now = FaceScene.bump(scene.event(7, every: 5).age, 0, 1.2, 0.2)
        let weight = max(scene.w(.working), scene.w(.done) * scene.glee, (scene.w(.idle) + scene.w(.done)) * now)
        guard weight > 0.02 else { return }
        for k in 0..<7 {
            let q = (scene.t * 1.1 + Double(k) / 7).truncatingRemainder(dividingBy: 1)
            let lean = (Double(k % 3) - 1) * 2.2
            let x = spout.0 + lean * q, y = spout.1 + lift - 7 * q + 6 * q * q
            square(x, y, 0.9 * (1 - q * 0.3), .sweat, (1 - q) * weight * 0.9, into: &sparks)
        }
    }

    /// Little four-pointed stars coming and going in a ring round the mark.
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
            let s = 1.7 * sin(.pi * q)
            guard s > 0.05 else { continue }
            let w = s * 0.24
            var pen = FacePen()
            pen.polygon([
                (x, y - s), (x + w, y - w), (x + s, y), (x + w, y + w), (x, y + s), (x - w, y + w), (x - s, y),
                (x - w, y - w),
            ])
            add(pen, .crest, weight * sin(.pi * q), into: &sparks)
        }
    }
}
