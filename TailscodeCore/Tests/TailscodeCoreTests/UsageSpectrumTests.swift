import Foundation
import Testing

@testable import TailscodeCore

@Suite("Usage spectrum")
struct UsageSpectrumTests {
    private static let systemGrounds = ["#1c1c1e", "#1e1e1e", "#2c2c2e", "#ffffff", "#f2f2f7"]

    private static var everyGround: [String] {
        systemGrounds
            + AppTheme.all.flatMap { theme in
                [theme.dark, theme.light].flatMap { [$0.canvas, $0.canvasRaised] }
            }
    }

    private struct Lab {
        let lightness: Double
        let a: Double
        let b: Double

        init(_ rgb: PresenceRGB) {
            func linear(_ channel: Double) -> Double {
                channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            let red = linear(rgb.red)
            let green = linear(rgb.green)
            let blue = linear(rgb.blue)
            let long = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
            let medium = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
            let short = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
            lightness = 0.2104542553 * long + 0.7936177850 * medium - 0.0040720468 * short
            a = 1.9779984951 * long - 2.4285922050 * medium + 0.4505937099 * short
            b = 0.0259040371 * long + 0.7827717662 * medium - 0.8086757660 * short
        }

        var chroma: Double { (a * a + b * b).squareRoot() }
        var hue: Double { atan2(b, a) * 180 / .pi }

        func distance(to other: Lab) -> Double {
            let dl = lightness - other.lightness
            let da = a - other.a
            let db = b - other.b
            return (dl * dl + da * da + db * db).squareRoot()
        }
    }

    @Test("Every sample separates from every ground: 3:1 on dark, the light floor on light")
    func everySampleReads() throws {
        for ground in Self.everyGround {
            for theme in UsageMeterTheme.all {
                let spectrum = UsageSpectrum(canvas: ground, theme: theme)
                let floor = spectrum.isDark ? Contrast.secondary : UsageSpectrum.lightFloor
                for stop in spectrum.stops {
                    let ratio = try #require(Contrast.ratio(stop.hex, on: ground))
                    #expect(
                        ratio >= floor,
                        "\(theme.id) \(stop.hex) at \(stop.position) on \(ground)")
                }
            }
        }
    }

    @Test("The catalog keeps the spectrum as Hetero and follows every Tailscode theme")
    func catalog() {
        #expect(UsageMeterTheme.all.first == .hetero)
        #expect(UsageMeterTheme.hetero.name == "Hetero")
        #expect(UsageMeterTheme.hetero.appThemeID == nil)
        #expect(UsageMeterTheme.fallback == .hetero)
        #expect(UsageMeterTheme.named("gone") == .hetero)
        #expect(UsageMeterTheme.named(nil) == .hetero)
        let followed = UsageMeterTheme.all.filter { $0.appThemeID != nil }
        #expect(followed.map(\.id) == AppTheme.all.map(\.id))
        #expect(followed.map(\.name) == AppTheme.all.map(\.name))
        #expect(Set(UsageMeterTheme.all.map(\.id)).count == UsageMeterTheme.all.count)
        for theme in AppTheme.all {
            #expect(UsageMeterTheme.named(theme.id).appThemeID == theme.id)
        }
    }

    @Test("Every theme-following meter wears a different walk from Hetero and from each other")
    func themesDiffer() {
        for ground in ["#1c1c1e", "#ffffff"] {
            let hetero = UsageSpectrum(canvas: ground)
            var signatures: Set<String> = []
            for theme in UsageMeterTheme.all.dropFirst() {
                let spectrum = UsageSpectrum(canvas: ground, theme: theme)
                #expect(spectrum.theme == theme)
                let signature = spectrum.stops.map(\.hex).joined(separator: ",")
                #expect(signature != hetero.stops.map(\.hex).joined(separator: ","))
                #expect(signatures.insert(signature).inserted, "\(theme.id) repeats another walk")
            }
        }
    }

    @Test("A theme's tight and nearly-out floors land on its own warning and danger")
    func themeFloorsFollowSignals() throws {
        for ground in ["#1c1c1e", "#ffffff"] {
            let dark = (Contrast.luminance(ground) ?? 0) < 0.18
            for theme in UsageMeterTheme.all.dropFirst() {
                let palette = AppTheme.named(theme.appThemeID).palette(dark: dark).corrected()
                let spectrum = UsageSpectrum(canvas: ground, theme: theme)
                let tight = spectrum.color(at: QuotaSurface.Pressure.tightFloor)
                let nearlyOut = spectrum.color(at: QuotaSurface.Pressure.nearlyOutFloor)
                let warn = try #require(PresenceRGB(hex: palette.warn))
                let danger = try #require(PresenceRGB(hex: palette.danger))
                #expect(tight.distance(to: warn) < 0.16, "\(theme.id) tight on \(ground)")
                #expect(nearlyOut.distance(to: danger) < 0.16, "\(theme.id) nearly out on \(ground)")
            }
        }
    }

    @Test("A theme follows its theme's dark or light face by the ground it sits on")
    func themeFollowsFace() {
        for theme in UsageMeterTheme.all.dropFirst() {
            let firstDark = UsageSpectrum(canvas: "#1c1c1e", theme: theme)
            let secondDark = UsageSpectrum(canvas: "#1c1c1e", theme: theme)
            #expect(firstDark == secondDark)
            #expect(firstDark.stops.map(\.hex) == secondDark.stops.map(\.hex))
            let light = UsageSpectrum(canvas: "#ffffff", theme: theme)
            #expect(firstDark.stops != light.stops)
        }
    }

    @Test("Muted colors mute a theme walk as it mutes Hetero")
    func calmThemeWalk() throws {
        for theme in UsageMeterTheme.all {
            let calm = UsageSpectrum(canvas: "#1c1c1e", calm: true, theme: theme)
            let loud = UsageSpectrum(canvas: "#1c1c1e", theme: theme)
            #expect(calm.calm && !loud.calm && calm.theme == theme)
            let calmChroma = calm.stops.map { Lab($0.rgb).chroma }.reduce(0, +)
            let loudChroma = loud.stops.map { Lab($0.rgb).chroma }.reduce(0, +)
            #expect(calmChroma < loudChroma, "\(theme.id) calm did not mute")
        }
    }

    @Test("On a dark ground the walk stays vivid end to end")
    func vividOnDark() {
        let chromas = UsageSpectrum(canvas: "#1c1c1e").stops.map { Lab($0.rgb).chroma }
        let sorted = chromas.sorted()
        #expect(sorted.first! >= 0.12, "least vivid sample \(sorted.first!)")
        #expect(sorted[sorted.count / 2] >= 0.17, "median \(sorted[sorted.count / 2])")
    }

    @Test("On white the walk keeps a real colour at every point")
    func colouredOnLight() {
        let chromas = UsageSpectrum(canvas: "#ffffff").stops.map { Lab($0.rgb).chroma }
        #expect(chromas.min()! >= 0.13, "least vivid sample \(chromas.min()!)")
    }

    @Test("The walk goes one way round the hue wheel and covers most of it")
    func oneWayRound() {
        let hues = UsageSpectrum(canvas: "#1c1c1e").stops.map { Lab($0.rgb).hue }
        var unwrapped = [hues[0]]
        for hue in hues.dropFirst() {
            var next = hue
            while next - unwrapped.last! > 180 { next -= 360 }
            while next - unwrapped.last! < -180 { next += 360 }
            unwrapped.append(next)
        }
        for (before, after) in zip(unwrapped, unwrapped.dropFirst()) {
            #expect(after <= before + 0.5, "hue turned back from \(before) to \(after)")
        }
        let travel = unwrapped.first! - unwrapped.last!
        #expect(travel >= 270, "travel \(travel)")
    }

    @Test("Neighbouring samples are close enough that a linear gradient never leaves the curve")
    func granular() {
        for ground in ["#1c1c1e", "#ffffff"] {
            let labs = UsageSpectrum(canvas: ground).stops.map { Lab($0.rgb) }
            let widest = zip(labs, labs.dropFirst()).map { $0.distance(to: $1) }.max()!
            #expect(widest <= 0.06, "widest step \(widest) on \(ground)")
        }
    }

    @Test("A span's stops begin and land on the exact colours of its ends")
    func spanEnds() {
        let spectrum = UsageSpectrum(canvas: "#1c1c1e")
        let span = spectrum.stops(from: 0.37, to: 0.81)
        #expect(span.first!.position == 0)
        #expect(span.last!.position == 1)
        #expect(span.first!.rgb.distance(to: spectrum.color(at: 0.37)) < 0.000_1)
        #expect(span.last!.rgb.distance(to: spectrum.color(at: 0.81)) < 0.000_1)
        #expect(zip(span, span.dropFirst()).allSatisfy { $0.position < $1.position })
        #expect(span.count > 10)
        #expect(spectrum.stops(from: 0.5, to: 0.5).count == 2)
    }

    @Test("A closed loop has no seam: it ends on its first colour and every step is small")
    func loopHasNoSeam() {
        for ground in ["#1c1c1e", "#ffffff"] {
            let loop = UsageSpectrum(canvas: ground).loop()
            #expect(loop.first!.position == 0)
            #expect(loop.last!.position == 1)
            #expect(loop.first!.rgb == loop.last!.rgb)
            #expect(zip(loop, loop.dropFirst()).allSatisfy { $0.position < $1.position })
            let labs = loop.map { Lab($0.rgb) }
            let widest = zip(labs, labs.dropFirst()).map { $0.distance(to: $1) }.max()!
            #expect(widest <= 0.06, "widest step \(widest) on \(ground)")
        }
    }

    @Test("Pressure floors land on yellow and on red")
    func floorsMatchWords() {
        let spectrum = UsageSpectrum(canvas: "#1c1c1e")
        let tight = spectrum.color(at: QuotaSurface.Pressure.tightFloor)
        let nearlyOut = spectrum.color(at: QuotaSurface.Pressure.nearlyOutFloor)
        #expect(tight.red > 0.85 && tight.green > 0.8 && tight.blue < 0.3)
        #expect(nearlyOut.red > 0.9 && nearlyOut.green < 0.35)
    }

    @Test("Out-of-range and non-finite fractions are pinned to the bar")
    func clamps() {
        let spectrum = UsageSpectrum(canvas: "#1c1c1e")
        #expect(spectrum.color(at: -3) == spectrum.stops.first!.rgb)
        #expect(spectrum.color(at: 9) == spectrum.stops.last!.rgb)
        #expect(spectrum.color(at: .nan) == spectrum.stops.first!.rgb)
    }

    @Test("A bar's state follows its level and is raised by its pace")
    func states() {
        #expect(UsageBarStyle(fill: 0.1, tone: .quiet).state == .calm)
        #expect(UsageBarStyle(fill: 0.45, tone: .quiet).state == .building)
        #expect(UsageBarStyle(fill: 0.7, tone: .quiet).state == .tight)
        #expect(UsageBarStyle(fill: 0.9, tone: .quiet).state == .critical)
        #expect(UsageBarStyle(fill: 1, tone: .danger).state == .wall)
        #expect(UsageBarStyle(fill: 0.2, tone: .quiet, tailTone: .attention).state == .tight)
        #expect(UsageBarStyle(fill: 0.4, tone: .attention, tailTone: .danger).state == .critical)
        #expect(UsageBarStyle(fill: 0.9, tone: .quiet, tailTone: .attention).state == .critical)
    }

    @Test("Each state glows harder than the one before, and only the wall breathes")
    func stylesEscalate() {
        let fills: [Double] = [0.1, 0.45, 0.7, 0.9, 1]
        let styles = fills.map { UsageBarStyle(fill: $0, tone: .quiet) }
        #expect(styles.map(\.state) == UsageBarStyle.State.allCases)
        for (before, after) in zip(styles, styles.dropFirst()) {
            #expect(after.glow > before.glow)
            #expect(after.trackTint >= before.trackTint)
        }
        #expect(styles.filter(\.breathes).map(\.state) == [.wall])
        #expect(styles[0].glow(isDark: false) < styles[0].glow(isDark: true))
        #expect(
            UsageBarStyle(fill: 0.2, tone: .quiet, tailTone: .danger).tailAlpha
                > UsageBarStyle(fill: 0.2, tone: .quiet, tailTone: .attention).tailAlpha)
    }

    @Test("A calm walk keeps every sample on its floor and cuts its chroma well below the walk")
    func calmWalkStaysReadable() throws {
        for ground in Self.everyGround {
            let calm = UsageSpectrum(canvas: ground, calm: true)
            let loud = UsageSpectrum(canvas: ground)
            let floor = calm.isDark ? Contrast.secondary : UsageSpectrum.lightFloor
            for stop in calm.stops {
                let ratio = try #require(Contrast.ratio(stop.hex, on: ground))
                #expect(ratio >= floor, "\(stop.hex) at \(stop.position) on \(ground)")
            }
            let calmChroma = calm.stops.map { Lab($0.rgb).chroma }.reduce(0, +)
            let loudChroma = loud.stops.map { Lab($0.rgb).chroma }.reduce(0, +)
            #expect(
                calmChroma < loudChroma * 0.5,
                "calm \(calmChroma) against \(loudChroma) on \(ground)")
        }
    }

    @Test("A calm walk keeps its hue order, and its halo is turned down")
    func calmWalkKeepsItsHue() {
        let calm = UsageSpectrum(canvas: "#1c1c1e", calm: true)
        let loud = UsageSpectrum(canvas: "#1c1c1e")
        #expect(calm.calm && !loud.calm)
        #expect(calm.haloScale == UsageSpectrum.calmHalo && loud.haloScale == 1)
        for (quiet, bright) in zip(calm.stops, loud.stops) {
            let muted = Lab(quiet.rgb)
            guard muted.chroma > 0.03 else { continue }
            let hueGap = abs(muted.hue - Lab(bright.rgb).hue).truncatingRemainder(dividingBy: 360)
            #expect(min(hueGap, 360 - hueGap) < 6, "hue moved at \(quiet.position)")
        }
    }
}
