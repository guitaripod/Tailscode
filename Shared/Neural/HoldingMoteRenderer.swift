import Metal
import MetalKit
import TailscodeCore

/// Paints a held reply's motes (`CleanMotes`) into a Metal view: one instanced quad a mote, every
/// mote's place already decided by Core, so the phone and the Mac draw the same frame. The device,
/// the queue and the pipeline are the process's one `NeuralMetalContext`; a frame is a uniform
/// write and one draw call, at most `CleanMotes.most` quads, whatever the reply's length.
@MainActor
final class HoldingMoteRenderer {
    private struct Mote {
        var place: SIMD4<Float>
        var look: SIMD4<Float>
    }

    private struct Uniforms {
        var size: SIMD2<Float>
        var pad: SIMD2<Float>
        var ink: SIMD4<Float>
        var model: SIMD4<Float>
    }

    static let shared = HoldingMoteRenderer()

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    private init?() {
        guard let context = NeuralMetalContext.shared,
            let pipeline = context.premultipliedPipeline(
                vertex: "holding_mote_vertex", fragment: "holding_mote_fragment", format: .bgra8Unorm)
        else { return nil }
        device = context.device
        queue = context.queue
        self.pipeline = pipeline
    }

    /// Sets a view up to be drawn by this renderer: clear, premultiplied, its clock left to the
    /// caller.
    func adopt(_ view: MTKView) {
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.autoResizeDrawable = true
        view.preferredFramesPerSecond = CleanMotes.tempo
    }

    /// `ink` and `model` are straight sRGB components with alpha 1.
    func draw(_ motes: [CleanMote], size: CGSize, ink: SIMD4<Float>, model: SIMD4<Float>, in view: MTKView) {
        guard let descriptor = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
            let commands = queue.makeCommandBuffer()
        else { return }
        encode(motes, size: size, ink: ink, model: model, pass: descriptor, into: commands)
        commands.present(drawable)
        commands.commit()
    }

    /// One frame's motes into `pass`: packed straight into the encoder's own bytes, with no array
    /// made on the way, one instanced draw.
    func encode(
        _ motes: [CleanMote], size: CGSize, ink: SIMD4<Float>, model: SIMD4<Float>,
        pass: MTLRenderPassDescriptor, into commands: MTLCommandBuffer
    ) {
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let count = min(motes.count, CleanMotes.most)
        if count > 0, size.width > 0, size.height > 0 {
            var uniforms = Uniforms(
                size: SIMD2(Float(size.width), Float(size.height)), pad: .zero, ink: ink, model: model)
            encoder.setRenderPipelineState(pipeline)
            withUnsafeTemporaryAllocation(of: Mote.self, capacity: count) { packed in
                for index in 0..<count {
                    let mote = motes[index]
                    packed[index] = Mote(
                        place: SIMD4(Float(mote.x), Float(mote.y), Float(mote.radius), Float(mote.alpha)),
                        look: SIMD4(Float(mote.tint), Float(mote.glow), 0, 0))
                }
                encoder.setVertexBytes(
                    packed.baseAddress!, length: count * MemoryLayout<Mote>.stride, index: 0)
            }
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        encoder.endEncoding()
    }
}
