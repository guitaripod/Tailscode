import CoreGraphics
import Dispatch
import Foundation
@preconcurrency import Metal
import TailscodeCore
import os

/// Draws one `ArenaScene` a frame: a lit backdrop, every shape by stencil-then-cover at 4× MSAA in
/// half-float colour, round sprites in one instanced draw a run, the words from a texture cache,
/// then a bloom chain and a tone curve onto the drawable. Buffers are three frames deep and only
/// grow, so a steady fight allocates nothing.
public final class ArenaRenderer: @unchecked Sendable {
    static let framesInFlight = 3
    static let samples = 4
    static let sceneFormat: MTLPixelFormat = .rgba16Float
    static let stencilFormat: MTLPixelFormat = .stencil8
    static let bloomLevels = 4
    static let spriteFloats = 12

    struct Frame {
        var size: SIMD2<Float>
        var time: Float
        var heat: Float
        var top: SIMD4<Float>
        var bottom: SIMD4<Float>
        var light: SIMD4<Float>
        var bloom: Float
        var scale: Float
        var pad = SIMD2<Float>(0, 0)
    }

    struct TextQuad {
        var place: SIMD4<Float>
        var extent: SIMD4<Float>
        var color: SIMD4<Float>
    }

    final class Slot {
        var vertices: MTLBuffer
        var sprites: MTLBuffer

        init(vertices: MTLBuffer, sprites: MTLBuffer) {
            self.vertices = vertices
            self.sprites = sprites
        }
    }

    struct Targets {
        let width: Int
        let height: Int
        let sceneMSAA: MTLTexture
        let scene: MTLTexture
        let stencil: MTLTexture
        let bloom: [MTLTexture]
    }

    public let device: MTLDevice
    let states: ArenaStates
    let outputFormat: MTLPixelFormat
    private let slots: [Slot]
    private var slotIndex = 0
    private var targets: Targets?
    private let inFlight = DispatchSemaphore(value: ArenaRenderer.framesInFlight)
    private let text: ArenaTextCache
    private let gpu = OSAllocatedUnfairLock(initialState: (last: 0.0, total: 0.0, frames: 0))

    /// How strongly the bloom is added back, `0` none.
    public var bloom: Float = 0.6
    /// The level above which a colour starts to glow.
    public var threshold: Float = 0.8

    /// Seconds the last finished frame spent on the GPU.
    public var lastGPUTime: Double { gpu.withLock { $0.last } }

    /// Every finished frame's GPU time since the renderer was made, and how many frames.
    public var gpuTally: (total: Double, frames: Int) { gpu.withLock { ($0.total, $0.frames) } }

    public init?(device: MTLDevice, pixelFormat: MTLPixelFormat = .bgra8Unorm) {
        guard let states = ArenaStates.states(device, pixelFormat) else { return nil }
        var made: [Slot] = []
        for _ in 0..<Self.framesInFlight {
            guard let vertices = device.makeBuffer(length: 1 << 20, options: .storageModeShared),
                let sprites = device.makeBuffer(length: 1 << 16, options: .storageModeShared)
            else { return nil }
            made.append(Slot(vertices: vertices, sprites: sprites))
        }
        self.device = device
        self.states = states
        outputFormat = pixelFormat
        slots = made
        text = ArenaTextCache(device: device)
    }

    /// Compiles the arena's shaders and pipelines off the calling thread, ahead of the first frame.
    public static func prewarm(pixelFormat: MTLPixelFormat = .bgra8Unorm) {
        DispatchQueue.global(qos: .utility).async {
            guard let device = MTLCreateSystemDefaultDevice() else { return }
            _ = ArenaStates.states(device, pixelFormat)
        }
    }

    /// Draws `scene` into `output`, a texture the size of the scene's pixels, at `time` seconds on
    /// the backdrop's clock.
    public func encode(_ scene: ArenaScene, into output: MTLTexture, commandBuffer: MTLCommandBuffer, time: Double) {
        inFlight.wait()
        let semaphore = inFlight
        commandBuffer.addCompletedHandler { [weak self] buffer in
            if let self, buffer.gpuEndTime > buffer.gpuStartTime {
                let spent = buffer.gpuEndTime - buffer.gpuStartTime
                self.gpu.withLock {
                    $0.last = spent
                    $0.total += spent
                    $0.frames += 1
                }
            }
            semaphore.signal()
        }
        let slot = slots[slotIndex]
        slotIndex = (slotIndex + 1) % slots.count
        let width = output.width, height = output.height
        guard let targets = ensureTargets(width: width, height: height) else { return }
        var frame = Frame(
            size: SIMD2(Float(width), Float(height)), time: Float(time.truncatingRemainder(dividingBy: 10_000)),
            heat: Float(scene.backdrop.heat), top: Self.ink(scene.backdrop.top), bottom: Self.ink(scene.backdrop.bottom),
            light: Self.ink(scene.backdrop.light), bloom: bloom, scale: Float(scene.scale))
        let layout = ArenaGeometry.write(scene, into: slot, device: device)
        drawScene(scene, layout: layout, slot: slot, targets: targets, frame: &frame, commandBuffer: commandBuffer)
        drawBloom(targets: targets, commandBuffer: commandBuffer)
        composite(targets: targets, output: output, frame: &frame, commandBuffer: commandBuffer)
    }

    static func ink(_ ink: WallInk) -> SIMD4<Float> {
        SIMD4(Float(ink.red), Float(ink.green), Float(ink.blue), 1)
    }

    private func drawScene(
        _ scene: ArenaScene, layout: ArenaGeometry.Layout, slot: Slot, targets: Targets, frame: inout Frame,
        commandBuffer: MTLCommandBuffer
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.sceneMSAA
        pass.colorAttachments[0].resolveTexture = targets.scene
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.stencilAttachment.texture = targets.stencil
        pass.stencilAttachment.loadAction = .clear
        pass.stencilAttachment.clearStencil = 0
        pass.stencilAttachment.storeAction = .dontCare
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "arena"
        encoder.setCullMode(.none)
        encoder.setRenderPipelineState(states.backdrop)
        encoder.setDepthStencilState(states.none)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setVertexBuffer(slot.vertices, offset: 0, index: 0)
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        var pipeline: ObjectIdentifier?
        func use(_ state: MTLRenderPipelineState) {
            let id = ObjectIdentifier(state)
            guard id != pipeline else { return }
            pipeline = id
            encoder.setRenderPipelineState(state)
        }
        var fillIndex = 0
        for item in scene.items {
            switch item {
            case .fill(let fill):
                let quad = layout.quads[fillIndex]
                fillIndex += 1
                var color = SIMD4(fill.red, fill.green, fill.blue, fill.alpha)
                if fill.isSimple {
                    let layer = layout.layers[Int(fill.layerStart)]
                    use(states.stencil)
                    encoder.setDepthStencilState(scene.layers[Int(fill.layerStart)].rule == .nonZero ? states.wind : states.flip)
                    encoder.drawPrimitives(type: .triangle, vertexStart: layer.start, vertexCount: layer.count)
                    use(states.cover)
                    encoder.setDepthStencilState(states.coverDirect)
                    encoder.setStencilReferenceValue(0)
                    encoder.setFragmentBytes(&color, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: quad, vertexCount: 6)
                    continue
                }
                for index in Int(fill.layerStart)..<Int(fill.layerStart + fill.layerCount) {
                    let layer = layout.layers[index]
                    use(states.stencil)
                    encoder.setDepthStencilState(scene.layers[index].rule == .nonZero ? states.wind : states.flip)
                    encoder.drawPrimitives(type: .triangle, vertexStart: layer.start, vertexCount: layer.count)
                    let adds = scene.layers[index].operation == .add
                    encoder.setDepthStencilState(adds ? states.markAdd : states.markCut)
                    encoder.setStencilReferenceValue(adds ? 0x80 : 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: quad, vertexCount: 6)
                }
                use(states.cover)
                encoder.setDepthStencilState(states.coverMarked)
                encoder.setStencilReferenceValue(0x80)
                encoder.setFragmentBytes(&color, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: quad, vertexCount: 6)
            case .sprites(let start, let count):
                use(states.sprite)
                encoder.setDepthStencilState(states.none)
                encoder.setVertexBuffer(
                    slot.sprites, offset: Int(start) * Self.spriteFloats * MemoryLayout<Float>.stride, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Int(count))
                encoder.setVertexBuffer(slot.vertices, offset: 0, index: 0)
            }
        }
        drawWords(scene, encoder: encoder, use: use, frame: &frame)
        encoder.endEncoding()
    }

    private func drawWords(
        _ scene: ArenaScene, encoder: MTLRenderCommandEncoder, use: (MTLRenderPipelineState) -> Void, frame: inout Frame
    ) {
        guard !scene.texts.isEmpty else { return }
        use(states.text)
        encoder.setDepthStencilState(states.none)
        encoder.setFragmentSamplerState(states.sampler, index: 0)
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        for line in scene.texts {
            guard let glyphs = text.texture(line.text, heavy: line.heavy, size: Double(line.size)) else { continue }
            let extent = SIMD4(Float(glyphs.width) * glyphs.scale, Float(glyphs.height) * glyphs.scale, 0, 0)
            encoder.setFragmentTexture(glyphs.texture, index: 0)
            let lift = max(1.5, line.size * 0.06)
            var shadow = TextQuad(
                place: SIMD4(line.x, line.y + lift, line.tilt, 0), extent: extent, color: SIMD4(0, 0, 0, line.alpha * 0.6))
            encoder.setVertexBytes(&shadow, length: MemoryLayout<TextQuad>.stride, index: 0)
            encoder.setFragmentBytes(&shadow, length: MemoryLayout<TextQuad>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            var face = TextQuad(
                place: SIMD4(line.x, line.y, line.tilt, 0), extent: extent,
                color: SIMD4(line.red, line.green, line.blue, line.alpha))
            encoder.setVertexBytes(&face, length: MemoryLayout<TextQuad>.stride, index: 0)
            encoder.setFragmentBytes(&face, length: MemoryLayout<TextQuad>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    private func drawBloom(targets: Targets, commandBuffer: MTLCommandBuffer) {
        var source = targets.scene
        for (level, target) in targets.bloom.enumerated() {
            var texel = SIMD4(1 / Float(source.width), 1 / Float(source.height), threshold, 1)
            fullScreen(
                level == 0 ? states.bright : states.down, into: target, load: false, textures: [source],
                bytes: &texel, commandBuffer: commandBuffer)
            source = target
        }
        for level in stride(from: targets.bloom.count - 2, through: 0, by: -1) {
            let small = targets.bloom[level + 1]
            var texel = SIMD4(1 / Float(small.width), 1 / Float(small.height), 0, 1)
            fullScreen(states.up, into: targets.bloom[level], load: true, textures: [small], bytes: &texel,
                commandBuffer: commandBuffer)
        }
    }

    private func composite(targets: Targets, output: MTLTexture, frame: inout Frame, commandBuffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = output
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(states.composite)
        encoder.setFragmentTexture(targets.scene, index: 0)
        encoder.setFragmentTexture(targets.bloom[0], index: 1)
        encoder.setFragmentSamplerState(states.sampler, index: 0)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func fullScreen(
        _ state: MTLRenderPipelineState, into target: MTLTexture, load: Bool, textures: [MTLTexture],
        bytes: inout SIMD4<Float>, commandBuffer: MTLCommandBuffer
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = load ? .load : .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(state)
        for (index, texture) in textures.enumerated() { encoder.setFragmentTexture(texture, index: index) }
        encoder.setFragmentSamplerState(states.sampler, index: 0)
        encoder.setFragmentBytes(&bytes, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    private func ensureTargets(width: Int, height: Int) -> Targets? {
        if let targets, targets.width == width, targets.height == height { return targets }
        let memoryless = device.supportsFamily(.apple3)
        func texture(
            _ format: MTLPixelFormat, _ w: Int, _ h: Int, samples: Int = 1, usage: MTLTextureUsage, transient: Bool = false
        ) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: max(1, w), height: max(1, h), mipmapped: false)
            descriptor.usage = usage
            if samples > 1 {
                descriptor.textureType = .type2DMultisample
                descriptor.sampleCount = samples
            }
            descriptor.storageMode = transient && memoryless ? .memoryless : .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard
            let sceneMSAA = texture(Self.sceneFormat, width, height, samples: Self.samples, usage: .renderTarget, transient: true),
            let scene = texture(Self.sceneFormat, width, height, usage: [.renderTarget, .shaderRead]),
            let stencil = texture(Self.stencilFormat, width, height, samples: Self.samples, usage: .renderTarget, transient: true)
        else { return nil }
        var bloom: [MTLTexture] = []
        var w = width, h = height
        for _ in 0..<Self.bloomLevels {
            w = max(1, w / 2)
            h = max(1, h / 2)
            guard let level = texture(Self.sceneFormat, w, h, usage: [.renderTarget, .shaderRead]) else { return nil }
            bloom.append(level)
        }
        let made = Targets(width: width, height: height, sceneMSAA: sceneMSAA, scene: scene, stencil: stencil, bloom: bloom)
        targets = made
        return made
    }
}
