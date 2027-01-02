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
        var bones: MTLBuffer
    }

    /// A figure's skin as the GPU keeps it.
    private struct Mold {
        var corners: MTLBuffer
        var triangles: MTLBuffer
        var count: Int
    }

    private static let turns = 3
    /// What a texture is cleared to: Metal's own choice is black, not clear.
    private static let nothing = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

    #if DEBUG
    /// What each pass is called for whoever looks at a captured frame, by the texture it draws into.
    private static let labels = Dictionary(uniqueKeysWithValues: ColosseumTexture.allCases.map { ($0.rawValue, "\($0)") })
    #endif

    public let device: MTLDevice
    private let pipelines: ColosseumPipelines
    private var textures: [Int32: MTLTexture] = [:]
    private var buffers: [Int32: MTLBuffer] = [:]
    private var ring: [Turn] = []
    private var turn = 0
    private let blank: MTLTexture
    private var samples: (color: MTLTexture, stencil: MTLTexture)?
    private var molds: [Int32: Mold] = [:]
    /// What figures are drawn through on their way into each texture.
    private var kilns: [Int32: (color: MTLTexture, depth: MTLTexture)] = [:]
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
                let points = device.makeBuffer(length: 1 << 17, options: .storageModeShared),
                let bones = device.makeBuffer(length: 1 << 12, options: .storageModeShared)
            else { throw ColosseumRefusal(description: "no buffers") }
            ring.append(Turn(uniforms: uniforms, quads: quads, points: points, bones: bones))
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
        molds = [:]
        kilns = [:]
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
            switch pass.kind {
            case 1: fills(frame, pass, into: target, commands)
            case 2, 3: figures(frame, pass, into: target, isFlat: pass.kind == 3, commands)
            case 4: shrink([target], commands)
            default: batches(frame, pass, into: target, commands)
            }
        }
    }

    /// A texture of the GPU's own, kept in half the memory where it `halves` and the GPU knows how to.
    private static func texture(
        _ device: MTLDevice, _ width: Int, _ height: Int, _ format: MTLPixelFormat, draws: Bool = true, shrinks: Bool = false, halves: Bool = false
    ) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: shrinks)
        descriptor.usage = draws ? [.renderTarget, .shaderRead] : .shaderRead
        descriptor.storageMode = .private
        if halves, device.supportsFamily(.apple8) { descriptor.compressionType = .lossy }
        return device.makeTexture(descriptor: descriptor)
    }

    #if DEBUG
    /// How many bytes each of its textures takes, the largest first, for a bench.
    var held: [(name: String, bytes: Int)] {
        textures.map { (name: Self.labels[$0] ?? "?", bytes: $1.allocatedSize) }.sorted { $0.bytes > $1.bytes }
    }
    #endif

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

    /// Lays some rows of a picture in its texture, which is made with the first of them, and makes its smaller
    /// copies with the last.
    private func lay(_ pictures: [ColosseumPicture], _ commands: MTLCommandBuffer) {
        guard !pictures.isEmpty else { return }
        for picture in pictures {
            let slot = picture.texture.rawValue, format = picture.depth == 2 ? MTLPixelFormat.rg8Unorm : .rgba8Unorm
            if let known = textures[slot], known.width == picture.width, known.height == picture.height, known.pixelFormat == format { continue }
            textures[slot] = Self.texture(
                device, picture.width, picture.height, format, draws: false, shrinks: picture.part == nil, halves: picture.texture.isPainted)
            textures[slot]?.label = "\(picture.texture)"
        }
        guard let encoder = commands.makeBlitCommandEncoder() else { return }
        encoder.label = "pictures"
        for picture in pictures {
            let length = picture.length
            guard let texture = textures[picture.texture.rawValue], length > 0, picture.pixels.count >= length, picture.row + picture.rows <= texture.height,
                let carried = device.makeBuffer(bytes: picture.pixels.base, length: length, options: [.storageModeShared, .cpuCacheModeWriteCombined])
            else { continue }
            encoder.copy(
                from: carried, sourceOffset: 0, sourceBytesPerRow: picture.across * picture.depth, sourceBytesPerImage: length,
                sourceSize: MTLSize(width: picture.across, height: picture.rows, depth: 1), to: texture, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: picture.part?.column ?? 0, y: picture.row, z: 0))
            if picture.ends, picture.part == nil { encoder.generateMipmaps(for: texture) }
        }
        encoder.endEncoding()
    }

    private func shrink(_ textures: [MTLTexture], _ commands: MTLCommandBuffer) {
        guard let encoder = commands.makeBlitCommandEncoder() else { return }
        encoder.label = "smaller copies"
        for texture in textures where texture.mipmapLevelCount > 1 { encoder.generateMipmaps(for: texture) }
        encoder.endEncoding()
    }

    private func ready(_ frame: ColosseumFrame, _ commands: MTLCommandBuffer) {
        for texture in frame.drops {
            textures[texture.rawValue] = nil
            kilns[texture.rawValue] = nil
        }
        lay(frame.pictures, commands)
        for mold in frame.molds {
            guard let corners = device.makeBuffer(bytes: mold.corners.base, length: max(1, mold.corners.count), options: .storageModeShared),
                let triangles = device.makeBuffer(bytes: mold.triangles.base, length: max(2, mold.triangles.count), options: .storageModeShared)
            else { continue }
            molds[Int32(mold.slot)] = Mold(corners: corners, triangles: triangles, count: mold.triangles.count / 2)
        }
        for target in frame.targets {
            let slot = target.texture.rawValue
            let isSheet = target.texture == .words
            let format = target.isDeep ? ColosseumPipelines.deep : (isSheet ? .rgba8Unorm : ColosseumPipelines.plain)
            if let known = textures[slot], known.width == target.width, known.height == target.height, known.pixelFormat == format { continue }
            guard let made = Self.texture(
                device, target.width, target.height, format, draws: !isSheet, shrinks: target.shrinks, halves: target.texture.isPainted) else { continue }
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
        frame.bones.withUnsafeBytes { put($0, in: \.bones) }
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
        #if DEBUG
        encoder.label = Self.labels[pass.target]
        #endif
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
                encoder.setDepthStencilState(pipelines.fills.stencils.steps[Int(fill.step)])
                if reference != pipelines.fills.stencils.reference[Int(fill.step)] {
                    reference = pipelines.fills.stencils.reference[Int(fill.step)]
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

    /// Draws figures: solid ones at four samples a pixel in memory only the GPU's own tiles hold, or ones
    /// laid flat as they come. A pass that is for a part of its texture has no tile beyond it, not even to wipe.
    private func figures(_ frame: ColosseumFrame, _ pass: ColosseumPass, into target: MTLTexture, isFlat: Bool, _ commands: MTLCommandBuffer) {
        let descriptor = MTLRenderPassDescriptor()
        let color = descriptor.colorAttachments[0]!
        color.loadAction = .clear
        color.clearColor = Self.nothing
        if isFlat {
            color.texture = target
            color.storeAction = .store
        } else {
            let known = kilns[pass.target]
            if known?.color.width != target.width || known?.color.height != target.height || known?.color.pixelFormat != target.pixelFormat {
                guard let color = tile(target.pixelFormat, target.width, target.height), let depth = tile(.depth32Float, target.width, target.height) else { return }
                kilns[pass.target] = (color, depth)
            }
            guard let kiln = kilns[pass.target] else { return }
            color.texture = kiln.color
            color.resolveTexture = target
            color.storeAction = .multisampleResolve
            descriptor.depthAttachment.texture = kiln.depth
            descriptor.depthAttachment.loadAction = .clear
            descriptor.depthAttachment.clearDepth = 1
            descriptor.depthAttachment.storeAction = .dontCare
        }
        let isPart = pass.scissor.2 > 0
        let part = (width: isPart ? min(Int(pass.scissor.2), target.width) : target.width, height: isPart ? min(Int(pass.scissor.3), target.height) : target.height)
        descriptor.renderTargetWidth = part.width
        descriptor.renderTargetHeight = part.height
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        #if DEBUG
        encoder.label = Self.labels[pass.target]
        #endif
        encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(target.width), height: Double(target.height), znear: 0, zfar: 1))
        encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: part.width, height: part.height))
        if !isFlat {
            encoder.setDepthStencilState(pipelines.nearest)
            encoder.setFrontFacing(.counterClockwise)
            encoder.setCullMode(.back)
        }
        encoder.setVertexBuffer(ring[turn].uniforms, offset: 0, index: 1)
        encoder.setFragmentBuffer(ring[turn].uniforms, offset: 0, index: 1)
        encoder.setVertexBuffer(ring[turn].bones, offset: 0, index: 3)
        let isDeep = target.pixelFormat == ColosseumPipelines.deep
        for draw in frame.draws[Int(pass.first)..<Int(pass.first + pass.count)] where draw.count > 0 {
            guard let mold = molds[draw.mold], Int(draw.first + draw.count) <= mold.count,
                let state = try? pipelines.figure(draw.program, isDeep: isDeep, isFlat: isFlat)
            else { continue }
            encoder.setRenderPipelineState(state)
            encoder.setVertexBuffer(mold.corners, offset: 0, index: 0)
            var words = (draw.color, draw.m, draw.a, draw.b)
            encoder.setVertexBytes(&words, length: MemoryLayout.size(ofValue: words), index: 2)
            encoder.setFragmentBytes(&words, length: MemoryLayout.size(ofValue: words), index: 2)
            for (index, slot) in [draw.texture0, draw.texture1, draw.texture2].enumerated() { encoder.setFragmentTexture(textures[slot] ?? blank, index: index) }
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: Int(draw.count), indexType: .uint16, indexBuffer: mold.triangles, indexBufferOffset: Int(draw.first) * 2)
        }
        encoder.endEncoding()
    }

    private func tiles(_ width: Int, _ height: Int) -> (color: MTLTexture, stencil: MTLTexture)? {
        guard let color = tile(ColosseumPipelines.plain, width, height), let stencil = tile(.stencil8, width, height) else { return nil }
        return (color, stencil)
    }

    /// A texture of four samples a pixel that lives only as long as its pass wherever the GPU can do that.
    private func tile(_ format: MTLPixelFormat, _ width: Int, _ height: Int) -> MTLTexture? {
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
}
