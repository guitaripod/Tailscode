import Foundation
@preconcurrency import Metal
import MidgarCore
import QuartzCore
import TailscodeCore

/// Everything the Journal's lakes share: the device, its queue, the programs, and the noise their
/// clouds and water are made of. Built once. Its programs are compiled from their source, which takes a
/// phone a second and more at every launch, so the interface's thread never asks for ``shared``: it asks
/// for ``screen``, and a lake's own thread builds the rest.
public final class LakeKit: @unchecked Sendable {
    private static let performance = MidgarLog.Category("performance")
    /// The device lakes are drawn on, known at once.
    public static let screen: MTLDevice? = MTLCreateSystemDefaultDevice()
    public static let shared: LakeKit? = timed { LakeKit(device: screen) }
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm

    let device: MTLDevice
    let queue: MTLCommandQueue
    let look: MTLRenderPipelineState
    let spark: MTLRenderPipelineState
    let noise: MTLTexture

    public init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue(), let library = LakeShaders.library(for: device) else { return nil }
        func drawn(_ vertex: String, _ fragment: String, over: Bool) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let target = descriptor.colorAttachments[0]!
            target.pixelFormat = Self.pixelFormat
            target.isBlendingEnabled = over
            target.sourceRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .one
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let look = drawn("lake_corner", "lake_look", over: false),
            let spark = drawn("lake_spark", "lake_spark_look", over: true), let noise = Self.clouds(on: device)
        else { return nil }
        self.device = device
        self.queue = queue
        self.look = look
        self.spark = spark
        self.noise = noise
    }

    /// Builds it all at a quiet moment, so a page never waits for it.
    public static func prewarm() { DispatchQueue.global(qos: .utility).async { _ = shared } }

    private static func timed(_ build: () -> LakeKit?) -> LakeKit? {
        let began = CACurrentMediaTime()
        let kit = build()
        let took = Int((CACurrentMediaTime() - began) * 1000)
        MidgarLog.info("journal lake: programs \(kit == nil ? "refused" : "ready") ms=\(took) main=\(Thread.isMainThread)", category: Self.performance)
        return kit
    }

    private static func clouds(on device: MTLDevice) -> MTLTexture? {
        let side = 256
        let fields = [LakeClouds.field(side: side, seed: 5), LakeClouds.field(side: side, seed: 9)]
        var words = [UInt16](repeating: 0, count: side * side * 2)
        for index in 0..<(side * side) {
            for channel in 0..<2 { words[index * 2 + channel] = UInt16(fields[channel][index] * 65_535) }
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        words.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: side * 4)
        }
        return texture
    }
}

/// What the page around a lake looks like, which its water runs out into.
public struct LakeDress: Sendable, Equatable {
    public var ground: PresenceRGB
    public var isDark: Bool

    public init(ground: PresenceRGB, isDark: Bool) {
        self.ground = ground
        self.isDark = isDark
    }
}
