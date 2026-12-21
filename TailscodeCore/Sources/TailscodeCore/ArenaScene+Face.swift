import Foundation

extension ArenaScene {
    /// A living face standing with its feet at `feetX`, `feetY`, `size` points tall, mirrored to
    /// face left for a negative `facing`, squashed and tipped about its feet: its glows, the aura
    /// behind it, the character with its eyes cut out, the flash of a transformation, the bits that
    /// fly round it and the aura in front.
    mutating func face(
        _ frame: FaceFrame, crest: AgentCrest?, feetX: Double, feetY: Double, size: Double, facing: Double,
        scaleX: Double, scaleY: Double, tilt: Double, alpha: Double, palette: Palette, through shift: ArenaAffine
    ) {
        let opacity = frame.opacity * alpha
        guard opacity > 0.01 else { return }
        let map = ArenaScene.faceMap(
            feetX: feetX, feetY: feetY, size: size, sx: facing * scaleX, sy: scaleY, tilt: tilt, shift: shift)
        let unitPixels = map.unit
        for glow in frame.aura.glows + frame.burst.glows where glow.alpha > 0.005 {
            sprite(.glow, x: glow.x, y: glow.y, radius: glow.radius, width: 0,
                ink: WallInk(red: glow.color.red, green: glow.color.green, blue: glow.color.blue),
                alpha: glow.alpha * opacity, through: map)
        }
        lights(frame.aura.behind, opacity: opacity, unitPixels: unitPixels, through: map)
        lights(frame.burst.behind, opacity: opacity, unitPixels: unitPixels, through: map)
        let hero = WallInk(hex: frame.heroInk.hex(in: palette, crest: crest))
        if frame.hero.isEmpty {
            let centre = map.apply(12, 12)
            text(crest?.initial ?? "·", x: centre.x, y: centre.y, size: unitPixels * 12,
                ink: WallInk(hex: FaceInk.crest.hex(in: palette, crest: crest)), alpha: opacity)
        } else {
            beginFill()
            for role in [FaceShape.Role.ink, .cut, .over] {
                for shape in frame.hero where shape.role == role {
                    openLayer(shape.evenOdd ? .evenOdd : .nonZero, role == .cut ? .cut : .add)
                    outline(shape.outline, through: map)
                    closeLayer()
                }
            }
            endFill(hero, alpha: frame.heroAlpha * opacity)
            if let flash = frame.flash, flash.alpha > 0.005 {
                beginFill()
                for shape in frame.hero where shape.role != .cut {
                    openLayer(shape.evenOdd ? .evenOdd : .nonZero, .add)
                    outline(shape.outline, through: map)
                    closeLayer()
                }
                endFill(
                    WallInk(red: flash.color.red, green: flash.color.green, blue: flash.color.blue),
                    alpha: flash.alpha * frame.heroAlpha * opacity)
            }
        }
        for spark in frame.sparks where spark.alpha > 0.005 {
            beginFill()
            openLayer(.nonZero, .add)
            outline(spark.outline, through: map)
            closeLayer()
            endFill(WallInk(hex: spark.ink.hex(in: palette, crest: crest)), alpha: spark.alpha * opacity)
        }
        lights(frame.aura.front, opacity: opacity, unitPixels: unitPixels, through: map)
        lights(frame.burst.front, opacity: opacity, unitPixels: unitPixels, through: map)
    }

    private mutating func lights(_ lights: [FaceLight], opacity: Double, unitPixels: Double, through map: ArenaAffine) {
        for light in lights where light.alpha > 0.005 {
            beginFill()
            openLayer(.nonZero, .add)
            if light.line > 0 {
                traced(light.outline, width: light.line * unitPixels, through: map)
            } else {
                outline(light.outline, through: map)
            }
            closeLayer()
            endFill(WallInk(red: light.color.red, green: light.color.green, blue: light.color.blue),
                alpha: light.alpha * opacity)
        }
    }

    /// The map from a face's 24-unit box to pixels: the character across 70% of a square `size`
    /// points on a side that stands on the feet, scaled and turned about them.
    static func faceMap(
        feetX: Double, feetY: Double, size: Double, sx: Double, sy: Double, tilt: Double, shift: ArenaAffine
    ) -> ArenaAffine {
        let unit = size * 0.7 / 24
        let cosT = cos(tilt), sinT = sin(tilt)
        let a1 = cosT * sx * unit, b1 = sinT * sx * unit
        let c1 = -sinT * sy * unit, d1 = cosT * sy * unit
        let ox = -12 * unit, oy = -12 * unit - size / 2
        let tx1 = cosT * sx * ox - sinT * sy * oy + feetX
        let ty1 = sinT * sx * ox + cosT * sy * oy + feetY
        return ArenaAffine(
            a: shift.a * a1 + shift.c * b1, b: shift.b * a1 + shift.d * b1,
            c: shift.a * c1 + shift.c * d1, d: shift.b * c1 + shift.d * d1,
            tx: shift.a * tx1 + shift.c * ty1 + shift.tx, ty: shift.b * tx1 + shift.d * ty1 + shift.ty)
    }
}
