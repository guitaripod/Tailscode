import Foundation

/// A living face as a beat of the clock asks about it: who it is, how it moves, and where it stands in its picture.
public struct FaceAsk: Sendable {
    public var sitter: FaceSitter
    public var motion: FaceMotion
    public var time: Double
    public var pose: FacePose
    public var cast: FaceCast
    public var dark: Bool
    public var seat: FaceSeat
    /// What each `FaceInk` is here, by its raw value: red, green, blue and how much it covers.
    public var inks: [SIMD4<Float>]
    /// Which showing of the face this is: one that has been told something new is drawn whatever it looks like.
    public var showing: Int

    public init(
        sitter: FaceSitter, motion: FaceMotion, time: Double, pose: FacePose, cast: FaceCast, dark: Bool, seat: FaceSeat, inks: [SIMD4<Float>], showing: Int
    ) {
        self.sitter = sitter
        self.motion = motion
        self.time = time
        self.pose = pose
        self.cast = cast
        self.dark = dark
        self.seat = seat
        self.inks = inks
        self.showing = showing
    }
}

/// What a face that was asked about does next.
public struct FaceAnswer: Sendable {
    public var motion: FaceMotion
    public var opacity: Double
    /// Whether it has begun to transform, which the sheet leaves to whoever paints one face at a time.
    public var evolves: Bool
    /// Whether it looks any different from the picture it has.
    public var isDrawn: Bool
}

/// What one face is drawn from, kept from one beat to the next in the pixels of its own picture, so that what did not
/// change is not worked out again. It belongs to whoever drafts the sheet.
public final class FaceSitter: @unchecked Sendable {
    /// An outline in one colour: the triangles that count it, the box round it, and how many others it lies over.
    struct Light {
        var points: Range<Int>
        var low: SIMD2<Float>
        var high: SIMD2<Float>
        var ink: SIMD4<Float>
        var rank: Int
    }

    /// Lights painted over one another, those that touch nobody else's in one go.
    struct Lights {
        var points: [SIMD2<Float>] = []
        var lights: [Light] = []
        var ranks = 0

        mutating func clear() {
            points.removeAll(keepingCapacity: true)
            lights.removeAll(keepingCapacity: true)
            ranks = 0
        }
    }

    /// A character cut from its page.
    struct Body {
        var page: FaceSheetPage?
        var corners: [FaceSheetCorner] = []
        var indices: [UInt32] = []

        mutating func clear() {
            page = nil
            corners.removeAll(keepingCapacity: true)
            indices.removeAll(keepingCapacity: true)
        }
    }

    private(set) var behind = Lights(), front = Lights(), bits = Lights()
    private(set) var glows: [FaceSheetCorner] = []
    private(set) var beads: [FaceSheetCorner] = []
    private(set) var hero = Body(), corner = Body()
    /// Whoever of the two is drawn flat.
    private(set) var flatHero = ColosseumOutliner(), flatCorner = ColosseumOutliner()
    private(set) var seat = FaceSeat(width: 0, height: 0, x: 0, y: 0, side: 0, heroShare: 1)
    private var tracer = FaceTracer()
    private var net = SculptNet()
    private var drawn: (frame: FaceFrame, hero: Body, corner: Body, showing: Int)?

    public init() {}

    /// How many pixels anything of a character has to have moved for a new picture of it to show something new.
    private static let least: Float = 0.25

    /// Takes up `frame`, and says whether it looks any different from the last that was drawn.
    func take(_ frame: FaceFrame, of ask: FaceAsk) -> Bool {
        let isNew = drawn?.showing != ask.showing || seat != ask.seat
        seat = ask.seat
        stand(frame, inks: ask.inks)
        let aura = isNew || drawn?.frame.aura.drawing != frame.aura.drawing
        if !aura, let drawn, frame.looksLike(drawn.frame, within: Double(Self.least) / max(0.01, seat.unit)),
            Self.isNear(hero, drawn.hero), Self.isNear(corner, drawn.corner)
        {
            return false
        }
        if aura { burn(frame.aura) }
        scatter(frame.sparks, inks: ask.inks)
        drawn = (frame, hero, corner, ask.showing)
        return true
    }

    /// The face has no picture any more, so the next is drawn whatever it looks like.
    func forget() { drawn = nil }

    private static func isNear(_ a: Body, _ b: Body) -> Bool {
        guard a.page?.key == b.page?.key, a.corners.count == b.corners.count else { return false }
        for index in a.corners.indices {
            let away = a.corners[index].at - b.corners[index].at
            if abs(away.x) > least || abs(away.y) > least { return false }
        }
        return true
    }

    /// Stands both characters up, as sculptures or flat.
    private func stand(_ frame: FaceFrame, inks: [SIMD4<Float>]) {
        hero.clear()
        corner.clear()
        flatHero.clear()
        flatCorner.clear()
        if let pose = frame.sculpt, seat.stands(pose.mark, inCorner: false) { stand(pose, map: seat.heroMap, room: nil, in: &hero) }
        if hero.page == nil, !frame.hero.isEmpty {
            let ink = inks[frame.heroInk.rawValue]
            flatHero.paint(frame.hero, map: seat.heroMap, color: SIMD3(ink.x, ink.y, ink.z), alpha: ink.w * Float(frame.heroAlpha))
        }
        guard let disc = seat.disc else { return }
        if let pose = frame.cornerSculpt, seat.stands(pose.mark, inCorner: true), let map = seat.cornerMap(share: FaceSeat.cornerShare.sculpt) {
            stand(pose, map: map, room: disc, in: &corner)
        }
        if corner.page == nil, let map = seat.cornerMap(share: FaceSeat.cornerShare.flat) {
            let ink = inks[FaceInk.corner.rawValue]
            for shape in frame.corner {
                flatCorner.paint(shape.outline, evenOdd: shape.evenOdd, map: map, color: SIMD3(ink.x, ink.y, ink.z), alpha: ink.w)
            }
        }
    }

    /// Lays the net of `pose` as it stands, no more of it than a little past `room`.
    private func stand(_ pose: SculptPose, map: ColosseumOutliner.Map, room: FaceSeat.Round?, in body: inout Body) {
        guard let sculpt = CastSculpt.of(pose.mark), let page = SculptStudio.shared.sheetPage(of: sculpt, unit: map.sx) else { return }
        pose.lay(sculpt, into: &net)
        body.page = page
        let tall = Float(CastSculpt.tall) / Float(sculpt.height)
        let scale = SIMD2(Float(map.sx), Float(map.sy)), shift = SIMD2(Float(map.x), Float(map.y))
        let light = MarkCharacter.of(pose.mark).light, tint = light.map { pose.glow.colour(of: $0.tint) } ?? SIMD3()
        let curve = light?.spread(pixels: map.sx * 24) ?? 1, lamp: Float = light?.heart == nil ? 0 : 1
        let middle = room.map { SIMD2(Float($0.x), Float($0.y)) }, reach = room.map { Float($0.radius * FaceSeat.cornerShare.sculpt + 2 * map.sx) } ?? 1
        body.corners.reserveCapacity(net.points.count)
        for point in net.points {
            let at = SIMD2(point.x, point.y) * scale + shift, off = middle.map { at - $0 } ?? SIMD2()
            body.corners.append(
                FaceSheetCorner(at: at, pin: SIMD2(point.u, point.v * tall), ink: SIMD4(1, 1, 1, 1), stuff: SIMD4(FaceSheetFrame.Stuff.page.rawValue, off.x, off.y, reach)))
        }
        for stretch in net.stretches where !stretch.shines || light != nil {
            for cell in net.cells[stretch.cells] {
                if stretch.shines {
                    for index in [cell.0, cell.1, cell.2, cell.3] {
                        body.corners[Int(index)].ink = SIMD4(tint, lamp)
                        body.corners[Int(index)].stuff = SIMD4(FaceSheetFrame.Stuff.light.rawValue, net.points[Int(index)].light, curve, 0)
                    }
                }
                for index in [cell.0, cell.1, cell.2, cell.1, cell.3, cell.2] { body.indices.append(UInt32(index)) }
            }
        }
    }

    /// Traces the flames, what is thrown over the character, and the light both give off.
    private func burn(_ aura: FaceAura) {
        let map = seat.heroMap
        trace(aura.behind, map: map, into: &behind)
        trace(aura.front, map: map, into: &front)
        glows.removeAll(keepingCapacity: true)
        for glow in aura.glows where glow.alpha > 0.005 {
            Self.square(
                at: map.apply(glow.x, glow.y), reach: Float(glow.radius * map.sx), pin: 1, ink: Self.ink(glow.color, glow.alpha),
                stuff: SIMD4(FaceSheetFrame.Stuff.glow.rawValue, 0, 0, 0), into: &glows)
        }
    }

    private static func ink(_ color: FaceRGB, _ alpha: Double) -> SIMD4<Float> {
        SIMD4(Float(color.red), Float(color.green), Float(color.blue), Float(min(1, max(0, alpha))))
    }

    private func trace(_ list: [FaceLight], map: ColosseumOutliner.Map, into lights: inout Lights) {
        lights.clear()
        for light in list where light.alpha > 0.005 {
            tracer.trace(light.outline, line: Float(light.line * map.sx), map: map, into: &lights.points)
            lights.put(tracer, ink: Self.ink(light.color, light.alpha))
        }
    }

    /// Scatters what flies round the character: what is round as a bead, and the rest as outlines.
    private func scatter(_ sparks: [FaceSpark], inks: [SIMD4<Float>]) {
        let map = seat.heroMap
        beads.removeAll(keepingCapacity: true)
        bits.clear()
        for spark in sparks where spark.alpha > 0.005 {
            var ink = inks[spark.ink.rawValue]
            ink.w *= Float(spark.alpha)
            guard let round = spark.round else {
                tracer.trace(spark.outline, line: 0, map: map, into: &bits.points)
                bits.put(tracer, ink: ink)
                continue
            }
            Self.bead(at: map.apply(round.x, round.y), radius: Float(round.z * map.sx), ink: ink, into: &beads)
        }
    }

    /// A round with a soft rim.
    static func bead(at middle: SIMD2<Float>, radius: Float, ink: SIMD4<Float>, into corners: inout [FaceSheetCorner]) {
        let reach = radius + 1
        square(at: middle, reach: reach, pin: reach, ink: ink, stuff: SIMD4(FaceSheetFrame.Stuff.round.rawValue, radius + 0.5, 0, 0), into: &corners)
    }

    /// The four corners of a square round `middle`, each pinned `pin` away from it.
    private static func square(
        at middle: SIMD2<Float>, reach: Float, pin: Float, ink: SIMD4<Float>, stuff: SIMD4<Float>, into corners: inout [FaceSheetCorner]
    ) {
        for way in [SIMD2<Float>(-1, -1), SIMD2(1, -1), SIMD2(-1, 1), SIMD2(1, 1)] {
            corners.append(FaceSheetCorner(at: middle + way * reach, pin: way * pin, ink: ink, stuff: stuff))
        }
    }
}

extension FaceSitter.Lights {
    /// Files what was traced last, over whatever it touches and beside whatever it does not.
    mutating func put(_ tracer: FaceTracer, ink: SIMD4<Float>) {
        guard tracer.count > 0, tracer.high.x > tracer.low.x, tracer.high.y > tracer.low.y else {
            points.removeLast(tracer.count)
            return
        }
        let low = tracer.low - 1, high = tracer.high + 1
        var rank = 0
        for other in lights where other.rank >= rank && low.x < other.high.x && high.x > other.low.x && low.y < other.high.y && high.y > other.low.y {
            rank = other.rank + 1
        }
        lights.append(.init(points: points.count - tracer.count..<points.count, low: low, high: high, ink: ink, rank: rank))
        ranks = max(ranks, rank + 1)
    }
}
