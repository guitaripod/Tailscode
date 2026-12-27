import CoreGraphics
import Foundation
@preconcurrency import Metal
import TailscodeCore

/// Lakes drawn where nobody sees them: for a picture to send on, for a tool that looks at them and
/// for a check that reads their pixels.
public final class LakeDarkroom {
    private let kit: LakeKit
    private let renderer: LakeRenderer
    private let target: MTLTexture
    private let scale: Double
    private var director = JournalLakeDirector()
    /// The seconds the GPU worked on the last exposure.
    public private(set) var worked = 0.0

    public init?(
        width: Double, height: Double, scale: Double, inset: Double = 0, dress: LakeDress, kit: LakeKit? = .shared
    ) {
        guard let kit, let renderer = LakeRenderer(kit: kit) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: LakeKit.pixelFormat, width: Int(width * scale), height: Int(height * scale), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let target = kit.device.makeTexture(descriptor: descriptor) else { return nil }
        self.kit = kit
        self.renderer = renderer
        self.target = target
        self.scale = scale
        renderer.dress = dress
        director.fit(width: width, height: height, inset: inset, at: 0)
    }

    /// The lake `seconds` after `play` was begun, having lived every frame until then.
    public func picture(after seconds: Double, play: (inout JournalLakeDirector, LakeRenderer, Double) -> Void) -> CGImage? {
        let frames = Int(seconds * 30)
        var frame = JournalLakeFrame()
        for index in 0...frames {
            let now = Double(index) / 30
            play(&director, renderer, now)
            frame = director.frame(at: now)
        }
        guard let commands = kit.queue.makeCommandBuffer() else { return nil }
        renderer.encode(frame, into: target, commands: commands)
        commands.commit()
        commands.waitUntilCompleted()
        worked = commands.gpuEndTime - commands.gpuStartTime
        return image()
    }

    public func pixels() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: target.width * target.height * 4)
        target.getBytes(&bytes, bytesPerRow: target.width * 4, from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
        return bytes
    }

    private func image() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels()) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: target.width, height: target.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: target.width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
