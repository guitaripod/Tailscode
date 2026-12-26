import Foundation
import TailscodeCore
import simd

/// What every portal shader reads, laid out as the shaders' own struct is.
struct PortalUniforms {
    var view = SIMD4<Float>()
    var box = SIMD4<Float>()
    var shape = SIMD4<Float>()
    var well = SIMD4<Float>()
    var air = SIMD4<Float>()
    var show = SIMD4<Float>()
    var dust = SIMD4<Float>()
    var light = SIMD4<Float>()
    var blow = SIMD4<Float>()
    var temper = SIMD4<Float>()
    var wind = SIMD4<Float>()
    var ground = SIMD4<Float>()
    var inkA = SIMD4<Float>()
    var inkB = SIMD4<Float>()
    var inkC = SIMD4<Float>()
    var hot = SIMD4<Float>()
    var ember = SIMD4<Float>()
    var finger = SIMD4<Float>(-10_000, -10_000, 0, 0)
    var ripples: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero, .zero)
    var pictures = SIMD4<Float>()

    init(_ frame: PortalFrame, scale: Double, isDark: Bool) {
        func four(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> {
            SIMD4(Float(a), Float(b), Float(c), Float(d))
        }
        view = four(frame.width, frame.height, scale, isDark ? 1 : 0)
        box = four(frame.box.midX, frame.box.midY, max(frame.box.width / 2, 1), max(frame.box.height / 2, 1))
        shape = four(max(frame.corner, 0.5), frame.turn, frame.fallen, frame.time.truncatingRemainder(dividingBy: 3600))
        well = four(frame.well.x, frame.well.y, frame.step, frame.temper.place)
        air = four(frame.stir, frame.draw, frame.glow, frame.hush)
        show = four(frame.melt, frame.sketch, frame.arc, frame.progress)
        dust = four(frame.stream, frame.orbit, frame.drift, frame.burst)
        light = four(frame.ember, frame.backdrop, frame.depth, frame.pulse)
        blow = four(frame.flash, frame.reveal, 0, 0)
        temper = four(
            Double(frame.temper.edge.rawValue), Double(frame.temper.depth.rawValue), Double(frame.temper.birth.rawValue),
            Double(frame.temper.arms))
        wind = four(frame.temper.twist, frame.temper.spin, 1, 1)
        ground.w = Float(frame.beads)
        pictures.x = Float(frame.inhale)
        if let finger = frame.finger {
            self.finger = four(finger.at.x, finger.at.y, finger.going.x, finger.going.y)
        }
        withUnsafeMutableBytes(of: &ripples) { raw in
            let slots = raw.bindMemory(to: SIMD4<Float>.self)
            for (index, ripple) in frame.ripples.prefix(4).enumerated() {
                slots[index] = four(ripple.x, ripple.y, ripple.age, ripple.strength)
            }
        }
    }

    /// Lays the inks in, keeping how many beads there are.
    mutating func paint(_ inks: PortalPaint) {
        ground = SIMD4(inks.ground, ground.w)
        inkA = SIMD4(inks.streams.0, 1)
        inkB = SIMD4(inks.streams.1, 1)
        inkC = SIMD4(inks.streams.2, 1)
        hot = SIMD4(inks.hot, 1)
        ember = SIMD4(inks.ember, 1)
    }
}

/// A portal's inks as they stand on the way from one set to the next.
struct PortalPaint {
    var ground: SIMD3<Float>
    var streams: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
    var hot: SIMD3<Float>
    var ember: SIMD3<Float>
    var isDark: Bool

    init(_ inks: PortalInks) {
        func three(_ color: PresenceRGB) -> SIMD3<Float> { SIMD3(Float(color.red), Float(color.green), Float(color.blue)) }
        ground = three(inks.ground)
        streams = (three(inks.streams[0]), three(inks.streams[1]), three(inks.streams[2]))
        hot = three(inks.hot)
        ember = three(inks.ember)
        isDark = inks.isDark
    }

    /// Goes `share` of the way to `other`; a ground of the other kind is taken at once, because half way between
    /// light and ink is neither.
    mutating func approach(_ other: PortalPaint, by share: Float) {
        guard isDark == other.isDark else { return self = other }
        ground = other.ground
        streams.0 += (other.streams.0 - streams.0) * share
        streams.1 += (other.streams.1 - streams.1) * share
        streams.2 += (other.streams.2 - streams.2) * share
        hot += (other.hot - hot) * share
        ember += (other.ember - ember) * share
    }
}
