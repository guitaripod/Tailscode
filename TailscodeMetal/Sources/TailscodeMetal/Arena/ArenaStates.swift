import Foundation
@preconcurrency import Metal

/// The arena's pipelines and stencil states, compiled once per device and output format for the
/// whole process.
///
/// A shape is filled by stencil-then-cover: its outlines' triangle fans count windings into the low
/// seven stencil bits (or flip the lowest for even-odd), then a quad over its bounds either paints
/// where the count is not zero, or, for a shape of several layers, folds the count into the top
/// bit (an added layer sets it, a cut clears it) before one last quad paints where the top bit
/// stands. Every pass leaves the stencil clear behind it.
struct ArenaStates: @unchecked Sendable {
    let backdrop: MTLRenderPipelineState
    let stencil: MTLRenderPipelineState
    let cover: MTLRenderPipelineState
    let sprite: MTLRenderPipelineState
    let text: MTLRenderPipelineState
    let bright: MTLRenderPipelineState
    let down: MTLRenderPipelineState
    let up: MTLRenderPipelineState
    let composite: MTLRenderPipelineState
    let sampler: MTLSamplerState
    let none: MTLDepthStencilState
    let wind: MTLDepthStencilState
    let flip: MTLDepthStencilState
    let markAdd: MTLDepthStencilState
    let markCut: MTLDepthStencilState
    let coverMarked: MTLDepthStencilState
    let coverDirect: MTLDepthStencilState

    private static let lock = NSLock()
    nonisolated(unsafe) private static var compiled: [String: ArenaStates] = [:]

    static func states(_ device: MTLDevice, _ output: MTLPixelFormat) -> ArenaStates? {
        let key = "\(device.registryID)|\(output.rawValue)"
        lock.lock()
        defer { lock.unlock() }
        if let known = compiled[key] { return known }
        guard let library = ArenaShaders.library(for: device) else { return nil }
        let scene = ArenaRenderer.sceneFormat
        func make(
            _ vertex: String, _ fragment: String, _ format: MTLPixelFormat, blend: Blend, msaa: Bool,
            writes: Bool = true
        ) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = format
            if msaa {
                descriptor.rasterSampleCount = ArenaRenderer.samples
                descriptor.stencilAttachmentPixelFormat = ArenaRenderer.stencilFormat
            }
            let attachment = descriptor.colorAttachments[0]!
            if !writes { attachment.writeMask = [] }
            switch blend {
            case .opaque:
                break
            case .over, .add:
                attachment.isBlendingEnabled = true
                attachment.rgbBlendOperation = .add
                attachment.alphaBlendOperation = .add
                attachment.sourceRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                let destination: MTLBlendFactor = blend == .over ? .oneMinusSourceAlpha : .one
                attachment.destinationRGBBlendFactor = destination
                attachment.destinationAlphaBlendFactor = destination
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard
            let backdrop = make("full_vs", "backdrop_fs", scene, blend: .opaque, msaa: true),
            let stencil = make("fill_vs", "stencil_fs", scene, blend: .opaque, msaa: true, writes: false),
            let cover = make("fill_vs", "cover_fs", scene, blend: .over, msaa: true),
            let sprite = make("sprite_vs", "sprite_fs", scene, blend: .over, msaa: true),
            let text = make("text_vs", "text_fs", scene, blend: .over, msaa: true),
            let bright = make("full_vs", "bright_fs", scene, blend: .opaque, msaa: false),
            let down = make("full_vs", "down_fs", scene, blend: .opaque, msaa: false),
            let up = make("full_vs", "up_fs", scene, blend: .add, msaa: false),
            let composite = make("full_vs", "composite_fs", output, blend: .opaque, msaa: false),
            let sampler = Self.sampler(device),
            let none = depth(device, { _ in }),
            let wind = depth(device, { state in
                let front = face(.always, pass: .incrementWrap, read: 0x7F, write: 0x7F)
                let back = face(.always, pass: .decrementWrap, read: 0x7F, write: 0x7F)
                state.frontFaceStencil = front
                state.backFaceStencil = back
            }),
            let flip = depth(device, { state in
                let both = face(.always, pass: .invert, read: 0x7F, write: 0x01)
                state.frontFaceStencil = both
                state.backFaceStencil = both
            }),
            let markAdd = depth(device, { state in
                let both = face(.notEqual, pass: .replace, read: 0x7F, write: 0xFF)
                state.frontFaceStencil = both
                state.backFaceStencil = both
            }),
            let markCut = depth(device, { state in
                let both = face(.notEqual, pass: .replace, read: 0x7F, write: 0xFF)
                state.frontFaceStencil = both
                state.backFaceStencil = both
            }),
            let coverMarked = depth(device, { state in
                let both = face(.equal, pass: .zero, read: 0x80, write: 0xFF)
                state.frontFaceStencil = both
                state.backFaceStencil = both
            }),
            let coverDirect = depth(device, { state in
                let both = face(.notEqual, pass: .zero, read: 0x7F, write: 0xFF)
                state.frontFaceStencil = both
                state.backFaceStencil = both
            })
        else { return nil }
        let states = ArenaStates(
            backdrop: backdrop, stencil: stencil, cover: cover, sprite: sprite, text: text, bright: bright, down: down,
            up: up, composite: composite, sampler: sampler, none: none, wind: wind, flip: flip, markAdd: markAdd,
            markCut: markCut, coverMarked: coverMarked, coverDirect: coverDirect)
        compiled[key] = states
        return states
    }

    enum Blend { case opaque, over, add }

    private static func face(
        _ compare: MTLCompareFunction, pass: MTLStencilOperation, read: UInt32, write: UInt32
    ) -> MTLStencilDescriptor {
        let descriptor = MTLStencilDescriptor()
        descriptor.stencilCompareFunction = compare
        descriptor.stencilFailureOperation = .keep
        descriptor.depthFailureOperation = .keep
        descriptor.depthStencilPassOperation = pass
        descriptor.readMask = read
        descriptor.writeMask = write
        return descriptor
    }

    private static func depth(
        _ device: MTLDevice, _ configure: (MTLDepthStencilDescriptor) -> Void
    ) -> MTLDepthStencilState? {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        configure(descriptor)
        return device.makeDepthStencilState(descriptor: descriptor)
    }

    private static func sampler(_ device: MTLDevice) -> MTLSamplerState? {
        let descriptor = MTLSamplerDescriptor()
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.sAddressMode = .clampToEdge
        descriptor.tAddressMode = .clampToEdge
        return device.makeSamplerState(descriptor: descriptor)
    }
}
