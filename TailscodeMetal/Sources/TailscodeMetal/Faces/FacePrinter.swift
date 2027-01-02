import Foundation
@preconcurrency import Metal
import TailscodeCore

/// Draws every living face on the screen with one command to the GPU: all of them on one sheet in one pass, and each then
/// cut out of it into a picture of its own that the screen shows as it is. It belongs to the thread that prints, and is
/// given the next beat once the last one is done.
public final class FacePrinter: @unchecked Sendable {
    public struct Order: Sendable {
        public var ask: FaceAsk
        public var plates: FacePlates

        public init(ask: FaceAsk, plates: FacePlates) {
            self.ask = ask
            self.plates = plates
        }
    }

    public struct Print: Sendable {
        public var answer: FaceAnswer
        /// Its new picture, where it looks any different from the one it has.
        public var plate: FacePlate?
        /// Whether the GPU refused it, which it does while the app is not in front.
        public var failed = false
    }

    private struct Looks {
        var ink: MTLRenderPipelineState, page: MTLRenderPipelineState, clear: MTLRenderPipelineState, under: MTLRenderPipelineState
        var count: MTLRenderPipelineState
    }

    private struct Sheet {
        var color: MTLTexture, samples: MTLTexture, stencil: MTLTexture
    }

    private struct Page {
        var texture: MTLTexture
        var used: Int
    }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let looks: Looks
    private let stencils: ColosseumPipelines.Stencils
    private let drafter = FaceDrafter()
    private var sheet: Sheet?
    private var points: MTLBuffer?, corners: MTLBuffer?, indices: MTLBuffer?
    private var pages: [FaceSheetPage.Key: Page] = [:]
    private var beat = 0

    private static let samples = 4
    /// What the sheet is rounded up to, so that a face more or less seldom asks for another, and how many pages are
    /// kept, those looked at last.
    private static let step = 256, shelf = 24

    public init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue(), let looks = try? Self.looks(device), let stencils = try? ColosseumPipelines.stencils(device) else {
            return nil
        }
        self.device = device
        self.queue = queue
        self.looks = looks
        self.stencils = stencils
        queue.label = "faces"
    }

    /// Moves every face in `orders` on and draws those that look any different. `done` is told once, on a thread of the
    /// GPU's own, or at once where nobody had to be drawn.
    public func print(_ orders: [Order], done: @escaping @Sendable ([Print]) -> Void) {
        beat += 1
        let (answers, frame) = drafter.draft(orders.map(\.ask))
        var prints = answers.map { Print(answer: $0) }
        guard let frame else { return done(prints) }
        guard let commands = queue.makeCommandBuffer(), draw(frame, commands), let encoder = commands.makeBlitCommandEncoder(), let sheet else {
            return done(Self.failed(prints, orders))
        }
        for cell in frame.cells {
            guard let plate = orders[cell.face].plates.take(device: device, width: cell.width, height: cell.height) else {
                prints[cell.face].failed = true
                continue
            }
            encoder.copy(
                from: sheet.color, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: cell.x, y: cell.y, z: 0),
                sourceSize: MTLSize(width: cell.width, height: cell.height, depth: 1), to: plate.texture, destinationSlice: 0, destinationLevel: 0,
                destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            prints[cell.face].plate = plate
        }
        encoder.endEncoding()
        let drawn = prints
        commands.addCompletedHandler { done($0.status == .completed ? drawn : Self.failed(drawn, orders)) }
        commands.commit()
    }

    /// Lets go of everything a next beat would make again.
    public func release() {
        sheet = nil
        pages = [:]
        (points, corners, indices) = (nil, nil, nil)
    }

    private static func failed(_ prints: [Print], _ orders: [Order]) -> [Print] {
        zip(prints, orders).map { print, order in
            var print = print
            if let plate = print.plate { order.plates.drop(plate) }
            print.failed = print.failed || print.answer.isDrawn
            print.plate = nil
            return print
        }
    }

    private func draw(_ frame: FaceSheetFrame, _ commands: MTLCommandBuffer) -> Bool {
        guard let sheet = ready(frame.width, frame.height), fill(frame) else { return false }
        let textures = frame.pages.map(texture)
        let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
        color.texture = sheet.samples
        color.resolveTexture = sheet.color
        color.loadAction = .clear
        color.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        color.storeAction = .multisampleResolve
        pass.stencilAttachment.texture = sheet.stencil
        pass.stencilAttachment.loadAction = .clear
        pass.stencilAttachment.storeAction = .dontCare
        pass.renderTargetWidth = frame.width
        pass.renderTargetHeight = frame.height
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.label = "faces"
        encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(sheet.color.width), height: Double(sheet.color.height), znear: 0, zfar: 1))
        encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: frame.width, height: frame.height))
        var size = SIMD2<Float>(Float(sheet.color.width), Float(sheet.color.height))
        encoder.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        encoder.setFrontFacing(.counterClockwise)
        for step in frame.steps { take(step, textures, encoder) }
        encoder.endEncoding()
        return true
    }

    private func take(_ step: FaceSheetStep, _ textures: [MTLTexture?], _ encoder: MTLRenderCommandEncoder) {
        let way = step.kind.stencil.rawValue
        encoder.setDepthStencilState(stencils.steps[Int(way)])
        encoder.setStencilReferenceValue(stencils.reference[Int(way)])
        if step.kind.isCounted {
            encoder.setRenderPipelineState(looks.count)
            encoder.setVertexBuffer(points, offset: 0, index: 0)
            return encoder.drawPrimitives(type: .triangle, vertexStart: step.start, vertexCount: step.count)
        }
        if step.page >= 0 {
            guard let texture = textures[step.page] else { return }
            encoder.setRenderPipelineState(looks.page)
            encoder.setFragmentTexture(texture, index: 0)
        } else {
            encoder.setRenderPipelineState(step.kind == .clear ? looks.clear : (step.kind == .under ? looks.under : looks.ink))
        }
        guard let indices else { return }
        encoder.setVertexBuffer(corners, offset: 0, index: 0)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: step.count, indexType: .uint32, indexBuffer: indices, indexBufferOffset: step.start * 4)
    }

    /// The sheet, larger than it was where that no longer does.
    private func ready(_ width: Int, _ height: Int) -> Sheet? {
        if let sheet, sheet.color.width >= width, sheet.color.height >= height { return sheet }
        let wide = max(sheet?.color.width ?? 0, (width + Self.step - 1) / Self.step * Self.step)
        let tall = max(sheet?.color.height ?? 0, (height + Self.step - 1) / Self.step * Self.step)
        let flat = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: wide, height: tall, mipmapped: false)
        flat.usage = [.renderTarget, .shaderRead]
        flat.storageMode = .private
        guard let color = device.makeTexture(descriptor: flat), let samples = tile(.bgra8Unorm, wide, tall), let stencil = tile(.stencil8, wide, tall) else { return nil }
        sheet = Sheet(color: color, samples: samples, stencil: stencil)
        return sheet
    }

    /// A texture of four samples a pixel that lives only as long as its pass wherever the GPU can do that.
    private func tile(_ format: MTLPixelFormat, _ width: Int, _ height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DMultisample
        descriptor.pixelFormat = format
        descriptor.width = width
        descriptor.height = height
        descriptor.sampleCount = Self.samples
        descriptor.usage = .renderTarget
        #if targetEnvironment(simulator)
            descriptor.storageMode = .private
        #else
            descriptor.storageMode = device.supportsFamily(.apple2) ? .memoryless : .private
        #endif
        return device.makeTexture(descriptor: descriptor)
    }

    private func fill(_ frame: FaceSheetFrame) -> Bool {
        put(frame.points, in: &points) && put(frame.corners, in: &corners) && put(frame.indices, in: &indices)
    }

    private func put<Element>(_ list: [Element], in buffer: inout MTLBuffer?) -> Bool {
        let length = list.count * MemoryLayout<Element>.stride
        guard length > 0 else { return true }
        if (buffer?.length ?? 0) < length { buffer = device.makeBuffer(length: length + length / 2, options: .storageModeShared) }
        guard let buffer else { return false }
        list.withUnsafeBytes { buffer.contents().copyMemory(from: $0.baseAddress!, byteCount: length) }
        return true
    }

    /// `page` as the GPU keeps it, sent over the first time somebody is cut from it.
    private func texture(_ page: FaceSheetPage) -> MTLTexture? {
        if let known = pages[page.key] {
            pages[page.key]?.used = beat
            return known.texture
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: page.width, height: page.height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        page.withPixels { texture.replace(region: MTLRegionMake2D(0, 0, page.width, page.height), mipmapLevel: 0, withBytes: $0, bytesPerRow: page.width * 4) }
        pages[page.key] = Page(texture: texture, used: beat)
        while pages.count > Self.shelf, let oldest = pages.min(by: { $0.value.used < $1.value.used }), oldest.value.used < beat { pages[oldest.key] = nil }
        return texture
    }

    private static func looks(_ device: MTLDevice) throws -> Looks {
        let library = try device.makeLibrary(source: FaceSheetShaders.source, options: nil)
        func look(_ vertex: String, _ fragment: String, _ source: MTLBlendFactor, _ under: MTLBlendFactor, writes: Bool = true) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = fragment
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.rasterSampleCount = samples
            descriptor.stencilAttachmentPixelFormat = .stencil8
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = true
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (source, source)
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (under, under)
            if !writes { color.writeMask = [] }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        return Looks(
            ink: try look("face_vs", "face_ink_fs", .one, .oneMinusSourceAlpha), page: try look("face_vs", "face_page_fs", .one, .oneMinusSourceAlpha),
            clear: try look("face_vs", "face_ink_fs", .zero, .oneMinusSourceAlpha), under: try look("face_vs", "face_ink_fs", .oneMinusDestinationAlpha, .one),
            count: try look("face_count_vs", "face_count_fs", .one, .one, writes: false))
    }
}

extension FaceSheetStep.Kind {
    fileprivate var isCounted: Bool { self == .wind || self == .flip || self == .add || self == .cut }

    /// What it does to the stencil, which is what the same step does for the Colosseum's outlines.
    fileprivate var stencil: ColosseumFill.Step {
        switch self {
        case .wind: return .wind
        case .flip: return .flip
        case .add: return .add
        case .cut: return .cut
        case .paintMarked: return .paintMarked
        case .paintCounted: return .paintCounted
        case .lay, .clear, .under: return .paint
        }
    }
}
