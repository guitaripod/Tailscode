import CoreGraphics
import Foundation
@preconcurrency import Metal
import TailscodeCore

/// Draws one portal, a frame after the other: moves its air on, feeds it, and paints it with whatever pictures it
/// was given. It keeps what the air did until now, so it belongs to one portal and to one thread at a time.
public final class PortalRenderer {
    /// How many cells the air has at the most. The ink it carries has four for each of them.
    private static let cells = 38_000.0
    private static let motes = 1_536
    /// How often the pressure is evened out for a frame. It starts from where the frame before left it.
    private static let rounds = 10
    /// How long one picture takes to cross over into the next, in seconds.
    private static let sketchCross = 0.16
    private static let behindCross = 0.6

    private let kit: PortalKit
    private var flow: [MTLTexture] = []
    private var press: [MTLTexture] = []
    private var spread: MTLTexture?
    private var ink: [MTLTexture] = []
    private var dust: MTLBuffer?
    private var grid = SIMD2<Int>(0, 0)
    private var side: Float = 1
    private var sketches: (was: MTLTexture?, now: MTLTexture?) = (nil, nil)
    private var sketchAge = 1.0
    private var behinds: (was: MTLTexture?, now: MTLTexture?) = (nil, nil)
    private var behindAge = 1.0
    private var picture: MTLTexture?
    private var paint: PortalPaint?
    private var goal: PortalPaint?

    public init?(kit: PortalKit? = .shared) {
        guard let kit else { return nil }
        self.kit = kit
    }

    public func paint(_ inks: PortalInks) {
        goal = PortalPaint(inks)
        if paint == nil { paint = goal }
    }

    /// The machine's newest sketch, which crosses over from the one before it; nil forgets them.
    public func sketch(_ picture: PortalPicture?) {
        guard let picture else { return sketches = (nil, nil) }
        sketches = (sketches.now ?? picture.texture, picture.texture)
        sketchAge = 0
    }

    /// The finished picture, to be broken through to.
    public func finish(_ picture: PortalPicture?) { self.picture = picture?.texture }

    /// What fills the room behind everything: a picture's colours with none of its lines, or nothing.
    public func behind(_ picture: PortalPicture?) {
        behinds = (behinds.now, picture?.texture)
        behindAge = 0
    }

    /// Whether something is still crossing over, which has to be drawn even when nothing else moves.
    public var isCrossing: Bool { behindAge < Self.behindCross || (sketches.now != nil && sketchAge < Self.sketchCross) }

    /// Has the next frame begin with still air and no ink in it.
    public func clear() {
        flow = []
        ink = []
    }

    private func furnish(_ frame: PortalFrame) -> Bool {
        let area = max(frame.width * frame.height, 1), cell = max(3.2, (area / Self.cells).squareRoot())
        let wanted = SIMD2(max(8, Int((frame.width / cell).rounded())), max(8, Int((frame.height / cell).rounded())))
        side = Float(frame.width / Double(wanted.x))
        guard wanted != grid || flow.isEmpty || ink.isEmpty else { return true }
        grid = wanted
        func field(_ format: MTLPixelFormat, _ scale: Int = 1) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: wanted.x * scale, height: wanted.y * scale, mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
            descriptor.storageMode = .private
            return kit.device.makeTexture(descriptor: descriptor)
        }
        flow = [field(.rg16Float), field(.rg16Float)].compactMap { $0 }
        press = [field(.r16Float), field(.r16Float)].compactMap { $0 }
        ink = [field(.rgba16Float, 2), field(.rgba16Float, 2)].compactMap { $0 }
        spread = field(.r16Float)
        if dust == nil {
            dust = kit.device.makeBuffer(length: Self.motes * 32, options: .storageModeShared)
            if let dust { memset(dust.contents(), 0, dust.length) }
        }
        guard flow.count == 2, press.count == 2, ink.count == 2, spread != nil, dust != nil,
            let commands = kit.queue.makeCommandBuffer()
        else { return false }
        for texture in flow + press + ink {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            commands.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        }
        commands.commit()
        return true
    }

    /// Paints `frame` over the whole of `target`, having moved the air on by the frame's own step.
    public func encode(_ frame: PortalFrame, into target: MTLTexture, commands: MTLCommandBuffer) {
        guard frame.width > 1, frame.height > 1, furnish(frame) else { return }
        sketchAge += frame.step
        behindAge += frame.step
        if let goal { paint?.approach(goal, by: frame.step > 0 ? Float(1 - exp(-frame.step / 0.3)) : 1) }
        guard let paint else { return }
        var uniforms = PortalUniforms(frame, scale: Double(target.width) / frame.width, isDark: paint.isDark)
        uniforms.paint(paint)
        uniforms.wind.z = Float(min(behindAge / Self.behindCross, 1))
        uniforms.wind.w = frame.step > 0 ? Float(min(sketchAge / Self.sketchCross, 1)) : 1
        uniforms.blow.z = sketches.now == nil ? 0 : 1
        uniforms.blow.w = picture == nil ? 0 : 1
        let (was, now): (Float, Float) = (behinds.was == nil ? 0 : 1, behinds.now == nil ? 0 : 1)
        uniforms.pictures.z = was + (now - was) * (frame.step > 0 ? uniforms.wind.z : 1)
        if behinds.was == nil || behinds.now == nil { uniforms.wind.z = behinds.now == nil ? 0 : 1 }
        if frame.step > 0 { move(&uniforms, commands) }
        draw(&uniforms, frame, target, commands)
    }

    private func move(_ uniforms: inout PortalUniforms, _ commands: MTLCommandBuffer) {
        guard let encoder = commands.makeComputeCommandEncoder(), let spread, let dust else { return }
        let length = MemoryLayout<PortalUniforms>.stride
        func run(_ program: MTLComputePipelineState, _ textures: [MTLTexture], over texture: MTLTexture) {
            encoder.setComputePipelineState(program)
            for (index, texture) in textures.enumerated() { encoder.setTexture(texture, index: index) }
            let width = program.threadExecutionWidth, height = max(1, program.maxTotalThreadsPerThreadgroup / width)
            encoder.dispatchThreadgroups(
                MTLSize(width: (texture.width + width - 1) / width, height: (texture.height + min(height, 8) - 1) / min(height, 8), depth: 1),
                threadsPerThreadgroup: MTLSize(width: width, height: min(height, 8), depth: 1))
        }
        encoder.setBytes(&uniforms, length: length, index: 0)
        run(kit.flow, [flow[0], flow[1], kit.noise], over: flow[1])
        var side = side
        encoder.setBytes(&side, length: MemoryLayout<Float>.size, index: 0)
        run(kit.spread, [flow[1], spread], over: spread)
        for _ in 0..<Self.rounds {
            run(kit.press, [press[0], spread, press[1]], over: press[1])
            press.swapAt(0, 1)
        }
        run(kit.even, [flow[1], press[0], flow[0]], over: flow[0])
        encoder.setBytes(&uniforms, length: length, index: 0)
        run(kit.ink, [ink[0], ink[1], flow[0], kit.noise], over: ink[1])
        ink.swapAt(0, 1)
        encoder.setComputePipelineState(kit.carry)
        encoder.setBuffer(dust, offset: 0, index: 1)
        encoder.setTexture(flow[0], index: 0)
        encoder.dispatchThreadgroups(
            MTLSize(width: (Self.motes + 63) / 64, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
        encoder.endEncoding()
    }

    private func draw(_ uniforms: inout PortalUniforms, _ frame: PortalFrame, _ target: MTLTexture, _ commands: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let length = MemoryLayout<PortalUniforms>.stride, nothing = kit.nothing
        encoder.setVertexBytes(&uniforms, length: length, index: 0)
        encoder.setFragmentBytes(&uniforms, length: length, index: 0)
        encoder.setRenderPipelineState(kit.look)
        let textures = [
            ink[0], flow[0], kit.noise, sketches.was ?? nothing, sketches.now ?? nothing, picture ?? nothing,
            behinds.was ?? behinds.now ?? nothing, behinds.now ?? behinds.was ?? nothing,
        ]
        for (index, texture) in textures.enumerated() { encoder.setFragmentTexture(texture, index: index) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if frame.stream + frame.orbit + frame.drift + frame.burst > 0.01 {
            encoder.setRenderPipelineState(kit.mote)
            encoder.setVertexBuffer(dust, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Self.motes)
        }
        if frame.beads > 0 {
            encoder.setRenderPipelineState(kit.bead)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: frame.beads)
        }
        encoder.endEncoding()
    }
}
