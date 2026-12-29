import CoreGraphics
import Foundation
import ImageIO
import Metal
import MidgarCore
import TailscodeCore
import simd

/// What every model's stage shares: the pipelines, compiled off the main thread the first time a
/// model comes to life, and how its pictures are read.
final class Model3DWorkshop: @unchecked Sendable {
    static let shared: Model3DWorkshop? = NeuralMetalContext.shared.flatMap {
        Model3DWorkshop(device: $0.device, queue: $0.queue, library: $0.library)
    }

    static let samples = 4
    static let shade = 2048
    static let colourFormat = MTLPixelFormat.bgra8Unorm
    static let depthFormat = MTLPixelFormat.depth32Float
    /// Sixteen bits, which every Apple graphics chip can blend between when it compares.
    static let shadowFormat = MTLPixelFormat.depth16Unorm

    let device: MTLDevice
    let queue: MTLCommandQueue
    let solid: MTLRenderPipelineState
    let cut: MTLRenderPipelineState
    let clear: MTLRenderPipelineState
    let shadow: MTLRenderPipelineState
    let writes: MTLDepthStencilState
    let reads: MTLDepthStencilState
    let sampler: MTLSamplerState
    let blank: MTLTexture
    /// Whether a target that never leaves the graphics card needs no memory of its own.
    let isTiled: Bool

    init?(device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary) {
        let corners = Self.corners
        func pipeline(cuts: Bool, isClear: Bool) -> MTLRenderPipelineState? {
            let values = MTLFunctionConstantValues()
            var (cuts, isClear) = (cuts, isClear)
            values.setConstantValue(&cuts, type: .bool, index: 0)
            values.setConstantValue(&isClear, type: .bool, index: 1)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = "model"
            descriptor.vertexFunction = library.makeFunction(name: "model_vertex")
            descriptor.fragmentFunction = try? library.makeFunction(name: "model_fragment", constantValues: values)
            descriptor.vertexDescriptor = corners
            descriptor.rasterSampleCount = Self.samples
            descriptor.depthAttachmentPixelFormat = Self.depthFormat
            let target = descriptor.colorAttachments[0]
            target?.pixelFormat = Self.colourFormat
            target?.isBlendingEnabled = isClear
            target?.sourceRGBBlendFactor = .one
            target?.sourceAlphaBlendFactor = .one
            target?.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        func depth(writes: Bool) -> MTLDepthStencilState? {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = .lessEqual
            descriptor.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: descriptor)
        }
        let shade = MTLRenderPipelineDescriptor()
        shade.label = "model shadow"
        shade.vertexFunction = library.makeFunction(name: "model_shadow_vertex")
        shade.vertexDescriptor = corners
        shade.depthAttachmentPixelFormat = Self.shadowFormat
        let look = MTLSamplerDescriptor()
        (look.minFilter, look.magFilter, look.mipFilter) = (.linear, .linear, .linear)
        (look.sAddressMode, look.tAddressMode) = (.repeat, .repeat)
        look.maxAnisotropy = 8
        let dot = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        dot.usage = .shaderRead
        dot.storageMode = .shared
        guard let solid = pipeline(cuts: false, isClear: false), let cut = pipeline(cuts: true, isClear: false),
            let clear = pipeline(cuts: false, isClear: true),
            let shadow = try? device.makeRenderPipelineState(descriptor: shade),
            let writes = depth(writes: true), let reads = depth(writes: false),
            let sampler = device.makeSamplerState(descriptor: look), let blank = device.makeTexture(descriptor: dot)
        else {
            MidgarLog.error("3D models cannot be drawn: no pipeline", category: .performance)
            return nil
        }
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt32.max], bytesPerRow: 4)
        self.device = device
        self.queue = queue
        self.solid = solid
        self.cut = cut
        self.clear = clear
        self.shadow = shadow
        self.writes = writes
        self.reads = reads
        self.sampler = sampler
        self.blank = blank
        isTiled = device.supportsFamily(.apple2)
    }

    /// A corner as `Model3DCargo` lays it out.
    private static var corners: MTLVertexDescriptor {
        let descriptor = MTLVertexDescriptor()
        let formats: [(MTLVertexFormat, Int)] = [(.float3, 0), (.float3, 12), (.float2, 24), (.uchar4Normalized, 32)]
        for (index, (format, offset)) in formats.enumerated() {
            descriptor.attributes[index].format = format
            descriptor.attributes[index].offset = offset
            descriptor.attributes[index].bufferIndex = 0
        }
        descriptor.layouts[0].stride = Model3DCargo.stride * 4
        return descriptor
    }

    /// The largest side a picture keeps: a phone shows no more of it than this.
    #if os(macOS)
        private static let widest = 4096
    #else
        private static let widest = 2048
    #endif

    /// A model's pictures on the graphics card, one for each it carries and nil for one nobody can
    /// read, the colours read as colours and everything else as plain numbers.
    func pictures(of cargo: Model3DCargo) -> [MTLTexture?] {
        let sources = cargo.model.pictures
        let made = Made(count: sources.count)
        DispatchQueue.concurrentPerform(iterations: sources.count) { index in
            guard let pixels = Model3DPixels(sources[index], widest: Self.widest) else { return }
            made.put(texture(pixels, isColour: cargo.colourPictures.contains(index)), at: index)
        }
        let textures = made.textures
        guard let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() else { return textures }
        for case let texture? in textures where texture.mipmapLevelCount > 1 { blit.generateMipmaps(for: texture) }
        blit.endEncoding()
        buffer.commit()
        return textures
    }

    private final class Made: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var textures: [MTLTexture?]
        init(count: Int) { textures = Array(repeating: nil, count: count) }
        func put(_ texture: MTLTexture?, at index: Int) { lock.withLock { textures[index] = texture } }
    }

    private func texture(_ pixels: Model3DPixels, isColour: Bool) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: isColour ? .rgba8Unorm_srgb : .rgba8Unorm, width: pixels.width, height: pixels.height,
            mipmapped: true)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        pixels.bytes.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            texture.replace(
                region: MTLRegionMake2D(0, 0, pixels.width, pixels.height), mipmapLevel: 0, withBytes: base,
                bytesPerRow: pixels.width * 4)
        }
        return texture
    }
}

/// A 3D model on the graphics card, and one view of it at a time.
///
/// It is made away from the main thread, all but the drawing: `stand` and `draw` belong to the main
/// one.
final class Model3DStage: @unchecked Sendable {
    let cargo: Model3DCargo
    private let workshop: Model3DWorkshop
    private let pieces: [Piece]
    private let shade: MTLTexture
    private var placed: [Placed]
    private var light: Frame
    private var isShadowStale = true
    private var samples: MTLTexture?
    private var depths: MTLTexture?
    private let backdrop: MTLClearColor

    private struct Piece {
        let corners: MTLBuffer
        let indices: MTLBuffer
        let count: Int
        let middle: SIMD4<Float>
        let pictures: [MTLTexture]
        let look: Item
        let isClear: Bool
        let isCut: Bool
        let isTwoSided: Bool
    }

    /// Where a piece stands at a moment, and the corners its bones left it with.
    struct Placed {
        let piece: Int
        let part: Int?
        let place: simd_float4x4
        let turn: simd_float3x3
        let isMirrored: Bool
        let bent: MTLBuffer?
    }

    /// `ModelLamp`, `ModelFilm` and `ModelFrame` in `Model3D.metal`, word for word.
    private struct Lamp {
        var place = SIMD4<Float>.zero
        var light = SIMD4<Float>.zero
        var facing = SIMD4<Float>.zero
        var cone = SIMD4<Float>(-3, -2, 0, 0)
    }

    private struct Film {
        var into = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
        var back = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
        var curve = (SIMD4<Float>.zero, SIMD4<Float>.zero)
    }

    private struct Frame {
        var view = matrix_identity_float4x4
        var shadowView = matrix_identity_float4x4
        var eye = SIMD4<Float>.zero
        var lamps = (Lamp(), Lamp(), Lamp(), Lamp(), Lamp(), Lamp())
        var film = Film()
        var room = SIMD4<Float>.zero
        /// The model's middle, and how far it reaches from there.
        var middle = SIMD4<Float>.zero
        var accent = SIMD4<Float>.zero
        /// How many lamps there are, and what all their light is multiplied with.
        var counts = SIMD4<Float>.zero
        /// How the key lamp's picture tells depth, its lens, and the nearest thing in it.
        var shade = SIMD4<Float>.zero
    }

    /// `ModelItem` in `Model3D.metal`, word for word.
    private struct Item {
        var place = matrix_identity_float4x4
        var turn = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
        var colour = SIMD4<Float>.one
        var glow = SIMD4<Float>.zero
        var surface = SIMD4<Float>(0, 0.5, 1, 0)
        var flags = SIMD4<Float>.zero
    }

    init?(_ cargo: Model3DCargo, facts: Model3DShelf.Facts, moment: Double, in workshop: Model3DWorkshop) {
        let device = workshop.device
        let shadow = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Model3DWorkshop.shadowFormat, width: Model3DWorkshop.shade, height: Model3DWorkshop.shade,
            mipmapped: false)
        shadow.usage = [.shaderRead, .renderTarget]
        shadow.storageMode = .private
        guard let shade = device.makeTexture(descriptor: shadow) else { return nil }
        let textures = workshop.pictures(of: cargo)
        var pieces: [Piece] = []
        for piece in cargo.pieces {
            guard let corners = Self.buffer(piece.corners, on: device),
                let indices = Self.buffer(piece.surface.indices, on: device)
            else { return nil }
            let material = piece.surface.material.map { cargo.model.materials[$0] }
            func worn(_ index: Int?) -> MTLTexture { index.flatMap { textures[$0] } ?? workshop.blank }
            pieces.append(
                Piece(
                    corners: corners, indices: indices, count: piece.surface.indices.count,
                    middle: SIMD4(piece.middle, 1),
                    pictures: [
                        worn(material?.colourPicture), worn(material?.surfacePicture), worn(material?.normalPicture),
                        worn(material?.glowPicture),
                    ],
                    look: Self.look(of: material, isBumped: material?.normalPicture.flatMap { textures[$0] } != nil),
                    isClear: material?.isClear == true, isCut: material?.cutoff != nil,
                    isTwoSided: material?.isTwoSided != false))
        }
        self.cargo = cargo
        self.workshop = workshop
        self.pieces = pieces
        self.shade = shade
        light = Self.light(Model3DStudio(facts))
        let behind = facts.isClear ? nil : facts.backdrop
        backdrop = behind.map { MTLClearColor(red: $0.x, green: $0.y, blue: $0.z, alpha: 1) } ?? MTLClearColor()
        placed = []
        placed = poses(at: moment)
    }

    private static func buffer(_ words: [UInt32], on device: MTLDevice) -> MTLBuffer? {
        words.withUnsafeBytes { bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }
    }

    private static func look(of material: GLBModel.Material?, isBumped: Bool) -> Item {
        var item = Item()
        guard let material else {
            item.colour = SIMD4(0.8, 0.8, 0.8, 1)
            return item
        }
        item.colour = material.colour
        item.glow = SIMD4(material.glow, 0)
        item.surface = SIMD4(material.metal, material.rough, material.normalDepth, material.cutoff ?? 0)
        item.flags.x = isBumped ? 1 : 0
        return item
    }

    private static func light(_ studio: Model3DStudio) -> Frame {
        var frame = Frame()
        let lamps = studio.lamps.enumerated().map { index, lamp in
            Lamp(
                place: SIMD4(SIMD3<Float>(lamp.place), Float(lamp.width)),
                light: SIMD4(SIMD3<Float>(lamp.light), index == 0 && lamp.isShadowing ? 1 : 0),
                facing: SIMD4(SIMD3<Float>(lamp.facing ?? .zero), lamp.facing != nil && lamp.cone == nil ? 1 : 0),
                cone: SIMD4(lowHalf: SIMD2<Float>(lamp.cone ?? SIMD2(-3, -2)), highHalf: .zero))
        }
        withUnsafeMutableBytes(of: &frame.lamps) { into in lamps.withUnsafeBytes { into.copyMemory(from: $0) } }
        frame.film = film(studio.film)
        frame.room = SIMD4(SIMD3<Float>(studio.room), 0)
        frame.middle = SIMD4(SIMD3<Float>(studio.middle), Float(studio.reach))
        frame.counts = SIMD4(Float(lamps.count), Float(studio.gain), 0, 0)
        if let key = studio.lamps.first {
            (frame.shadowView, frame.shade) = shadowView(
                from: SIMD3<Float>(key.place), middle: SIMD3<Float>(studio.middle), reach: Float(studio.reach))
        }
        return frame
    }

    private static func film(_ film: Model3DFilm) -> Film {
        guard !film.isPlain else { return Film() }
        func rows(_ mix: [SIMD3<Double>]) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
            (SIMD4(SIMD3<Float>(mix[0]), 1), SIMD4(SIMD3<Float>(mix[1]), 1), SIMD4(SIMD3<Float>(mix[2]), 1))
        }
        let curve = film.curve.map(Float.init)
        return Film(
            into: rows(film.into), back: rows(film.back),
            curve: (SIMD4(curve[0], curve[1], curve[2], curve[3]), SIMD4(curve[4], curve[5], curve[6], 0)))
    }

    /// Everything where it is at a moment of the animation, for `stand`. Any thread may ask.
    func poses(at moment: Double) -> [Placed] {
        cargo.poses(at: moment).map { pose in
            let columns = pose.place.columns
            let place = simd_float4x4(columns.0, columns.1, columns.2, columns.3)
            let upper = simd_float3x3(columns.0.xyz, columns.1.xyz, columns.2.xyz)
            let whole = upper.determinant
            return Placed(
                piece: pose.piece, part: pose.part, place: place,
                turn: abs(whole) > 1e-30 ? upper.inverse.transpose : simd_float3x3(), isMirrored: whole < 0,
                bent: pose.corners.flatMap { Self.buffer($0, on: workshop.device) })
        }
    }

    func stand(_ poses: [Placed]) {
        placed = poses
        isShadowStale = true
    }

    /// Draws one view into a picture of `Model3DWorkshop.colourFormat`.
    func draw(
        _ orbit: Model3DOrbit, lit: String?, named: Set<String>, accent: SIMD3<Float>, into target: MTLTexture,
        by buffer: MTLCommandBuffer
    ) {
        guard let (samples, depths) = targets(target.width, target.height) else { return }
        if isShadowStale { drawShadow(by: buffer) }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = samples
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = backdrop
        pass.depthAttachment.texture = depths
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "model"
        var frame = light
        frame.view = Self.view(orbit, shape: Double(target.width) / Double(max(1, target.height)))
        frame.eye = SIMD4(SIMD3<Float>(orbit.eye), 1)
        frame.accent = SIMD4(accent, 1)
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        encoder.setFragmentTexture(shade, index: 4)
        encoder.setFragmentSamplerState(workshop.sampler, index: 0)
        encoder.setDepthStencilState(workshop.writes)
        let marks = cargo.names.map { name -> Float in name == lit ? 1 : named.contains(name) ? 0.72 : 0 }
        for isCut in [false, true] {
            let these = placed.filter { !pieces[$0.piece].isClear && pieces[$0.piece].isCut == isCut }
            guard !these.isEmpty else { continue }
            encoder.setRenderPipelineState(isCut ? workshop.cut : workshop.solid)
            for item in these { draw(item, marks: marks, by: encoder) }
        }
        let clear = placed.filter { pieces[$0.piece].isClear }
        if !clear.isEmpty {
            encoder.setRenderPipelineState(workshop.clear)
            encoder.setDepthStencilState(workshop.reads)
            let far = clear.map { simd_length_squared(($0.place * pieces[$0.piece].middle).xyz - frame.eye.xyz) }
            for index in clear.indices.sorted(by: { far[$0] > far[$1] }) { draw(clear[index], marks: marks, by: encoder) }
        }
        encoder.endEncoding()
    }

    private func draw(_ item: Placed, marks: [Float], by encoder: MTLRenderCommandEncoder) {
        let piece = pieces[item.piece]
        var look = piece.look
        look.place = item.place
        look.turn = (SIMD4(item.turn.columns.0, 0), SIMD4(item.turn.columns.1, 0), SIMD4(item.turn.columns.2, 0))
        look.glow.w = item.part.map { marks[$0] } ?? 0
        encoder.setVertexBytes(&look, length: MemoryLayout<Item>.stride, index: 2)
        encoder.setFragmentBytes(&look, length: MemoryLayout<Item>.stride, index: 2)
        encoder.setVertexBuffer(item.bent ?? piece.corners, offset: 0, index: 0)
        encoder.setFragmentTextures(piece.pictures, range: 0..<4)
        encoder.setFrontFacing(item.isMirrored ? .clockwise : .counterClockwise)
        encoder.setCullMode(piece.isTwoSided ? .none : .back)
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: piece.count, indexType: .uint32, indexBuffer: piece.indices, indexBufferOffset: 0)
    }

    /// What the key lamp sees, for the shadows it throws: once, and again when something moved.
    private func drawShadow(by buffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.depthAttachment.texture = shade
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .store
        pass.depthAttachment.clearDepth = 1
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "model shadow"
        encoder.setRenderPipelineState(workshop.shadow)
        encoder.setDepthStencilState(workshop.writes)
        encoder.setCullMode(.none)
        encoder.setVertexBytes(&light, length: MemoryLayout<Frame>.stride, index: 1)
        for item in placed where !pieces[item.piece].isClear {
            let piece = pieces[item.piece]
            var look = piece.look
            look.place = item.place
            encoder.setVertexBytes(&look, length: MemoryLayout<Item>.stride, index: 2)
            encoder.setVertexBuffer(item.bent ?? piece.corners, offset: 0, index: 0)
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: piece.count, indexType: .uint32, indexBuffer: piece.indices,
                indexBufferOffset: 0)
        }
        encoder.endEncoding()
        isShadowStale = false
    }

    private func targets(_ width: Int, _ height: Int) -> (MTLTexture, MTLTexture)? {
        if let samples, let depths, samples.width == width, samples.height == height { return (samples, depths) }
        func target(_ format: MTLPixelFormat) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = Model3DWorkshop.samples
            descriptor.usage = .renderTarget
            descriptor.storageMode = workshop.isTiled ? .memoryless : .private
            return workshop.device.makeTexture(descriptor: descriptor)
        }
        samples = target(Model3DWorkshop.colourFormat)
        depths = target(Model3DWorkshop.depthFormat)
        guard let samples, let depths else { return nil }
        return (samples, depths)
    }
}

extension Model3DStage {
    /// The world as an eye sees it, from the three ways it looks.
    private static func seen(
        from eye: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>, back: SIMD3<Float>
    ) -> simd_float4x4 {
        simd_float4x4(
            SIMD4(right.x, up.x, back.x, 0), SIMD4(right.y, up.y, back.y, 0), SIMD4(right.z, up.z, back.z, 0),
            SIMD4(-simd_dot(right, eye), -simd_dot(up, eye), -simd_dot(back, eye), 1))
    }

    private static func lens(tall: Float, shape: Float, near: Float, far: Float) -> simd_float4x4 {
        let focus = 1 / tan(tall / 2)
        return simd_float4x4(
            SIMD4(focus / shape, 0, 0, 0), SIMD4(0, focus, 0, 0), SIMD4(0, 0, far / (near - far), -1),
            SIMD4(0, 0, far * near / (near - far), 0))
    }

    private static func view(_ orbit: Model3DOrbit, shape: Double) -> simd_float4x4 {
        let back = simd_normalize(SIMD3<Float>(orbit.eye - orbit.target))
        let seen = seen(from: SIMD3<Float>(orbit.eye), right: SIMD3<Float>(orbit.right), up: SIMD3<Float>(orbit.up), back: back)
        let depth = orbit.depth
        return lens(
            tall: Float(orbit.angle(inFrame: shape)), shape: Float(shape), near: Float(depth.lowerBound),
            far: Float(depth.upperBound)) * seen
    }

    /// The key lamp's view of the model, and what `ModelFrame.shade` says of it.
    private static func shadowView(
        from lamp: SIMD3<Float>, middle: SIMD3<Float>, reach: Float
    ) -> (simd_float4x4, SIMD4<Float>) {
        let far = simd_length(lamp - middle)
        guard far > 0, reach > 0 else { return (matrix_identity_float4x4, .zero) }
        let back = (lamp - middle) / far
        let level = (back.x * back.x + back.z * back.z).squareRoot()
        let right = level > 1e-4 ? SIMD3(back.z / level, 0, -back.x / level) : SIMD3<Float>(1, 0, 0)
        let up = simd_cross(back, right)
        let lens = lens(
            tall: 2 * asin(min(reach * 1.08 / far, 0.98)), shape: 1, near: max(far - reach * 1.1, far * 0.02),
            far: far + reach * 1.1)
        let shade = SIMD4(lens.columns.2.z, lens.columns.3.z, lens.columns.0.x, max(far - reach, far * 0.02))
        return (lens * seen(from: lamp, right: right, up: up, back: back), shade)
    }
}

extension SIMD4 where Scalar == Float {
    fileprivate var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}
