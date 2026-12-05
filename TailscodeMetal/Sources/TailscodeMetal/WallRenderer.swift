import CoreGraphics
import Dispatch
import Foundation
@preconcurrency import Metal
import QuartzCore
import TailscodeCore
import os

/// Draws one `WallScene` per frame in a single render pass: the ground, the glass plates and bars, the
/// motes, the glyphs and the added light. Instance data goes straight into buffers allocated once, three
/// frames deep, so a frame allocates nothing.
public final class WallRenderer: @unchecked Sendable {
    static let maxPlates = 128
    static let maxBars = 768
    static let maxGlyphs = 512
    static let maxGlows = 384
    static let maxDots = 2400
    static let maxLights = 8
    static let maxRipples = 12
    static let framesInFlight = 3
    static let instanceFloats = 16
    static let dotFloats = 8

    struct FrameUniforms {
        var canvas: SIMD2<Float>
        var shift: SIMD2<Float>
        var scale: Float
        var unit: Float
        var dim: Float
        var pad: Float = 0
        var text: SIMD4<Float>
        var dimInk: SIMD4<Float>
    }

    struct Slot {
        let quads: MTLBuffer
        let glyphs: MTLBuffer
        let glows: MTLBuffer
        let dots: MTLBuffer
    }

    let device: MTLDevice
    let groundState: MTLRenderPipelineState
    let groundLightState: MTLRenderPipelineState
    let groundSampler: MTLSamplerState
    let plateState: MTLRenderPipelineState
    let glyphState: MTLRenderPipelineState
    let glowState: MTLRenderPipelineState
    let pointState: MTLRenderPipelineState
    let slots: [Slot]
    let groundScratch: UnsafeMutablePointer<Float>
    private let inFlight = DispatchSemaphore(value: WallRenderer.framesInFlight)
    private var slotIndex = 0
    var light: GroundLight?
    private let gpuTime = OSAllocatedUnfairLock(initialState: WallGPUTally())

    #if DEBUG
        /// The passes a bench leaves out, to read what each one costs the GPU. Set before the
        /// first frame and never while drawing.
        nonisolated(unsafe) public static var benchSkips: Set<String> = []
    #endif

    /// The clock the Aurora field drifts on; nil reads the system's. A snapshot sets it so two renders
    /// of one scene match.
    public var time: TimeInterval?

    /// Seconds the last finished frame spent on the GPU, for a DEBUG overlay.
    public var lastGPUTime: Double { gpuTime.withLock { $0.last } }

    /// Every finished frame's GPU time since the renderer was made, for a bench that subtracts two
    /// readings.
    public var gpuTally: WallGPUTally { gpuTime.withLock { $0 } }

    public init?(device: MTLDevice, pixelFormat: MTLPixelFormat = .bgra8Unorm) {
        guard let states = Self.states(device, pixelFormat) else { return nil }
        var made: [Slot] = []
        let stride = Self.instanceFloats * MemoryLayout<Float>.stride
        for _ in 0..<Self.framesInFlight {
            guard
                let quads = device.makeBuffer(length: (Self.maxPlates + Self.maxBars) * stride, options: .storageModeShared),
                let glyphs = device.makeBuffer(length: Self.maxGlyphs * stride, options: .storageModeShared),
                let glows = device.makeBuffer(length: Self.maxGlows * stride, options: .storageModeShared),
                let dots = device.makeBuffer(
                    length: Self.maxDots * Self.dotFloats * MemoryLayout<Float>.stride, options: .storageModeShared)
            else { return nil }
            made.append(Slot(quads: quads, glyphs: glyphs, glows: glows, dots: dots))
        }
        self.device = device
        groundState = states.ground
        groundLightState = states.groundLight
        groundSampler = states.sampler
        plateState = states.plate
        glyphState = states.glyph
        glowState = states.glow
        pointState = states.point
        slots = made
        groundScratch = .allocate(capacity: GroundLayout.floats)
        groundScratch.initialize(repeating: 0, count: GroundLayout.floats)
    }

    deinit { groundScratch.deallocate() }

    enum Blend { case opaque, over, add }

    /// The five pipelines a wall draws with, compiled once per device and pixel format for the
    /// whole process. Each wall used to compile its own on the main thread as it opened, after the
    /// shader library itself was compiled from source the first time, which an iPad logged as a
    /// 120–530 ms stall on opening the wall.
    struct States: @unchecked Sendable {
        let ground: MTLRenderPipelineState
        let groundLight: MTLRenderPipelineState
        let sampler: MTLSamplerState
        let plate: MTLRenderPipelineState
        let glyph: MTLRenderPipelineState
        let glow: MTLRenderPipelineState
        let point: MTLRenderPipelineState
    }

    private static let statesLock = NSLock()
    nonisolated(unsafe) private static var compiled: [String: States] = [:]

    static func states(_ device: MTLDevice, _ pixelFormat: MTLPixelFormat) -> States? {
        let key = "\(device.registryID)|\(pixelFormat.rawValue)"
        statesLock.lock()
        defer { statesLock.unlock() }
        if let known = compiled[key] { return known }
        guard
            let library = WallShaders.library(for: device),
            let ground = pipeline(device, library, "ground_vs", "ground_fs", pixelFormat, .opaque),
            let groundLight = pipeline(
                device, library, "ground_vs", "ground_light_fs", GroundLight.format, .opaque, targets: 2),
            let sampler = groundSampler(device),
            let plate = pipeline(device, library, "plate_vs", "plate_fs", pixelFormat, .over),
            let glyph = pipeline(device, library, "glyph_vs", "glyph_fs", pixelFormat, .over),
            let glow = pipeline(device, library, "glyph_vs", "glyph_fs", pixelFormat, .add),
            let point = pipeline(device, library, "point_vs", "point_fs", pixelFormat, .add)
        else { return nil }
        let states = States(
            ground: ground, groundLight: groundLight, sampler: sampler, plate: plate, glyph: glyph, glow: glow,
            point: point)
        compiled[key] = states
        return states
    }

    /// Compiles the shader library and the pipelines ahead of the first wall, off the calling
    /// thread, so opening the wall only draws. Safe to call more than once and from anywhere.
    public static func prewarm(pixelFormat: MTLPixelFormat = .bgra8Unorm) {
        DispatchQueue.global(qos: .utility).async {
            guard let device = MTLCreateSystemDefaultDevice() else { return }
            _ = states(device, pixelFormat)
        }
    }

    private static func groundSampler(_ device: MTLDevice) -> MTLSamplerState? {
        let descriptor = MTLSamplerDescriptor()
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.sAddressMode = .clampToEdge
        descriptor.tAddressMode = .clampToEdge
        return device.makeSamplerState(descriptor: descriptor)
    }

    private static func pipeline(
        _ device: MTLDevice, _ library: MTLLibrary, _ vertex: String, _ fragment: String,
        _ format: MTLPixelFormat, _ blend: Blend, targets: Int = 1
    ) -> MTLRenderPipelineState? {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        for index in 0..<targets { descriptor.colorAttachments[index].pixelFormat = format }
        let attachment = descriptor.colorAttachments[0]!
        if blend != .opaque {
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            let destination: MTLBlendFactor = blend == .over ? .oneMinusSourceAlpha : .one
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = destination
            attachment.destinationAlphaBlendFactor = destination
        }
        return try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    /// Draws `scene` into `pass`. The scale to pixels is read from the drawable and the scene's own width,
    /// which is the view's width in points, so the two can never disagree; `pointsPerPixel` is the
    /// fallback for a scene that carries no width.
    public func encode(
        _ scene: WallScene, commandBuffer: MTLCommandBuffer, pass: MTLRenderPassDescriptor,
        drawableSize: CGSize, pointsPerPixel: Double
    ) {
        inFlight.wait()
        let semaphore = inFlight
        commandBuffer.addCompletedHandler { [weak self] buffer in
            if let self, buffer.gpuEndTime > buffer.gpuStartTime {
                self.gpuTime.withLock { $0.add(buffer.gpuEndTime - buffer.gpuStartTime) }
            }
            semaphore.signal()
        }
        let slot = slots[slotIndex]
        slotIndex = (slotIndex + 1) % Self.framesInFlight
        let pixelsPerPoint = Self.pixelsPerPoint(scene, drawableSize, pointsPerPixel)
        let counts = write(scene, into: slot)
        let light = groundLight(for: scene, drawableSize: drawableSize, pixelsPerPoint: pixelsPerPoint)
        writeGround(scene, scale: pixelsPerPoint, light: light)

        let deep = scene.palette.deep
        pass.colorAttachments[0].clearColor = MTLClearColor(red: deep.red, green: deep.green, blue: deep.blue, alpha: 1)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        var skips: Set<String> = []
        #if DEBUG
            skips = Self.benchSkips
        #endif
        if !skips.contains("ground") { encodeGroundLight(light, commandBuffer: commandBuffer) }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        var frame = uniforms(scene, drawableSize, pixelsPerPoint)

        if !skips.contains("ground"), let texture = light.texture, let edges = light.edges {
            encoder.setRenderPipelineState(groundState)
            encoder.setFragmentBytes(groundScratch, length: GroundLayout.floats * 4, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentTexture(edges, index: 1)
            encoder.setFragmentSamplerState(groundSampler, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        encoder.setVertexBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<FrameUniforms>.stride, index: 0)
        if !skips.contains("plates") { draw(encoder, plateState, slot.quads, counts.quads) }
        if !skips.contains("dots") { draw(encoder, pointState, slot.dots, counts.dots, primitive: .point) }
        if !skips.contains("glyphs") { draw(encoder, glyphState, slot.glyphs, counts.glyphs) }
        if !skips.contains("glows") { draw(encoder, glowState, slot.glows, counts.glows) }
        encoder.endEncoding()
    }

    private func draw(
        _ encoder: MTLRenderCommandEncoder, _ state: MTLRenderPipelineState, _ buffer: MTLBuffer, _ count: Int,
        primitive: MTLPrimitiveType = .triangleStrip
    ) {
        guard count > 0 else { return }
        encoder.setRenderPipelineState(state)
        encoder.setVertexBuffer(buffer, offset: 0, index: 1)
        if primitive == .point {
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        } else {
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
    }

    private static func pixelsPerPoint(_ scene: WallScene, _ size: CGSize, _ pointsPerPixel: Double) -> Float {
        if scene.width > 0, size.width > 0 { return Float(size.width / scene.width) }
        return pointsPerPixel > 0 ? Float(1 / pointsPerPixel) : 1
    }

    private func uniforms(_ scene: WallScene, _ size: CGSize, _ scale: Float) -> FrameUniforms {
        FrameUniforms(
            canvas: SIMD2(Float(size.width), Float(size.height)),
            shift: SIMD2(Float(scene.driftX), Float(scene.driftY)),
            scale: scale, unit: Float(scene.unit), dim: Float(scene.dim),
            text: Self.vector(scene.palette.text), dimInk: Self.vector(scene.palette.dim))
    }

    static func vector(_ ink: WallInk, _ w: Double = 0) -> SIMD4<Float> {
        SIMD4(Float(ink.red), Float(ink.green), Float(ink.blue), Float(w))
    }
}

/// The GPU time of the frames a renderer finished: the last one, and the sum and count of all.
public struct WallGPUTally: Sendable, Equatable {
    public private(set) var last: Double = 0
    public private(set) var total: Double = 0
    public private(set) var frames = 0

    mutating func add(_ seconds: Double) {
        last = seconds
        total += seconds
        frames += 1
    }
}
