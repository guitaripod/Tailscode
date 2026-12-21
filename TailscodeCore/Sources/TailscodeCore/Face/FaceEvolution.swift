import Foundation

/// Whether the person asked the system to dim flashing lights, as the client reads it. A
/// transformation's silhouette then brightens steadily as the power gathers instead of strobing,
/// which it otherwise does up to seventeen times a second just before the blow.
public enum FaceFlashes {
    /// Written only by the client's interface thread when the setting changes and read by face
    /// renders; a render that reads it a frame late strobes or brightens for that one frame.
    nonisolated(unsafe) public static var dimmed = false
}

/// A face changing into a stronger form, the way a fighter powers up: it crouches, then swells with
/// a heartbeat that quickens and shakes harder and harder inside a column of light while rings of it
/// climb round its body, motes rush in and its silhouette strobes white, and in the last instant it
/// is crushed in on itself, white hot, until the power lands in one blow: the body bursts apart in
/// shards of light, a shockwave and rays are thrown out with the new form's flames far past their
/// size, and the character bursts back out of the light larger than its own, springing back and
/// blazing while the form settles in over the rest of the show. Everything it adds is in the hero's 24-unit box, inside the room a
/// face leaves its aura (`reach` of the box's middle), and told from the moment it began, so a face
/// drawn at any rate plays the same show.
struct FaceEvolution: Sendable, Equatable {
    let from: AuraForm
    var to: AuraForm
    let began: Double
    var move: AuraTransformation

    var landsAt: Double { began + move.impact }
    var endsAt: Double { began + move.duration }

    /// How far the power has gathered at `time`, `0` when it began to `1` on the blow.
    func gathered(at time: Double) -> Double { min(1, max(0, (time - began) / move.impact)) }

    /// The height the character grows and springs about, a little under its middle.
    static let pivot = 14.0
    /// How far from the box's middle the show's light may reach, the room every client leaves a
    /// face's aura past its square.
    static let reach = 25.0

    /// What the show does to the character at `time`, its middle at `x`: a crouch, then a swell
    /// that beats faster and a shaking that grows as it rises, crushed small in the last instant,
    /// and on the blow bursting back out of the light past its size, springing back and blazing a
    /// moment larger.
    func hero(at time: Double, x: Double) -> FaceAffine {
        let u = time - began
        guard time >= landsAt else {
            let g = gathered(at: time)
            let crouch = sin(.pi * min(1, u / 0.16))
            let beat = 0.5 + 0.5 * sin(2 * .pi * (1.2 * u + 3.4 * u * u / move.impact))
            let swell = 1 + 0.1 * g + 0.07 * g * beat
            let crush = FaceScene.smooth((u - move.impact + FaceEvolution.crush) / FaceEvolution.crush)
            let size = swell * (1 - 0.32 * crush)
            let shake = 0.55 * pow(g, 1.6) * (1 - crush)
            let dx = shake * sin(2 * .pi * 27 * u), dy = 0.45 * shake * sin(2 * .pi * 19 * u + 1.3)
            return FaceAffine.scale(size * (1 + 0.1 * crouch), size * (1 - 0.16 * crouch), about: x, FaceEvolution.pivot)
                .then(.move(dx, dy - 1.2 * FaceScene.smooth(g)))
        }
        let a = time - landsAt
        let scale: Double
        if a < FaceEvolution.burstOut {
            let k = a / FaceEvolution.burstOut
            scale = 0.68 + 0.67 * (1 - (1 - k) * (1 - k))
        } else {
            let b = a - FaceEvolution.burstOut
            scale = 1 + 0.35 * exp(-b / 0.17) * cos(2 * .pi * b / 0.42) + 0.04 * (1 - FaceScene.smooth(a / 1.1))
        }
        return FaceAffine.scale(scale, scale, about: x, FaceEvolution.pivot).then(.move(0, -1.2 * exp(-a / 0.12)))
    }

    /// How long before the blow the character is crushed in on itself.
    static let crush = 0.12
    /// How long the character takes to burst back out of the light to the most it grows.
    static let burstOut = 0.09

    /// The light the character's whole silhouette is lit with at `time`: strobing faster and
    /// brighter as the power gathers, whole on the blow, then fading to show the new form.
    func flash(at time: Double, dark: Bool, dimmed: Bool = FaceFlashes.dimmed) -> FaceFlash? {
        let alpha: Double
        if time < landsAt {
            let u = time - began, g = gathered(at: time)
            let strobe = dimmed ? 0.5 : 0.5 + 0.5 * cos(2 * .pi * (3 * u + 7 * u * u / move.impact))
            let whole = FaceScene.smooth((u - move.impact + FaceEvolution.crush) / FaceEvolution.crush)
            alpha = max(pow(g, 1.4) * (0.35 + 0.65 * strobe), whole)
        } else {
            alpha = exp(-(time - landsAt) / 0.2)
        }
        guard alpha > 0.01 else { return nil }
        return FaceFlash(color: Shade(to, dark: dark).white, alpha: min(1, alpha))
    }

    /// The power the face's flames burn at during the show, from the pose's `charge`: drawn in as
    /// the power gathers, then thrown out far past it on the blow, ebbing over the rest, never so
    /// far that the flames would leave the room a face has for them.
    func power(_ charge: Double, at time: Double) -> Double {
        guard time >= landsAt else { return charge * (1 - 0.5 * gathered(at: time)) }
        let reach = AuraLook.of(to).reach
        let boost = min(0.9, max(0.15, (12 / reach - 0.45) / 0.55 - charge))
        return charge + boost * exp(-(time - landsAt) / 0.45)
    }

    /// How much faster than the pose's pace the flames climb during the show: roaring as the power
    /// gathers, calming after the blow.
    func heat(at time: Double) -> Double {
        time < landsAt ? 2.5 * gathered(at: time) : 2.5 * exp(-(time - landsAt) / 0.35)
    }

    /// Whether what flies round a face in its pose is hidden at `time`, from the start until a
    /// moment after the blow.
    func hidesSparks(at time: Double) -> Bool { time < landsAt + 0.4 }

    /// The light the show throws round `body` at `time`: before the blow the column, the rays and
    /// the far side of each climbing ring behind the character, the near side, the motes rushing
    /// in and the lightning over it; after it, the flare, the rays thrown out, the shockwave on the
    /// air and on the ground, and what the blow scatters.
    func burst(at time: Double, body: AuraBody, seed: UInt64, dark: Bool) -> FaceAura {
        let shade = Shade(to, dark: dark)
        var aura = FaceAura.none
        if time < landsAt {
            gather(into: &aura, at: time, body: body, seed: seed, shade)
        } else {
            blow(into: &aura, since: time - landsAt, body: body, seed: seed, shade)
        }
        return aura
    }

    private func gather(into aura: inout FaceAura, at time: Double, body: AuraBody, seed: UInt64, _ shade: Shade) {
        let u = time - began, g = gathered(at: time)
        let r = body.radius
        aura.glows.append(
            FaceGlow(
                x: body.cx, y: body.cy, radius: min(FaceEvolution.reach - FaceEvolution.off(body), r * (0.7 + 1.1 * g)),
                color: shade.glow,
                alpha: (0.2 + 0.6 * g * g) * shade.share))
        aura.behind.append(
            FaceEvolution.column(body, width: r * (0.3 + 1.2 * g), color: shade.glow, alpha: 0.3 * FaceScene.smooth(g / 0.4) * shade.share))
        aura.behind.append(
            FaceEvolution.column(body, width: r * (0.1 + 0.45 * g), color: shade.white, alpha: 0.5 * g * shade.share))
        aura.behind += FaceEvolution.rays(
            body, count: 10, turn: 0.25 * u + 0.6 * u * u, inner: r * 0.75, outer: r * (0.95 + 0.8 * g), width: 0.8,
            colors: [shade.glow, shade.white], alpha: 0.45 * g * g * shade.share, seed: seed)
        let climb = 1.6 * u + 2.2 * u * u / move.impact
        for ring in 0..<3 {
            var q = climb + Double(ring) / 3
            q -= floor(q)
            let y = body.cy + r * 0.95 - q * (1.9 * r + 1.5)
            let rx = r * (1.05 + 0.2 * sin(.pi * q))
            let alpha = sin(.pi * q) * (0.35 + 0.65 * g) * shade.share
            aura.behind.append(
                FaceEvolution.ellipse(
                    body.cx, y, rx, rx * 0.24, from: .pi, to: 2 * .pi, width: 0.5, color: shade.edge, alpha: alpha * 0.55))
            aura.front.append(
                FaceEvolution.ellipse(
                    body.cx, y, rx, rx * 0.24, from: 0, to: .pi, width: 0.65, color: shade.white, alpha: alpha))
        }
        aura.front += inrush(at: u, gathered: g, body: body, seed: seed, shade)
        if shade.crackles {
            aura.front += FaceEvolution.lightning(
                body, slot: Int(u / 0.06), count: 2, strength: g, seed: seed, dark: shade.dark)
        }
    }

    private func blow(into aura: inout FaceAura, since a: Double, body: AuraBody, seed: UInt64, _ shade: Shade) {
        let r = body.radius
        let rest = max(0.1, move.duration - move.impact)
        let room = FaceEvolution.reach - FaceEvolution.off(body) - 0.1 * r
        aura.glows.append(
            FaceGlow(
                x: body.cx, y: body.cy, radius: min(room, r * (1.3 + 1.6 * FaceScene.smooth(a / 0.22))), color: shade.flare,
                alpha: 0.95 * exp(-a / 0.28) * shade.share))
        aura.glows.append(
            FaceGlow(
                x: body.cx, y: body.cy - 0.1 * r, radius: min(room, r * 2.3), color: shade.glow,
                alpha: 0.32 * FaceScene.smooth(a / 0.1) * (1 - FaceScene.smooth(a / rest)) * shade.share))
        let fade = exp(-a / 0.32)
        if fade > 0.02 {
            let far = min(r * 2.55, FaceEvolution.reach - 1.5)
            aura.behind += FaceEvolution.rays(
                body, count: 16, turn: 0.02 + 0.05 * a, inner: r * 0.6,
                outer: r * 1.25 + max(0, far - r * 1.25) * FaceScene.smooth(a / 0.16),
                width: 2.2 * (1 - 0.6 * FaceScene.smooth(a / 0.5)), colors: [shade.white, shade.glow],
                alpha: 0.9 * fade * shade.share, seed: seed)
        }
        if a < 0.4 {
            let k = a / 0.4
            let wave = r * 1.15 + max(0, FaceEvolution.reach - 1.5 - r * 1.15) * (1 - exp(-a / 0.09))
            aura.front.append(
                FaceEvolution.ellipse(
                    body.cx, body.cy, wave, wave * 0.92, from: 0, to: 2 * .pi, width: 0.9 * (1 - k) + 0.08,
                    color: shade.white, alpha: 0.9 * (1 - FaceScene.smooth(k)) * shade.share))
        }
        let blast = a - 0.04
        if blast > 0, blast < 0.45 {
            let k = blast / 0.45
            let wave = r * 1.3 + max(0, FaceEvolution.reach - 2.6 - r * 1.3) * (1 - exp(-blast / 0.13))
            aura.behind.append(
                FaceEvolution.ellipse(
                    body.cx, body.cy, wave, wave * 0.92, from: 0, to: 2 * .pi, width: 2.6 * (1 - 0.5 * k),
                    color: shade.glow, alpha: 0.4 * (1 - FaceScene.smooth(k)) * shade.share))
        }
        let ground = a - 0.05
        if ground > 0, ground < 0.5 {
            let k = ground / 0.5
            let feet = body.cy + r * 0.85
            let below = feet - 12, room = FaceEvolution.reach - 1.2
            let widest = min(r * 0.8 + 14, (max(0, room * room - below * below)).squareRoot())
            let rx = r * 0.8 + max(0, widest - r * 0.8) * (1 - exp(-ground / 0.14))
            let width = 1.0 * (1 - k) + 0.1, alpha = 0.85 * (1 - FaceScene.smooth(k)) * shade.share
            aura.behind.append(
                FaceEvolution.ellipse(body.cx, feet, rx, rx * 0.28, from: .pi, to: 2 * .pi, width: width, color: shade.glow, alpha: alpha * 0.6))
            aura.front.append(
                FaceEvolution.ellipse(body.cx, feet, rx, rx * 0.28, from: 0, to: .pi, width: width, color: shade.glow, alpha: alpha))
        }
        if a < 0.9 { aura.front += shatter(since: a, body: body, seed: seed, shade) }
        if a < 0.7 { aura.front += scatter(since: a, body: body, seed: seed, shade) }
        if shade.crackles, a < 0.18 {
            aura.front += FaceEvolution.lightning(
                body, slot: 1000 + Int(a / 0.06), count: 3, strength: 1 - a / 0.18, seed: seed, dark: shade.dark)
        }
    }

    /// The motes rushing in toward the body from every side as the power gathers, each a streak
    /// that swirls inward and is swallowed, brighter the nearer the blow.
    private func inrush(at u: Double, gathered g: Double, body: AuraBody, seed: UInt64, _ shade: Shade) -> [FaceLight] {
        let life = 0.34, count = 12
        var lights: [FaceLight] = []
        for mote in 0..<count {
            let run = u / life + Double(mote) / Double(count)
            let round = floor(run), q = run - round
            let index = UInt64(bitPattern: Int64(round)) &* 29 &+ UInt64(mote)
            let angle = 2 * .pi * FaceScene.unit(seed, 410, index) + 1.2 * q
            let from = min(body.radius * (1.5 + 0.9 * FaceScene.unit(seed, 411, index)), FaceEvolution.reach - 3 - FaceEvolution.off(body))
            let d = from * (1 - pow(q, 1.5)) + body.radius * 0.2 * pow(q, 1.5)
            let alpha = FaceScene.smooth(q / 0.15) * (1 - FaceScene.smooth((q - 0.8) / 0.2)) * g.squareRoot() * shade.share
            guard alpha > 0.01 else { continue }
            let c = cos(angle), s = sin(angle)
            let head = (body.cx + d * c, body.cy + d * s * 0.9)
            let length = 0.9 + 2.2 * q
            let tail = (head.0 + c * length, head.1 + s * length * 0.9)
            let w = 0.45 * (1 - 0.4 * q)
            lights.append(
                FaceLight(
                    outline: FaceEvolution.kite(head, tail, width: w), color: mote.isMultiple(of: 2) ? shade.white : shade.spark,
                    alpha: alpha))
        }
        return lights
    }

    /// The body bursting apart on the blow: shards of light torn from all over it, flung outward
    /// tumbling, dragged to a stop and burnt out, while the new form bursts out of the light where
    /// it stood.
    private func shatter(since a: Double, body: AuraBody, seed: UInt64, _ shade: Shade) -> [FaceLight] {
        var lights: [FaceLight] = []
        let r = body.radius
        for index in 0..<26 {
            let key = UInt64(index)
            let life = 0.5 + 0.35 * FaceScene.unit(seed, 450, key)
            guard a < life else { continue }
            let angle = 2 * .pi * (Double(index) / 26 + 0.5 * FaceScene.unit(seed, 451, key) / 26)
            let from = r * 0.85 * FaceScene.unit(seed, 452, key).squareRoot()
            let c = cos(angle), s = sin(angle)
            let speed = 26 + 30 * FaceScene.unit(seed, 453, key)
            let drag = 3.8
            let size = (0.75 + 0.85 * FaceScene.unit(seed, 454, key)) * (1 - 0.6 * a / life)
            let room = FaceEvolution.reach - 0.5 - FaceEvolution.off(body) - size * 1.5 - from
            let d = from + min(speed / drag, max(0, room)) * (1 - exp(-drag * a))
            let x = body.cx + d * c, y = body.cy + d * s * 0.92
            let spin = (FaceScene.unit(seed, 455, key) - 0.5) * 14 * a + angle
            let corners = (0..<4).map { corner -> (Double, Double) in
                let turn = spin + Double(corner) * .pi / 2
                let stretch = corner.isMultiple(of: 2) ? 1.0 : 0.55
                return (x + cos(turn) * size * stretch, y + sin(turn) * size * stretch)
            }
            var pen = FacePen()
            pen.polygon(corners)
            let colors = [shade.white, shade.flare, shade.spark]
            let alpha = (1 - FaceScene.smooth((a - 0.35 * life) / (0.65 * life))) * shade.share
            guard alpha > 0.01, let outline = pen.shapes.first?.outline else { continue }
            lights.append(FaceLight(outline: outline, color: colors[index % colors.count], alpha: alpha))
        }
        return lights
    }

    /// What the blow scatters: streaks flung out from the body, quick at first and dragged to a
    /// stop, fading as they go, and for the blue form glitter left twinkling in the air.
    private func scatter(since a: Double, body: AuraBody, seed: UInt64, _ shade: Shade) -> [FaceLight] {
        var lights: [FaceLight] = []
        for index in 0..<16 {
            let j = FaceScene.unit(seed, 430, UInt64(index))
            let angle = 2 * .pi * (Double(index) / 16 + 0.04 * j)
            let speed = 45 + 30 * FaceScene.unit(seed, 431, UInt64(index))
            let drag = 4.5
            let start = body.radius * 0.6, room = FaceEvolution.reach - 1 - FaceEvolution.off(body) - start
            let d = start + min(speed / drag, room) * (1 - exp(-drag * a))
            let length = min(4, 0.04 * speed * exp(-drag * a) + 0.3)
            let c = cos(angle), s = sin(angle)
            let head = (body.cx + d * c, body.cy + d * s * 0.95)
            let tail = (head.0 - c * length, head.1 - s * length * 0.95)
            let alpha = (1 - FaceScene.smooth(a / (0.45 + 0.2 * j))) * shade.share
            guard alpha > 0.01 else { continue }
            lights.append(
                FaceLight(
                    outline: FaceEvolution.kite(head, tail, width: 0.45), color: index.isMultiple(of: 2) ? shade.white : shade.spark,
                    alpha: alpha))
        }
        guard shade.glitters else { return lights }
        for index in 0..<8 {
            let born = 0.05 + 0.35 * FaceScene.unit(seed, 440, UInt64(index))
            let age = a - born
            guard age > 0, age < 0.3 else { continue }
            let angle = 2 * .pi * FaceScene.unit(seed, 441, UInt64(index))
            let d = min(body.radius * (1.1 + 0.9 * FaceScene.unit(seed, 442, UInt64(index))), FaceEvolution.reach - 2.5 - FaceEvolution.off(body))
            let x = body.cx + d * cos(angle), y = body.cy + d * sin(angle) * 0.9
            let size = 1.1 * sin(.pi * age / 0.3)
            let w = size * 0.22
            var pen = FacePen()
            pen.polygon([
                (x, y - size), (x + w, y - w), (x + size, y), (x + w, y + w), (x, y + size), (x - w, y + w), (x - size, y),
                (x - w, y - w),
            ])
            for shape in pen.shapes {
                lights.append(FaceLight(outline: shape.outline, color: shade.white, alpha: shade.share))
            }
        }
        return lights
    }

    /// How far the body's middle stands from the box's.
    private static func off(_ body: AuraBody) -> Double {
        ((body.cx - 12) * (body.cx - 12) + (body.cy - 12) * (body.cy - 12)).squareRoot()
    }

    /// A column of light standing through the body, a long lens soft at both ends.
    private static func column(_ body: AuraBody, width: Double, color: FaceRGB, alpha: Double) -> FaceLight {
        let top = max(body.cy - body.radius - 14, 12 - reach + 1.5)
        let bottom = min(body.cy + body.radius + 6, 12 + reach - 1.5)
        let steps = 16
        var right: [(Double, Double)] = [], left: [(Double, Double)] = []
        for step in 0...steps {
            let k = Double(step) / Double(steps)
            let half = width / 2 * pow(sin(.pi * k), 0.6)
            let y = top + (bottom - top) * k
            right.append((body.cx + half, y))
            left.append((body.cx - half, y))
        }
        var pen = FacePen()
        pen.polygon(right + left.reversed())
        return FaceLight(outline: pen.shapes.first?.outline ?? BrandOutline(steps: []), color: color, alpha: alpha)
    }

    /// Spikes of light standing out from behind the body, the way a blow is drawn in a comic, each
    /// its own length, turned `turn` of the way round.
    private static func rays(
        _ body: AuraBody, count: Int, turn: Double, inner: Double, outer: Double, width: Double, colors: [FaceRGB],
        alpha: Double, seed: UInt64
    ) -> [FaceLight] {
        guard alpha > 0.01 else { return [] }
        return (0..<count).map { index in
            let jitter = FaceScene.unit(seed, 300, UInt64(index))
            let angle = 2 * .pi * (Double(index) / Double(count) + turn + 0.03 * jitter)
            let c = cos(angle), s = sin(angle)
            let length = outer * (0.72 + 0.28 * jitter)
            let half = width / 2
            var pen = FacePen()
            pen.polygon([
                (body.cx + c * inner - s * half, body.cy + s * inner + c * half),
                (body.cx + c * length, body.cy + s * length),
                (body.cx + c * inner + s * half, body.cy + s * inner - c * half),
            ])
            return FaceLight(
                outline: pen.shapes.first?.outline ?? BrandOutline(steps: []), color: colors[index % colors.count],
                alpha: alpha * (0.6 + 0.4 * jitter))
        }
    }

    /// The stretch of an ellipse about `cx`, `cy` from angle `from` to `to`, traced `width` wide;
    /// from naught to a half turn is the side nearer the eye, which hangs below the middle.
    private static func ellipse(
        _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, from: Double, to: Double, width: Double,
        color: FaceRGB, alpha: Double
    ) -> FaceLight {
        let steps = 24
        var points = (0...steps).map { step -> (Double, Double) in
            let angle = from + (to - from) * Double(step) / Double(steps)
            return (cx + rx * cos(angle), cy + ry * sin(angle))
        }
        if to - from >= 2 * .pi - 1e-9 { points.append(points[1]) }
        var pen = FacePen()
        pen.stroke(points, width: width)
        return FaceLight(outline: pen.shapes.first?.outline ?? BrandOutline(steps: []), color: color, alpha: alpha)
    }

    /// A thin four-cornered streak from `head` back to `tail`.
    private static func kite(_ head: (Double, Double), _ tail: (Double, Double), width: Double) -> BrandOutline {
        let dx = tail.0 - head.0, dy = tail.1 - head.1
        let length = max(1e-9, (dx * dx + dy * dy).squareRoot())
        let nx = -dy / length * width / 2, ny = dx / length * width / 2
        let mid = (head.0 + dx * 0.25, head.1 + dy * 0.25)
        var pen = FacePen()
        pen.polygon([head, (mid.0 + nx, mid.1 + ny), tail, (mid.0 - nx, mid.1 - ny)])
        return pen.shapes.first?.outline ?? BrandOutline(steps: [])
    }

    /// Lightning crawling off the body, a few jagged bolts struck again every slot.
    private static func lightning(
        _ body: AuraBody, slot: Int, count: Int, strength: Double, seed: UInt64, dark: Bool
    ) -> [FaceLight] {
        guard strength > 0.01 else { return [] }
        var lights: [FaceLight] = []
        for bolt in 0..<count {
            let key = UInt64(bitPattern: Int64(slot &* 7 &+ bolt))
            let side = FaceScene.unit(seed, 421, key) < 0.5 ? 1.0 : -1.0
            let theta = Double.pi * (0.15 + 0.7 * FaceScene.unit(seed, 420, key))
            let base = body.point(theta, side), normal = body.normal(theta, side)
            var at = (base.x, base.y)
            var points = [at]
            let heading = atan2(normal.y - 0.4, normal.x)
            for step in 0..<4 {
                let turn = (step % 2 == 0 ? 1.0 : -1.0) * (0.4 + 0.5 * FaceScene.unit(seed, 422 + UInt64(step), key))
                let length = 1.1 + 0.9 * FaceScene.unit(seed, 430 + UInt64(step), key)
                at = (at.0 + cos(heading + turn) * length, at.1 + sin(heading + turn) * length)
                points.append(at)
            }
            for (width, color, share) in [
                (0.9, dark ? AuraLook.boltOuter.dark : AuraLook.boltOuter.light, 0.7),
                (0.35, dark ? AuraLook.boltCore.dark : AuraLook.boltCore.light, 1.0),
            ] {
                var pen = FacePen()
                pen.stroke(points, width: width)
                for shape in pen.shapes {
                    lights.append(FaceLight(outline: shape.outline, color: color, alpha: share * strength))
                }
            }
        }
        return lights
    }

    /// The colours a form's show is lit in on a canvas, and how strongly: white light on a dark
    /// canvas, the form's own deepest edge on a light one, where white would vanish.
    struct Shade {
        let dark: Bool
        let glow: FaceRGB
        let white: FaceRGB
        let flare: FaceRGB
        let edge: FaceRGB
        let spark: FaceRGB
        let share: Double
        let crackles: Bool
        let glitters: Bool

        init(_ form: AuraForm, dark: Bool) {
            let look = AuraLook.of(form)
            self.dark = dark
            glow = look.glow
            white = dark ? look.glow.mixed(with: .white, 0.8) : look.edge.light.mixed(with: look.glow, 0.25)
            flare = dark ? look.glow.mixed(with: .white, 0.55) : look.glow
            edge = dark ? look.edge.dark : look.edge.light
            switch look.motes {
            case .embers: spark = dark ? AuraLook.ember.dark : AuraLook.ember.light
            case .glitter: spark = dark ? AuraLook.glitter.dark : AuraLook.glitter.light
            case .none: spark = edge
            }
            share = dark ? 1 : 0.85
            crackles = look.bolts > 0
            glitters = look.motes == .glitter
        }
    }
}
