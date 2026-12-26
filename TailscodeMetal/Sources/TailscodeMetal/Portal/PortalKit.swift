import Foundation
@preconcurrency import Metal
import TailscodeCore

/// Everything portals share: the device, its queue, the programs, and the noise they are all torn with.
/// Built once, and found ready by whichever studio opens first.
public final class PortalKit: @unchecked Sendable {
    public static let shared: PortalKit? = PortalKit()
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm

    public let device: MTLDevice
    let queue: MTLCommandQueue
    let flow: MTLComputePipelineState
    let spread: MTLComputePipelineState
    let press: MTLComputePipelineState
    let even: MTLComputePipelineState
    let ink: MTLComputePipelineState
    let carry: MTLComputePipelineState
    let look: MTLRenderPipelineState
    let mote: MTLRenderPipelineState
    let bead: MTLRenderPipelineState
    let noise: MTLTexture
    /// A pixel of nothing, for a picture there is not.
    let nothing: MTLTexture

    public init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue(), let library = PortalShaders.library(for: device) else { return nil }
        func program(_ name: String) -> MTLComputePipelineState? {
            library.makeFunction(name: name).flatMap { try? device.makeComputePipelineState(function: $0) }
        }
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
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let flow = program("portal_flow"), let spread = program("portal_spread"), let press = program("portal_press"),
            let even = program("portal_even"), let ink = program("portal_ink"), let carry = program("portal_carry"),
            let look = drawn("portal_corner", "portal_look", over: false),
            let mote = drawn("portal_mote", "portal_mote_look", over: true),
            let bead = drawn("portal_bead", "portal_bead_look", over: true),
            let noise = Self.clouds(on: device), let nothing = Self.pixel(on: device)
        else { return nil }
        self.device = device
        self.queue = queue
        self.flow = flow
        self.spread = spread
        self.press = press
        self.even = even
        self.ink = ink
        self.carry = carry
        self.look = look
        self.mote = mote
        self.bead = bead
        self.noise = noise
        self.nothing = nothing
    }

    /// Builds it all at a quiet moment, so the first studio opened never waits for it.
    public static func prewarm() {
        DispatchQueue.global(qos: .utility).async { _ = shared }
    }

    private static func pixel(on device: MTLDevice) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        return texture
    }

    /// Four fields of clouds that run on past every edge into themselves, spread evenly over 0...1.
    private static func clouds(on device: MTLDevice) -> MTLTexture? {
        let side = 256
        var words = [UInt16](repeating: 0, count: side * side * 4)
        for channel in 0..<4 {
            let field = PortalClouds.field(side: side, seed: UInt64(channel + 1))
            for index in field.indices { words[index * 4 + channel] = UInt16(field[index] * 65535) }
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        words.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: side * 8)
        }
        return texture
    }
}

enum PortalClouds {
    /// Gradient noise at three sizes on a square that repeats, stretched to fill 0...1.
    static func field(side: Int, seed: UInt64) -> [Float] {
        var sum = [Float](repeating: 0, count: side * side)
        for (cells, weight) in [(6, Float(0.6)), (12, 0.28), (24, 0.12)] {
            let slopes = slopes(cells: cells, seed: seed &* 977 &+ UInt64(cells))
            for y in 0..<side {
                for x in 0..<side {
                    let u = (Float(x) + 0.5) / Float(side) * Float(cells), v = (Float(y) + 0.5) / Float(side) * Float(cells)
                    let column = Int(u), row = Int(v), a = u - Float(column), b = v - Float(row)
                    func pull(_ dx: Int, _ dy: Int) -> Float {
                        let slope = slopes[(row + dy) % cells * cells + (column + dx) % cells]
                        return slope.x * (a - Float(dx)) + slope.y * (b - Float(dy))
                    }
                    let s = a * a * a * (a * (a * 6 - 15) + 10), t = b * b * b * (b * (b * 6 - 15) + 10)
                    let top = pull(0, 0) + (pull(1, 0) - pull(0, 0)) * s, low = pull(0, 1) + (pull(1, 1) - pull(0, 1)) * s
                    sum[y * side + x] += (top + (low - top) * t) * weight
                }
            }
        }
        let low = sum.min() ?? 0, high = sum.max() ?? 1
        return sum.map { ($0 - low) / max(high - low, .ulpOfOne) }
    }

    private static func slopes(cells: Int, seed: UInt64) -> [SIMD2<Float>] {
        var state = seed
        return (0..<(cells * cells)).map { _ in
            state = (state &+ 0x9E37_79B9_7F4A_7C15) &* 0xBF58_476D_1CE4_E5B9
            let angle = Float((state ^ (state >> 31)) >> 40) / Float(1 << 24) * 2 * .pi
            return SIMD2(cos(angle), sin(angle))
        }
    }
}
