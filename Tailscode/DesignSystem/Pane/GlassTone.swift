import UIKit

/// What the system's regular glass makes of the colour behind it.
///
/// Live glass blurs what lies under it again for every frame it is on screen, whether or not
/// anything there moved, and a page of cards is a page of those blurs. Behind a conversation nothing
/// moves, so the answer can be worked out once and shown as a picture. These are the curves the
/// material itself follows, measured on a device of each kind over some seventy colours: a colour's
/// lightness goes through a gentle bend and its difference from grey is kept or stretched. They land
/// within a level of the real thing out of 255. A simulator's glass is not the device's: its light
/// panes have less colour in them and its dark ones a brighter edge, so nothing here is read off one.
struct GlassTone: Hashable, Sendable {
    let lift: Float
    let slope: Float
    let bend: Float
    let chroma: Float
    /// How the material spreads what is behind it: a share of a tight blur over a wide one, in
    /// points.
    let tightShare: Float
    let tightRadius: Float
    let wideRadius: Float

    /// Liquid Glass since iOS 26, the ultra-thin material before it.
    static func regular(dark: Bool) -> GlassTone {
        if #available(iOS 26.0, *) { return dark ? liquidDark : liquidLight }
        return dark ? materialDark : materialLight
    }

    private static let liquidDark = GlassTone(
        lift: 31.85, slope: 0.92566, bend: -0.00123, chroma: 1.203, tightShare: 0.3, tightRadius: 4,
        wideRadius: 19.5)
    private static let liquidLight = GlassTone(
        lift: 95.4, slope: 0.75019, bend: -0.00052, chroma: 1.168, tightShare: 0.3, tightRadius: 4,
        wideRadius: 19.5)
    private static let materialDark = GlassTone(
        lift: 30.55, slope: 0.51884, bend: 0, chroma: 0.552, tightShare: 0, tightRadius: 4,
        wideRadius: 24)
    private static let materialLight = GlassTone(
        lift: 100.45, slope: 0.56735, bend: 0, chroma: 0.547, tightShare: 0, tightRadius: 4,
        wideRadius: 24)

    /// A channel's level once the glass is over it, given the lightness of the colour it belongs to:
    /// out of 255, which a red or a yellow can go a little past, since the screens this is shown on do.
    func level(_ channel: Float, lightness: Float) -> Float {
        lift + slope * lightness + bend * lightness * lightness + chroma * (channel - lightness)
    }

    static func lightness(red: Float, green: Float, blue: Float) -> Float {
        0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    /// The one colour glass is over a ground of one colour.
    func color(over ground: UIColor) -> UIColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        ground.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let levels = [red, green, blue].map { Float($0) * 255 }
        let lightness = Self.lightness(red: levels[0], green: levels[1], blue: levels[2])
        let toned = levels.map { CGFloat(level($0, lightness: lightness)) / 255 }
        return UIColor(red: toned[0], green: toned[1], blue: toned[2], alpha: 1)
    }
}

/// What the edges of a pane of Liquid Glass do to it, measured on an iPad half a point at a time: a
/// bright line along its top and its foot, and a soft shade that lies along its sides and, some way
/// down, under its top.
struct GlassRim: Hashable, Sendable {
    /// How many levels out of 255 the light's own colour lies above the pane's. The light lifts every
    /// channel alike, so a pane over a coloured ground keeps its colour in it.
    let reach: CGFloat
    /// The share of that light every half point in from the top and from the foot.
    let light: [CGFloat]

    /// The ultra-thin material has no edge of its own, so before iOS 26 there is none.
    static func regular(dark: Bool) -> GlassRim? {
        #if DEBUG
            if CardPaneView.wearsLiveGlass { return nil }
        #endif
        if #available(iOS 26.0, *) { return dark ? liquidDark : liquidLight }
        return nil
    }

    private static let liquidDark = GlassRim(
        reach: 104, light: [0.5, 0.29, 0.096, 0.067, 0.048, 0.038, 0.029, 0.019, 0.019, 0.01, 0.01])
    private static let liquidLight = GlassRim(
        reach: 16, light: [1, 0.75, 0.22, 0.155, 0.095, 0.09, 0.07, 0.03, 0.01])

    /// The share of black every half point in from a side.
    static let shade: [CGFloat] = [
        0.016, 0.017, 0.018, 0.018, 0.018, 0.018, 0.017, 0.016, 0.016, 0.014, 0.014, 0.012, 0.012,
        0.011, 0.009, 0.008, 0.008, 0.006, 0.005, 0.005, 0.004, 0.004, 0.003, 0.002, 0.001,
    ]
    /// The same shade lies this far down from the top, and comes up to it in these steps.
    static let shadeDrop: CGFloat = 8
    static let shadeRise: [CGFloat] = [
        0, 0, 0, 0.002, 0.002, 0.004, 0.006, 0.006, 0.008, 0.01, 0.01, 0.011, 0.012, 0.013, 0.014, 0.015,
    ]

    /// How much of the light is left from the middle of an edge out to its corners, a tenth of the
    /// way at a time. A pane no taller than a line or two is lit evenly.
    static let falloff: [CGFloat] = [1, 0.98, 0.95, 0.9, 0.84, 0.79, 0.745, 0.7, 0.675, 0.66, 0.65]
    static let tallestEven: CGFloat = 66

    /// The colour the light comes to over a pane of one colour.
    func glint(over pane: UIColor) -> UIColor {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        pane.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let lit = [red, green, blue].map { min(1, $0 + reach / 255) }
        return UIColor(red: lit[0], green: lit[1], blue: lit[2], alpha: 1)
    }

    /// The share laid over a line `distance` points in from the edge, read between the half points
    /// either side of it so a display with three pixels to a point draws the same edge.
    static func share(of stops: [CGFloat], at distance: CGFloat) -> CGFloat {
        guard !stops.isEmpty else { return 0 }
        let place = max(0, distance * 2 - 0.5)
        let index = Int(place)
        guard index < stops.count else { return 0 }
        let next = index + 1 < stops.count ? stops[index + 1] : 0
        return stops[index] + (next - stops[index]) * (place - CGFloat(index))
    }

    static func reach(of stops: [CGFloat]) -> CGFloat { CGFloat(stops.count) / 2 }
}
