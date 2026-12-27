import Foundation
@preconcurrency import Metal
import TailscodeCore
import simd

/// What every lake shader reads, laid out as the shaders' own struct is.
struct LakeUniforms {
    var view = SIMD4<Float>()
    var state = SIMD4<Float>()
    var more = SIMD4<Float>()
    var span = SIMD4<Float>()
    var ground = SIMD4<Float>()
    var accent = SIMD4<Float>()
    var land = SIMD4<Float>()
    var ripples: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero, .zero)

    init(_ frame: JournalLakeFrame, lake: JournalLake, dress: LakeDress, scale: Double) {
        func four(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> { SIMD4(Float(a), Float(b), Float(c), Float(d)) }
        view = four(frame.width, frame.height, scale, dress.isDark ? 1 : 0)
        state = four(frame.rise, frame.turn, frame.mist, frame.aurora)
        more = four(frame.beat, frame.gloom, frame.time.truncatingRemainder(dividingBy: 7_200), frame.sun)
        span = four(Double(lake.days), lake.lived ?? 2, lake.isQuiet ? 1 : 0, frame.grip)
        ground = four(dress.ground.red, dress.ground.green, dress.ground.blue, 1)
        let water = frame.height * LakeRenderer.waterline
        land = four(
            water, min(water * LakeRenderer.tallest, max(water - frame.inset - 46, water * 0.3)), Double(LakeRenderer.shore), frame.inset)
        withUnsafeMutableBytes(of: &ripples) { raw in
            let slots = raw.bindMemory(to: SIMD4<Float>.self)
            for (index, ripple) in frame.ripples.prefix(4).enumerated() {
                slots[index] = four(ripple.x, ripple.y, ripple.age, ripple.strength)
            }
        }
    }
}

/// Draws one lake, a frame after the other. It holds the land as it was before the last change, to
/// turn the one into the other, so it belongs to one lake and to one thread at a time.
public final class LakeRenderer {
    /// How far down the picture the water begins, how much of the sky the highest ridge takes, and
    /// where the water starts to run out into the page.
    public static let waterline = 0.66
    public static let tallest = 0.56
    static let shore = Float(0.74)

    private let kit: LakeKit
    private var lake: JournalLake?
    private var profile: MTLTexture?
    private var lights: MTLBuffer?
    private var lit = 0
    public var dress = LakeDress(ground: PresenceRGB(red: 0, green: 0, blue: 0), isDark: true)

    /// Whether it was told what to draw.
    var hasLake: Bool { profile != nil }

    public init?(kit: LakeKit? = .shared) {
        guard let kit else { return nil }
        self.kit = kit
    }

    /// A height from 0 to 1 as the texture holds it: a whole number, since an Intel Mac has no `Float16`.
    private static func level(_ height: Float) -> UInt16 { UInt16(min(max(0, height), 1) * 65_535) }

    /// The land from now on. The one before is kept beside it.
    public func show(_ next: JournalLake) {
        let was = lake ?? next
        lake = next
        let width = JournalLake.samples
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Unorm, width: width, height: 2, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = kit.device.makeTexture(descriptor: descriptor) else { return }
        for (row, land) in [next, was].enumerated() {
            var words = [UInt16](repeating: 0, count: width * 4)
            for index in 0..<width {
                words[index * 4] = Self.level(land.far[index])
                words[index * 4 + 1] = Self.level(land.middle[index])
                words[index * 4 + 2] = Self.level(land.near[index])
            }
            words.withUnsafeBytes {
                texture.replace(region: MTLRegionMake2D(0, row, width, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: width * 8)
            }
        }
        profile = texture
        lit = next.lights.count
        guard lit > 0 else { return lights = nil }
        let places = next.lights.map { light in
            SIMD4<Float>(
                Float(light.x), Float(next.height(at: light.x) * light.lift), Float(light.size), light.isUnsent ? 1 : 0)
        }
        lights = kit.device.makeBuffer(bytes: places, length: MemoryLayout<SIMD4<Float>>.stride * lit, options: .storageModeShared)
    }

    /// Paints `frame` over the whole of `target`.
    public func encode(_ frame: JournalLakeFrame, into target: MTLTexture, commands: MTLCommandBuffer) {
        guard frame.width > 1, frame.height > 1, let lake, let profile else { return }
        var uniforms = LakeUniforms(frame, lake: lake, dress: dress, scale: Double(target.width) / frame.width)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let length = MemoryLayout<LakeUniforms>.stride
        encoder.setVertexBytes(&uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&uniforms, length: length, index: 0)
        encoder.setRenderPipelineState(kit.look)
        encoder.setFragmentTexture(profile, index: 0)
        encoder.setFragmentTexture(kit.noise, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let lights, lit > 0 {
            encoder.setRenderPipelineState(kit.spark)
            encoder.setVertexBuffer(lights, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lit * 2)
        }
        encoder.endEncoding()
    }
}
