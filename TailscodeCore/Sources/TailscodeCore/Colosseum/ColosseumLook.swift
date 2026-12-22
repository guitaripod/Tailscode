import Foundation

/// The light the Colosseum stands in: the sky of the hour, the moon or the sun and what they throw,
/// the torches, and the theme's own colour in the stone, the glass and the grass. All of it is
/// linear light; a screen's own curve comes last, in the shaders.
public struct ColosseumLook: Sendable, Equatable {
    typealias Light = SIMD3<Float>

    var sky0 = Light()
    var sky1 = Light()
    var sky2 = Light()
    /// How much of the night there is in the hour: stars, torches and the moon.
    var night: Float = 1
    var key = Light()
    var ambient = Light()
    var stone = Light()
    var torch = Light(1.0, 0.46, 0.13)
    var grass0 = Light()
    var grass1 = Light()
    var soil = Light()
    var glass = Light()
    var accent = Light()
    var violet = Light()
    var sand = Light()
    /// Where the moon or the sun stands, across the screen `0...1` and up the sky.
    var lampX: Float = 0.6
    var lampY: Float = -0.47
    var exposure: Float = 1

    private struct Hour {
        var sky0: Light, sky1: Light, sky2: Light, key: Light, ambient: Light
        var night: Float

        static func mix(_ a: Hour, _ b: Hour, _ k: Float) -> Hour {
            func blend(_ x: Light, _ y: Light) -> Light { x + (y - x) * k }
            return Hour(
                sky0: blend(a.sky0, b.sky0), sky1: blend(a.sky1, b.sky1), sky2: blend(a.sky2, b.sky2), key: blend(a.key, b.key),
                ambient: blend(a.ambient, b.ambient), night: a.night + (b.night - a.night) * k)
        }
    }

    private static let nightSky = Hour(
        sky0: Light(0.006, 0.010, 0.030), sky1: Light(0.020, 0.034, 0.085), sky2: Light(0.075, 0.085, 0.150),
        key: Light(0.62, 0.74, 1.0), ambient: Light(0.085, 0.10, 0.16), night: 1)
    private static let dawnSky = Hour(
        sky0: Light(0.022, 0.036, 0.105), sky1: Light(0.120, 0.080, 0.150), sky2: Light(0.520, 0.250, 0.150),
        key: Light(1.25, 0.80, 0.50), ambient: Light(0.170, 0.150, 0.190), night: 0.22)
    private static let daySky = Hour(
        sky0: Light(0.030, 0.120, 0.330), sky1: Light(0.085, 0.260, 0.520), sky2: Light(0.420, 0.560, 0.660),
        key: Light(1.55, 1.38, 1.08), ambient: Light(0.270, 0.310, 0.360), night: 0)
    private static let duskSky = Hour(
        sky0: Light(0.016, 0.016, 0.064), sky1: Light(0.090, 0.038, 0.120), sky2: Light(0.430, 0.140, 0.100),
        key: Light(1.0, 0.48, 0.28), ambient: Light(0.110, 0.085, 0.140), night: 0.42)

    public init(palette: WallPalette, style: ColosseumStyle, now: Date, calendar: Calendar = .current) {
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        let hour = Float(clock.hour ?? 0) + Float((clock.minute ?? 0) / 10) / 6
        let sky: Hour
        switch style.sky {
        case .night: sky = Self.nightSky
        case .dawn: sky = Self.dawnSky
        case .day: sky = Self.daySky
        case .dusk: sky = Self.duskSky
        case .hour: sky = Self.sky(at: hour)
        }
        let theme = Self.linear(palette.ground)
        let shine = max(0.0001, simdLuma(theme))
        let cast = Light(repeating: 1) + (theme / shine - Light(repeating: 1)) * 0.55
        func tinted(_ light: Light, _ share: Float) -> Light { light * (Light(repeating: 1) + (cast - Light(repeating: 1)) * share) }
        accent = Self.linear(palette.working)
        violet = Self.linear(palette.thinking)
        sky0 = tinted(sky.sky0, 0.55)
        sky1 = tinted(sky.sky1, 0.5)
        sky2 = tinted(sky.sky2, 0.35)
        night = sky.night
        key = sky.key
        ambient = tinted(sky.ambient, 0.4)
        stone = tinted(Light(0.42, 0.36, 0.33), 0.35)
        soil = tinted(Light(0.10, 0.075, 0.06), 0.3)
        sand = Light(0.42, 0.31, 0.20)
        glass = tinted(Light(0.012, 0.017, 0.030), 0.8)
        grass0 = Self.blend(Light(0.05, 0.16, 0.06), accent * 0.35, 0.14)
        grass1 = Self.blend(Light(0.22, 0.46, 0.14), accent, 0.12)
        let daylight = style.sky == .hour ? min(1, max(0, (hour - 5) / 16)) : 0.55
        lampX = night > 0.6 ? 0.60 : 0.30 + 0.32 * daylight
        lampY = night > 0.6 ? -0.47 : -0.40 - 0.05 * sin(daylight * .pi)
        exposure = style.isNight(at: now, calendar: calendar) ? 0.72 : 1
    }

    private static func blend(_ a: Light, _ b: Light, _ k: Float) -> Light { a + (b - a) * k }

    /// The sky at an hour of the day: the four of them, one giving way to the next.
    private static func sky(at hour: Float) -> Hour {
        let marks: [(Float, Hour)] = [
            (0, nightSky), (4.6, nightSky), (6.8, dawnSky), (9.2, daySky), (16.2, daySky), (19.0, duskSky), (21.4, nightSky), (24, nightSky),
        ]
        for (from, to) in zip(marks, marks.dropFirst()) where hour >= from.0 && hour <= to.0 {
            let k = (hour - from.0) / max(0.001, to.0 - from.0)
            return Hour.mix(from.1, to.1, k * k * (3 - 2 * k))
        }
        return nightSky
    }

    /// A screen colour as the light that makes it.
    static func linear(_ ink: WallInk) -> Light {
        func lift(_ x: Double) -> Float { Float(pow(max(0, x), 2.2)) }
        return Light(lift(ink.red), lift(ink.green), lift(ink.blue))
    }

    func apply(to uniforms: inout ColosseumUniforms) {
        func four(_ light: Light, _ w: Float = 0) -> SIMD4<Float> { SIMD4(light, w) }
        uniforms.sky0 = four(sky0, night)
        uniforms.sky1 = four(sky1)
        uniforms.sky2 = four(sky2)
        uniforms.stone = four(stone)
        uniforms.torch = four(torch)
        uniforms.key = four(key)
        uniforms.ambient = four(ambient)
        uniforms.grass0 = four(grass0)
        uniforms.grass1 = four(grass1)
        uniforms.soil = four(soil)
        uniforms.glass = four(glass)
        uniforms.accent = four(accent)
        uniforms.violet = four(violet)
        uniforms.sand = four(sand)
    }
}

func simdLuma(_ light: SIMD3<Float>) -> Float { light.x * 0.2126 + light.y * 0.7152 + light.z * 0.0722 }
