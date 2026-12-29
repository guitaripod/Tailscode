import CodingAgentKit
import Foundation

/// An island as it stands on the screen: where, and since when it has been rising or sinking. The
/// layout says where one should be; this is where it is.
struct ColosseumStand: Sendable {
    var isle: ColosseumLayout.Isle
    var rises: Double
    var sinks: Double?

    /// How far from its new place its ground was when it was given a plate of another height, and when.
    private var came = 0.0
    private var heaved = -9.0

    static let sinking = 0.30
    static let rising = 0.62
    static let heaving = 0.46

    init(isle: ColosseumLayout.Isle, rises: Double, sinks: Double? = nil) {
        self.isle = isle
        self.rises = rises
        self.sinks = sinks
    }

    /// Takes the shape of `next` from where its ground is seen now.
    mutating func heave(to next: ColosseumLayout.Isle, at time: Double) {
        came = isle.ground + shift(at: time) - next.ground
        heaved = time
        isle = next
    }

    /// How far its ground still is from its place because its plate changed height, in points.
    func shift(at time: Double) -> Double {
        guard came != 0 else { return 0 }
        return came * (1 - ColosseumMath.smooth((time - heaved) / Self.heaving))
    }

    /// The island with its ground where it is now.
    func live(at time: Double) -> ColosseumLayout.Isle {
        let shift = shift(at: time)
        guard shift != 0 else { return isle }
        var live = isle
        live.rise(to: isle.ground + shift)
        return live
    }

    /// Whether it is on its way anywhere.
    func moves(at time: Double) -> Bool { time < rises + Self.rising || sinks != nil || shift(at: time) != 0 }

    /// How much of what stands on its ground is there, and how far that is under its place, in points.
    func lift(at time: Double) -> (alive: Double, drop: Double) {
        let (alive, drop) = presence(at: time)
        return (alive, drop + shift(at: time))
    }

    /// How much of it is there, and how far it stands under its place, in points.
    func presence(at time: Double) -> (alive: Double, drop: Double) {
        if let sinks, time >= sinks {
            let k = ColosseumMath.unit((time - sinks) / Self.sinking)
            return (1 - ColosseumMath.smooth(k), isle.unit * 46 * k * k)
        }
        let k = (time - rises) / Self.rising
        guard k < 1 else { return (1, 0) }
        guard k > 0 else { return (0, isle.unit * 60) }
        return (ColosseumMath.smooth(k * 1.6), isle.unit * 60 * (1 - ColosseumMath.spring(k, over: 0.9)))
    }
}

/// Everything there is to see at one moment, laid on a canvas: the bowl, the islands with what
/// stands and grows on them, the agents and their helpers at war, the weather their states bring,
/// what every blow throws about, and the words.
struct ColosseumScene {
    typealias Light = SIMD3<Float>
    typealias Four = SIMD4<Float>

    var canvas = ColosseumCanvas()
    var war = ColosseumWar()
    var print = ColosseumPrint()
    var outliner = ColosseumOutliner()
    /// Those of the faces that are sculpted, as they were drawn last.
    var casting = ColosseumCasting()
    var sheet = ColosseumFaceSheet()
    var hearth = ColosseumFireSheet()
    /// The fires there are now, each in its cell of their sheet.
    var fires: [ColosseumQuad] = []
    var stands: [Int: ColosseumStand] = [:]
    var page: ColosseumPage? {
        didSet { screen = page?.layout.screen ?? Self.nowhere }
    }
    /// What it is laid out on, kept by itself: everything that is drawn asks for it.
    private(set) var screen = nowhere
    private static let nowhere = ColosseumScreen(width: 1, height: 1)
    var palette = WallPalette(palette: AppTheme.farReach.dark)
    var source = AppTheme.farReach.dark
    var look = ColosseumLook(palette: WallPalette(palette: AppTheme.farReach.dark), style: .standard, now: Date(timeIntervalSince1970: 0))
    var style = ColosseumStyle.standard
    /// What a pointer is over or a finger holds, as a control's id.
    var hovered: String?
    /// How far words are from their place in the dark, in whole pixels.
    var drift = ColosseumPoint(x: 0, y: 0)
    /// How much of the client's own buttons there is: all while somebody is there, less when nobody
    /// has been near for a while.
    var attended = 1.0
    var pressed: String?
    /// How far a hold to approve has come, `0...1`; nil while none is under way.
    var held: Double?
    /// How far the view leans, `-1...1` each way, for a phone tilted or a pointer moved.
    var lean = ColosseumPoint(x: 0, y: 0)
    /// How dim the whole world is, `0` not at all.
    var dim = 0.0
    /// How far the sky has given way to the next one baked.
    var skyShare: Float = 0
    /// How much of the baked sky the glass shows: all of it, but for one baked for another shape,
    /// which is cut to this one rather than pulled out of its own.
    var skyShown = SIMD2<Float>(1, 1)
    /// Where each maker's mark lies on the sheet of them.
    var marks: [BrandMark: Four] = [:]
    /// The time the shaders are told, small enough for them to be exact with.
    var clock = 0.0
    var time = 0.0
    /// How often a second faces are drawn anew.
    var facesAt = -9.0
    private var inks: [String: ColosseumOutliner.Inks] = [:]
    /// How each of those asleep at the camp moves.
    private var sleepers: [String: FaceMotion] = [:]

    var layout: ColosseumLayout? { page?.layout }
    var isStill: Bool { style.fight == .still }
    var flares: Double { style.fight == .lively ? 1 : 0.6 }

    static func glow(_ ink: WallInk) -> Light { Light(Float(ink.red), Float(ink.green), Float(ink.blue)) }

    /// Lays the whole of `time` on the canvas.
    mutating func draw(at time: Double) {
        self.time = time
        canvas.clear()
        fires.removeAll(keepingCapacity: true)
        canvas.scale = Float(screen.scale)
        canvas.shift = ColosseumPoint(x: 0, y: 0)
        backdrop()
        crowd()
        for slot in stands.keys.sorted() {
            if let stand = stands[slot] { island(stand) }
        }
        let shake = war.shaking(at: time)
        canvas.shift = ColosseumPoint(x: shake.x, y: shake.y)
        let order = war.fighters.indices.sorted { war.fighters[$0].slot < war.fighters[$1].slot }
        for index in order { fighter(index) }
        for spark in war.sparks where time >= spark.start && time < spark.end { draw(spark) }
        for blow in war.blows where time >= blow.time { draw(blow) }
        for callout in war.callouts where time >= callout.start { draw(callout) }
        canvas.shift = ColosseumPoint(x: 0, y: 0)
        if page?.layout.isCamp == true { camp() }
        air()
        read()
        veil()
    }

    /// Whether faces have to be drawn anew now. They stand on bodies that move with every frame; what
    /// is drawn anew is how they look, and a small one's look moves half as many pixels as a large
    /// one's, so it is drawn half as often: thirty times a second, as every face in the app is.
    mutating func wantsFaces(at time: Double) -> Bool {
        let most = screen.isGlimpse ? Self.glanced : (Double(sheet.big) / ColosseumFaceSheet.room / screen.scale < Self.smallFace ? 33.0 : 66.0)
        guard time - facesAt > 1 / most || time < facesAt else { return false }
        facesAt = time
        return true
    }

    /// The height, in points, from which a face is large enough to be drawn sixty times a second.
    private static let smallFace = 96.0
    /// How often a second faces are drawn in a small window, where one is as large as a fingertip.
    static let glanced = 16.0

    /// Draws every face there is on their own sheet, from the pages `cast` has of them.
    mutating func drawFaces(at time: Double, from cast: ColosseumCast) {
        outliner.clear()
        casting.begin(on: sheet)
        var helper = 0
        for index in war.fighters.indices where time >= war.fighters[index].joined {
            let key = war.fighters[index].id
            let crest = war.fighters[index].guise.crest
            if inks[key]?.crest != crest || inks[key]?.palette != source {
                inks[key] = ColosseumOutliner.Inks(crest: crest, palette: source)
            }
            let frame = war.face(index, at: time, dark: true, from: cast)
            outliner.face(frame, in: sheet.cell(war.fighters[index].slot), inks: &inks[key, default: ColosseumOutliner.Inks(crest: crest, palette: source)], casting: &casting, from: cast)
            for n in war.fighters[index].helpers.indices {
                let small = war.face(index, helper: n, at: time, dark: true, from: cast)
                outliner.face(
                    small, in: sheet.helper(helper), inks: &inks[key, default: ColosseumOutliner.Inks(crest: crest, palette: source)], casting: &casting, from: cast)
                helper += 1
            }
        }
        for (n, chip) in campers.enumerated() {
            if inks[chip.id]?.crest != chip.crest || inks[chip.id]?.palette != source {
                inks[chip.id] = ColosseumOutliner.Inks(crest: chip.crest, palette: source)
            }
            var motion = sleepers[chip.id] ?? FaceMotion(seed: chip.id, bare: true)
            var frame = motion.frame(at: time, pose: .asleep, crest: chip.crest?.wearing(.rest), dark: true, reduceMotion: isStill, stands: cast.has)
            frame.opacity = 1
            sleepers[chip.id] = motion
            outliner.face(frame, in: sheet.cell(n), inks: &inks[chip.id]!, casting: &casting, from: cast)
        }
        if inks.count > 24 { inks.removeAll() }
        if sleepers.count > 12 { sleepers.removeAll() }
    }

    /// Those who came back in the last hour, asleep round the fire once the last fighter has left.
    var campers: [WallChip] {
        guard let page, page.layout.isCamp, war.fighters.isEmpty else { return [] }
        return Array(page.wall.recent.prefix(page.layout.isles[0].cell.width < 480 ? 4 : ColosseumFaceSheet.fighters))
    }

    /// Whoever's face there is or is about to be, for their pages to be there before they are.
    var calls: [ColosseumCast.Call] {
        let campers = campers
        return ColosseumCast.calls(campers.isEmpty ? war.fighters.map(\.guise.crest) : campers.map(\.crest), on: sheet)
    }

    /// How many of the large cells of the faces' sheet are spoken for.
    var seats: Int {
        var last = 0
        for isle in page?.layout.isles ?? [] { last = max(last, isle.slot) }
        for index in war.fighters.indices { last = max(last, war.fighters[index].slot) }
        return max(campers.count, last + 1)
    }

    /// Who is drawn in which cell of the faces' sheet, as a number that is another when that changes.
    func seating(at time: Double) -> Int {
        var hasher = Hasher()
        for fighter in war.fighters {
            hasher.combine(fighter.seed)
            hasher.combine(fighter.slot)
            hasher.combine(time >= fighter.joined)
            for helper in fighter.helpers { hasher.combine(helper.seed) }
        }
        return hasher.finalize()
    }

    var helperCount: Int { war.fighters.reduce(0) { $0 + $1.helpers.count } }

    /// What the grass and the leaves of each island are told: how far it stands from its place, how
    /// much of it is there, and what colour its agent's state turns it.
    func apply(to uniforms: inout ColosseumUniforms, at time: Double) {
        for index in 0..<8 {
            guard let stand = stands[index] else {
                uniforms.setLift(index, Four(0, 0, 0, 0))
                uniforms.setIsle(index, Four())
                continue
            }
            let (alive, drop) = stand.lift(at: time)
            uniforms.setLift(index, Four(0, Float(drop * screen.scale), Float(alive), 0))
            let (tint, share) = turf(of: index)
            uniforms.setIsle(index, Four(tint, share))
        }
        uniforms.setLift(ColosseumGrower.front, Four(Float(-lean.x * 10 * screen.scale), Float(-lean.y * 4 * screen.scale), 1, 0))
        for index in 0..<4 { uniforms.setShock(index, Four(0, 0, -9999, 0)) }
        for (index, shock) in war.shocks.suffix(4).enumerated() where time >= shock.time {
            let age = time - shock.time
            let k = age / ColosseumShock.lasts
            uniforms.setShock(
                index,
                Four(Float(shock.at.x * screen.scale), Float(shock.at.y * screen.scale), Float((20 + 560 * age) * screen.scale),
                    Float(shock.strength * 0.62 * (1 - k) * (1 - k))))
        }
    }

    /// The colour the turf of an island takes from how its agent stands, and how much of it.
    private func turf(of slot: Int) -> (Light, Float) {
        guard let index = war.index(in: slot) else { return (Light(0.16, 0.20, 0.22), 0.45) }
        let k = Float(ColosseumMath.smooth((time - war.fighters[index].stanceSince) / 1.4))
        switch war.fighters[index].stance {
        case .fighting, .tending: return (war.fighters[index].guise.hue, 0.10 * k)
        case .meditating: return (look.violet, 0.24 * k)
        case .frozen: return (ColosseumLook.linear(palette.needs), 0.26 * k)
        case .dazed: return (Light(0.10, 0.14, 0.20), 0.42 * k)
        case .quiet: return (Light(0.42, 0.52, 0.62), 0.34 * k)
        case .victory: return (Light(0.42, 0.62, 0.14), 0.26 * k)
        case .knockout: return (Light(0.12, 0.055, 0.035), 0.72 * k)
        case .bowing: return (Light(0.20, 0.20, 0.18), 0.35 * k)
        case .ghost: return (Light(0.20, 0.24, 0.30), 0.62 * k)
        }
    }

    private mutating func backdrop() {
        for part in openSky() {
            canvas.put(
                .far, part.midX, part.midY, part.width, part.height, color: Four(1, 1, 1, 1), a: Four(1.05, 0.46, 0.20, skyShare),
                b: Four(0.40, 0.16, skyShown.x, skyShown.y))
        }
        guard let front = layout?.front else { return }
        canvas.put(.bank, front.midX, front.midY, front.width, front.height, color: Four(1, 1, 1, 1))
    }

    /// The crowd's own lights: a lantern here and there, and a wave of them held up in the colour of
    /// whoever has just landed a blow, all through the stands for one that has won.
    private mutating func crowd() {
        guard !isStill else { return }
        let focal = max(screen.height * 0.98, screen.width * 0.62), horizon = screen.height * 0.66
        let reach = screen.width / 2 / focal / 1.25
        func seat(_ seed: UInt64, _ n: UInt64) -> ColosseumPoint {
            let turn = (ColosseumMath.chance(seed, n &* 2) * 2 - 1) * min(1.2, atan(reach * 1.62) * 1.05)
            let up = 0.125 + 0.20 * ColosseumMath.chance(seed, n &* 2 &+ 1)
            let far = cos(turn) + 0.62
            return ColosseumPoint(x: screen.width / 2 + sin(turn) / far * 1.25 * focal, y: horizon - (up - 0.16) / far * focal)
        }
        let side = ColosseumMath.clamp(focal * 0.0085, 3.4, 9)
        for n in 0..<UInt64(14) {
            let at = seat(977, n)
            let flicker = 0.55 + 0.45 * sin(time * (2.1 + 0.3 * Double(n % 5)) + Double(n) * 1.9)
            canvas.light(.farLight, .glow, at.x, at.y, side * 1.5, side * 1.5, tint: Light(1, 0.62, 0.24), alpha: 0.55 * flicker)
        }
        for cheer in war.cheers.suffix(3) where time >= cheer.start {
            for n in 0..<UInt64(8 + 60 * cheer.strength) {
                let begin = cheer.start + 0.55 * ColosseumMath.chance(cheer.seed, n &+ 900)
                let life = (time - begin) / (0.7 + 0.9 * ColosseumMath.chance(cheer.seed, n &+ 1800))
                guard life > 0, life < 1 else { continue }
                let at = seat(cheer.seed, n)
                let rise = sin(min(1, life * 1.6) * .pi / 2) * side * 0.9
                canvas.light(
                    .farLight, n % 6 == 0 ? .glint : .glow, at.x + sin(time * 7 + Double(n)) * side * 0.35, at.y - rise, side * (n % 6 == 0 ? 2.6 : 1.9),
                    side * (n % 6 == 0 ? 2.6 : 1.9), tint: cheer.tint * 0.7 + 0.3, alpha: sin(life * .pi) * (0.55 + 0.45 * cheer.strength))
            }
        }
    }

    private mutating func veil() {
        let depth = 1 - (1 - dim) * Double(look.exposure)
        guard depth > 0.004 else { return }
        canvas.put(.veil, screen.width / 2, screen.height / 2, screen.width, screen.height, color: Four(0.02, 0.012, 0, Float(depth)))
    }

    /// Fireflies over the islands, as many as there is work going on, and the odd leaf on the wind.
    private mutating func air() {
        guard !isStill else { return }
        let busy = Double(war.fighters.filter { $0.stance == .fighting || $0.stance == .meditating }.count)
        let count = Int(8 + busy * 5)
        for n in 0..<count {
            let seed = UInt64(n) &* 31 &+ 7
            let pace = 0.02 + 0.03 * ColosseumMath.chance(seed, 1)
            let life = (time * pace + ColosseumMath.chance(seed, 2)).truncatingRemainder(dividingBy: 1)
            let x = (ColosseumMath.chance(seed, 3) + 0.05 * sin(time * 0.4 + Double(n))) * screen.width
            let y = screen.height * (0.16 + 0.80 * ColosseumMath.chance(seed, 4)) - life * 90 + 14 * sin(time * 0.9 + Double(n) * 2)
            let blink = 0.4 + 0.6 * max(0, sin(time * (1.1 + ColosseumMath.chance(seed, 5)) + Double(n) * 1.7))
            let size = 5 + 7 * ColosseumMath.chance(seed, 6)
            canvas.light(
                .light, .glow, x, y, size, size, tint: Light(1, 0.86, 0.42), alpha: 0.75 * blink * sin(life * .pi) * Double(0.35 + 0.65 * look.night))
        }
    }
}
