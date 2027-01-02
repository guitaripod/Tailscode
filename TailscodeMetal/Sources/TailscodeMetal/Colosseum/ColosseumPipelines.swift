import Foundation
@preconcurrency import Metal
import TailscodeCore

/// The Colosseum's programs as pipelines, built once for the whole process. A program is needed
/// once for every way it is blended and every kind of texture it is drawn into; the ones a frame
/// asks for are known beforehand, so they can all be built long before anybody looks.
final class ColosseumPipelines: @unchecked Sendable {
    /// What eight-bit textures and the screen are kept in, so one pipeline serves both.
    static let plain = MTLPixelFormat.bgra8Unorm
    static let deep = MTLPixelFormat.rgba16Float
    static let samples = 4

    /// The states an outline is filled through, by `ColosseumFill.Step`.
    struct Stencils: @unchecked Sendable {
        var steps: [MTLDepthStencilState]
        /// What each step marks with.
        var reference: [UInt32]
    }

    struct Fills: @unchecked Sendable {
        var count: MTLRenderPipelineState
        var cover: MTLRenderPipelineState
        var stencils: Stencils
    }

    private struct Key: Hashable {
        var program: Int32
        var blend: Int32
        var isDeep: Bool
    }

    let device: MTLDevice
    let fills: Fills
    /// What lets a figure's near side hide its far one.
    let nearest: MTLDepthStencilState
    private let library: MTLLibrary
    private let lock = NSLock()
    private var made: [Key: MTLRenderPipelineState] = [:]

    private static let shelf = NSLock()
    nonisolated(unsafe) private static var kept: [UInt64: ColosseumPipelines] = [:]

    /// The pipelines of `device`, built on the first ask; nil when its GPU refuses them.
    static func on(_ device: MTLDevice, parts: [(name: String, text: String)]? = nil) throws -> ColosseumPipelines {
        shelf.lock()
        defer { shelf.unlock() }
        if parts == nil, let known = kept[device.registryID] { return known }
        let pipelines = try ColosseumPipelines(device, parts: parts ?? ColosseumShaders.parts)
        if parts == nil { kept[device.registryID] = pipelines }
        return pipelines
    }

    private init(_ device: MTLDevice, parts: [(name: String, text: String)]) throws {
        self.device = device
        let options = MTLCompileOptions()
        options.mathMode = .fast
        library = try device.makeLibrary(source: ColosseumShaders.metal(parts: parts) + Self.fillSource, options: options)
        fills = try Self.fills(device, library)
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let nearest = device.makeDepthStencilState(descriptor: depth) else { throw ColosseumRefusal(description: "no depth") }
        self.nearest = nearest
    }

    /// Builds everything a frame can ask for.
    func warm() throws {
        for recipe in ColosseumFrame.recipes { _ = try pipeline(recipe.program.rawValue, recipe.blend.rawValue, isDeep: recipe.isDeep) }
        for recipe in ColosseumFrame.figures { _ = try figure(recipe.program.rawValue, isDeep: recipe.isDeep, isFlat: recipe.isFlat) }
    }

    /// The pipeline a figure is drawn with, solid or laid flat.
    func figure(_ program: Int32, isDeep: Bool, isFlat: Bool) throws -> MTLRenderPipelineState {
        let key = Key(program: program, blend: isFlat ? -2 : -1, isDeep: isDeep)
        if let known = lock.withLock({ made[key] }) { return known }
        guard let program = ColosseumProgram(rawValue: program), program.isFigure else { throw ColosseumRefusal(description: "no figure \(program)") }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = program.name
        descriptor.vertexFunction = library.makeFunction(name: program.vertex)
        descriptor.fragmentFunction = library.makeFunction(name: program.fragment)
        descriptor.colorAttachments[0]!.pixelFormat = isDeep ? Self.deep : Self.plain
        if !isFlat {
            descriptor.rasterSampleCount = Self.samples
            descriptor.depthAttachmentPixelFormat = .depth32Float
        }
        let state = try device.makeRenderPipelineState(descriptor: descriptor)
        lock.withLock { made[key] = state }
        return state
    }

    /// The pipeline a batch is drawn with. One is built with the shelf open, so a frame that needs
    /// this one never stands behind the warm-up building another.
    func pipeline(_ program: Int32, _ blend: Int32, isDeep: Bool) throws -> MTLRenderPipelineState {
        let key = Key(program: program, blend: blend, isDeep: isDeep)
        if let known = lock.withLock({ made[key] }) { return known }
        guard let program = ColosseumProgram(rawValue: program) else { throw ColosseumRefusal(description: "no program \(program)") }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = program.name
        descriptor.vertexFunction = library.makeFunction(name: program.vertex)
        descriptor.fragmentFunction = library.makeFunction(name: program.fragment)
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = isDeep ? Self.deep : Self.plain
        Self.blend(color, ColosseumBatch.Blend(rawValue: blend) ?? .over)
        let state = try device.makeRenderPipelineState(descriptor: descriptor)
        lock.withLock { made[key] = state }
        return state
    }

    private static func blend(_ color: MTLRenderPipelineColorAttachmentDescriptor, _ blend: ColosseumBatch.Blend) {
        guard blend != .replace else { return }
        color.isBlendingEnabled = true
        switch blend {
        case .replace: break
        case .over:
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.one, .one)
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
        case .add:
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.one, .one)
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.one, .one)
        case .glow:
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.oneMinusDestinationColor, .zero)
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.one, .one)
        case .cut:
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.zero, .zero)
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
        }
    }

    private static let fillSource = """

        struct FillOut { float4 position [[position]]; };
        vertex FillOut fill_vs(uint vertex_ [[vertex_id]], const device float2 *points [[buffer(0)]], constant float2 &size [[buffer(1)]]) {
          FillOut o;
          float2 p = points[vertex_];
          o.position = float4(p.x / size.x * 2.0 - 1.0, 1.0 - p.y / size.y * 2.0, 0.0, 1.0);
          return o;
        }
        fragment float4 fill_fs(constant float4 &color [[buffer(0)]]) { return float4(color.rgb * color.a, color.a); }
        fragment float4 count_fs() { return float4(0.0); }

        """

    private static func fills(_ device: MTLDevice, _ library: MTLLibrary) throws -> Fills {
        func pipeline(_ fragment: String, writes: Bool) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = fragment
            descriptor.vertexFunction = library.makeFunction(name: "fill_vs")
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.rasterSampleCount = samples
            descriptor.stencilAttachmentPixelFormat = .stencil8
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = plain
            blend(color, .over)
            if !writes { color.writeMask = [] }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        return try Fills(count: pipeline("count_fs", writes: false), cover: pipeline("fill_fs", writes: true), stencils: stencils(device))
    }

    /// What counting an outline, adding it to a shape and painting that do to the stencil.
    static func stencils(_ device: MTLDevice) throws -> Stencils {
        func face(_ compare: MTLCompareFunction, _ pass: MTLStencilOperation, reads: UInt32, writes: UInt32) -> MTLStencilDescriptor {
            let one = MTLStencilDescriptor()
            one.stencilCompareFunction = compare
            one.depthStencilPassOperation = pass
            one.readMask = reads
            one.writeMask = writes
            return one
        }
        func state(_ front: MTLStencilDescriptor, _ back: MTLStencilDescriptor? = nil) throws -> MTLDepthStencilState {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.frontFaceStencil = front
            descriptor.backFaceStencil = back ?? front
            guard let made = device.makeDepthStencilState(descriptor: descriptor) else { throw ColosseumRefusal(description: "no stencil") }
            return made
        }
        let mark = face(.notEqual, .replace, reads: 0x7F, writes: 0xFF)
        return try Stencils(
            steps: [
                state(face(.always, .incrementWrap, reads: 0x7F, writes: 0x7F), face(.always, .decrementWrap, reads: 0x7F, writes: 0x7F)),
                state(face(.always, .invert, reads: 0x7F, writes: 0x01)),
                state(mark), state(mark),
                state(face(.equal, .zero, reads: 0x80, writes: 0xFF)),
                state(face(.notEqual, .zero, reads: 0x7F, writes: 0xFF)),
                state(face(.always, .keep, reads: 0, writes: 0)),
            ],
            reference: [0, 0, 0x80, 0x00, 0x80, 0x00, 0x00])
    }
}

/// Why a GPU cannot draw the Colosseum.
public struct ColosseumRefusal: Error, CustomStringConvertible {
    public let description: String
}
