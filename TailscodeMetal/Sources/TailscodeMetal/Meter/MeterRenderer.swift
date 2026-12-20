import CoreGraphics
import Foundation
@preconcurrency import Metal
import Synchronization
import TailscodeCore
import simd

/// The two shapes a usage meter comes in.
public enum MeterShape: Sendable, Equatable {
    case bar
    case ring
}

/// The colours a meter walks along its length, sampled finely enough that the GPU's own linear
/// filtering never leaves the curve: ``UsageSpectrum``'s walk for usage, or one ink for a level that
/// is not usage.
public struct MeterWalk: Sendable, Equatable {
    public static let resolution = 256

    public let id: String
    public let samples: [PresenceRGB]

    /// The spectrum's walk, sampled once per ground, register and theme and remembered: every bar
    /// on a list asks again whenever it lays out.
    public init(spectrum: UsageSpectrum) {
        let id = "walk|\(spectrum.canvas)|\(spectrum.calm)|\(spectrum.theme.id)"
        self.id = id
        if let known = Self.memo.withLock({ $0[id] }) {
            samples = known
            return
        }
        let sampled = (0..<Self.resolution).map {
            spectrum.color(at: Double($0) / Double(Self.resolution - 1))
        }
        samples = sampled
        Self.memo.withLock { memo in
            if memo.count >= Self.memoCapacity { memo.removeAll() }
            memo[id] = sampled
        }
    }

    private static let memoCapacity = 64
    private static let memo = Mutex<[String: [PresenceRGB]]>([:])

    public init(ink: PresenceRGB) {
        id = String(format: "ink|%.4f|%.4f|%.4f", ink.red, ink.green, ink.blue)
        samples = [ink, ink]
    }

    public static func == (lhs: MeterWalk, rhs: MeterWalk) -> Bool { lhs.id == rhs.id }

    /// The walk's colour at `fraction`, read as the GPU's linear filter reads the walk's texture.
    func color(at fraction: Double) -> PresenceRGB {
        let count = samples.count
        guard count > 1 else { return samples.first ?? PresenceRGB(red: 0, green: 0, blue: 0) }
        let x = (fraction.isFinite ? min(max(fraction, 0), 1) : 0) * Double(count) - 0.5
        let low = min(max(Int(x.rounded(.down)), 0), count - 1)
        let high = min(low + 1, count - 1)
        let t = min(max(x - Double(low), 0), 1)
        let a = samples[low]
        let b = samples[high]
        return PresenceRGB(
            red: a.red + (b.red - a.red) * t, green: a.green + (b.green - a.green) * t,
            blue: a.blue + (b.blue - a.blue) * t)
    }
}

/// How a meter is dressed on the surface it sits on: its walk, the track behind it, the ground its
/// tick is outlined in, and the state's dress from ``UsageBarStyle``.
public struct MeterLook: Sendable, Equatable {
    public var walk: MeterWalk
    public var track: PresenceRGB
    public var trackAlpha: Double
    public var ground: PresenceRGB
    public var tickInk: PresenceRGB
    /// The halo's opacity on this ground, the walk's halo scale already applied.
    public var glow: Double
    public var trackTint: Double
    public var gloss: Double
    public var tailAlpha: Double
    public var isDark: Bool

    public init(
        walk: MeterWalk, track: PresenceRGB, trackAlpha: Double, ground: PresenceRGB,
        tickInk: PresenceRGB, glow: Double, trackTint: Double, gloss: Double, tailAlpha: Double,
        isDark: Bool
    ) {
        self.walk = walk
        self.track = track
        self.trackAlpha = trackAlpha
        self.ground = ground
        self.tickInk = tickInk
        self.glow = glow
        self.trackTint = trackTint
        self.gloss = gloss
        self.tailAlpha = tailAlpha
        self.isDark = isDark
    }

    /// The look of a usage meter: the spectrum's walk on `ground`, dressed for `style`.
    public init(
        spectrum: UsageSpectrum, style: UsageBarStyle, track: PresenceRGB, trackAlpha: Double,
        ground: PresenceRGB, tickInk: PresenceRGB, ink: PresenceRGB? = nil
    ) {
        self.init(
            walk: ink.map { MeterWalk(ink: $0) } ?? MeterWalk(spectrum: spectrum), track: track,
            trackAlpha: trackAlpha, ground: ground, tickInk: tickInk,
            glow: style.glow(isDark: spectrum.isDark) * spectrum.haloScale,
            trackTint: style.trackTint, gloss: style.gloss, tailAlpha: style.tailAlpha,
            isDark: spectrum.isDark)
    }
}

/// The marks a reading carries beside its fill: where an even burn would be by now, and where the
/// pace so far lands.
public struct MeterMarks: Sendable, Equatable {
    public var tick: Double?
    public var tickApproximate: Bool
    public var tailEnd: Double?

    public init(tick: Double? = nil, tickApproximate: Bool = false, tailEnd: Double? = nil) {
        self.tick = tick
        self.tickApproximate = tickApproximate
        self.tailEnd = tailEnd
    }
}

/// One meter at one instant, laid out in its drawable's pixels.
public struct MeterDraw: Sendable {
    public var shape: MeterShape
    /// Pixels per point.
    public var scale: Double
    /// The track's rectangle for a bar, the square the ring is inscribed in, in pixels.
    public var body: CGRect
    /// The ring's stroke, in pixels; a bar's thickness is its body's height.
    public var ringThickness: Double
    /// How far the tick reaches past the bar, in points.
    public var tickOverhang: Double
    public var frame: MeterFrame
    public var marks: MeterMarks
    public var look: MeterLook

    public init(
        shape: MeterShape, scale: Double, body: CGRect, ringThickness: Double = 0,
        tickOverhang: Double = 4, frame: MeterFrame, marks: MeterMarks, look: MeterLook
    ) {
        self.shape = shape
        self.scale = scale
        self.body = body
        self.ringThickness = ringThickness
        self.tickOverhang = tickOverhang
        self.frame = frame
        self.marks = marks
        self.look = look
    }

    /// How thick the meter is, in pixels.
    public var thickness: Double {
        shape == .bar ? Double(body.height) : ringThickness
    }

    /// How long the meter is along its stroke, in points: a bar's width, a ring's circumference.
    public var lengthInPoints: Double {
        switch shape {
        case .bar: return Double(body.width) / scale
        case .ring: return 2 * .pi * ringRadius / scale
        }
    }

    var ringRadius: Double {
        max((Double(min(body.width, body.height)) - ringThickness) / 2, 0)
    }

    /// How many cells the meter is cut into.
    public var cells: Int {
        switch shape {
        case .bar: return MeterCells.bar(length: lengthInPoints, thickness: thickness / scale)
        case .ring:
            return MeterCells.ring(
                diameter: Double(min(body.width, body.height)) / scale, thickness: thickness / scale)
        }
    }
}

/// The uniforms the meter shader reads, laid out as the MSL struct is: fifteen vectors and the
/// sparks.
struct MeterUniforms {
    var canvas = SIMD4<Float>()
    var body = SIMD4<Float>()
    var fill = SIMD4<Float>()
    var tickMark = SIMD4<Float>()
    var tail = SIMD4<Float>()
    var chip = SIMD4<Float>()
    var motion = SIMD4<Float>()
    var heat = SIMD4<Float>()
    var style = SIMD4<Float>()
    var track = SIMD4<Float>()
    var ground = SIMD4<Float>()
    var tickInk = SIMD4<Float>()
    var head = SIMD4<Float>()
    var extent = SIMD4<Float>()
    var headColor = SIMD4<Float>()
    var sparks:
        (
            SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
            SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>
        ) = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

    static let noGlint: Float = -100_000

    /// The uniforms for `draw` in a drawable of `size` pixels: every position worked out in pixels
    /// here, once, so the shader only shades. The glow fades out over most of the margin between
    /// the body and the drawable's edge, so it never ends in a hard line where the drawable does.
    static func make(_ draw: MeterDraw, size: CGSize) -> MeterUniforms {
        var uniforms = MeterUniforms()
        let margin = min(
            min(draw.body.minX, draw.body.minY),
            min(size.width - draw.body.maxX, size.height - draw.body.maxY))
        uniforms.extent = SIMD4(
            Float(size.width), Float(size.height), Float(max(margin * 0.85, 1)), 0)
        let frame = draw.frame
        let look = draw.look
        let scale = draw.scale
        let thickness = draw.thickness
        let fill = min(max(frame.fill.isFinite ? frame.fill : 0, 0), 1)
        let hasFill = fill > 0.000_5
        uniforms.canvas = SIMD4(
            Float(scale), draw.shape == .bar ? 0 : 1, Float(draw.cells), look.isDark ? 1 : 0)

        var headAlong = 0.0
        var head = SIMD2<Double>()
        var length = 0.0
        var fillEnd = 0.0
        var spacing = thickness * MeterTuning.flowSpacing
        let toPoint: (Double, Double) -> SIMD2<Double>

        switch draw.shape {
        case .bar:
            let x0 = Double(draw.body.minX)
            let y = Double(draw.body.midY)
            length = Double(draw.body.width)
            uniforms.body = SIMD4(Float(x0), Float(y), Float(length), Float(thickness))
            fillEnd = hasFill ? min(max(fill * length, thickness), length) : 0
            headAlong = max(fillEnd - thickness / 2, thickness / 2)
            head = SIMD2(x0 + headAlong, y)
            uniforms.fill = SIMD4(Float(fill), Float(fillEnd), 0, Float(length))
            toPoint = { along, rise in SIMD2(x0 + along, y - rise) }
            if let tick = draw.marks.tick {
                let x = min(max(x0 + min(max(tick, 0), 1) * length, x0 + scale), x0 + length - scale)
                uniforms.tickMark = SIMD4(
                    Float(x), Float(scale), Float(thickness / 2 + draw.tickOverhang * scale),
                    draw.marks.tickApproximate ? 0.55 : 1)
            } else {
                uniforms.tickMark = SIMD4(-1, 0, 0, 0)
            }
            if let end = draw.marks.tailEnd {
                let tailEnd = min(max(end, 0), 1) * length
                if tailEnd > fillEnd + 0.5 {
                    uniforms.tail = SIMD4(
                        Float(fillEnd), Float(tailEnd), Float(look.tailAlpha), Float(frame.march))
                }
            }
        case .ring:
            let centre = SIMD2(Double(draw.body.midX), Double(draw.body.midY))
            let radius = draw.ringRadius
            length = 2 * .pi * radius
            uniforms.body = SIMD4(
                Float(centre.x), Float(centre.y), Float(radius), Float(thickness))
            let loop = frame.fill >= QuotaSurface.exhaustedFloor - 0.000_5
            fillEnd = hasFill ? fill * length : 0
            headAlong = fillEnd
            let angle = 2 * Double.pi * fill
            head = centre + radius * SIMD2(sin(angle), -cos(angle))
            uniforms.fill = SIMD4(Float(fill), Float(fillEnd), loop ? 1 : 0, Float(length))
            uniforms.tickMark = SIMD4(-1, 0, 0, 0)
            let bands = max(1, (length / max(spacing, 1)).rounded())
            spacing = length / bands
            toPoint = { along, rise in
                let turn = along / max(radius, 1)
                let reach = radius + rise
                return centre + reach * SIMD2(sin(turn), -cos(turn))
            }
        }

        if frame.chip > 0, hasFill {
            uniforms.chip = SIMD4(
                Float(frame.chipFrom * length), Float(min(frame.chipTo * length, fillEnd)),
                Float(frame.chip), 0)
        }
        let glint = frame.glint.map { Float($0 * fillEnd) } ?? noGlint
        uniforms.motion = SIMD4(
            Float(frame.flowPhase), Float(frame.flow), glint, Float(frame.glintStrength))
        uniforms.heat = SIMD4(
            Float(frame.heat), Float(frame.breath), Float(frame.overload),
            Float(frame.crackle.truncatingRemainder(dividingBy: 1000)))
        uniforms.style = SIMD4(
            Float(look.glow), Float(look.trackTint), Float(look.gloss), Float(max(spacing, 1)))
        uniforms.track = SIMD4(
            Float(look.track.red), Float(look.track.green), Float(look.track.blue),
            Float(look.trackAlpha))
        uniforms.ground = SIMD4(
            Float(look.ground.red), Float(look.ground.green), Float(look.ground.blue), 1)
        uniforms.tickInk = SIMD4(
            Float(look.tickInk.red), Float(look.tickInk.green), Float(look.tickInk.blue), 1)
        let headInk = look.walk.color(at: fill)
        uniforms.headColor = SIMD4(
            Float(headInk.red), Float(headInk.green), Float(headInk.blue), 1)

        var sparks: [SIMD4<Float>] = []
        if hasFill {
            for spark in frame.sparks.prefix(MeterShaders.maxSparks) {
                let along = headAlong - spark.back * thickness
                guard along > -thickness, spark.alpha > 0.01 else { continue }
                let point = toPoint(along, spark.rise * thickness)
                sparks.append(
                    SIMD4(
                        Float(point.x), Float(point.y), Float(max(spark.radius * thickness, scale * 0.6)),
                        Float(spark.alpha)))
            }
        }
        uniforms.head = SIMD4(Float(head.x), Float(head.y), Float(headAlong), Float(sparks.count))
        withUnsafeMutableBytes(of: &uniforms.sparks) { raw in
            let slots = raw.bindMemory(to: SIMD4<Float>.self)
            for (index, spark) in sparks.enumerated() { slots[index] = spark }
        }
        return uniforms
    }
}

/// The Metal state every meter in the process shares: one device, one queue, the two pipelines and
/// the walks as tiny textures. Built once, off the main thread when ``prewarm()`` runs at launch,
/// and found ready by the first meter that appears.
public final class MeterRenderer: @unchecked Sendable {
    public static let shared: MeterRenderer? = MeterRenderer()
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm
    /// The most walks kept as textures: a handful of grounds times the themes in use.
    public static let walkCapacity = 32

    public let device: MTLDevice
    public let queue: MTLCommandQueue
    private let bar: MTLRenderPipelineState
    private let ring: MTLRenderPipelineState
    private let lock = NSLock()
    private var walks: [String: (texture: MTLTexture, touched: UInt64)] = [:]
    private var clock: UInt64 = 0

    public init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue(),
            let library = MeterShaders.library(for: device),
            let bar = Self.pipeline(device, library, "meter_bar_fragment"),
            let ring = Self.pipeline(device, library, "meter_ring_fragment")
        else { return nil }
        self.device = device
        self.queue = queue
        self.bar = bar
        self.ring = ring
    }

    /// Compiles the shaders ahead of the first meter, off the calling thread.
    public static func prewarm() {
        DispatchQueue.global(qos: .utility).async { _ = shared }
    }

    private static func pipeline(_ device: MTLDevice, _ library: MTLLibrary, _ fragment: String)
        -> MTLRenderPipelineState?
    {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "meter_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        descriptor.colorAttachments[0].pixelFormat = pixelFormat
        return try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    /// Draws `draw` over the whole of `texture`. The one triangle covers every pixel and the shader
    /// writes each of them, so nothing is loaded or cleared first.
    public func encode(_ draw: MeterDraw, into texture: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let walk = walkTexture(draw.look.walk),
            let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        var uniforms = MeterUniforms.make(
            draw, size: CGSize(width: texture.width, height: texture.height))
        encoder.setRenderPipelineState(draw.shape == .bar ? bar : ring)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MeterUniforms>.stride, index: 0)
        encoder.setFragmentTexture(walk, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// The walk's texture, made the first time it is asked for and kept while it is in use; the
    /// least recently drawn go once there are more than ``walkCapacity``.
    func walkTexture(_ walk: MeterWalk) -> MTLTexture? {
        lock.lock()
        defer { lock.unlock() }
        clock &+= 1
        if let known = walks[walk.id] {
            walks[walk.id] = (known.texture, clock)
            return known.texture
        }
        let width = max(walk.samples.count, 2)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: 1, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        var bytes = [UInt8](repeating: 255, count: width * 4)
        for (index, rgb) in walk.samples.enumerated() {
            bytes[index * 4] = Self.byte(rgb.red)
            bytes[index * 4 + 1] = Self.byte(rgb.green)
            bytes[index * 4 + 2] = Self.byte(rgb.blue)
        }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, 1), mipmapLevel: 0, withBytes: bytes,
            bytesPerRow: width * 4)
        walks[walk.id] = (texture, clock)
        if walks.count > Self.walkCapacity {
            let oldest = walks.min { $0.value.touched < $1.value.touched }
            if let oldest { walks[oldest.key] = nil }
        }
        return texture
    }

    var walkCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return walks.count
    }

    private static func byte(_ channel: Double) -> UInt8 {
        UInt8(min(max(channel, 0), 1) * 255 + 0.5)
    }
}
