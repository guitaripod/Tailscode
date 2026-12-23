import Foundation

/// What an aura burns around: the main character's silhouette as it is posed, the reach of its
/// outline at each heading from its middle with a little air, in the 24-unit box.
struct AuraBody: Sendable, Equatable {
    var cx: Double, cy: Double
    var rim: [Double]
    /// The farthest the silhouette reaches, for what is sized by the whole body.
    var radius: Double

    static let air = 0.7

    /// The body of `mark` posed with its middle at `x` and its top at `top`.
    static func of(_ mark: BrandMark?, x: Double, top: Double) -> AuraBody {
        guard let mark else {
            return AuraBody(cx: 12, cy: 12, rim: Array(repeating: 7.5, count: MarkAnatomy.rimBins), radius: 7.5)
        }
        let anatomy = MarkAnatomy.of(mark)
        let rim = anatomy.rim.map { $0 + air }
        return AuraBody(
            cx: x, cy: top + (anatomy.cy - anatomy.minY), rim: rim, radius: rim.max() ?? 7.5)
    }

    /// The silhouette's reach at `heading` turns of a whole circle clockwise from straight up.
    func reach(_ heading: Double) -> Double {
        let bins = Double(rim.count)
        var at = heading / (2 * .pi) * bins - 0.5
        at -= floor(at / bins) * bins
        let low = Int(at) % rim.count, high = (low + 1) % rim.count
        let k = at - floor(at)
        return rim[low] + (rim[high] - rim[low]) * k
    }

    /// The point at `theta` of a half turn from the top, on the right side for `side` `1` and the
    /// left for `-1`.
    func point(_ theta: Double, _ side: Double) -> (x: Double, y: Double) {
        let r = reach(side > 0 ? theta : 2 * .pi - theta)
        return (cx + side * r * sin(theta), cy - r * cos(theta))
    }

    /// The way out from the middle through the same place.
    func normal(_ theta: Double, _ side: Double) -> (x: Double, y: Double) {
        (side * sin(theta), -cos(theta))
    }
}

/// Draws an aura of flames at an instant as flat layers, the way a manga inks one: spiked tongues
/// climbing both sides of the body to a crown over its head, jumping from drawing to drawing, or
/// soft flames licking slowly upward, each layer brighter and closer than the one outside it, with
/// the lightning, embers or glitter the look brings.
enum AuraFlames {
    /// The flames of `look` at the instant `now`, lit by `kindled` of what they are at full: a design
    /// says how much power it takes to kindle them.
    static func make(_ look: FlameLook, _ now: PowerAuraInstant, kindled present: Double) -> FaceAura {
        let body = now.body, scene = now.scene, dark = now.dark, still = now.still, flash = now.flash
        var power = now.charge
        if look.drains, !still {
            let gutter = scene.event(61, every: 2.6)
            power *= 1 - 0.3 * FaceScene.bump(gutter.age, 0, 0.36, 0.1)
        }
        let shown = present * now.alpha
        let ringing = now.flashAge.map { $0 >= 0 && $0 < 0.45 } ?? false
        guard shown > 0.01 || flash > 0.01 || ringing else { return .none }
        let reach = look.reach * (0.45 + 0.55 * power) * (1 + 0.3 * flash) * now.reach
        var aura = FaceAura.none
        aura.glows.append(
            FaceGlow(
                x: body.cx, y: body.cy - 0.12 * reach, radius: body.radius + reach * 0.85, color: look.glow,
                alpha: min(1, look.glowAlpha * shown * (dark ? 1 : 0.8) + 0.9 * flash * present)))
        let last = look.layers.count - 1
        for (index, layer) in look.layers.enumerated() {
            let outline = flame(
                body, reach: reach * layer.scale, look: look, scene: scene, rise: now.rise + Double(index) * 0.37,
                cel: now.cel, flow: now.flow, key: UInt64(index + 1), still: still)
            var color = dark ? layer.dark : layer.light
            if index == last { color = color.mixed(with: .white, flash) }
            aura.behind.append(FaceLight(outline: outline, color: color, alpha: min(1, (dark ? layer.alpha.dark : layer.alpha.light) * shown)))
            guard index < last else { continue }
            let edge = index == 0 ? look.edge.on(dark: dark) : color
            aura.behind.append(
                FaceLight(
                    outline: outline, color: edge, alpha: min(1, (index == 0 ? 0.75 : 0.5) * shown),
                    line: index == 0 ? 0.34 : 0.22))
        }
        if !still {
            aura.behind += streaks(look, body: body, reach: reach, scene: scene, dark: dark, shown: shown)
        }
        if let flashAge = now.flashAge, flashAge >= 0, flashAge < 0.45 {
            let mid = look.layers[min(1, last)]
            aura.behind.append(shockwave(body, age: flashAge, color: dark ? mid.dark : mid.light, alpha: present))
        }
        guard !still else { return aura }
        aura.front += bolts(look, body: body, reach: reach, scene: scene, dark: dark, shown: shown)
        aura.front += motes(look, body: body, reach: reach, scene: scene, dark: dark, shown: shown)
        return aura
    }

    /// How far a tongue reaches at `theta` from the top, as a share of the crown's: all of it over
    /// the head, about three quarters at the shoulders, under half at the feet.
    static func profile(_ theta: Double) -> Double {
        0.42 + 0.58 * pow((1 + cos(theta)) / 2, 1.3)
    }

    /// How much of a form's reach is the body of its flame, standing off the silhouette, and how
    /// much the tongues that rise off that body.
    static let body = 0.28, tongue = 0.95

    /// How far either side of the top the crown's base spreads, in turns of a half circle: the
    /// tongues climbing the sides fold away before they reach it.
    static let crownBase = 0.13
    /// Where a climbing tongue begins to fold away, and where it is gone, as shares of its climb.
    static let foldFrom = 0.6, foldTo = 0.8

    static func unit(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        let length = max(1e-9, (x * x + y * y).squareRoot())
        return (x / length, y / length)
    }

    private struct Corner {
        var x: Double, y: Double
        /// For a tongue's tip, the middle of its base, which its sides bow toward or away from.
        var anchor: (x: Double, y: Double)?
    }

    /// One layer's outline: a broad crown over the head, and tongues born at the feet that climb
    /// each side, lengthen as they rise and fold away under the crown. A spiked one jumps from drawing to
    /// drawing, or runs from one to the next where `flow` says how far on its way it is, every tongue then
    /// swaying as itself all the way up.
    static func flame(
        _ body: AuraBody, reach: Double, look: FlameLook, scene: FaceScene, rise: Double, cel: Int, flow: Double? = nil,
        key: UInt64, still: Bool
    ) -> BrandOutline {
        let count = look.tongues
        let climbed = rise * look.rise
        let whole = floor(climbed), part = climbed - whole
        let t = still ? 0 : scene.t
        let cel = UInt64(bitPattern: Int64(still ? 0 : cel)), eased = flow.map(FaceScene.smooth) ?? 0
        func wobble(_ side: UInt64, _ identity: Int) -> Double {
            let index = UInt64(bitPattern: Int64(identity))
            func drawn(_ cel: UInt64) -> Double {
                2 * FaceScene.unit(scene.seed, key &* 131 &+ side, index &* 7919 &+ cel) - 1
            }
            if look.spiked { return eased == 0 ? drawn(cel) : drawn(cel) + (drawn(cel &+ 1) - drawn(cel)) * eased }
            return sin(2 * .pi * (t * 1.1 + FaceScene.unit(scene.seed, key &* 131 &+ side, index)))
        }
        func valley(_ theta: Double, _ side: Double) -> Corner {
            let base = body.point(theta, side)
            let normal = body.normal(theta, side)
            let thick = reach * profile(theta) * AuraFlames.body
            return Corner(x: base.x + normal.x * thick, y: base.y + normal.y * thick - thick * 0.3, anchor: nil)
        }
        func tip(_ theta: Double, _ side: Double, _ length: Double, _ sway: Double) -> Corner {
            let base = valley(theta, side)
            let normal = body.normal(theta, side)
            let direction = unit(normal.x * 0.8 + sway, normal.y - look.lean)
            return Corner(
                x: base.x + direction.x * length, y: base.y + direction.y * length, anchor: (base.x, base.y))
        }
        var sides: [(side: Double, tips: [(theta: Double, corner: Corner)])] = []
        for side in [1.0, -1.0] {
            var tips: [(theta: Double, corner: Corner)] = []
            for index in 0..<count {
                let q = (Double(index) + part) / Double(count) * foldTo
                let identity = index - Int(whole)
                let theta = Double.pi * (1 - q)
                let envelope = FaceScene.smooth(q / 0.2) * (1 - FaceScene.smooth((q - foldFrom) / (foldTo - foldFrom)))
                let sideKey: UInt64 = side > 0 ? 1 : 2
                let swayer = flow == nil ? UInt64(index) : UInt64(bitPattern: Int64(identity))
                let length = reach * profile(theta) * AuraFlames.tongue * envelope * (1 + look.jitter * wobble(sideKey, identity))
                let sway =
                    look.spiked
                    ? 0 : 0.35 * sin(2 * .pi * (t * 0.9 + 3 * FaceScene.unit(scene.seed, key &+ sideKey, swayer)))
                tips.append((theta, tip(theta, side, max(0, length), sway)))
            }
            sides.append((side, tips.sorted { $0.theta < $1.theta }))
        }
        let crownSway = look.spiked ? 0 : 0.3 * sin(2 * .pi * t * 0.7)
        let crown = tip(0, 1, reach * AuraFlames.tongue * (1.05 + 0.6 * look.jitter * wobble(9, 0)), crownSway)
        var corners: [Corner] = [crown]
        let shoulder = Double.pi * crownBase
        corners.append(valley(shoulder, 1))
        var last = shoulder
        for (theta, corner) in sides[0].tips {
            corners.append(valley((last + theta) / 2, 1))
            corners.append(corner)
            last = theta
        }
        corners.append(valley((last + .pi) / 2, 1))
        corners.append(valley(.pi, 1))
        last = .pi
        for (theta, corner) in sides[1].tips.reversed() {
            corners.append(valley((last + theta) / 2, -1))
            corners.append(corner)
            last = theta
        }
        corners.append(valley((last + shoulder) / 2, -1))
        corners.append(valley(shoulder, -1))
        return outline(corners, spiked: look.spiked)
    }

    /// The corners joined into one closed outline: straight between two valleys, and bowed along
    /// each side of a tongue, in toward its middle for a spike and out for a flame.
    private static func outline(_ corners: [Corner], spiked: Bool) -> BrandOutline {
        guard let first = corners.first else { return BrandOutline(steps: []) }
        var steps: [BrandOutline.Step] = [.move(x: first.x, y: first.y)]
        steps.reserveCapacity(corners.count * 2)
        let bow = spiked ? 0.22 : -0.3
        for index in corners.indices {
            let from = corners[index], to = corners[(index + 1) % corners.count]
            guard let anchor = to.anchor ?? from.anchor else {
                steps.append(.line(x: to.x, y: to.y))
                continue
            }
            let mx = (from.x + to.x) / 2, my = (from.y + to.y) / 2
            let cx = mx + (anchor.x - mx) * bow, cy = my + (anchor.y - my) * bow
            steps.append(
                .curve(
                    x1: from.x + (cx - from.x) * 2 / 3, y1: from.y + (cy - from.y) * 2 / 3,
                    x2: to.x + (cx - to.x) * 2 / 3, y2: to.y + (cy - to.y) * 2 / 3, x: to.x, y: to.y))
        }
        steps.append(.close)
        return BrandOutline(steps: steps)
    }

    /// The ring a transformation throws off in its first instant, racing out and thinning away.
    private static func shockwave(_ body: AuraBody, age: Double, color: FaceRGB, alpha: Double) -> FaceLight {
        let k = age / 0.45
        let radius = body.radius + 1 + age * 30
        let points = (0...28).map { step -> (Double, Double) in
            let angle = Double(step) / 28 * 2 * .pi
            return (body.cx + radius * cos(angle), body.cy + radius * sin(angle) * 0.92)
        }
        var pen = FacePen()
        pen.stroke(points + [points[1]], width: 1.1 * (1 - k) + 0.1)
        let outline = pen.shapes.first?.outline ?? BrandOutline(steps: [])
        return FaceLight(outline: outline, color: color, alpha: 0.75 * (1 - k) * alpha)
    }

    /// The streaks of light that race up through the flames, the power visibly rising: thin
    /// slivers born low beside the body that shoot past its head and fade.
    private static func streaks(
        _ look: FlameLook, body: AuraBody, reach: Double, scene: FaceScene, dark: Bool, shown: Double
    ) -> [FaceLight] {
        guard look.streaks > 0 else { return [] }
        let color = look.edge.on(dark: dark)
        var lights: [FaceLight] = []
        for streak in 0..<look.streaks {
            let run = scene.t * look.rise * 0.45 + Double(streak) / Double(look.streaks)
            let round = floor(run), q = run - round
            let index = UInt64(bitPattern: Int64(round)) &* 37 &+ UInt64(streak)
            let x = body.cx + (2 * FaceScene.unit(scene.seed, 91, index) - 1) * (body.radius + reach * 0.22)
            let y = body.cy + body.radius * 0.55 - q * (body.radius * 1.6 + reach * 0.9)
            let length = (1.8 + 1.6 * FaceScene.unit(scene.seed, 92, index)) * (0.6 + reach / 20)
            let w = 0.2
            var pen = FacePen()
            pen.polygon([(x, y - length / 2), (x + w, y), (x, y + length / 2), (x - w, y)])
            for shape in pen.shapes {
                lights.append(FaceLight(outline: shape.outline, color: color, alpha: 0.65 * sin(.pi * q) * shown))
            }
        }
        return lights
    }

    /// The lightning that crackles through the flames: a few bolts at a time, each a jagged
    /// run out from the body that flickers twice and is gone.
    private static func bolts(
        _ look: FlameLook, body: AuraBody, reach: Double, scene: FaceScene, dark: Bool, shown: Double
    ) -> [FaceLight] {
        guard look.bolts >= 1, look.boltsAtOnce > 0 else { return [] }
        var lights: [FaceLight] = []
        for slot in 0..<look.boltsAtOnce {
            let strike = scene.event(70 + UInt64(slot), every: Double(look.boltsAtOnce) / look.bolts)
            guard strike.age >= 0, strike.age < 0.15 else { continue }
            let side = strike.r(0) < 0.5 ? 1.0 : -1.0
            let theta = Double.pi * (0.1 + 0.75 * strike.r(1))
            let base = body.point(theta, side), normal = body.normal(theta, side)
            let out = reach * profile(theta) * (0.02 + 0.25 * strike.r(2))
            var at = (base.x + normal.x * out, base.y + normal.y * out)
            var points = [at]
            let heading = atan2(normal.y - 1.1, normal.x)
            for step in 0..<4 {
                let turn = (step % 2 == 0 ? 1.0 : -1.0) * (0.35 + 0.4 * strike.r(3 + UInt64(step)))
                let length = (1.6 + 1.2 * strike.r(9 + UInt64(step))) * (0.5 + reach / 16)
                at = (at.0 + cos(heading + turn) * length, at.1 + sin(heading + turn) * length)
                points.append(at)
            }
            let flicker = strike.age < 0.05 || (strike.age > 0.08 && strike.age < 0.12) ? 1.0 : 0.35
            for (width, color, strength) in [
                (1.0, FlameLook.boltOuter.on(dark: dark), 0.75),
                (0.4, FlameLook.boltCore.on(dark: dark), 1.0),
            ] {
                var pen = FacePen()
                pen.stroke(points, width: width)
                for shape in pen.shapes {
                    lights.append(FaceLight(outline: shape.outline, color: color, alpha: strength * flicker * shown))
                }
            }
        }
        return lights
    }

    /// What drifts up through the flames: embers, or glitter, four-pointed and twinkling.
    private static func motes(
        _ look: FlameLook, body: AuraBody, reach: Double, scene: FaceScene, dark: Bool, shown: Double
    ) -> [FaceLight] {
        let count: Int, pace: Double, color: FaceRGB
        switch look.motes {
        case .none: return []
        case .embers:
            count = 4
            pace = 0.42
            color = FlameLook.ember.on(dark: dark)
        case .glitter:
            count = 6
            pace = 0.3
            color = FlameLook.glitter.on(dark: dark)
        }
        var lights: [FaceLight] = []
        for mote in 0..<count {
            let run = scene.t * pace + Double(mote) / Double(count)
            let round = floor(run), q = run - round
            let index = UInt64(bitPattern: Int64(round)) &* 31 &+ UInt64(mote)
            let x = body.cx + (2 * FaceScene.unit(scene.seed, 81, index) - 1) * (body.radius * 0.9 + reach * 0.3)
            let y = body.cy + body.radius * 0.6 - q * (body.radius * 1.5 + reach * 1.1)
            var pen = FacePen()
            let alpha: Double
            if look.motes == .embers {
                let s = 0.42 * (1 - 0.5 * q)
                pen.polygon([(x, y - s), (x + s, y), (x, y + s), (x - s, y)])
                alpha = sin(.pi * q)
            } else {
                let s = 0.85 * (0.7 + 0.3 * FaceScene.unit(scene.seed, 82, index))
                let w = s * 0.22
                pen.polygon([(x, y - s), (x + w, y - w), (x + s, y), (x + w, y + w), (x, y + s), (x - w, y + w), (x - s, y), (x - w, y - w)])
                alpha = sin(.pi * q) * (0.55 + 0.45 * sin(2 * .pi * (scene.t * 2.6 + Double(mote) * 0.37)))
            }
            for shape in pen.shapes { lights.append(FaceLight(outline: shape.outline, color: color, alpha: alpha * shown)) }
        }
        return lights
    }
}
