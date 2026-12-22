import Foundation

/// The strokes a transformation's show is drawn with: columns, rays, rings, streaks and lightning
/// round a character's body, each a shape of flat light in the face's 24-unit box, for any style to
/// compose its own show out of.
enum ShowLight {
    /// How far the body's middle stands from the box's.
    static func off(_ body: AuraBody) -> Double {
        ((body.cx - 12) * (body.cx - 12) + (body.cy - 12) * (body.cy - 12)).squareRoot()
    }

    /// A column of light standing through the body, a long lens soft at both ends.
    static func column(_ body: AuraBody, width: Double, color: FaceRGB, alpha: Double) -> FaceLight {
        let top = max(body.cy - body.radius - 14, 12 - FaceEvolution.reach + 1.5)
        let bottom = min(body.cy + body.radius + 6, 12 + FaceEvolution.reach - 1.5)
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
    static func rays(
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
    static func ellipse(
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
    static func kite(_ head: (Double, Double), _ tail: (Double, Double), width: Double) -> BrandOutline {
        let dx = tail.0 - head.0, dy = tail.1 - head.1
        let length = max(1e-9, (dx * dx + dy * dy).squareRoot())
        let nx = -dy / length * width / 2, ny = dx / length * width / 2
        let mid = (head.0 + dx * 0.25, head.1 + dy * 0.25)
        var pen = FacePen()
        pen.polygon([head, (mid.0 + nx, mid.1 + ny), tail, (mid.0 - nx, mid.1 - ny)])
        return pen.shapes.first?.outline ?? BrandOutline(steps: [])
    }

    /// Lightning crawling off the body, a few jagged bolts struck again every slot.
    static func lightning(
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
                (0.9, FlameLook.boltOuter.on(dark: dark), 0.7),
                (0.35, FlameLook.boltCore.on(dark: dark), 1.0),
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
}
