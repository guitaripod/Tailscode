import Foundation

/// Poses a character for a frame, whole in the middle of a face or at half the swing in its corner.
enum FaceRigs {
    struct Posed {
        var shapes: [FaceShape]
        /// Where the character's top stands and where its middle is, for what floats above it.
        var top: Double
        var x: Double
        /// How a sculpture of it stands the same way.
        var sculpt: SculptPose
    }

    /// The map that lifts, leans and squashes a whole character about the point it stands on.
    static func body(
        pivotX: Double, pivotY: Double, x: Double, y: Double, rot: Double, sx: Double, sy: Double
    ) -> FaceAffine {
        FaceAffine.move(-pivotX, -pivotY).then(.scale(sx, sy)).then(.turn(rot)).then(.move(pivotX + x, pivotY + y))
    }

    static func pose(_ mark: BrandMark, scene: FaceScene, minor: Bool, start: FaceAffine = .identity, isStood: Bool = false) -> Posed {
        var pen = FacePen()
        pen.map = start
        let blink = scene.blink()
        let awake = (1 - scene.w(.asleep)) * (1 - scene.w(.done))
        let d = MarkRig.dials(scene)
        let laid = MarkRig.draw(mark, d, open: d.open * (1 - blink * awake), scene: scene, minor: minor, isStood: isStood, into: &pen)
        return Posed(shapes: pen.shapes, top: laid.top, x: MarkAnatomy.of(mark).cx + d.x, sculpt: laid.sculpt)
    }

    /// The mark as its outline draws it, for a face that holds still.
    static func rest(_ mark: BrandMark) -> [FaceShape] {
        [FaceShape(outline: mark.outline, role: .ink, evenOdd: true)]
    }
}
