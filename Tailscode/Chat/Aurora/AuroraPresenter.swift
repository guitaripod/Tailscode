import Metal
import MidgarCore
import QuartzCore

/// Draws tiles of words, either inside the transaction being built or on a thread of its own.
///
/// A Metal layer hands out three drawables and the display holds two of them, so asking for the
/// next one at the display's own rate waits on the display about as often as not: on an iPad Pro,
/// over a millisecond of every frame of an answer, on the thread that also scrolls the transcript.
/// Frames of the wave are therefore drawn on the presenter's own thread. The main thread hands over
/// what a frame is, a few numbers and the buffers the words already live in, and returns at once;
/// a frame still waiting for a drawable when a newer one arrives for the same tile is replaced by
/// it, so a slow display drops a frame of the wave and never a frame of the app.
///
/// What a job reads is never written again: a change of words is a new buffer, so a frame being
/// drawn here, or still being read by the GPU, keeps the words it was handed.
final class AuroraPresenter: @unchecked Sendable {
    struct Job: @unchecked Sendable {
        let layer: CAMetalLayer
        let uniforms: AuroraInkUniforms
        let mono: MTLTexture
        let colour: MTLTexture
        let fills: MTLBuffer?
        let fillCount: Int
        let glyphs: MTLBuffer?
        let range: Range<Int>
    }

    private let commandQueue: MTLCommandQueue
    private let ink: MTLRenderPipelineState
    private let pen: MTLRenderPipelineState
    private let thread = DispatchQueue(label: "com.guitaripod.tailscode.aurora-ink", qos: .userInteractive)
    private let lock = NSLock()
    private var waiting: [ObjectIdentifier: Job] = [:]
    private var refusals = 0
    private var away = false
    private weak var lastCommitted: MTLCommandBuffer?

    /// How long a wait for a drawable is said in the log, in milliseconds: three frames of the wave
    /// at 60Hz, lost while the tile waited.
    private static let slowDrawable: Double = 50

    init(queue: MTLCommandQueue, ink: MTLRenderPipelineState, pen: MTLRenderPipelineState) {
        commandQueue = queue
        self.ink = ink
        self.pen = pen
    }

    /// Draws the tiles and presents them with the transaction being built, so the words and the
    /// layout they belong to reach the screen together. Answers the layers that got no drawable,
    /// whose tiles are still to be drawn.
    func drawNow(_ jobs: [Job]) -> Set<ObjectIdentifier> {
        var missed = Set(jobs.map { ObjectIdentifier($0.layer) })
        guard !jobs.isEmpty, let commands = commandQueue.makeCommandBuffer() else { return missed }
        var drawables: [CAMetalDrawable] = []
        for job in jobs {
            guard let drawable = timedDrawable(job.layer), encode(job, into: commands, drawable: drawable) else {
                continue
            }
            drawables.append(drawable)
            missed.remove(ObjectIdentifier(job.layer))
        }
        commit(commands)
        guard !drawables.isEmpty else { return missed }
        commands.waitUntilScheduled()
        for drawable in drawables { drawable.present() }
        return missed
    }

    /// Stops drawing for an app going to the background, as Metal asks of one: the frames still
    /// waiting are dropped, since every tile is drawn again on return, and the last frame committed
    /// is scheduled before the app hands control back to the system.
    func goAway() {
        lock.lock()
        away = true
        waiting.removeAll()
        let last = lastCommitted
        lock.unlock()
        last?.waitUntilScheduled()
    }

    func comeBack() {
        lock.lock()
        away = false
        lock.unlock()
    }

    /// Hands the tiles to the presenter's thread, replacing any frame of the same tile still waiting.
    func submit(_ jobs: [Job]) {
        var fresh: [ObjectIdentifier] = []
        lock.lock()
        for job in jobs {
            let id = ObjectIdentifier(job.layer)
            if waiting.updateValue(job, forKey: id) == nil { fresh.append(id) }
        }
        lock.unlock()
        for id in fresh {
            thread.async { [self] in drawWaiting(id) }
        }
    }

    /// Takes a drawable first and the newest frame second, so the frame drawn is the newest one
    /// there was when a drawable came free rather than the one there was when it was asked for.
    private func drawWaiting(_ id: ObjectIdentifier) {
        lock.lock()
        let layer = away ? nil : waiting[id]?.layer
        lock.unlock()
        guard let layer else { return }
        let drawable = timedDrawable(layer)
        lock.lock()
        let job = away ? nil : waiting.removeValue(forKey: id)
        lock.unlock()
        guard let job, let drawable, let commands = commandQueue.makeCommandBuffer() else { return }
        guard encode(job, into: commands, drawable: drawable) else { return }
        commands.present(drawable)
        commit(commands)
    }

    private func commit(_ commands: MTLCommandBuffer) {
        watch(commands)
        commands.commit()
        lock.lock()
        lastCommitted = commands
        lock.unlock()
    }

    /// The layer's next drawable, said in the log when it was slow enough to cost the wave frames: a
    /// layer that is resized or still holds its drawables makes the caller wait up to a second.
    private func timedDrawable(_ layer: CAMetalLayer) -> CAMetalDrawable? {
        let start = CACurrentMediaTime()
        let drawable = layer.nextDrawable()
        let waited = (CACurrentMediaTime() - start) * 1000
        if waited > Self.slowDrawable {
            let size = layer.drawableSize
            MidgarLog.info(
                "aurora: waited \(Int(waited)) ms for a drawable\(drawable == nil ? " and got none" : "") "
                    + "on a \(Int(size.width))x\(Int(size.height)) tile",
                category: .ui)
        }
        return drawable
    }

    /// Logs the first frame of each run the GPU refuses, so a tile that shows no words can be
    /// traced to the frame that never drew them.
    private func watch(_ commands: MTLCommandBuffer) {
        commands.addCompletedHandler { [self] buffer in
            let refused = buffer.status == .error
            lock.lock()
            let first = refused && refusals == 0
            refusals = refused ? refusals + 1 : 0
            lock.unlock()
            guard first else { return }
            MidgarLog.error(
                "aurora: the GPU refused a frame: \(buffer.error?.localizedDescription ?? "no reason given")",
                category: .ui)
        }
    }

    private func encode(_ job: Job, into commands: MTLCommandBuffer, drawable: CAMetalDrawable) -> Bool {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        var uniforms = job.uniforms
        let length = MemoryLayout<AuroraInkUniforms>.stride
        let stride = MemoryLayout<AuroraInstance>.stride
        encoder.setVertexBytes(&uniforms, length: length, index: 1)
        encoder.setFragmentBytes(&uniforms, length: length, index: 1)
        encoder.setFragmentTexture(job.mono, index: 0)
        encoder.setFragmentTexture(job.colour, index: 1)
        let lit = uniforms.pen.w > 0.003
        if job.fillCount > 0, let fills = job.fills {
            encoder.setRenderPipelineState(ink)
            encoder.setVertexBuffer(fills, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: job.fillCount)
        }
        if lit {
            encoder.setRenderPipelineState(pen)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1, baseInstance: 0)
        }
        if !job.range.isEmpty, let glyphs = job.glyphs {
            encoder.setRenderPipelineState(ink)
            encoder.setVertexBuffer(glyphs, offset: job.range.lowerBound * stride, index: 0)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: job.range.count)
        }
        if lit {
            encoder.setRenderPipelineState(pen)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1, baseInstance: 1)
        }
        encoder.endEncoding()
        return true
    }
}
