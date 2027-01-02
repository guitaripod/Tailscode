import TailscodeCore
import UIKit

/// How the keyboard of the iOS this runs on is built and painted, measured off it, so a row that stands
/// on it is cut from the same cloth. Since iOS 26 the keyboard is a sheet of glass with round upper
/// corners that lets what is behind it shine through, so the row paints a panel of the same grey that
/// runs down round those corners, and its light in the colours the glass gives the light behind the
/// keyboard. Before it the keyboard is a flat slab, which the system draws under the row by itself. That
/// one lets nothing through, and the glass turns into the same grey for a person who asked for less
/// transparency or more contrast, so there the light has gone out where the row ends and no letter is read
/// over it.
@MainActor
struct KeyboardFinish {
    let build: PowerDeckLayout.Build
    /// Whether the keyboard is the sheet of glass it has been since iOS 26.
    let isGlass: Bool
    /// Whether light behind the keyboard shines through it.
    let isClear: Bool
    /// Whether a line runs round the glass in place of the light on its edge, for a person who has the system
    /// show borders. A keyboard nothing shines through has none.
    let isLined: Bool
    /// One pixel of the screen it is drawn on.
    private let pixel: Double
    /// The size a key's word is set at where it fits.
    private let word: CGFloat

    /// The keyboard of this device, `width` across.
    static func of(_ traits: UITraitCollection, across width: CGFloat = 0) -> KeyboardFinish {
        let isPad = traits.userInterfaceIdiom == .pad
        let build =
            isGlassHere
            ? PowerDeckLayout.Build(
                height: 48, key: 37, top: 20.0 / 3, margin: isPad ? 6 : 20.0 / 3, gap: isPad ? 9 : 19.0 / 3, corner: 27,
                keyCorner: isPad ? 9 : 8.5)
            : PowerDeckLayout.Build(
                height: 45, key: 36, top: 6, margin: isPad ? 7 : width < 400 ? 3 : 4, gap: isPad ? 10 : 6, corner: 0, keyCorner: 5)
        let isClear = isGlassHere && !UIAccessibility.isReduceTransparencyEnabled && traits.accessibilityContrast != .high
        return KeyboardFinish(
            build: build, isGlass: isGlassHere, isClear: isClear, isLined: isClear && UIAccessibility.buttonShapesEnabled,
            pixel: 1 / Double(max(1, traits.displayScale)), word: isPad ? 16 : 14.5)
    }

    /// Whether this system's keyboard is glass. `TAILSCODE_KEYBOARD=flat` (DEBUG) dresses the row for the one
    /// before it, which a copy built with `UIDesignRequiresCompatibility` is given by iOS 26.
    static let isGlassHere: Bool = {
        #if DEBUG
            if ProcessInfo.processInfo.environment["TAILSCODE_KEYBOARD"] == "flat" { return false }
        #endif
        if #available(iOS 26, *) { return true }
        return false
    }()

    /// What the system's glass makes of what is behind it: the panel that comes out as grey as it does over
    /// an empty screen and lets through as much, what black is seen as through it, how much of a light passes
    /// and how many times deeper its colour comes out.
    private struct Glass {
        let panel: UIColor
        let black: FaceRGB
        let passes: Double
        let deepens: Double
        let edge: Edge
    }

    /// The edge of the glass: the light caught on it, for each third of a point from the rim inward, and the
    /// hair of shadow just outside it, both as strong as they are so many points down the corner.
    struct Edge {
        typealias Fall = [(down: Double, share: Double)]
        let light: [Double]
        let falls: Fall
        var shade: Fall
        /// What is drawn just outside it, for each third of a point from the rim away, and whether in white.
        var outside = [1, 0.54]
        var isLit = false
        /// How wide a band each share of it is drawn in.
        var band = 1.0 / 3

        static let none = Edge(light: [], falls: [], shade: [])

        /// The same edge where it bends out at a `foot` onto the keyboard's own, as faint there as that one is
        /// along its top.
        func landing(at foot: Double) -> Edge {
            guard !isLit, let top = shade.first(where: { $0.down >= 1 }), let deep = shade.last(where: { $0.down <= foot - 20 }) else { return self }
            var edge = self
            edge.shade = shade.filter { $0.down <= deep.down } + [(foot - 14, deep.share), (foot, top.share)]
            return edge
        }

        /// The line the system runs round the glass for a person who has it show borders, `long` points down
        /// from its top and as strong all the way: a bright `pixel` outside the glass and a fainter one inside.
        static func line(_ long: Double, pixel: Double) -> Edge {
            let whole: Fall = [(0, 1), (long, 1), (long, 0)]
            return Edge(light: [0.4], falls: whole, shade: whole, outside: [0.9], isLit: true, band: pixel)
        }
    }

    /// The glass of the system this runs on. iOS 27 made it lighter in the dark and thicker everywhere, and
    /// gave its edge a shadow.
    private func glass(dark: Bool) -> Glass {
        if #available(iOS 27, *) {
            let falls: Edge.Fall = [(1, 1), (1.8, 0.47), (5.3, 0.3), (9.3, 0.23), (13.3, 0.13), (20, 0)]
            return dark
                ? Glass(
                    panel: UIColor(white: 0.126, alpha: 0.77), black: FaceRGB(0.113, 0.114, 0.117), passes: 0.101, deepens: 2.94,
                    edge: Edge(
                        light: [0.135, 0.103, 0.072], falls: falls,
                        shade: [(0, 0), (0.5, 0.2), (3, 0.31), (8, 0.45), (13, 0.56), (20, 0.69), (26, 0.84)]))
                : Glass(
                    panel: UIColor(red: 0.875, green: 0.882, blue: 0.903, alpha: 0.86), black: FaceRGB(0.765, 0.77, 0.791), passes: 0.126,
                    deepens: 1.6,
                    edge: Edge(
                        light: [0.59, 0.48, 0.33], falls: falls,
                        shade: [(0, 0.13), (1.3, 0.22), (4.3, 0.28), (8.3, 0.32), (13.7, 0.35), (20, 0.39), (26, 0.41)]))
        }
        let falls: Edge.Fall = [(1, 1), (1.8, 0.79), (5.3, 0.62), (9.3, 0.5), (14.7, 0.37), (20, 0.25), (25.3, 0.12), (29.3, 0)]
        return dark
            ? Glass(
                panel: UIColor(white: 0.069, alpha: 0.62), black: FaceRGB(0.067, 0.068, 0.073), passes: 0.176, deepens: 2.3,
                edge: Edge(light: [0.159, 0.121, 0.078], falls: falls, shade: []))
            : Glass(
                panel: UIColor(red: 0.854, green: 0.867, blue: 0.89, alpha: 0.68), black: FaceRGB(0.635, 0.642, 0.658), passes: 0.261,
                deepens: 1.67, edge: Edge(light: [0.85, 0.63, 0.37], falls: falls, shade: []))
    }

    /// The edge of the keyboard's glass, which one that lets nothing through has none of, `long` points down
    /// from its top where a line runs round it.
    func edge(dark: Bool, long: CGFloat) -> Edge {
        guard isClear else { return .none }
        return isLined ? .line(Double(long), pixel: pixel) : glass(dark: dark).edge
    }

    /// The ground under the keys.
    func panel(dark: Bool) -> UIColor { isClear ? glass(dark: dark).panel : UIColor(cgColor: ground(dark: dark).lit()) }

    /// The ground of a keyboard nothing shines through.
    private func ground(dark: Bool) -> FaceRGB {
        dark ? FaceRGB(0.169, 0.169, 0.169) : FaceRGB(0.82, 0.831, isGlass ? 0.851 : 0.859)
    }

    /// The colour `light` has once it has come through the keyboard's glass, which the row paints its own
    /// light in so the two run on from one into the other. A keyboard nothing shines through has it lie on
    /// the ground as softly, so a word on a key over it is as easy to read.
    func seen(_ light: FaceRGB, dark: Bool) -> FaceRGB {
        guard isClear else { return ground(dark: dark).mixed(with: light, 0.3) }
        let glass = glass(dark: dark), grey = 0.2126 * light.red + 0.7152 * light.green + 0.0722 * light.blue
        func through(_ part: Double, _ black: Double) -> Double {
            min(1, max(0, black + glass.passes * (grey + glass.deepens * (part - grey))))
        }
        return FaceRGB(through(light.red, glass.black.red), through(light.green, glass.black.green), through(light.blue, glass.black.blue))
    }

    /// How much more of a light burns away from its middle to come through this keyboard's glass as it
    /// does through the clearest.
    var gain: Double {
        guard isClear, #available(iOS 27, *) else { return 1 }
        return 1.7
    }

    /// The keyboard's outline, whose corners bend as all of the system's do rather than along a circle.
    static func outline(_ box: CGRect, round: CGFloat) -> CGPath { UIBezierPath(roundedRect: box, cornerRadius: round).cgPath }

    /// The same outline of a row whose `foot` stands on a keyboard that runs on past an end of it by `spill`: it
    /// bends out there onto the keyboard's edge, and goes on along it. `inset` is how far inside the row's own
    /// outline this one runs, as `box` and `round` already have it.
    static func outline(_ box: CGRect, round: CGFloat, foot: CGFloat, spill: UIEdgeInsets, inset: CGFloat = 0) -> CGPath {
        var whole = outline(box, round: round)
        for (bend, side) in [(spill.left, -1.0), (spill.right, 1.0)] where bend > 0 {
            let end = (side < 0 ? box.minX : box.maxX) + side * inset, far = 4 * bend
            func across(from near: CGFloat, to past: CGFloat, _ top: CGFloat, _ low: CGFloat) -> CGRect {
                let (one, other) = (end + side * near, end + side * past)
                return CGRect(x: min(one, other), y: top, width: abs(other - one), height: low - top)
            }
            let hollow = across(from: bend, to: bend, foot - bend, foot - bend).insetBy(dx: -bend - inset, dy: -bend - inset)
            let step = CGPath(rect: across(from: -bend, to: far, foot - bend, box.maxY), transform: nil)
                .subtracting(CGPath(ellipseIn: hollow, transform: nil))
                .subtracting(CGPath(rect: across(from: bend, to: far + 1, foot - bend - 1, foot + inset), transform: nil))
            whole = whole.union(step)
        }
        return whole
    }

    /// A key, and the one in force where no power lights it.
    func cap(dark: Bool, chosen: Bool) -> UIColor {
        switch (dark, chosen) {
        case (true, false): return UIColor(white: 1, alpha: isClear ? 0.161 : 0.3)
        case (true, true): return UIColor(white: 1, alpha: isClear ? 0.3 : 0.46)
        case (false, false): return .white
        case (false, true):
            return isClear ? UIColor(red: 0.79, green: 0.8, blue: 0.83, alpha: 1) : UIColor(red: 0.675, green: 0.694, blue: 0.725, alpha: 1)
        }
    }

    /// What every key's word is set in, so the longest of `words` has the room beside it on a key `width`
    /// across that the system leaves beside its own, and set narrower where it would be too small to read.
    func word(for words: [String], on width: CGFloat) -> UIFont {
        let room = width - 2 * 6.5
        func set(_ size: CGFloat, _ shape: UIFont.Width) -> UIFont { .systemFont(ofSize: size, weight: .regular, width: shape) }
        func fits(_ shape: UIFont.Width) -> CGFloat {
            let widest = words.map { ($0 as NSString).size(withAttributes: [.font: set(word, shape)]).width }.max() ?? 1
            return (word * min(1, room / max(1, widest)) * 4).rounded(.down) / 4
        }
        let plain = fits(.standard)
        return plain >= 11.5 ? set(plain, .standard) : set(fits(.condensed), .condensed)
    }

    /// How dark the hair of shadow is that a key of the flat keyboard stands on, or nil on glass.
    func shade(dark: Bool) -> UIColor? { isGlass ? nil : UIColor(white: 0, alpha: dark ? 0.42 : 0.35) }

    /// The hair of shadow a key cut to `path` stands on: only what shows under it, since a key lets the
    /// ground through.
    static func shade(under path: CGPath) -> CGPath {
        var fall = CGAffineTransform(translationX: 0, y: 1)
        return path.copy(using: &fall)?.subtracting(path) ?? path
    }

    static func ink(dark: Bool) -> UIColor { dark ? .white : .black }
}
