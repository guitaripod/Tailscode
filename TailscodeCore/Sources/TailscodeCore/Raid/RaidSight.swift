import Foundation

/// How a raid is looked at on one screen: where the plates of the army are, what is left between them and
/// the boss's name for the fight to be seen in, and the camera that fits it there. A tall screen sees it
/// from behind the army, a wide one from beside it.
struct RaidSight: Sendable, Equatable {
    var isWide = false
    /// Whether it is seen through a strip no taller than a button: the army in one line across it, as large as it goes.
    private(set) var isStrip = false
    /// The camera at rest, in pixels.
    var camera = RaidCamera()
    /// The room there is for the fight, and what is written over it, in points.
    var stage = ColosseumRect.zero
    var title = ColosseumRect.zero
    var life = ColosseumRect.zero
    var gauge = ColosseumRect.zero
    var cast = ColosseumRect.zero
    /// The pixels the boss is drawn in: x, y, width, height.
    var frame = (x: 0, y: 0, width: 1, height: 1)
    var field = RaidField()
    /// How far the boss is turned toward whoever looks.
    var turn: Float = 0
    /// How much of the room for the fight a question laid over it takes, `0...1`.
    var taken: Double = 0
    /// How much of an army there is behind the heroes, `0...1`: the more of them, the higher the camera stands and
    /// the more of the floor it sees.
    private(set) var crowd: Float = 0
    /// Pixels a point.
    private var scaled: Float = 1

    static func == (a: RaidSight, b: RaidSight) -> Bool {
        a.isWide == b.isWide && a.isStrip == b.isStrip && a.camera == b.camera && a.stage == b.stage && a.life == b.life && a.frame == b.frame && a.field == b.field && a.taken == b.taken && a.crowd == b.crowd
    }

    private static let far: Float = 13.3

    static func make(_ layout: ColosseumLayout, crowd: Float = 0) -> RaidSight {
        let screen = layout.screen, text = screen.textScale
        var sight = RaidSight()
        sight.crowd = crowd
        let safe = ColosseumRect(
            x: screen.insets.left, y: screen.insets.top, width: max(40, screen.width - screen.insets.left - screen.insets.right),
            height: max(40, screen.height - screen.insets.top - screen.insets.bottom))
        let floor = layout.shore ?? layout.isles.map(\.cell.y).min() ?? safe.maxY
        sight.isWide = safe.width > (floor - safe.y) * 1.12
        guard !screen.isGlimpse else {
            sight.glimpse(layout, in: safe, floor: floor)
            return sight
        }
        let pad = max(14, safe.width * 0.03)
        let center = sight.isWide ? 0.60 : 0.5
        let wide = sight.isWide ? min(620, safe.width * 0.46) : safe.width - pad * 2
        let middle = sight.isWide ? min(safe.x + safe.width * center, safe.maxX - pad - wide / 2) : safe.midX
        let name = (screen.isShort ? 15.0 : (sight.isWide ? 23 : 21)) * text
        let top = layout.header.maxY + (screen.isShort ? 0 : 6)
        sight.title = ColosseumRect(x: middle - wide / 2, y: top, width: wide, height: name * 1.3)
        let bar = screen.isShort ? 7.0 : (sight.isWide ? 11 : 10)
        sight.life = ColosseumRect(x: middle - wide / 2, y: sight.title.maxY + 3, width: wide, height: bar)
        sight.gauge = ColosseumRect(x: middle - wide / 2 + wide * 0.02, y: sight.life.maxY + 4, width: wide * 0.62, height: max(3, bar * 0.42))
        let castWide = min(wide * 0.8, 340)
        sight.cast = ColosseumRect(x: middle - castWide / 2, y: sight.gauge.maxY + 12, width: castWide, height: 18 * text)
        sight.stage = ColosseumRect(x: safe.x, y: sight.gauge.maxY + 4, width: safe.width, height: max(60, floor - sight.gauge.maxY - 10))
        sight.fit(screen, middle: safe.x + safe.width * center, count: layout.isles.count)
        let least = layout.isles.map(\.cell.y).min() ?? floor
        sight.taken = ColosseumMath.clamp((floor - least) / sight.stage.height, 0, 0.6)
        return sight
    }

    /// The view through a small window: all of it is the fight's, and all that is written over it is how much of the
    /// boss is left, along its foot.
    private mutating func glimpse(_ layout: ColosseumLayout, in safe: ColosseumRect, floor: Double) {
        isStrip = layout.screen.isStrip
        let bar = isStrip ? 2.0 : 2.5, aside = isStrip ? max(4, layout.screen.height * 0.5 - layout.screen.insets.left) : max(8, safe.width * 0.10)
        life = ColosseumRect(x: safe.x + aside, y: floor - bar - (isStrip ? 4 : 6), width: safe.width - aside * 2, height: bar)
        title = life
        stage = ColosseumRect(x: safe.x, y: safe.y, width: safe.width, height: max(20, floor - safe.y - (isStrip ? 4 : 0)))
        fit(layout.screen, middle: safe.x + safe.width * (isStrip ? 0.68 : isWide ? 0.60 : 0.5), count: layout.isles.count)
    }

    /// How much of an army `soldiers` are, given how much of one there was: a few more or less move nothing.
    static func crowd(_ soldiers: Int, was: Float) -> Float {
        let steps: [(from: Int, share: Float)] = [(0, 0), (3, 0.4), (10, 0.75), (32, 1)]
        let now = steps.last { soldiers >= $0.from }!, held = steps.last { $0.share <= was }!
        return now.share < was && Double(soldiers) > Double(held.from) * 0.6 ? was : now.share
    }

    private mutating func fit(_ screen: ColosseumScreen, middle: Double, count: Int) {
        let nominal = 4.7, scale = Float(screen.scale)
        scaled = scale
        let more = Double(crowd)
        let most = isWide ? min(stage.height * 0.80, stage.width * 0.52) : min(stage.height * 0.66, stage.width * 0.98)
        let tall = isWide ? min(stage.height * (0.80 - 0.12 * more), stage.width * 0.52) : most
        let unit = tall / nominal
        let lowest = isWide ? stage.y + stage.height * 0.875 : stage.y + tall + stage.height * 0.045
        let feet = isWide ? lowest - stage.height * 0.135 * more : lowest
        let heroes = isWide ? min(stage.maxY - 6, feet + stage.height * (0.13 + 0.13 * more)) : stage.maxY - max(14, stage.height * 0.055)
        let yaw: Float = isWide ? 0.56 : 0
        field.line = isWide ? 4.5 - 1.0 * crowd : 4.8 - 0.9 * crowd
        field.back = isWide ? 5.0 : 5.3
        let near = Double((crowd > 0 ? field.back : field.line) * cos(yaw)), far = Double(Self.far), focal = unit * far
        let high = ColosseumMath.clamp((heroes - feet) / (focal * (1 / (far - near) - 1 / far)), 1.1, 4.6)
        camera.eye = RaidPlace(Self.far * sin(yaw), Float(high), Self.far * cos(yaw))
        camera.yaw = yaw
        camera.focal = Float(focal) * scale
        camera.center = SIMD2(Float(middle) * scale, Float(feet - focal * high / far) * scale)
        camera.size = SIMD2(Float(screen.pixelWidth), Float(screen.pixelHeight))
        let ahead = focal / (far - near)
        if isWide {
            field.half = Float(min(2.9, max(1.6, middle / ahead * 0.62)))
            field.spill = 1.4
            field.gate = -1
            field.sweep = 1.55
            field.aside = -0.9
            if isStrip { stretch(middle / ahead, count: count, yaw: yaw) }
        } else {
            field.half = Float(ColosseumMath.clamp(stage.width / 2 / ahead * 0.88, 1.2, 3.4))
            field.gate = 0
        }
        field.rows = field.half < 2.3 && !isStrip ? 2 : 1
        clear(feet: feet, focal: focal, count: max(6, count))
        turn = isWide ? 0.16 : 0
        let width = screen.pixelWidth, height = screen.pixelHeight
        let left = isWide ? max(0, Int((middle - most * 1.02) * screen.scale)) : 0
        let bottom = min(height, Int((lowest + stage.height * 0.16) * screen.scale))
        frame = (left, 0, max(16, width - left), max(16, bottom))
        paintable()
    }

    /// Has the heroes of a strip stand in one line across it from the boss to its near end, `room` units long, as the
    /// camera sees it.
    private mutating func stretch(_ room: Double, count: Int, yaw: Float) {
        field.gap = Float(ColosseumMath.clamp((room - 3.6) / Double(max(1, count)), 1.6, 3.2))
        field.lead = 2.4
        field.turn = yaw
    }

    /// Sees to it that whoever stands nearest to the camera has the floor under their feet in sight, however the
    /// line bends toward it: first by looking from lower down, then by having the line closer to the boss.
    private mutating func clear(feet: Double, focal: Double, count: Int) {
        let shore = Float(stage.maxY + 2) * scaled
        func stands() -> Bool {
            (0..<count).allSatisfy { camera.sees(field.hero($0, of: count)).y <= shore } && (crowd == 0 || (0..<48).allSatisfy { camera.sees(field.soldier($0, of: 48)).y <= shore })
        }
        func look(from high: Float) {
            camera.eye.y = high
            camera.center.y = Float(feet - focal * Double(high) / Double(Self.far)) * scaled
        }
        guard !stands() else { return }
        var low: Float = 1.0, high = camera.eye.y
        look(from: low)
        while !stands(), field.line > 2.9 {
            field.line -= 0.1
            field.back -= 0.1
        }
        guard stands() else { return }
        for _ in 0..<10 {
            let middle = (low + high) / 2
            look(from: middle)
            if stands() { low = middle } else { high = middle }
        }
        look(from: low)
    }

    /// How far to either side of where it rests the camera is turned, and how far under it and over it the eye goes.
    static let swings: Float = 0.18
    private static let turns = -swings * 0.9...swings * 0.9
    private static let heights: ClosedRange<Float> = -1...1.4
    /// The furthest the camera draws back of its own.
    private static let widest: Float = 0.95

    /// The furthest the camera draws back for a question, as a share of how large everything was. Across a wide screen
    /// a question covers a few of the army and never all of it.
    var least: Float { isWide ? 0.66 : 0.56 }

    /// How large everything is once the camera has drawn back far enough for the army to stand clear of a
    /// question laid over `taken` of the room.
    func back(_ taken: Float) -> Float {
        let feet = camera.sees(RaidPlace(0, 0, field.line + (field.rows > 1 ? RaidField.deep * 0.38 : 0))).y / scaled, top = Float(stage.y)
        let share = (feet - top) / Float(max(1, stage.height))
        return ColosseumFloat.clamp((1 - taken - 0.03) / max(0.1, share), least, 1)
    }

    /// The camera that rests at `rest`, once it has gone where `lens` says, with a boss `tall` units high in front of it.
    func placed(_ lens: RaidLens, from rest: RaidCamera, tall: Float) -> RaidCamera {
        placed(zoom: lens.zoom, yaw: lens.yaw, high: lens.high, toward: lens.toward, back: lens.away > 0.001 ? back(lens.away) : 1, from: rest, tall: tall)
    }

    private func placed(zoom: Float, yaw: Float, high: Float, toward: Float, back: Float, from rest: RaidCamera, tall: Float) -> RaidCamera {
        var camera = rest
        let far = (rest.eye.x * rest.eye.x + rest.eye.z * rest.eye.z).squareRoot(), zoom = max(Self.widest, zoom)
        camera.yaw += ColosseumFloat.clamp(yaw, Self.turns.lowerBound, Self.turns.upperBound)
        camera.eye = RaidPlace(sin(camera.yaw) * far, max(0.9, rest.eye.y + ColosseumFloat.clamp(high, Self.heights.lowerBound, Self.heights.upperBound)), cos(camera.yaw) * far)
        let feet = rest.sees(RaidPlace()), now = camera.sees(RaidPlace())
        camera.center.y += feet.y - now.y
        let middle = SIMD2(feet.x, feet.y - tall * 0.55 * feet.unit), pivot = SIMD2(camera.size.x * 0.5 + (middle.x - camera.size.x * 0.5) * toward, middle.y)
        camera.center = pivot + (camera.center - pivot) * zoom
        camera.focal *= zoom
        let head = SIMD2(camera.size.x * 0.5, Float(stage.y) * scaled)
        camera.center = head + (camera.center - head) * back
        camera.focal *= back
        return camera
    }

    /// The part of the bowl that is painted, in the pixels of a camera at rest: x, y, width, height. All that is
    /// seen from the furthest places the camera goes, and a little more for the ground being thrown about. Its foot
    /// ends where there is nothing but sand left, which is the same all the way down.
    private(set) var bowl = SIMD4<Float>()

    private mutating func paintable() {
        var low = SIMD2<Float>(), high = camera.size
        for yaw in [Self.turns.lowerBound, 0, Self.turns.upperBound] {
            for height in [Self.heights.lowerBound, Self.heights.upperBound] {
                for back in [1, least] {
                    let part = window(of: placed(zoom: Self.widest, yaw: yaw, high: height, toward: 0, back: back, from: camera, tall: 4.7))
                    low = pointwiseMin(low, SIMD2(part.x, part.y))
                    high = pointwiseMax(high, SIMD2(part.x + part.z, part.y + part.w))
                }
            }
        }
        let spare = camera.size * 0.01 + SIMD2(repeating: 0.12 * camera.focal / Self.far)
        low -= spare
        high += spare
        high.y = min(high.y, camera.size.y * (1.05 + 0.3 * (1 / least - 1)))
        bowl = SIMD4(low.x, low.y, high.x - low.x, high.y - low.y)
    }

    /// What of the bowl's wall a camera sees, in the pixels of the camera at rest.
    private func window(of now: RaidCamera) -> SIMD4<Float> {
        let zoom = now.focal / camera.focal, pan = camera.focal * tan(now.yaw - camera.yaw)
        return SIMD4(camera.center.x - now.center.x / zoom - pan, camera.center.y - now.center.y / zoom, camera.size.x / zoom, camera.size.y / zoom)
    }

    /// Which part of the painted bowl a camera sees, as shares of it: where that begins and how large it is.
    func seen(from now: RaidCamera) -> SIMD4<Float> {
        let part = window(of: now)
        return SIMD4((part.x - bowl.x) / bowl.z, (part.y - bowl.y) / bowl.w, part.z / bowl.z, part.w / bowl.w)
    }

    /// What takes a corner from the screen to the part of it the boss is drawn in.
    var crop: SIMD4<Float> {
        let w = camera.size.x, h = camera.size.y
        let x = Float(frame.x), y = Float(frame.y), wide = Float(frame.width), tall = Float(frame.height)
        return SIMD4(w / wide, h / tall, (w - 2 * x) / wide - 1, 1 - (h - 2 * y) / tall)
    }
}
