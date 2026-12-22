import Foundation
@preconcurrency import Metal
import TailscodeCore

/// Draws the Colosseum's frames with Metal: it readies the textures and the buffers a frame names
/// and runs its passes in order, and knows nothing of what they show. It belongs to the thread that
/// draws.
public final class ColosseumRenderer {
    /// What a frame hands the GPU, filled anew each time one comes round again.
    private struct Turn {
        var uniforms: MTLBuffer
        var quads: MTLBuffer
        var points: MTLBuffer
    }

    private static let turns = 3
    /// What a texture is cleared to: Metal's own choice is black, not clear.
    private static let nothing = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

    public let device: MTLDevice
    private let pipelines: ColosseumPipelines
    private var textures: [Int32: MTLTexture] = [:]
    private var buffers: [Int32: MTLBuffer] = [:]
    private var ring: [Turn] = []
    private var turn = 0
    private let blank: MTLTexture
    private var samples: (color: MTLTexture, stencil: MTLTexture)?
    private let room = DispatchSemaphore(value: ColosseumRenderer.turns)
    private let tally = Tally()
    /// Told, on a thread of the GPU's own, of a frame it could not draw.
    var lost: (@Sendable () -> Void)?

    /// The GPU's own time for the frames it has drawn, kept by the threads that hear of it.
    private final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var spent = 0.0
        private var frames = 0

        func note(_ seconds: Double) {
            lock.withLock {
                spent += seconds
                frames += 1
            }
        }

        func take() -> (seconds: Double, frames: Int) {
            lock.withLock {
                defer { (spent, frames) = (0, 0) }
                return (spent, frames)
            }
        }
    }

    /// Builds what every frame needs; `parts` replaces the shaders' texts for a tool working on them.
    public init(device: MTLDevice, parts: [(name: String, text: String)]? = nil) throws {
        self.device = device
        pipelines = try ColosseumPipelines.on(device, parts: parts)
        guard let blank = Self.texture(device, 1, 1, .bgra8Unorm) else { throw ColosseumRefusal(description: "no texture") }
        self.blank = blank
        for _ in 0..<Self.turns {
            guard let uniforms = device.makeBuffer(length: MemoryLayout<ColosseumUniforms>.stride, options: .storageModeShared),
                let quads = device.makeBuffer(length: 1 << 17, options: .storageModeShared),
                let points = device.makeBuffer(length: 1 << 17, options: .storageModeShared)
            else { throw ColosseumRefusal(description: "no buffers") }
            ring.append(Turn(uniforms: uniforms, quads: quads, points: points))
        }
    }

    /// Builds every pipeline there is on `device`, for a quiet moment before anybody asks for one.
    public static func warm(_ device: MTLDevice) throws { try ColosseumPipelines.on(device).warm() }

    /// The same for this one's own, which are its alone when it was given its own shaders.
    func warm() throws { try pipelines.warm() }

    /// Lets go of everything it holds that a new reading and a new frame would bring back.
    public func release() {
        textures = [:]
        buffers = [:]
        samples = nil
    }

    /// Seconds the GPU spent on the frames drawn since the last ask, and how many there were.
    public func gpuTime() -> (seconds: Double, frames: Int) { tally.take() }

    /// Draws `frame` into `drawable`, which is as large as it says, everything it needs readied first.
    public func encode(_ frame: ColosseumFrame, into drawable: MTLTexture, commands: MTLCommandBuffer) {
        room.wait()
        commands.addCompletedHandler { [room, tally, lost] done in
            room.signal()
            tally.note(done.gpuEndTime - done.gpuStartTime)
            if done.status == .error { lost?() }
        }
        turn = (turn + 1) % Self.turns
        ready(frame, commands)
        fill(frame)
        for pass in frame.passes {
            guard let target = pass.target == 0 ? drawable : textures[pass.target] else { continue }
            if pass.kind == 1 { fills(frame, pass, into: target, commands) } else { batches(frame, pass, into: target, commands) }
        }
    }

    private static func texture(
        _ device: MTLDevice, _ width: Int, _ height: Int, _ format: MTLPixelFormat, draws: Bool = true
    ) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = draws ? [.renderTarget, .shaderRead] : .shaderRead
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    /// Lays new words on the sheet in the GPU's own order, so a frame it is still drawing keeps the
    /// words it was given.
    private func lay(_ patches: [ColosseumPatch], on sheet: MTLTexture, _ commands: MTLCommandBuffer) {
        let length = patches.reduce(0) { $0 + $1.pixels.count }
        guard length > 0, let carried = device.makeBuffer(length: length, options: [.storageModeShared, .cpuCacheModeWriteCombined]),
            let encoder = commands.makeBlitCommandEncoder()
        else { return }
        encoder.label = "words"
        var offset = 0
        for patch in patches {
            patch.pixels.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                carried.contents().advanced(by: offset).copyMemory(from: base, byteCount: bytes.count)
            }
            encoder.copy(
                from: carried, sourceOffset: offset, sourceBytesPerRow: patch.width * 4, sourceBytesPerImage: patch.pixels.count,
                sourceSize: MTLSize(width: patch.width, height: patch.height, depth: 1), to: sheet, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: patch.x, y: patch.y, z: 0))
            offset += patch.pixels.count
        }
        encoder.endEncoding()
    }

    private func ready(_ frame: ColosseumFrame, _ commands: MTLCommandBuffer) {
        for target in frame.targets {
            let slot = target.texture.rawValue
            let isSheet = target.texture == .words
            let format = target.isDeep ? ColosseumPipelines.deep : (isSheet ? .rgba8Unorm : ColosseumPipelines.plain)
            if let known = textures[slot], known.width == target.width, known.height == target.height, known.pixelFormat == format { continue }
            guard let made = Self.texture(device, target.width, target.height, format, draws: !isSheet) else { continue }
            made.label = "\(target.texture)"
            textures[slot] = made
            guard !isSheet else { continue }
            let clear = MTLRenderPassDescriptor()
            clear.colorAttachments[0].texture = made
            clear.colorAttachments[0].loadAction = .clear
            clear.colorAttachments[0].clearColor = Self.nothing
            clear.colorAttachments[0].storeAction = .store
            commands.makeRenderCommandEncoder(descriptor: clear)?.endEncoding()
        }
        if let sheet = textures[ColosseumTexture.words.rawValue] { lay(frame.patches, on: sheet, commands) }
        for upload in frame.uploads {
            let length = upload.quads.count * MemoryLayout<ColosseumQuad>.stride
            buffers[upload.buffer.rawValue] = length == 0
                ? nil : upload.quads.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: length, options: .storageModeShared) }
        }
    }

    private func fill(_ frame: ColosseumFrame) {
        withUnsafeBytes(of: frame.uniforms) { ring[turn].uniforms.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        frame.quads.withUnsafeBytes { put($0, in: \.quads) }
        frame.points.withUnsafeBytes { put($0, in: \.points) }
    }

    private func put(_ bytes: UnsafeRawBufferPointer, in buffer: WritableKeyPath<Turn, MTLBuffer>) {
        guard let base = bytes.baseAddress, bytes.count > 0 else { return }
        if ring[turn][keyPath: buffer].length < bytes.count {
            guard let larger = device.makeBuffer(length: bytes.count + bytes.count / 2, options: .storageModeShared) else { return }
            ring[turn][keyPath: buffer] = larger
        }
        ring[turn][keyPath: buffer].contents().copyMemory(from: base, byteCount: bytes.count)
    }

    private func batches(_ frame: ColosseumFrame, _ pass: ColosseumPass, into target: MTLTexture, _ commands: MTLCommandBuffer) {
        let descriptor = MTLRenderPassDescriptor()
        let color = descriptor.colorAttachments[0]!
        color.texture = target
        color.loadAction = pass.clears == 1 ? .clear : .load
        color.clearColor = MTLClearColor(red: Double(pass.color.0), green: Double(pass.color.1), blue: Double(pass.color.2), alpha: Double(pass.color.3))
        color.storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.label = pass.target == 0 ? "frame" : "into \(ColosseumTexture(rawValue: pass.target).map { "\($0)" } ?? "")"
        if pass.scissor.2 > 0 {
            let x = min(Int(pass.scissor.0), target.width - 1), y = min(Int(pass.scissor.1), target.height - 1)
            encoder.setScissorRect(
                MTLScissorRect(x: x, y: y, width: min(Int(pass.scissor.2), target.width - x), height: min(Int(pass.scissor.3), target.height - y)))
        }
        encoder.setVertexBuffer(ring[turn].uniforms, offset: 0, index: 1)
        encoder.setFragmentBuffer(ring[turn].uniforms, offset: 0, index: 1)
        let isDeep = target.pixelFormat == ColosseumPipelines.deep
        var bound: (Int32, Int32, Int32) = (-1, -1, -1)
        var program: (Int32, Int32) = (-1, -1)
        var source: Int32 = -1
        for batch in frame.batches[Int(pass.first)..<Int(pass.first + pass.count)] where batch.count > 0 {
            guard let quads = batch.buffer == 0 ? ring[turn].quads : buffers[batch.buffer] else { continue }
            if program != (batch.program, batch.blend) {
                guard let state = try? pipelines.pipeline(batch.program, batch.blend, isDeep: isDeep) else { continue }
                encoder.setRenderPipelineState(state)
                program = (batch.program, batch.blend)
            }
            if bound != (batch.texture0, batch.texture1, batch.texture2) {
                bound = (batch.texture0, batch.texture1, batch.texture2)
                for (index, slot) in [bound.0, bound.1, bound.2].enumerated() { encoder.setFragmentTexture(textures[slot] ?? blank, index: index) }
            }
            let offset = Int(batch.first) * MemoryLayout<ColosseumQuad>.stride
            if source == batch.buffer { encoder.setVertexBufferOffset(offset, index: 0) } else { encoder.setVertexBuffer(quads, offset: offset, index: 0) }
            source = batch.buffer
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Int(batch.vertices), instanceCount: Int(batch.count))
        }
        encoder.endEncoding()
    }

    /// Fills every outline by stencil and cover, in memory only the GPU's own tiles ever hold.
    private func fills(_ frame: ColosseumFrame, _ pass: ColosseumPass, into target: MTLTexture, _ commands: MTLCommandBuffer) {
        if samples?.color.width != target.width || samples?.color.height != target.height { samples = tiles(target.width, target.height) }
        guard let samples else { return }
        let descriptor = MTLRenderPassDescriptor()
        let color = descriptor.colorAttachments[0]!
        color.texture = samples.color
        color.resolveTexture = target
        color.loadAction = .clear
        color.clearColor = Self.nothing
        color.storeAction = .multisampleResolve
        descriptor.stencilAttachment.texture = samples.stencil
        descriptor.stencilAttachment.loadAction = .clear
        descriptor.stencilAttachment.storeAction = .dontCare
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.label = "outlines"
        encoder.setVertexBuffer(ring[turn].points, offset: 0, index: 0)
        var size = SIMD2<Float>(Float(target.width), Float(target.height))
        encoder.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        encoder.setFrontFacing(.counterClockwise)
        var step: Int32 = -1, reference: UInt32 = 0
        for fill in frame.fills[Int(pass.first)..<Int(pass.first + pass.count)] where fill.count > 0 {
            if step != fill.step {
                let paints = fill.step >= ColosseumFill.Step.paintMarked.rawValue
                if step < 0 || paints != (step >= ColosseumFill.Step.paintMarked.rawValue) {
                    encoder.setRenderPipelineState(paints ? pipelines.fills.cover : pipelines.fills.count)
                }
                encoder.setDepthStencilState(pipelines.fills.steps[Int(fill.step)])
                if reference != pipelines.fills.reference[Int(fill.step)] {
                    reference = pipelines.fills.reference[Int(fill.step)]
                    encoder.setStencilReferenceValue(reference)
                }
                step = fill.step
            }
            if fill.step >= ColosseumFill.Step.paintMarked.rawValue {
                var ink = SIMD4<Float>(fill.color.0, fill.color.1, fill.color.2, fill.color.3)
                encoder.setFragmentBytes(&ink, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: Int(fill.start), vertexCount: Int(fill.count))
        }
        encoder.endEncoding()
    }

    private func tiles(_ width: Int, _ height: Int) -> (color: MTLTexture, stencil: MTLTexture)? {
        func made(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor()
            descriptor.textureType = .type2DMultisample
            descriptor.pixelFormat = format
            descriptor.width = width
            descriptor.height = height
            descriptor.sampleCount = ColosseumPipelines.samples
            descriptor.usage = .renderTarget
            #if targetEnvironment(simulator)
            descriptor.storageMode = .private
            #else
            descriptor.storageMode = device.supportsFamily(.apple2) ? .memoryless : .private
            #endif
            return device.makeTexture(descriptor: descriptor)
        }
        guard let color = made(ColosseumPipelines.plain), let stencil = made(.stencil8) else { return nil }
        return (color, stencil)
    }
}
