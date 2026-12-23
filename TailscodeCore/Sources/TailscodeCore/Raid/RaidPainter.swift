import CodingAgentKit
import Foundation

/// The side of a raid that draws: it takes pages as they come, keeps what is painted once and looked at
/// often, sends the bosses' art over a little at a time, and lays out each frame. It belongs to one thread.
struct RaidPainter {
    /// Something painted a strip a frame, and what it was painted for.
    private struct Strips<Key: Equatable>: Equatable {
        var key: Key
        var width: Int
        var height: Int
        var count: Int
        var done = 0
        var isWhole: Bool { done >= count }
    }

    private struct Sky: Equatable {
        var look: ColosseumLook
        var bowl: SIMD4<Float>
        var width: Int
        var height: Int
    }

    var scene = RaidScene()
    var passage = ColosseumPassage.open
    private(set) var frame = ColosseumFrame()
    let wardrobe: RaidWardrobe
    /// The most pixels the fight is drawn in, for a GPU that is behind the times; what is read is always as fine as
    /// the screen. Nil for as many as there are.
    var budget: Double?
    /// Where what is to be heard goes, a frame at a time.
    var sounds: [RaidSoundCall] = []

    private var sky: Strips<Sky>?
    private var floor: Strips<Int>?
    private var isGround = false
    private var troops: RaidPictures.Sheet?
    private var troopRow = 0
    /// The one that is fought and the next, as far as they are on the GPU.
    private var dressings: [RaidDressing] = []
    private var sheets: [ColosseumTexture: (Int, Int)] = [:]
    private var patches: [ColosseumPatch] = []
    private var seated = 0
    private var burns = false
    private var epoch = 0.0
    private var hasStarted = false
    private var entered = -99.0
    private var cleared: Double?
    private var blooms = false
    private var lean = (from: ColosseumPoint(x: 0, y: 0), at: 0.0)
    private var walkedAt = 0.0
    private var dark = (depth: 0.0, goal: 0.0, at: 0.0)
    private var calmSince: Double?

    /// How many pixels are painted of the sky and of the floor in one frame.
    private static let strip = 90_000
    private static let slabs = 300_000
    /// The most pixels a screen has whose floor is as fine as it can be seen at three quarters of the size.
    private static let small = 4_000_000
    private static let dusk = 256
    /// The most pixels the boss is drawn in: past that nobody sees more of it, and four samples of each are
    /// a lot of memory.
    private static let most = 5_200_000.0

    init(wardrobe: RaidWardrobe = RaidWardrobe()) { self.wardrobe = wardrobe }

    mutating func lose() {
        sky = nil
        floor = nil
        isGround = false
        troops = nil
        troopRow = 0
        dressings = []
        sheets = [:]
        cleared = nil
        scene.facesAt = -9
        scene.rig = nil
        scene.hasTroops = false
        scene.board.stands = [:]
    }

    mutating func leans(to goal: ColosseumPoint, at time: Double) {
        let k = 1 - exp(-max(0, min(0.1, time - lean.at)) * 5)
        lean = (ColosseumPoint.mix(lean.from, goal, k), time)
        scene.board.lean = lean.from
    }

    /// Goes on the way the view is pushed, and stays there.
    mutating func walks(_ push: ColosseumPoint, resets: Bool, at time: Double) {
        let passed = ColosseumMath.clamp(time - walkedAt, 0, 0.1)
        walkedAt = time
        if resets || scene.isStill { scene.walk = ColosseumPoint(x: 0, y: 0) }
        guard !scene.isStill else { return }
        scene.isWalked = push.x != 0 || push.y != 0
        scene.walk.x = ColosseumMath.clamp(scene.walk.x + push.x * passed * Self.stride, -1, 1)
        scene.walk.y = ColosseumMath.clamp(scene.walk.y + push.y * passed * Self.stride, -1, 1)
    }

    /// How much of the way from the middle to an end a whole push goes in a second.
    private static let stride = 1.8

    /// Goes dark when it is asked to, or once nobody has been at work or near for as long as the style says.
    mutating func dims(stirred: Double, rests: Double?, at time: Double) {
        let quiet = scene.board.style.dimAfter.flatMap { after in calmSince.map { max($0, stirred) + after } }
        let goal = (rests ?? quiet).map { time >= $0 ? 1.0 : 0.0 } ?? 0
        let eased = 1 - exp(-max(0, time - dark.at) * (goal > dark.depth ? (rests == nil ? 0.8 : 3) : 6))
        dark = (dark.depth + (goal - dark.depth) * eased, goal, time)
        if abs(dark.goal - dark.depth) < 0.004 { dark.depth = dark.goal }
        scene.board.dim = dark.depth * 0.66
        scene.board.attended = scene.isStill ? 1 : 1 - 0.62 * ColosseumMath.smooth((time - stirred - 6) / 0.8)
    }

    mutating func take(_ page: ColosseumPage, palette: WallPalette, source: Palette, style: ColosseumStyle, tempo: some RaidTempo, at time: Double) {
        calmSince = page.layout.isCamp ? calmSince ?? time : nil
        let turned = scene.board.page?.layout.screen != page.layout.screen
        scene.board.palette = palette
        scene.board.source = source
        scene.board.look = page.look
        scene.board.style = style
        patches += page.patches
        let soldiers = page.wall.tiles.reduce(0) { $0 + $1.workers.count { RaidSoldier.serves($0) } }
        scene.sight = RaidSight.make(page.layout, crowd: RaidSight.crowd(soldiers, was: scene.sight.crowd))
        if !hasStarted {
            hasStarted = true
            entered = time
            blooms = passage.openness(at: time) > 0.04 && passage.openness(at: time) < 1
            epoch = time - 16
        }
        for isle in page.layout.isles { scene.board.stands[isle.slot] = ColosseumStand(isle: isle, rises: -99) }
        for slot in scene.board.stands.keys where page.layout.isle(slot) == nil { scene.board.stands[slot] = nil }
        let first = scene.board.page == nil
        scene.board.page = page
        scene.board.print.read(page, at: time, cuts: first || turned)
        scene.battle.isReady = isReady(scene.battle.boss)
        scene.battle.stand(still: style.fight == .still, at: time, tempo: tempo)
        scene.battle.read(muster(page), palette: palette, field: scene.sight.field, at: time, tempo: tempo)
        if first || turned { scene.lens.reset() }
    }

    /// The sessions of a page as they are to stand: in the order of their plates.
    private func muster(_ page: ColosseumPage) -> [RaidMuster] {
        guard !page.layout.isCamp else { return [] }
        let tiles = Dictionary(page.wall.tiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return page.layout.isles.compactMap { isle in page.seats.agent(in: isle.slot).flatMap { tiles[$0] }.map { RaidMuster(slot: isle.slot, tile: $0) } }
    }

    private func isReady(_ boss: RaidBoss) -> Bool { dressings.contains { $0.boss == boss && $0.isWhole } || wardrobe.isMissing(boss) }

    /// Lays out the frame of `time`; false while no page has come.
    mutating func paint(at time: Double, tempo: some RaidTempo) -> Bool {
        guard let page = scene.board.page else { return false }
        if time - epoch > 6400 { epoch += 2000 * .pi }
        frame.clear()
        let screen = page.layout.screen
        frame.width = screen.pixelWidth
        frame.height = screen.pixelHeight
        scene.battle.isReady = isReady(scene.battle.stage == .spoils ? scene.battle.next : scene.battle.boss)
        scene.battle.advance(to: time, tempo: tempo)
        dress()
        sounds += scene.battle.sounds
        scene.battle.sounds.removeAll(keepingCapacity: true)
        scene.count = tempo.count(at: time)
        scene.time = time
        scene.board.time = time
        scene.mood.go(to: scene.battle, at: time)
        scene.look(at: time, lean: scene.board.lean)
        stand(at: time)
        light(page, at: time)
        frame.patches = patches
        patches = []
        target(.words, page.sheet.width, page.sheet.height)
        grind()
        pave()
        paintSky(page)
        faces(at: time)
        cast()
        let coarse = ColosseumPainter.coarseness(scale: screen.scale)
        target(.light, max(8, frame.width / coarse), max(8, frame.height / coarse), deep: true)
        scene.draw(at: time)
        burn()
        if cleared == nil, isPainted { cleared = max(time, entered + 0.10) }
        reveal(screen, at: time)
        return true
    }

    /// Whether everything that is there from the first is, or never will be.
    private var isPainted: Bool {
        guard sky?.isWhole ?? false, floor?.isWhole ?? false, scene.hasTroops || wardrobe.hasNoArmy else { return false }
        return scene.rig != nil || wardrobe.isMissing(scene.battle.boss)
    }

    /// Sees to it that the one that is fought and the next are there, and sends what is missing of them.
    private mutating func dress() {
        let now = scene.battle.boss, next = scene.battle.next
        dressings.removeAll { $0.boss != now && $0.boss != next }
        for boss in [now, next] where !dressings.contains(where: { $0.boss == boss }) {
            guard boss == now || isReady(now), let model = wardrobe.model(boss, isSmall: budget != nil) else { continue }
            let side = dressings.first.map { 1 - $0.side } ?? 0
            dressings.append(RaidDressing(model, boss: boss, side: side))
        }
        wardrobe.keep(Set([now, next]).subtracting(dressings.map(\.boss)))
        if let index = dressings.firstIndex(where: { !$0.isWhole }) { dressings[index].send(into: &frame, all: wardrobe.isPatient) }
        for dressing in dressings {
            for (texture, size) in dressing.sizes { sheets[texture] = size }
        }
        scene.rig = dressings.first { $0.boss == now && $0.isWhole }?.rig
        recruits()
    }

    /// Sends the soldiers' pictures over, once.
    private mutating func recruits() {
        guard !scene.hasTroops else { return }
        troops = troops ?? wardrobe.army()
        guard let troops else { return }
        let rows = min(troops.height - troopRow, wardrobe.isPatient ? troops.height : max(1, 1_600_000 / (troops.width * 4)))
        let stride = troops.width * 4, ends = troopRow + rows >= troops.height
        frame.pictures.append(
            ColosseumPicture(
                texture: .troops, width: troops.width, height: troops.height, row: troopRow, rows: rows, pixels: troops.pixels.part(troopRow * stride, rows * stride), ends: ends))
        troopRow += rows
        scene.hasTroops = ends
        if ends { self.troops = nil }
    }

    /// Where every bone of the boss is now.
    private mutating func stand(at time: Double) {
        guard let rig = scene.rig else { return scene.standing = RaidMotion.Standing() }
        scene.standing = RaidMotion.stand(scene.battle, rig: rig, at: time, count: scene.count, turned: scene.sight.turn)
        rig.skin(scene.standing.frames, into: &frame.bones)
    }

    private mutating func light(_ page: ColosseumPage, at time: Double) {
        let screen = page.layout.screen, wide = Float(frame.width), tall = Float(frame.height), rest = scene.sight.camera, mood = scene.mood
        page.look.apply(to: &frame.uniforms)
        frame.uniforms.screen = SIMD4(wide, tall, Float(screen.scale), Float(time - epoch))
        frame.uniforms.camera = SIMD4()
        frame.uniforms.wind = SIMD4(0, scene.isStill ? 0 : 1, 0, 1)
        frame.uniforms.bowl = SIMD4(rest.center.x, rest.center.y, rest.focal, rest.eye.y / 21.4)
        frame.uniforms.mood = SIMD4(page.look.lampX * wide, rest.center.y + page.look.lampY * rest.focal, min(0.047, 0.062 * wide / rest.focal), 1)
        scene.camera.apply(to: &frame.uniforms)
        let yaw = scene.camera.yaw, from = RaidPlace(-0.52 * cos(yaw) + 0.55 * sin(yaw), 0.68, 0.52 * sin(yaw) + 0.55 * cos(yaw)).way
        frame.uniforms.sun = SIMD4(from, 1.7 * mood.lit)
        let ambient = page.look.ambient * (0.35 + 0.75 * mood.lit) + mood.fog * 0.5
        frame.uniforms.ambient = SIMD4(ambient, 0)
        frame.uniforms.torch = SIMD4(page.look.torch * (0.30 + 0.70 * mood.far), 0)
        let at = scene.duskAt
        frame.uniforms.dusk = SIMD4(at.x, at.z, 1 / RaidScene.dusk, 1 / RaidScene.dusk)
        frame.uniforms.pit = (
            SIMD4(ColosseumFloat.linear(mood.stone) * 1.6, 0), SIMD4(ColosseumFloat.linear(mood.glow), mood.runes),
            SIMD4(ColosseumFloat.linear(mood.rim), 2.1 * (0.5 + 0.5 * mood.lit)), SIMD4(scene.isStill ? 0 : mood.cheer, mood.fog.x, mood.fog.y, mood.fog.z)
        )
        spells(at: time)
    }

    /// The four brightest things near the boss, which light it from where they are.
    private mutating func spells(at time: Double) {
        var lights: [(gain: Float, at: RaidPlace, fades: Float, tint: SIMD3<Float>)] = []
        for strike in scene.battle.strikes {
            let age = Float(time - strike.lands), before = Float(strike.lands - strike.begins)
            guard age > -before * 0.5 else { continue }
            let k = age < 0 ? (1 + age / (before * 0.5)) * 0.35 : exp(-age * 6)
            let gain = k * (0.18 + 1.5 * Float(strike.weight)) * (strike.kind == .finisher ? 3 : 1)
            guard gain > 0.05 else { continue }
            lights.append((gain, strike.to + RaidPlace(0, 0.1, 0.75), strike.kind == .finisher ? 0.7 : 1.7, ColosseumFloat.linear(strike.tint * 0.35 + strike.element.glow * 0.65)))
        }
        for cast in scene.battle.casts where time >= cast.begins {
            let share = Float(cast.share(at: time)), over = Float(time - (cast.lands.last ?? cast.ends))
            let gain = 1.9 * share * (over > 0 ? exp(-over * 4) : 1)
            guard gain > 0.05 else { continue }
            let isMouth = cast.attack.form == .breath || cast.attack.form == .roar
            let at = isMouth ? scene.spot("head", RaidPlace(0, 0, 0.3)) : (scene.spot("handL") + scene.spot("handR")) * 0.5
            lights.append((gain, at + RaidPlace(0, 0, 0.35), 1.6, ColosseumFloat.linear(cast.attack.element.glow)))
        }
        if let one = scene.battle.heroes.first(where: { $0.act.move == .finisher && time < ($0.act.lands.first ?? 0) }) {
            let k = Float(ColosseumMath.smooth((time - one.act.begins) / 0.8))
            lights.append((3.4 * k, one.place + RaidPlace(0, 1.6, -0.6), 0.10, ColosseumFloat.linear(one.guise.glow)))
        }
        lights.sort { $0.gain > $1.gain }
        func spot(_ n: Int) -> (SIMD4<Float>, SIMD4<Float>) {
            guard n < lights.count else { return (SIMD4(0, 0, 0, 1), SIMD4()) }
            return (SIMD4(lights[n].at, lights[n].fades), SIMD4(lights[n].tint, min(6, lights[n].gain)))
        }
        let four = (0..<4).map(spot)
        frame.uniforms.spot = (four[0].0, four[1].0, four[2].0, four[3].0)
        frame.uniforms.tint = (four[0].1, four[1].1, four[2].1, four[3].1)
    }

    private mutating func target(_ texture: ColosseumTexture, _ width: Int, _ height: Int, deep: Bool = false, shrinks: Bool = false) {
        frame.targets.append(ColosseumFrame.Target(texture: texture, width: width, height: height, isDeep: deep, shrinks: shrinks))
        sheets[texture] = (width, height)
    }

    private func whole(color: SIMD4<Float>, m: SIMD4<Float> = SIMD4(), a: SIMD4<Float>, b: SIMD4<Float> = SIMD4()) -> ColosseumQuad {
        let wide = Float(frame.width), tall = Float(frame.height)
        return ColosseumQuad(rect: SIMD4(wide / 2, tall / 2, wide, tall), m: m, color: color, a: a, b: b)
    }

    private mutating func paint(
        _ quad: ColosseumQuad, _ program: ColosseumProgram, _ blend: ColosseumBatch.Blend = .replace, into texture: ColosseumTexture, clears: Bool = false,
        textures: RaidCanvas.Textures = (.frame, .frame, .frame), scissor: (Int32, Int32, Int32, Int32) = (0, 0, 0, 0)
    ) {
        let first = frame.batches.count
        ColosseumCanvas.batch([quad], program: program, blend: blend, textures: textures, into: &frame)
        frame.passes.append(ColosseumPass(texture, clears: clears, first: first, count: 1, scissor: scissor))
    }

    private mutating func grind() {
        target(.grit, 257, 257)
        guard !isGround else { return }
        isGround = true
        paint(whole(color: SIMD4(), a: SIMD4()), .grit, into: .grit, clears: true)
    }

    /// How large the floor is painted on a side, which is settled once: nobody sees more of it than this.
    private var slab: Int { budget != nil ? 1024 : (frame.width * frame.height > Self.small ? 2048 : 1536) }

    /// The pit's floor, laid once, some of it every frame.
    private mutating func pave() {
        let side = floor?.width ?? slab
        target(.pit, side, side, shrinks: true)
        var laid = floor ?? Strips(key: 0, width: side, height: side, count: wardrobe.isPatient ? 1 : max(1, side * side / Self.slabs))
        guard !laid.isWhole else { return }
        let top = side * laid.done / laid.count, bottom = side * (laid.done + 1) / laid.count
        paint(whole(color: SIMD4(), a: SIMD4(RaidScene.pit, 3.4, 0, 0)), .floor, into: .pit, scissor: (0, Int32(top), Int32(side), Int32(max(1, bottom - top))))
        laid.done += 1
        if laid.isWhole { frame.passes.append(ColosseumPass(shrinking: .pit)) }
        floor = laid
    }

    /// The bowl as it is seen from where the camera rests, and some way to either side.
    private mutating func paintSky(_ page: ColosseumPage) {
        let bowl = scene.sight.bowl, coarse = (scene.board.screen.scale > 2.5 ? 2.5 : 2) / Float(share), wide = max(8, Int(bowl.z / coarse)), tall = max(8, Int(bowl.w / coarse))
        let wanted = Sky(look: page.look, bowl: bowl, width: wide, height: tall)
        if sky?.key != wanted {
            let count = wardrobe.isPatient ? 1 : max(1, min(24, Int((Double(wide * tall) / Double(Self.strip)).rounded(.up))))
            sky = Strips(key: wanted, width: wide, height: tall, count: count)
        }
        target(.sky, wide, tall)
        guard var up = sky, !up.isWhole else { return }
        let top = tall * up.done / up.count, bottom = tall * (up.done + 1) / up.count
        paint(
            whole(color: SIMD4(), m: SIMD4(0, 0, 1, 0), a: SIMD4(1.1 * frame.uniforms.screen.z, bowl.x, bowl.y, 1), b: SIMD4(bowl.z, bowl.w, 0, 0)), .sky, into: .sky,
            scissor: (0, Int32(top), Int32(wide), Int32(max(1, bottom - top))))
        up.done += 1
        sky = up
    }

    private mutating func faces(at time: Double) {
        let size = scene.faceSize, screen = scene.board.screen
        let sheet = ColosseumFaceSheet(size: size, scale: screen.scale, seats: scene.seats, helpers: 0), seating = scene.seating
        let grew = sheet != scene.sheet || sheets[.faces] == nil || seating != seated
        seated = seating
        scene.sheet = sheet
        target(.faces, sheet.width, sheet.height)
        let hearth = ColosseumFireSheet(size: size, scale: screen.scale, seats: scene.seats)
        burns = scene.isStill || hearth != scene.hearth || sheets[.fires] == nil
        scene.hearth = hearth
        target(.fires, hearth.width, hearth.height)
        guard scene.wantsFaces(at: time) || grew else { return }
        burns = true
        scene.drawFaces(at: time)
        let first = frame.fills.count
        frame.points.append(contentsOf: scene.outliner.points)
        frame.fills.append(contentsOf: scene.outliner.fills)
        frame.passes.append(ColosseumPass(filling: .faces, first: first, count: frame.fills.count - first))
    }

    private mutating func burn() {
        guard burns, !scene.fires.isEmpty else { return }
        let first = frame.batches.count
        ColosseumCanvas.batch(scene.fires, program: .aura, blend: .replace, textures: (.frame, .frame, .grit), into: &frame)
        frame.passes.append(ColosseumPass(.fires, clears: true, first: first, count: 1))
    }

    /// The boss itself, what glows of it, smoothed, and the shadow it throws, smoothed.
    private mutating func cast() {
        guard let dressing = dressings.first(where: { $0.boss == scene.battle.boss && $0.isWhole }), scene.standing.gone < 1 else { return }
        let box = scene.sight.frame, fit = min(share, (Self.most / Double(box.width * box.height)).squareRoot()), standing = scene.standing
        target(.boss, max(8, Int(Double(box.width) * fit)), max(8, Int(Double(box.height) * fit)))
        let small = (max(8, box.width / 5), max(8, box.height / 5))
        target(.ember, small.0, small.1, deep: true)
        target(.haze, small.0, small.1, deep: true)
        let traits = scene.battle.traits, count = dressing.rig.figure.count, textures = dressing.textures
        let glow = SIMD4(traits.shine * standing.shine, 0, standing.slip * 0.03 * scene.live, frame.uniforms.screen.w)
        let first = frame.draws.count
        for (program, bright) in [(ColosseumProgram.boss, Float(1)), (.ember, 1)] {
            frame.draws.append(
                ColosseumDraw(
                    program, mold: dressing.side, count: count, bones: 0, textures: textures, color: standing.flash, m: SIMD4(0, 0, 1, standing.hidden * 0.7), a: scene.sight.crop,
                    b: glow * SIMD4(bright, 1, 1, 1)))
        }
        frame.passes.append(ColosseumPass(figures: .boss, first: first, count: 1))
        frame.passes.append(ColosseumPass(figures: .ember, first: first + 1, count: 1))
        let px = SIMD2(1 / Float(small.0), 1 / Float(small.1))
        paint(whole(color: SIMD4(1, 1, 1, 1), a: SIMD4(px.x * 1.4, 0, 0, 0)), .blur, into: .haze, clears: true, textures: (.ember, .frame, .frame))
        paint(whole(color: SIMD4(1, 1, 1, 1), a: SIMD4(0, px.y * 1.4, 0, 0)), .blur, into: .ember, clears: true, textures: (.haze, .frame, .frame))
        target(.shadow, Self.dusk, Self.dusk)
        target(.dusk, Self.dusk, Self.dusk)
        frame.draws.append(ColosseumDraw(.shadow, mold: dressing.side, count: count, bones: 0))
        frame.passes.append(ColosseumPass(flat: .shadow, first: first + 2, count: 1))
        let soft = 1.6 / Float(Self.dusk)
        paint(whole(color: SIMD4(1, 1, 1, 1), a: SIMD4(soft, 0, 0, 0)), .blur, into: .dusk, clears: true, textures: (.shadow, .frame, .frame))
        paint(whole(color: SIMD4(1, 1, 1, 1), a: SIMD4(0, soft, 0, 0)), .blur, into: .shadow, clears: true, textures: (.dusk, .frame, .frame))
    }

    /// How large the fight is drawn, as a share of the screen: whole unless that saves something worth having.
    private var share: Double {
        guard let budget else { return 1 }
        let share = (budget / Double(max(1, frame.width * frame.height))).squareRoot()
        return share < 0.92 ? max(0.5, share) : 1
    }

    /// The world itself when it is all there is, else the world in its globe over whatever the client shows
    /// behind it.
    private mutating func reveal(_ screen: ColosseumScreen, at time: Double) {
        let mist = cleared.map { 1 - ColosseumMath.smooth((time - $0) / 0.42) } ?? 1
        frame.isWhole = passage.isOpen(at: time) && (!passage.fades || mist == 0)
        if frame.isWhole {
            if mist > 0 {
                scene.canvas.stand(
                    .top, .veil, textures: (.frame, .frame, .grit), Float(frame.width) / 2, Float(frame.height) / 2, Float(frame.width), Float(frame.height),
                    color: SIMD4(scene.mood.fog * 0.3, Float(mist)))
            }
            let share = share
            guard share < 1 else { return scene.canvas.write(into: &frame, target: .frame) }
            target(.fight, max(8, Int(Double(frame.width) * share)), max(8, Int(Double(frame.height) * share)))
            return scene.canvas.write(into: &frame, lifted: whole(color: SIMD4(), a: SIMD4()))
        }
        target(.world, frame.width, frame.height)
        scene.canvas.write(into: &frame, target: .world)
        let iris = passage.iris(at: time, on: screen, grown: blooms ? ColosseumMath.smooth((time - entered) / 0.24) : 1), scale = Float(screen.scale)
        frame.uniforms.iris = SIMD4(Float(iris.center.x) * scale, Float(iris.center.y) * scale, Float(iris.radius) * scale, Float(iris.glass))
        let first = frame.batches.count
        ColosseumCanvas.batch([whole(color: SIMD4(0, 0, 0, Float(iris.dusk)), a: SIMD4())], program: .veil, blend: .replace, into: &frame)
        ColosseumCanvas.batch(
            [
                whole(
                    color: SIMD4(1, 1, 1, Float(passage.fades ? iris.alpha * (1 - mist) : iris.alpha)), a: SIMD4(passage.fades ? 0 : Float(mist), Float(iris.halo), 0, 0))
            ], program: .globe, blend: .over, textures: (.world, .frame, .grit), into: &frame)
        frame.passes.append(ColosseumPass(.frame, clears: true, first: first, count: frame.batches.count - first))
    }

    /// The last touches of a frame: the dark between two rooms, and what the other one leaves behind.
    mutating func finish(dark: Double, dropping leaves: [ColosseumTexture]) {
        frame.darken(dark)
        frame.drop(leaves)
    }

    /// How soon the next frame is worth drawing.
    func pace(at time: Double) -> ColosseumPace {
        if passage.moves(at: time) || cleared == nil || time - entered < 2 || scene.board.held != nil || scene.board.print.moves(at: time) { return .full }
        if dark.depth != dark.goal { return dark.goal == 0 ? .full : .calm }
        if scene.isStill { return .still }
        if scene.battle.stage == .camp { return dark.goal == 1 ? .drowsy : (time - scene.battle.since < 2 ? .full : .calm) }
        return dark.goal == 1 ? .calm : .full
    }
}
