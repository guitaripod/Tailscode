import Foundation

/// Which rig a mark is posed by: Claude Code's critter, opencode's window and Oh My Pi's legs have
/// rigs of their own, and every other mark, and every mark in a corner, is posed by its character.
enum FaceRigs {
    struct Posed {
        var shapes: [FaceShape]
        /// Where the character's top stands and where its middle is, for what floats above it.
        var top: Double
        var x: Double
    }

    /// The map that lifts, leans and squashes a whole character about the point it stands on.
    static func body(
        pivotX: Double, pivotY: Double, x: Double, y: Double, rot: Double, sx: Double, sy: Double
    ) -> FaceAffine {
        FaceAffine.move(-pivotX, -pivotY).then(.scale(sx, sy)).then(.turn(rot)).then(.move(pivotX + x, pivotY + y))
    }

    static func pose(_ mark: BrandMark, scene: FaceScene, minor: Bool, start: FaceAffine = .identity) -> Posed {
        var pen = FacePen()
        pen.map = start
        let blink = scene.blink()
        let awake = (1 - scene.w(.asleep)) * (1 - scene.w(.done))
        switch mark {
        case .claudeCode where !minor:
            let d = CritterRig.dials(scene)
            CritterRig.draw(d, open: d.open * (1 - blink * awake), into: &pen)
            return Posed(shapes: pen.shapes, top: CritterRig.top(d), x: 12 + d.x)
        case .openCode where !minor:
            let d = WindowRig.dials(scene)
            WindowRig.draw(d, open: d.open * (1 - blink * scene.w(.idle)), scene: scene, into: &pen)
            return Posed(shapes: pen.shapes, top: WindowRig.top(d), x: 12 + d.x)
        case .ohMyPi where !minor:
            let d = PiRig.dials(scene)
            PiRig.draw(d, open: d.open * (1 - blink * awake), into: &pen)
            return Posed(shapes: pen.shapes, top: PiRig.top(d), x: 12 + d.x)
        default:
            let d = MarkRig.dials(scene)
            let top = MarkRig.draw(mark, d, open: d.open * (1 - blink * awake), scene: scene, minor: minor, into: &pen)
            return Posed(shapes: pen.shapes, top: top, x: MarkAnatomy.of(mark).cx + d.x)
        }
    }

    /// The mark as its outline draws it, for a face that holds still.
    static func rest(_ mark: BrandMark) -> [FaceShape] {
        [FaceShape(outline: mark.outline, role: .ink, evenOdd: true)]
    }
}
