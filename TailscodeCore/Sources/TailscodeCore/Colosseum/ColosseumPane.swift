import Foundation

/// What a small window onto the world is like that the world comes out of and goes home into: how round its
/// corners are and the line round it, in points.
public struct ColosseumPort: Sendable, Equatable {
    public var corner: Double
    public var line: Double
    /// Red, green, blue and how much of it there is.
    public var tint: SIMD4<Float>

    public init(corner: Double, line: Double = 0, tint: SIMD4<Float> = SIMD4()) {
        self.corner = corner
        self.line = line
        self.tint = tint
    }
}

/// When the light of the lamps is worked out anew in a small window: never in a frame that has the faces to draw,
/// unless frames come so seldom that all of them have. Everywhere else it is in every frame.
struct ColosseumShining {
    private static let kept = 0.06
    private var last = -9.0

    mutating func take(at time: Double, isBusy: Bool, isNew: Bool, isGlimpse: Bool) -> Bool {
        guard !isGlimpse || isNew || !isBusy || time < last || time - last >= Self.kept else { return false }
        last = time
        return true
    }
}

/// What such a window showed last, four bytes a pixel, red first and no gaps.
public struct ColosseumStill: Sendable {
    public var width: Int
    public var height: Int
    public var pixels: ColosseumBytes

    public init?(width: Int, height: Int, pixels: ColosseumBytes) {
        guard width > 0, height > 0, pixels.count >= width * height * 4 else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// How many rows its light takes, which lie under it in its texture.
    static let glowRows = 10
    /// How much of the height of its texture is the picture itself, where that has `height` rows.
    static func share(of height: Int) -> Double { Double(height) / Double(height + glowRows) }

    private static let across = 12, down = 4

    /// Its colours without its shapes, as a pane of frosted glass would have them: `glowRows` rows as wide as it is, smooth in
    /// both directions, so a single look at them is enough for what a pane shows round the picture.
    func glow() -> ColosseumBytes {
        let spots = spots(), rows = Self.glowRows
        var out = Data(count: width * rows * 4)
        let columns = (0..<width).map { Self.reach(Double($0) / Double(max(1, width - 1)) * Double(Self.across - 1), of: Self.across) }
        out.withUnsafeMutableBytes { bytes in
            let to = bytes.bindMemory(to: UInt8.self)
            for row in 0..<rows {
                let up = Self.reach(Double(row) / Double(rows - 1) * Double(Self.down - 1), of: Self.down)
                let line = (0..<Self.across).map { x in up.reduce(SIMD3<Float>()) { $0 + spots[$1.at * Self.across + x] * $1.share } }
                for x in 0..<width {
                    let color = columns[x].reduce(SIMD3<Float>()) { $0 + line[$1.at] * $1.share }, at = (row * width + x) * 4
                    for part in 0..<3 { to[at + part] = UInt8(max(0, min(255, color[part]))) }
                    to[at + 3] = 255
                }
            }
        }
        return ColosseumBytes(out)
    }

    /// The mean colour of each field of a coarse grid over it.
    private func spots() -> [SIMD3<Float>] {
        let from = pixels.base.assumingMemoryBound(to: UInt8.self)
        return (0..<Self.across * Self.down).map { spot in
            let x = spot % Self.across, y = spot / Self.across
            let wide = x * width / Self.across..<max(x * width / Self.across + 1, (x + 1) * width / Self.across)
            let tall = y * height / Self.down..<max(y * height / Self.down + 1, (y + 1) * height / Self.down)
            var sum = SIMD3<Float>(), count: Float = 0
            for row in stride(from: tall.lowerBound, to: min(height, tall.upperBound), by: 2) {
                for column in stride(from: wide.lowerBound, to: min(width, wide.upperBound), by: 2) {
                    let at = (row * width + column) * 4
                    sum += SIMD3(Float(from[at]), Float(from[at + 1]), Float(from[at + 2]))
                    count += 1
                }
            }
            return sum / max(1, count)
        }
    }

    /// The four fields of `count` that make the colour at `place`, by a curve without a corner in it.
    private static func reach(_ place: Double, of count: Int) -> [(at: Int, share: Float)] {
        let first = Int(place.rounded(.down)), t = Float(place - place.rounded(.down)), u = 1 - t
        let shares = [u * u * u, 3 * t * t * t - 6 * t * t + 4, 3 * u * u * u - 6 * u * u + 4, t * t * t].map { $0 / 6 }
        return shares.enumerated().map { (max(0, min(count - 1, first - 1 + $0.offset)), $0.element) }
    }
}

/// The world as a pane that is exactly the window it came out of at one end of its way and the whole screen at
/// the other. All of it is in points.
public struct ColosseumPane: Sendable, Equatable {
    public var center: ColosseumPoint
    public var width: Double
    public var height: Double
    public var corner: Double
    /// How far open it is, `0...1`.
    public var openness: Double
    /// How thick its edge is as glass, which bends what is seen through it.
    public var bevel: Double
    /// How much of what the window showed is still to be seen in it.
    public var still: Double
    /// How much of the window's own line is still round it.
    public var line: Double
    public var shadow: Double
    public var alpha: Double
    /// How far what is behind it is darkened.
    public var dusk: Double

    /// How round it is in mid-air, before the screen's own corners take over.
    private static let round = 44.0

    /// The pane `openness` of the way from `start` to all of `screen`, carried `aside`. It lands with some speed left,
    /// which presses it a little smaller than the window for a moment.
    init(from start: ColosseumRect, of window: ColosseumPort, to screen: ColosseumScreen, openness: Double, aside: ColosseumPoint) {
        let k = max(0, openness), loose = 1 - ColosseumMath.smooth((k - 0.66) / 0.34), near = ColosseumMath.smooth(k / 0.22)
        self.openness = k
        center = ColosseumPoint.mix(start.center, ColosseumPoint(x: screen.width / 2, y: screen.height / 2), k)
        center.x += aside.x * loose * near
        center.y += aside.y * loose * near
        width = ColosseumMath.mix(start.width, screen.width, k) * (1 + min(0, openness))
        height = ColosseumMath.mix(start.height, screen.height, k) * (1 + min(0, openness) * 2)
        let rounded = ColosseumMath.mix(window.corner, max(window.corner, Self.round), ColosseumMath.smooth(k / 0.35))
        corner = min(min(width, height) / 2, rounded * ColosseumMath.smooth((1 - k) / 0.06))
        bevel = ColosseumMath.smooth(k / 0.12) * (1 - ColosseumMath.smooth((k - 0.62) / 0.36))
        still = 1 - ColosseumMath.smooth((k - 0.05) / 0.37)
        line = 1 - ColosseumMath.smooth(k / 0.5)
        shadow = ColosseumMath.smooth(k / 0.12) * (1 - ColosseumMath.smooth((k - 0.86) / 0.14))
        alpha = 1
        dusk = 0.52 * ColosseumMath.smooth(k / 0.6)
    }

    /// Which part of the world is seen in it: the spot in its middle and how large the world is drawn there. The
    /// whole width or height always fits, and never more than there is, with `fight` in the middle as long as
    /// little of it is seen.
    func view(of screen: ColosseumScreen, fight: ColosseumPoint) -> (middle: ColosseumPoint, scale: Double) {
        let scale = max(width / screen.width, height / screen.height)
        let across = min(screen.width, width / scale) / 2, down = min(screen.height, height / scale) / 2
        let aim = ColosseumPoint.mix(fight, ColosseumPoint(x: screen.width / 2, y: screen.height / 2), ColosseumMath.smooth(openness))
        return (
            ColosseumPoint(x: ColosseumMath.clamp(aim.x, across, screen.width - across), y: ColosseumMath.clamp(aim.y, down, screen.height - down)), scale
        )
    }
}

extension ColosseumFrame {
    /// How far round a pane its shadow reaches, in points.
    private static let shade = 64.0

    /// Shows the world, which is in `.world` by now, in a pane over what the client has behind it: `mist` of it still
    /// hidden, and `still` how large the picture is that the window left behind. Where there is one the world melts into
    /// its light as the pane closes, so what the window shows is never seen over the same thing drawn larger.
    mutating func show(_ pane: ColosseumPane, of window: ColosseumPort, on screen: ColosseumScreen, fight: ColosseumPoint, mist: Double, still: (width: Int, height: Int)?) {
        let scale = Float(screen.scale), wide = Float(width), tall = Float(height), view = pane.view(of: screen, fight: fight)
        uniforms.iris = SIMD4(Float(pane.alpha), Float(window.line) * scale, window.tint.w * Float(pane.line), Float(pane.openness))
        let first = batches.count
        let dusk = ColosseumQuad(rect: SIMD4(wide / 2, tall / 2, wide, tall), m: SIMD4(), color: SIMD4(0, 0, 0, Float(pane.dusk)), a: SIMD4(), b: SIMD4())
        ColosseumCanvas.batch([dusk], program: .veil, blend: .replace, into: &self)
        let strip = still.map { Float(pane.width) * scale * Float($0.height) / Float(max(1, $0.width)) / 2 } ?? 1
        let hidden = still == nil ? mist : max(mist, pane.still)
        let quad = ColosseumQuad(
            rect: SIMD4(Float(pane.center.x), Float(pane.center.y), Float(pane.width + Self.shade * 2), Float(pane.height + Self.shade * 2)) * scale,
            m: SIMD4(0, strip, Float(pane.shadow), Float(hidden)), color: SIMD4(window.tint.x, window.tint.y, window.tint.z, Float(still.map { ColosseumStill.share(of: $0.height) } ?? 1)),
            a: SIMD4(Float(pane.width) * scale / 2, Float(pane.height) * scale / 2, Float(pane.corner) * scale, Float(pane.bevel)),
            b: SIMD4(Float(view.middle.x) * scale, Float(view.middle.y) * scale, Float(view.scale), still == nil ? 0 : Float(hidden)))
        ColosseumCanvas.batch([quad], program: .pane, blend: .over, textures: (.world, .glance, .grit), into: &self)
        passes.append(ColosseumPass(.frame, clears: true, first: first, count: batches.count - first))
    }

    /// Has the picture a window left behind laid in its texture.
    mutating func lay(_ still: ColosseumStill) {
        let tall = still.height + ColosseumStill.glowRows
        pictures.append(
            ColosseumPicture(texture: .glance, width: still.width, height: tall, row: 0, rows: still.height, pixels: still.pixels, ends: false))
        pictures.append(
            ColosseumPicture(
                texture: .glance, width: still.width, height: tall, row: still.height, rows: ColosseumStill.glowRows, pixels: still.glow(), ends: true))
    }
}
