import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The pictures a model wears, read by GTK away from its thread and handed to the card on it.
struct Model3DPictures: @unchecked Sendable {
    let pictures: [OpaquePointer?]

    init(of cargo: Model3DCargo) {
        pictures = cargo.model.pictures.map { data in
            data.withUnsafeBytes { tailscode_model_picture($0.baseAddress, $0.count) }
        }
    }

    /// Lets go of them, once they are on the card.
    func finish() { for case let picture? in pictures { g_object_unref(UnsafeMutableRawPointer(picture)) } }
}

/// A 3D model on the graphics card. Used on GTK's thread only.
final class Model3DStage {
    let cargo: Model3DCargo
    private let stage: OpaquePointer
    private var meshes: [Int32] = []

    /// What stands behind the model: its scene's own colour, or nothing at all.
    private var backdrop: (Float, Float, Float, Float) = (0, 0, 0, 0)

    init?(_ cargo: Model3DCargo, wearing pictures: Model3DPictures, facts: Model3DShelf.Facts, moment: Double) {
        guard let display = gdk_display_get_default(), let stage = tailscode_model_stage_new(display) else {
            pictures.finish()
            return nil
        }
        self.cargo = cargo
        self.stage = stage
        let numbers = pictures.pictures.enumerated().map { index, picture in
            tailscode_model_stage_add_picture(stage, picture, cargo.colourPictures.contains(index) ? 1 : 0)
        }
        pictures.finish()
        for material in cargo.model.materials { add(material, pictures: numbers) }
        for piece in cargo.pieces {
            meshes.append(
                piece.corners.withUnsafeBytes { corners in
                    piece.surface.indices.withUnsafeBufferPointer { indices in
                        tailscode_model_stage_add_mesh(
                            stage, corners.baseAddress?.assumingMemoryBound(to: Float.self),
                            Int32(piece.surface.points.count), indices.baseAddress, Int32(indices.count),
                            Int32(piece.surface.material ?? -1))
                    }
                })
        }
        light(Model3DStudio(facts))
        if !facts.isClear, let behind = facts.backdrop {
            backdrop = (Float(behind.x), Float(behind.y), Float(behind.z), 1)
        }
        place(at: moment)
    }

    deinit { tailscode_model_stage_free(stage) }

    private func add(_ material: GLBModel.Material, pictures: [Int32]) {
        func number(_ index: Int?) -> Int32 { index.map { pictures[$0] } ?? -1 }
        var worn = TailscodeModelMaterial()
        worn.colour = (material.colour.x, material.colour.y, material.colour.z, material.colour.w)
        worn.glow = (material.glow.x, material.glow.y, material.glow.z)
        worn.metal = material.metal
        worn.rough = material.rough
        worn.normal_depth = material.normalDepth
        worn.cutoff = material.cutoff ?? 0
        worn.colour_picture = number(material.colourPicture)
        worn.surface_picture = number(material.surfacePicture)
        worn.normal_picture = number(material.normalPicture)
        worn.glow_picture = number(material.glowPicture)
        worn.is_clear = material.isClear ? 1 : 0
        worn.is_two_sided = material.isTwoSided ? 1 : 0
        tailscode_model_stage_add_material(stage, &worn)
    }

    private func light(_ studio: Model3DStudio) {
        var light = TailscodeModelLight()
        let lamps = studio.lamps.enumerated().map { index, lamp in
            var one = TailscodeModelLamp()
            let (place, shines, facing) = (Self.three(lamp.place), Self.three(lamp.light), Self.three(lamp.facing ?? .zero))
            one.place = (place.0, place.1, place.2, Float(lamp.width))
            one.light = (shines.0, shines.1, shines.2, index == 0 && lamp.isShadowing ? 1 : 0)
            one.facing = (facing.0, facing.1, facing.2, lamp.facing != nil && lamp.cone == nil ? 1 : 0)
            one.cone = lamp.cone.map { (Float($0.x), Float($0.y)) } ?? (-3, -2)
            return one
        }
        withUnsafeMutableBytes(of: &light.lamps) { into in lamps.withUnsafeBytes { into.copyMemory(from: $0) } }
        light.lamp_count = Int32(lamps.count)
        light.room = Self.three(studio.room)
        light.gain = Float(studio.gain)
        light.middle = Self.three(studio.middle)
        light.reach = Float(studio.reach)
        light.is_film_plain = studio.film.isPlain ? 1 : 0
        Self.fill(&light.film_into, studio.film.into.flatMap { [$0.x, $0.y, $0.z] })
        Self.fill(&light.film_back, studio.film.back.flatMap { [$0.x, $0.y, $0.z] })
        Self.fill(&light.film_curve, studio.film.curve)
        tailscode_model_stage_set_light(stage, &light)
    }

    /// Puts numbers in a fixed array of C's.
    private static func fill<Array>(_ array: inout Array, _ numbers: [Double]) {
        let numbers = numbers.map(Float.init)
        withUnsafeMutableBytes(of: &array) { into in numbers.withUnsafeBytes { into.copyMemory(from: $0) } }
    }

    private static func three(_ vector: SIMD3<Double>) -> (Float, Float, Float) {
        (Float(vector.x), Float(vector.y), Float(vector.z))
    }

    /// Puts everything where it is at a moment of the animation.
    func place(at moment: Double) {
        var items: [TailscodeModelItem] = []
        items.reserveCapacity(cargo.pieces.count)
        for pose in cargo.poses(at: moment) {
            var item = TailscodeModelItem()
            item.mesh = meshes[pose.piece]
            item.part = Int32(pose.part ?? -1)
            let place = pose.place.list
            withUnsafeMutableBytes(of: &item.place) { into in place.withUnsafeBytes { into.copyMemory(from: $0) } }
            items.append(item)
            pose.corners?.withUnsafeBytes { corners in
                tailscode_model_stage_move_mesh(
                    stage, meshes[pose.piece], corners.baseAddress?.assumingMemoryBound(to: Float.self),
                    Int32(cargo.pieces[pose.piece].surface.points.count))
            }
        }
        tailscode_model_stage_set_items(stage, items, Int32(items.count))
    }

    /// One view of the model, for the caller to let go of. Nil while GTK holds every picture there is.
    func draw(
        _ orbit: Model3DOrbit, width: Int32, height: Int32, lit: String?, named: Set<String>, accent: (Float, Float, Float)
    ) -> OpaquePointer? {
        var look = TailscodeModelLook()
        look.eye = Self.three(orbit.eye)
        look.right = Self.three(orbit.right)
        look.up = Self.three(orbit.up)
        look.target = Self.three(orbit.target)
        look.angle = Float(orbit.angle(inFrame: Double(width) / Double(max(1, height))))
        look.nearest = Float(orbit.depth.lowerBound)
        look.farthest = Float(orbit.depth.upperBound)
        look.lit_part = lit.flatMap { cargo.names.firstIndex(of: $0) }.map(Int32.init) ?? -1
        look.accent = accent
        look.backdrop = backdrop
        let numbers = cargo.names.enumerated().compactMap { named.contains($0.element) ? Int32($0.offset) : nil }
        return numbers.withUnsafeBufferPointer { numbers in
            look.named_parts = numbers.baseAddress
            look.named_count = Int32(numbers.count)
            return tailscode_model_stage_draw(stage, &look, width, height)
        }
    }
}
