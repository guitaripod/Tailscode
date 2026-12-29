import CodingAgentKit
import Foundation

/// Everything there is to see of a raid at one moment, laid on a canvas: the bowl and the pit in it, the one
/// that is fought, the army in front of it, what either throws at the other, and what is read.
struct RaidScene {
    typealias Light = SIMD3<Float>
    typealias Four = SIMD4<Float>

    var battle = RaidBattle()
    var sight = RaidSight()
    var canvas = RaidCanvas()
    /// The board's own hand for whatever is read: its plates, its words and its buttons.
    var board = ColosseumScene()
    var outliner = ColosseumOutliner()
    /// Those of the faces that are sculpted, as they were drawn last.
    var casting = ColosseumCasting()
    var sheet = ColosseumFaceSheet()
    var hearth = ColosseumFireSheet()
    /// The fires there are now, each in its cell of their sheet.
    var fires: [ColosseumQuad] = []
    /// The boss as it stands now, on bones that have been read; nil before they are.
    var rig: RaidRig?
    var standing = RaidMotion.Standing()
    /// How much of the room for the boss it takes.
    var room = RaidRoom()
    /// How much of the picture of the boss's shadow there is anything in, and which spot of the ground its middle is.
    var shade = RaidBox(low: SIMD2(), high: SIMD2(1, 1))
    var duskAt = RaidPlace()
    var camera = RaidCamera()
    var lens = RaidLens()
    /// How far somebody has walked round the fight, `-1...1` each way, and whether they are on their way now.
    var walk = ColosseumPoint(x: 0, y: 0)
    var isWalked = false
    var mood = RaidMood()
    /// How many beats there have been, for what moves with the music.
    var count = 0.0
    var time = 0.0
    /// Whether the soldiers' pictures are there.
    var hasTroops = false
    /// Which hero is pointed at, by its session.
    var chosen: String?
    /// What was left of the boss a moment ago, which its bar shows going.
    var lag = 1.0
    private var lagAt = 0.0
    var facesAt = -9.0
    private var inks: [String: ColosseumOutliner.Inks] = [:]
    /// The palette those are from.
    private var inked: Palette?

    var layout: ColosseumLayout? { board.page?.layout }
    var isStill: Bool { board.isStill }
    var live: Float { isStill ? 0 : 1 }
    /// How bright what flares may be, `0...1`.
    var flares: Float { board.style.fight == .lively ? 1 : 0.6 }
    var scale: Float { Float(board.screen.scale) }

    /// How large a hero is among `count` of them, in units.
    static func stature(of count: Int) -> Float { count <= 1 ? 1.06 : (count == 2 ? 0.96 : (count == 3 ? 0.86 : 0.76)) }

    /// How large each is and how large its face is drawn, where that is not the raid's to say.
    var stature: Float?
    var faced: Double?
    /// Whether there is nobody to be named over what is read.
    var isBossless = false
    /// How bright the fire of an effort burns here, how much of what is behind it it hides as a share of how
    /// bright it is, how much of a blow is seen, and whether what lies on the ground under anybody is left out.
    var fire: Float = 1
    var smoke: Float = 0.34
    var might: Float = 1
    var isSpare = false

    var heroSize: Float { stature ?? Self.stature(of: battle.heroes.reduce(0) { $0 + ($1.leaving == nil ? 1 : 0) }) * (sight.isStrip ? 1.9 : sight.isWide ? 1.22 : 1) }

    /// How large a hero is drawn where it stands, in points, which is what its face is drawn for.
    var faceSize: Double {
        if let faced { return faced }
        let near = sight.camera.focal / max(1, sight.camera.depth(RaidPlace(0, 0, sight.field.line)))
        return max(24, Double(heroSize * near / max(0.5, scale)) * 1.04)
    }

    var seats: Int { max(1, (battle.heroes.map(\.slot).max() ?? 0) + 1) }

    /// Who is drawn in which cell of the faces' sheet, as a number that is another when that changes.
    var seating: Int {
        var hasher = Hasher()
        for hero in battle.heroes {
            hasher.combine(hero.seed)
            hasher.combine(hero.slot)
        }
        return hasher.finalize()
    }

    /// Lays the whole of `time` on the canvas.
    mutating func draw(at time: Double) {
        self.time = time
        lag = lag < battle.life || battle.stage == .entering ? battle.life : lag + (battle.life - lag) * (1 - exp(-ColosseumMath.clamp(time - lagAt, 0, 0.2) * 3.2))
        lagAt = time
        canvas.clear()
        fires.removeAll(keepingCapacity: true)
        backdrop()
        ground()
        boss()
        army()
        for strike in battle.strikes where time >= strike.begins { draw(strike) }
        for cast in battle.casts where time >= cast.begins { draw(cast) }
        for lash in battle.lashes where time >= lash.begins { draw(lash) }
        bomb()
        air()
        words()
    }

    /// Whether the faces have to be drawn anew now: as often as the board draws ones that size.
    mutating func wantsFaces(at time: Double) -> Bool {
        let most = board.screen.isGlimpse ? ColosseumScene.glanced : (faceSize < 96 ? 33.0 : 66.0)
        guard time - facesAt > 1 / most || time < facesAt else { return false }
        facesAt = time
        return true
    }

    /// Draws every hero's face on their sheet.
    mutating func drawFaces(at time: Double, from cast: ColosseumCast) {
        outliner.clear()
        casting.begin(on: sheet)
        if inked != board.source || inks.count > 24 {
            inks.removeAll()
            inked = board.source
        }
        for index in battle.heroes.indices {
            let key = battle.heroes[index].id, crest = battle.heroes[index].guise.crest
            if inks[key]?.crest != crest { inks[key] = nil }
            let isHurt = time - battle.heroes[index].hurt < 0.9 && time >= battle.heroes[index].hurt
            let pose: FacePose = isHurt ? .error : battle.heroes[index].stance.pose
            let frame = battle.heroes[index].motion.frame(
                at: time, pose: pose, crest: crest?.wearing(.rest), dark: true, reduceMotion: isStill, light: battle.heroes[index].guise.tier, stands: cast.has)
            outliner.face(frame, in: sheet.cell(battle.heroes[index].slot), inks: &inks[key, default: ColosseumOutliner.Inks(crest: crest, palette: board.source)],
                casting: &casting, from: cast)
        }
    }

    /// Whoever's face there is, for their pages to be there.
    var calls: [ColosseumCast.Call] { ColosseumCast.calls(battle.heroes.map(\.guise.crest), on: sheet) }
}

/// How the camera moves about where it rests: it glides after what it is told, so nothing it does begins or
/// ends at once.
struct RaidLens: Sendable {
    private(set) var zoom: Float = 1
    private(set) var yaw: Float = 0
    private(set) var high: Float = 0
    /// How far toward the boss's middle it is moved, `0...1`.
    private(set) var toward: Float = 0
    /// How far it has drawn back for a question laid over the foot of the fight, `0...1`.
    private(set) var away: Float = 0
    /// Where the camera rests, which glides when the plates below give it more room or less.
    private var rest: RaidCamera?
    private var at: Double?

    mutating func reset() { self = RaidLens() }

    /// Where the camera rests at `time` on its way to `camera`.
    mutating func settle(_ camera: RaidCamera, at time: Double, isStill: Bool) -> RaidCamera {
        guard var now = rest, let at, !isStill, now.size == camera.size, now.yaw == camera.yaw else {
            rest = camera
            return camera
        }
        let k = Float(1 - exp(-ColosseumMath.clamp(time - at, 0, 0.2) * 4.5))
        now.eye = now.eye + (camera.eye - now.eye) * k
        now.center += (camera.center - now.center) * k
        now.focal += (camera.focal - now.focal) * k
        rest = now
        return now
    }

    mutating func go(zoom: Float, yaw: Float, high: Float, toward: Float, away: Float, pace: Double, at time: Double) {
        guard let before = at else {
            (self.zoom, self.yaw, self.high, self.toward, self.away) = (zoom, yaw, high, toward, away)
            return at = time
        }
        let k = Float(1 - exp(-ColosseumMath.clamp(time - before, 0, 0.2) * pace))
        at = time
        self.zoom += (zoom - self.zoom) * k
        self.yaw += (yaw - self.yaw) * k
        self.high += (high - self.high) * k
        self.toward += (toward - self.toward) * k
        self.away += (away - self.away) * Float(1 - exp(-ColosseumMath.clamp(time - before, 0, 0.2) * 7))
    }
}

/// The light a raid is seen in, which glides from one boss's to the next's.
struct RaidMood: Sendable {
    typealias Light = SIMD3<Float>

    private(set) var stone = Light(0.36, 0.36, 0.37)
    private(set) var glow = Light(0.2, 1, 0.5)
    private(set) var rim = Light(0.5, 0.8, 1)
    private(set) var fog = Light(0.03, 0.05, 0.06)
    /// How much of the pit's light there is, and of what is far away.
    private(set) var lit: Float = 1
    private(set) var far: Float = 1
    /// How bright what glows in the floor is, and how loud the stands are.
    private(set) var runes: Float = 0.6
    private(set) var cheer: Float = 0
    private var at: Double?

    mutating func go(to battle: RaidBattle, at time: Double) {
        let traits = battle.traits
        var lit: Float = 1, far: Float = 1, runes = 0.55 + 0.35 * Float(battle.phase), cheer: Float = 0.12, pace = 1.6
        switch battle.stage {
        case .camp: (lit, far, runes) = (0.52, 0.62, 0.20)
        case .entering: (lit, far, runes, cheer) = (0.80, 0.80, 0.9, 0.5)
        case .fighting:
            if time < battle.dark.to, time >= battle.dark.from { (lit, far, runes, pace) = (0.16, 0.12, 1.5, 5) }
            if time < battle.broken.to, time >= battle.broken.from { cheer = 0.8 }
            if battle.phase == 2 { far *= 0.84 }
        case .finishing: (lit, far, runes, cheer, pace) = (0.34, 0.26, 1.2, 0.3, 4)
        case .falling: (lit, far, runes, cheer) = (0.85, 0.7, 0.5, 0.9)
        case .rising: (lit, far, runes, pace) = (0.5, 0.4, 1.6, 3)
        case .spoils: (lit, far, runes, cheer, pace) = (1.12, 1.0, 0.35, 1.0, 2.4)
        }
        let first = at == nil, k = first ? 1 : Float(1 - exp(-ColosseumMath.clamp(time - (at ?? time), 0, 0.2) * pace)), slow = first ? 1 : k * 0.6
        at = time
        stone += (traits.stone - stone) * slow
        glow += (traits.glow - glow) * slow
        rim += (traits.rim - rim) * slow
        fog += (traits.fog - fog) * slow
        self.lit += (lit - self.lit) * k
        self.far += (far - self.far) * k
        self.runes += (runes - self.runes) * k
        self.cheer += (cheer - self.cheer) * k
    }
}

extension RaidElement {
    /// The colour of it as a screen shows it.
    var glow: SIMD3<Float> {
        switch self {
        case .fire: return SIMD3(1.0, 0.44, 0.13)
        case .ice: return SIMD3(0.46, 0.86, 1.0)
        case .thunder: return SIMD3(0.66, 0.70, 1.0)
        case .light: return SIMD3(1.0, 0.88, 0.56)
        case .dark: return SIMD3(0.68, 0.30, 1.0)
        case .wind: return SIMD3(0.44, 1.0, 0.68)
        }
    }
}

extension RaidScene {
    /// Puts the camera where this moment is seen from, blows and all.
    mutating func look(at time: Double, lean: ColosseumPoint) {
        var zoom: Float = 1, yaw = Float(lean.x) * 0.045, high = Float(lean.y) * 0.18, toward: Float = 0, pace = 2.4
        if !isStill {
            yaw += 0.022 * sin(Float(time.truncatingRemainder(dividingBy: 4000)) * 0.19)
            switch battle.stage {
            case .camp: (zoom, high) = (0.97, high + 0.25)
            case .entering:
                let left = Float(1 - ColosseumMath.unit((time - battle.since) / max(1, battle.until - battle.since - 1)))
                (zoom, toward, high) = (1 + 0.16 * left, left, high - 0.5 * left)
            case .fighting:
                if battle.isBroken { (zoom, toward, yaw) = (1.06, 0.5, yaw - 0.05) }
                if let cast = battle.casts.last(where: { time >= $0.begins && time < $0.ends }), cast.attack.windup > 4 { (zoom, high, pace) = (0.955, high + 0.2, 1.6) }
            case .finishing: (zoom, toward, yaw, high, pace) = (1.12, 0.7, yaw + 0.13, high - 0.4, 1.3)
            case .falling: (zoom, toward, yaw, pace) = (1.06, 0.6, yaw + 0.05, 1.2)
            case .rising: (zoom, toward, high) = (1.10, 1, high - 0.4)
            case .spoils: (zoom, toward, yaw, pace) = (1.02, 0, yaw - 0.09, 0.8)
            }
        }
        yaw += Float(walk.x) * RaidSight.swings * 0.8
        high += Float(walk.y) * (walk.y > 0 ? 1.1 : 0.8)
        if isWalked { pace = 7 }
        let rest = lens.settle(sight.camera, at: time, isStill: isStill)
        lens.go(zoom: zoom, yaw: yaw, high: high, toward: toward, away: Float(sight.taken), pace: pace, at: time)
        camera = sight.placed(lens, from: rest, tall: battle.traits.tall)
        let shake = shaking(at: time)
        camera.center += shake * rest.sees(RaidPlace()).unit
    }

    /// How far the ground is thrown about, in units: once for every heavy thing that lands, and gone in a
    /// tenth of a second.
    private func shaking(at time: Double) -> SIMD2<Float> {
        guard !isStill else { return SIMD2() }
        var out = SIMD2<Float>()
        func add(_ moment: Double, _ force: Float, _ seed: Float) {
            let age = Float(time - moment)
            guard age >= 0, age < 0.34 else { return }
            let k = force * exp(-age * 15) * flares
            out += SIMD2(sin(age * 88 + seed) * 0.35, cos(age * 101 + seed * 2)) * k
        }
        for (n, knock) in battle.knocks.enumerated() where knock.radius > 1.2 { add(knock.time, min(0.085, 0.045 * knock.force), Float(n)) }
        for strike in battle.strikes where strike.weight > 0.5 { add(strike.lands, 0.05 * Float(strike.weight), Float(strike.seed % 7)) }
        return out * 0.9
    }

    /// The bowl round the pit, and the pit's floor.
    mutating func backdrop() {
        for part in around(camera.fills(disc: Self.pit - camera.seam(of: Self.pit))) { vista(part) }
        let floor = camera.holds(disc: Self.pit)
        canvas.stand(
            .back, .pit, .over, textures: (.pit, .light, .grit), floor.middle.x, floor.middle.y, floor.size.x, floor.size.y, color: Four(1, 1, 1, 1),
            a: Four(Self.pit, 0.35, 1, 0.10 + 0.14 * Float(battle.phase)), b: Four(0.55, 0, 0, 0))
    }

    private mutating func vista(_ part: RaidBox) {
        let bowl = sight.bowl, seen = sight.seen(from: camera), from = part.low / camera.size, share = part.size / camera.size
        canvas.stand(
            .back, .vista, .replace, textures: (.sky, .light, .frame), part.middle.x, part.middle.y, part.size.x, part.size.y, t: bowl.w, color: Four(0, 0, 0, mood.far),
            a: Four(seen.x + from.x * seen.z, seen.y + from.y * seen.w, share.x * seen.z, share.y * seen.w), b: Four(0.5, bowl.x, bowl.y, bowl.z))
    }

    /// The screen without what of it is hidden by `covered`, in whole pixels: above it, below it and to either side,
    /// each reaching a pixel under it.
    private func around(_ covered: RaidBox?) -> [RaidBox] {
        let size = camera.size, all = RaidBox(low: SIMD2(), high: size)
        guard let covered else { return [all] }
        let low = SIMD2(covered.low.x <= 0 ? 0 : covered.low.x.rounded(.up) + 1, covered.low.y.rounded(.up) + 1)
        let high = SIMD2(covered.high.x >= size.x ? size.x : covered.high.x.rounded(.down) - 1, covered.high.y >= size.y ? size.y : covered.high.y.rounded(.down) - 1)
        guard high.x - low.x > 64, high.y - low.y > 32 else { return [all] }
        return [
            RaidBox(low: SIMD2(), high: SIMD2(size.x, low.y)), RaidBox(low: SIMD2(0, high.y), high: size),
            RaidBox(low: SIMD2(0, low.y - 1), high: SIMD2(low.x, min(size.y, high.y + 1))), RaidBox(low: SIMD2(high.x, low.y - 1), high: SIMD2(size.x, min(size.y, high.y + 1))),
        ].filter { $0.size.x > 0 && $0.size.y > 0 }
    }

    /// How far the floor of the pit reaches from its middle, in units.
    static let pit: Float = 7

    /// The boss set in among everything, with the glow of it round it.
    mutating func boss() {
        guard rig != nil, standing.gone < 1 else { return }
        let box = sight.frame, from = SIMD2(Float(box.x), Float(box.y)), size = SIMD2(Float(box.width), Float(box.height)), part = room.part
        let middle = from + part.middle * size, wide = part.size * size
        canvas.put(
            .boss, .stand, .over, textures: (.boss, .ember, .grit),
            ColosseumQuad(
                rect: Four(middle.x, middle.y, wide.x, wide.y), m: Four(0, part.low.x, part.low.y, part.size.x), color: Four(mood.glow, 1 - standing.hidden * 0.92),
                a: Four(0, 0, part.size.x, part.size.y), b: Four(standing.gone, 0.85 * flares + 0.15, standing.slip * live, part.size.y)))
        let core = camera.sees(battle.core)
        canvas.lamp(core.x, core.y, core.unit * 9, core.unit * 8, tint: mood.glow, gain: 0.16 * standing.shine * (1 - standing.gone) * (1 - standing.hidden))
    }

    /// Where a spot of the boss is now, in the pit; its middle while there are no bones to ask.
    func spot(_ bone: String, _ off: RaidPlace = RaidPlace()) -> RaidPlace { rig?.point(bone, off, standing.frames) ?? battle.core }

    /// What drifts between the fight and the eye.
    mutating func air() {
        guard !isStill else { return }
        let kind = battle.traits.air, heavy: Float = kind == 5 ? 130 : (kind == 0 ? 70 : 54)
        let glow = kind == 1 ? Light(0.55, 0.56, 0.58) : (kind == 3 ? mood.glow * 0.7 + Light(0.3, 0.25, 0.25) : mood.glow)
        let drift: RaidPlace = kind == 1 || kind == 3 ? RaidPlace(0.10, -0.20, 0.02) : (kind == 5 ? RaidPlace(-0.4, -7, 0) : RaidPlace(0.05, 0.34, 0.03))
        let size: Float = [0.030, 0.026, 0.085, 0.070, 0.075, 0.16][min(5, max(0, kind))]
        canvas.put(
            .air, .mote, kind == 0 ? .glow : .over, textures: (.frame, .light, .grit),
            ColosseumQuad(
                rect: Four(0, 0.6, 12, 11), m: Four(0, Float(kind), 0.37, 0), color: Four(glow, (kind == 5 ? 0.30 : 0.75) * (0.5 + 0.5 * mood.lit)),
                a: Four(size, heavy, 1, kind == 5 ? 1.1 : 7), b: Four(drift, kind == 5 ? 9 : 5.5)))
    }
}
