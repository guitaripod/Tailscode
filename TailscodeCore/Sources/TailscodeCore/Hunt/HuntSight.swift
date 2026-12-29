import Foundation

/// The ground the hunt has: how deep it is, how wide it is at any depth, and whether everybody has to stay in one line
/// so that each can be told from the next in a window no taller than a button.
struct HuntField: Sendable, Equatable {
    /// Whether it is one line, in which nobody passes anybody.
    var isLine = false
    /// The nearest to whoever looks that anybody stands, and the furthest.
    var front: Float = 3
    var back: Float = -3
    /// How far away the eye is, and how much of the ground it sees to either side for every unit of that.
    var eye: Float = 9
    var spread: Float = 0.4

    /// The size of an agent and the tiger's height and length, in units.
    static let agent: Float = 1
    static let tiger: Float = 1.28
    static let long: Float = 2.1

    /// How far to either side of the middle one that is `half` as wide can stand at a depth and be seen whole.
    func reach(at z: Float, half: Float) -> Float { max(0.2, (eye - z) * spread - half) }

    func holds(_ place: RaidPlace, half: Float) -> RaidPlace {
        let z = ColosseumFloat.clamp(place.z, back, front), reach = reach(at: z, half: half)
        return RaidPlace(ColosseumFloat.clamp(place.x, -reach, reach), 0, z)
    }

    /// Whether this is another screen's ground, which nobody can run over from.
    func isElsewhere(than other: HuntField) -> Bool { isLine != other.isLine || abs(spread - other.spread) > 0.12 || abs(eye - other.eye) > 1.5 }
}

/// One painting of the steppe, for screens of about its shape.
struct HuntLand: Sendable, Equatable {
    /// The file it is in, beside the tiger's films.
    let name: String
    /// How large it was painted.
    let width: Int
    let height: Int
    /// Where on it the horizon meets the middle of what is seen, as shares of it.
    let heart: SIMD2<Float>
    /// Where the middle of its moon is, and how many of its widths the moon is from there to its edge.
    let moon: SIMD2<Float>
    let round: Float

    /// How much wider than tall it is.
    var shape: Float { Float(width) / Float(height) }

    static let wide = HuntLand(name: "steppe/wide.jpg", width: 2976, height: 2016, heart: SIMD2(0.5, 0.631), moon: SIMD2(0.5247, 0.4702), round: 0.0856)
    static let tall = HuntLand(name: "steppe/tall.jpg", width: 2016, height: 2976, heart: SIMD2(0.5, 0.500), moon: SIMD2(0.500, 0.3214), round: 0.1375)
}

/// How the hunt is looked at on one screen: a camera low over the steppe, with the sky it is hunted under above and the
/// plates of the agents below.
struct HuntSight: Sendable, Equatable {
    /// How the ground lies on a screen, in points from its top: where it ends in the sky, where whoever is nearest stands,
    /// and how large an agent is there.
    struct Lie: Sendable, Equatable {
        var horizon = 100.0
        var ground = 200.0
        var unit = 60.0
    }

    private(set) var camera = RaidCamera()
    private(set) var field = HuntField()
    private(set) var lie = Lie()
    private var screen = ColosseumScreen(width: 390, height: 844, scale: 1)
    /// How large an agent is where it stands nearest, in points, which is what its face is drawn for.
    var near: Double { lie.unit }
    private(set) var land = HuntLand.wide
    /// The painting as it lies on the screen with the camera at rest: how many of its own widths and heights a pixel is
    /// over the horizon, and how many of its heights one is under it, where it is stretched down to the foot.
    private(set) var grain = SIMD2<Float>(0.001, 0.001)
    private(set) var sinks: Float = 0.001
    /// Where the moon is in pixels, and how large.
    private(set) var moon = SIMD3<Float>(0, 0, 1)
    /// Whether it is seen through a window no taller than a button.
    private(set) var isStrip = false

    static func make(_ layout: ColosseumLayout, agents: Int) -> HuntSight {
        let screen = layout.screen
        var sight = HuntSight()
        sight.screen = screen
        sight.isStrip = screen.isStrip
        let wide = sight.across.upperBound - sight.across.lowerBound, top = screen.isGlimpse ? screen.insets.top : layout.header.maxY
        let foot = foot(of: layout, under: top), tall = max(24, foot - top), isWide = wide > tall * 1.12
        if sight.isStrip {
            sight.lie = Lie(horizon: top + tall * 0.34, ground: foot - tall * 0.07, unit: min(tall * 0.60, wide / (Double(max(1, agents)) * 1.2 + 3.3)))
            sight.field = HuntField(isLine: true, front: 0, back: -1.5, eye: 11)
        } else {
            let unit = max(20, min(tall * 0.23, wide * 0.19, wide / (Double(agents) * 0.8 + 2.5)))
            sight.lie = Lie(horizon: top + tall * (isWide ? 0.42 : 0.44), ground: foot - unit * 0.12, unit: unit)
            sight.field = HuntField(isLine: false, front: 0, back: isWide ? -4.6 : -5.6, eye: 6)
        }
        sight.land = !sight.isStrip && screen.width < screen.height * 1.05 ? .tall : .wide
        sight.settle()
        return sight
    }

    /// What of the screen's width nothing covers.
    private var across: ClosedRange<Double> { screen.insets.left...max(screen.insets.left + 40, screen.width - screen.insets.right) }

    /// Where the ground anybody stands on ends: over the plates, and over a card that asks for something as long as that
    /// leaves the hunt most of its room.
    private static func foot(of layout: ColosseumLayout, under top: Double) -> Double {
        let screen = layout.screen, shore = layout.shore ?? screen.height - screen.insets.bottom
        guard !screen.isGlimpse, !layout.isCamp, let asks = layout.isles.filter({ !$0.isLow }).map(\.cell.y).min(), asks < shore else { return shore }
        return max(asks, top + (shore - top) * 0.6)
    }

    /// This one on its way to `goal`, where a card that comes or goes has the ground end elsewhere.
    func nearing(_ goal: HuntSight, by share: Double) -> HuntSight {
        guard lie != goal.lie, screen == goal.screen else { return goal }
        let isThere = abs(lie.ground - goal.lie.ground) < 0.2 && abs(lie.horizon - goal.lie.horizon) < 0.2 && abs(lie.unit - goal.lie.unit) < 0.05
        guard !isThere else { return goal }
        var sight = goal
        sight.lie = Lie(
            horizon: ColosseumMath.mix(lie.horizon, goal.lie.horizon, share), ground: ColosseumMath.mix(lie.ground, goal.lie.ground, share), unit: ColosseumMath.mix(lie.unit, goal.lie.unit, share))
        sight.settle()
        return sight
    }

    /// Puts the camera where it sees the ground lie as it does.
    private mutating func settle() {
        let scale = Float(screen.scale)
        camera.size = SIMD2(Float(screen.pixelWidth), Float(screen.pixelHeight))
        camera.eye = RaidPlace(0, Float((lie.ground - lie.horizon) / lie.unit), field.eye)
        camera.focal = Float(lie.unit) * field.eye * scale
        camera.center = SIMD2(Float((across.lowerBound + across.upperBound) / 2), Float(lie.horizon)) * scale
        field.spread = Float((across.upperBound - across.lowerBound) / 2) * scale / camera.focal
        fit()
    }

    /// Lays the painting so that it covers the screen, its horizon on the camera's. The ground is stretched down to the
    /// foot, which grass bears and the moon would not, and goes on past the sides as its own reflection when the eye moves.
    /// Through a small window the sky is drawn out upwards, so that it is all mountains and the last light: of the moon
    /// there would be no more than a slice, brighter than anybody in front of it.
    private mutating func fit() {
        let size = camera.size, below = size.y - camera.center.y, above = camera.center.y
        let high = max(above / land.heart.y * 1.03, (size.x + 2 * abs(camera.center.x - size.x / 2)) * 1.03 / land.shape)
        grain = SIMD2(1 / (high * land.shape), (isStrip ? 0.48 : 1) / high)
        sinks = min(1 / high, (1 - land.heart.y) / (below * 1.03))
        let off = (land.moon - land.heart) / grain
        moon = SIMD3(camera.center.x + off.x, camera.center.y + off.y, land.round / grain.x)
    }

    /// The painting with as many pixels as the screen shows of it and few more, in steps so wide that a window being resized
    /// has it read again only now and then.
    var painting: HuntShelf.Wanted {
        func size(_ whole: Int, _ seen: Float) -> Int {
            let step = whole / 16
            return min(whole, (Int(seen) / step + 1) * step)
        }
        return HuntShelf.Wanted(name: land.name, width: size(land.width, 1 / grain.x), height: size(land.height, max(1 / sinks, 1 / (grain.x * land.shape))))
    }

    /// How far to either side of the middle the camera goes, in units.
    static let sways: Float = 0.34

    /// The camera that looks `aside` of the middle, drawn closer by `zoom`.
    func placed(aside: Float, zoom: Float) -> RaidCamera {
        var camera = camera
        camera.eye.x = ColosseumFloat.clamp(aside, -Self.sways, Self.sways)
        let pivot = SIMD2(camera.size.x / 2, camera.center.y + (camera.size.y - camera.center.y) * 0.4)
        camera.center = pivot + (camera.center - pivot) * zoom
        camera.focal *= zoom
        return camera
    }
}
