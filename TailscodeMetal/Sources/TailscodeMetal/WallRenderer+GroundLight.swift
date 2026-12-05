import CoreGraphics
import Foundation
@preconcurrency import Metal
import TailscodeCore

/// The smooth part of the ground, drawn a texel a point or coarser and stretched over the screen by
/// the ground pass, which adds the grid's hairlines and the dither at the display's own pixels.
/// Everything in it changes over tens of points (the gradient, the bloom, the field, the light a tile
/// spills, a ripple, the vignette), so shading it at every pixel of a 3x phone spent nine times the
/// work for the same picture: 7.3 of an iPhone XS's 13.6 ms a frame.
///
/// A tile's spill and a ripple stop dead at the tile's edge, which a stretched texel would smear into
/// a dark seam a point wide. So `texture` carries them on under the tile as if the edge were
/// not there, `edges` carries what that added under each tile and marks the texels beside an edge,
/// and the ground pass takes the addition back out, deciding which side of the edge a pixel is on at
/// the display's own pixels wherever a texel is marked.
struct GroundLight {
    static let format = MTLPixelFormat.rgba16Float

    /// Texels the light is kept at, at most; a larger screen gets coarser texels instead.
    static let budget = 600_000.0

    let texture: MTLTexture?
    let edges: MTLTexture?
    let texelsPerPoint: SIMD2<Float>
    let inverse: SIMD2<Float>

    /// The texture's size for a screen of `points`: a texel a point where that fits the budget.
    static func texels(for points: CGSize) -> (width: Int, height: Int) {
        let area = Double(points.width * points.height)
        let pointsPerTexel = max(1, (area / budget).squareRoot())
        return (
            max(1, Int((Double(points.width) / pointsPerTexel).rounded())),
            max(1, Int((Double(points.height) / pointsPerTexel).rounded()))
        )
    }
}

extension WallRenderer {
    /// The light texture for this frame's screen, made again only when its size changes.
    func groundLight(for scene: WallScene, drawableSize: CGSize, pixelsPerPoint: Float) -> GroundLight {
        let scale = Double(max(pixelsPerPoint, 0.0001))
        let points = CGSize(
            width: scene.width > 0 ? scene.width : Double(drawableSize.width) / scale,
            height: scene.height > 0 ? scene.height : Double(drawableSize.height) / scale)
        let texels = GroundLight.texels(for: points)
        var texture = light?.texture
        var edges = light?.edges
        if texture?.width != texels.width || texture?.height != texels.height {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: GroundLight.format, width: texels.width, height: texels.height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            texture = device.makeTexture(descriptor: descriptor)
            edges = device.makeTexture(descriptor: descriptor)
        }
        let made = GroundLight(
            texture: texture,
            edges: edges,
            texelsPerPoint: SIMD2(Float(Double(texels.width) / points.width), Float(Double(texels.height) / points.height)),
            inverse: SIMD2(Float(1 / max(1, drawableSize.width)), Float(1 / max(1, drawableSize.height))))
        light = made
        return made
    }

    func encodeGroundLight(_ light: GroundLight, commandBuffer: MTLCommandBuffer) {
        guard let texture = light.texture, let edges = light.edges else { return }
        let pass = MTLRenderPassDescriptor()
        for (index, target) in [texture, edges].enumerated() {
            pass.colorAttachments[index].texture = target
            pass.colorAttachments[index].loadAction = .dontCare
            pass.colorAttachments[index].storeAction = .store
        }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(groundLightState)
        encoder.setFragmentBytes(groundScratch, length: GroundLayout.floats * 4, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }
}
