import CoreGraphics
import Foundation
import ImageIO
@preconcurrency import Metal
import TailscodeCore

/// Draws the Colosseum's frames into a picture nobody sees, for a snapshot or a tool that saves them.
public final class ColosseumDarkroom {
    private let renderer: ColosseumRenderer
    private let queue: MTLCommandQueue
    private var paper: MTLTexture?
    private var last: MTLCommandBuffer?

    public init(device: MTLDevice? = nil, parts: [(name: String, text: String)]? = nil) throws {
        guard let device = device ?? MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw ColosseumRefusal(description: "no GPU")
        }
        self.queue = queue
        renderer = try ColosseumRenderer(device: device, parts: parts)
        if parts != nil { try renderer.warm() }
    }

    /// One that draws with a renderer that is already at work, and everything it has painted.
    init(renderer: ColosseumRenderer, queue: MTLCommandQueue) {
        self.renderer = renderer
        self.queue = queue
    }

    public var name: String { renderer.device.name }

    /// Draws `frame` on paper of its own size and sends it off. `drawn` is told when the GPU began it and was done
    /// with it, in the host's time.
    public func expose(_ frame: ColosseumFrame, drawn: (@Sendable (_ began: Double, _ ended: Double) -> Void)? = nil) {
        if paper?.width != frame.width || paper?.height != frame.height { paper = sheet(frame.width, frame.height) }
        guard let paper, let commands = queue.makeCommandBuffer() else { return }
        renderer.encode(frame, into: paper, commands: commands)
        #if os(macOS)
        if paper.storageMode == .managed, let blit = commands.makeBlitCommandEncoder() {
            blit.synchronize(resource: paper)
            blit.endEncoding()
        }
        #endif
        if let drawn { commands.addCompletedHandler { drawn($0.gpuStartTime, $0.gpuEndTime) } }
        commands.commit()
        last = commands
    }

    /// Waits until everything sent off is drawn.
    public func finish() { last?.waitUntilCompleted() }

    /// Milliseconds the GPU spent on a frame, on average since the last ask.
    public func gpuTime() -> Double? {
        let (seconds, frames) = renderer.gpuTime()
        return frames > 0 ? seconds / Double(frames) * 1000 : nil
    }

    /// The last frame drawn, whole.
    public func image() -> CGImage? {
        finish()
        guard let paper else { return nil }
        let row = paper.width * 4
        var data = Data(count: row * paper.height)
        data.withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            paper.getBytes(base, bytesPerRow: row, from: MTLRegionMake2D(0, 0, paper.width, paper.height), mipmapLevel: 0)
        }
        guard let provider = CGDataProvider(data: data as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGImage(
            width: paper.width, height: paper.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: space, bitmapInfo: info,
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// The same as the pane that comes out of a small window takes it.
    public func still() -> ColosseumStill? { image().flatMap(ColosseumStill.init) }

    public func save(to path: String) -> Bool {
        guard let image = image(),
            let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file)
    }

    private func sheet(_ width: Int, _ height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: ColosseumPipelines.plain, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        #if os(macOS)
        descriptor.storageMode = renderer.device.hasUnifiedMemory ? .shared : .managed
        #else
        descriptor.storageMode = .shared
        #endif
        return renderer.device.makeTexture(descriptor: descriptor)
    }
}

extension ColosseumStill {
    /// `image` as it is seen on the screen.
    public init?(_ image: CGImage) {
        let wide = image.width, tall = image.height
        var data = Data(count: wide * tall * 4)
        let isDrawn = data.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let page = CGContext(
                    data: bytes.baseAddress, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            page.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: tall))
            return true
        }
        guard isDrawn else { return nil }
        self.init(width: wide, height: tall, pixels: ColosseumBytes(data))
    }
}
