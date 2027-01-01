import CodingAgentKit
import Foundation

/// The side of the hunt that draws: it takes pages as they come, sends the steppe and the tiger's pictures over a little at
/// a time, and lays out each frame. It belongs to one thread.
struct HuntPainter {
    var scene = HuntScene()
    var passage = ColosseumPassage.open
    /// How large the picture is that the window it came out of left behind.
    var still: (width: Int, height: Int)?
    private(set) var frame = ColosseumFrame()
    let shelf: HuntShelf
    /// Everybody who is sculpted, as far as they are on the GPU.
    let troupe: ColosseumCast
    private let film: TigerStage
    private var hands = ColosseumStageHand()
    /// The painting that is on the GPU, and the one on its way there.
    private var land: HuntShelf.Wanted?
    private var landing: (wanted: HuntShelf.Wanted, sheet: RaidPictures.Sheet, row: Int)?
    /// Whether there is no painting to be had for this screen.
    private var isLandless = false
    private var isGround = false
    private var sheets: [ColosseumTexture: (Int, Int)] = [:]
    private var patches: [ColosseumPatch] = []
    private var seated = 0
    private var burns = false
    private var shining = ColosseumShining()
    private var epoch = 0.0
    private var hasStarted = false
    private var entered = -99.0
    private var cleared: Double?
    private var blooms = false
    private var lean = (from: ColosseumPoint(x: 0, y: 0), at: 0.0)
    private var dark = (depth: 0.0, goal: 0.0, at: 0.0)
    private var calmSince: Double?
    /// Whether it comes up out of the dark between two rooms, which hides all the mist would.
    var isOutOfTheDark = false

    init(shelf: HuntShelf = HuntShelf(), troupe: ColosseumCast = ColosseumCast()) {
        self.shelf = shelf
        self.troupe = troupe
        film = TigerStage(isPatient: shelf.isPatient)
    }

    mutating func lose() {
        hands = ColosseumStageHand()
        land = nil
        landing = nil
        isGround = false
        sheets = [:]
        cleared = nil
        film.lose()
        scene.showing = nil
        scene.hand.facesAt = -9
        scene.hand.board.stands = [:]
    }

    mutating func leans(to goal: ColosseumPoint, at time: Double) {
        let k = 1 - exp(-max(0, min(0.1, time - lean.at)) * 5)
        lean = (ColosseumPoint.mix(lean.from, goal, k), time)
        scene.hand.board.lean = lean.from
    }

    /// Goes dark when it is asked to, or once nobody has been at work or near for as long as the style says.
    mutating func dims(stirred: Double, rests: Double?, at time: Double) {
        let quiet = scene.hand.board.style.dimAfter.flatMap { after in calmSince.map { max($0, stirred) + after } }
        let goal = (rests ?? quiet).map { time >= $0 ? 1.0 : 0.0 } ?? 0
        let eased = 1 - exp(-max(0, time - dark.at) * (goal > dark.depth ? (rests == nil ? 0.8 : 3) : 6))
        dark = (dark.depth + (goal - dark.depth) * eased, goal, time)
        if abs(dark.goal - dark.depth) < 0.004 { dark.depth = dark.goal }
        scene.hand.board.dim = dark.depth * 0.66
        scene.hand.board.attended = scene.hand.isStill ? 1 : 1 - 0.62 * ColosseumMath.smooth((time - stirred - 6) / 0.8)
    }

    mutating func take(_ page: ColosseumPage, palette: WallPalette, source: Palette, style: ColosseumStyle, at time: Double) {
        calmSince = page.layout.isCamp ? calmSince ?? time : nil
        let first = scene.hand.board.page == nil, turned = scene.hand.board.page?.layout.screen != page.layout.screen
        scene.hand.board.palette = palette
        scene.hand.board.source = source
        scene.hand.board.look = page.look
        scene.hand.board.style = style
        patches += page.patches
        let muster = muster(page)
        scene.turn(to: HuntSight.make(page.layout, agents: muster.count), cuts: first || turned)
        if !hasStarted {
            hasStarted = true
            entered = time
            blooms = passage.openness(at: time) > 0.04 && passage.openness(at: time) < 1
            epoch = time - 16
        }
        for isle in page.layout.isles { scene.hand.board.stands[isle.slot] = ColosseumStand(isle: isle, rises: -99) }
        for slot in scene.hand.board.stands.keys where page.layout.isle(slot) == nil { scene.hand.board.stands[slot] = nil }
        scene.hand.board.page = page
        scene.hand.board.print.read(page, at: time, cuts: first || turned)
        equip()
        scene.war.read(muster, palette: palette, field: scene.sight.field, still: style.fight == .still, at: time)
        if turned { scene.reset() }
    }

    /// The sessions of a page as they are to stand: in the order of their plates.
    private func muster(_ page: ColosseumPage) -> [RaidMuster] {
        guard !page.layout.isCamp else { return [] }
        let tiles = Dictionary(page.wall.tiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return page.layout.isles.compactMap { isle in page.seats.agent(in: isle.slot).flatMap { tiles[$0] }.map { RaidMuster(slot: isle.slot, tile: $0) } }
    }

    /// Lays out the frame of `time`; false while no page has come.
    mutating func paint(at time: Double) -> Bool {
        guard let page = scene.hand.board.page else { return false }
        if time - epoch > 6400 { epoch += 2000 * .pi }
        frame.clear()
        let screen = page.layout.screen
        frame.width = screen.pixelWidth
        frame.height = screen.pixelHeight
        stock(for: scene.sight.painting, isGlimpse: screen.isGlimpse)
        scene.hasLand = sheets[.steppe] != nil
        scene.war.advance(to: time)
        scene.hand.time = time
        scene.hand.board.time = time
        scene.hand.count = time * 2
        scene.look(at: time)
        light(page, at: time)
        frame.patches = patches
        patches = []
        target(.words, page.sheet.width, page.sheet.height)
        grind()
        faces(at: time)
        let coarse = ColosseumPainter.coarseness(scale: screen.scale), lit = (max(8, frame.width / coarse), max(8, frame.height / coarse))
        let shines = shining.take(at: time, isBusy: scene.hand.facesAt == time, isNew: sheets[.light].map { $0 != lit } ?? true, isGlimpse: screen.isGlimpse)
        target(.light, lit.0, lit.1, deep: true)
        scene.draw(at: time)
        if let showing = scene.showing { frame.uniforms.spot = showing.spots }
        burn()
        if cleared == nil, isStocked, passage.isWaiting || troupe.isReady || time - entered > ColosseumPainter.waits { cleared = passage.window == nil ? max(time, entered + 0.10) : time }
        reveal(screen, at: time, shines: shines)
        return true
    }

    /// Whether all that only the hunt is drawn from is there, or never will be.
    var isStocked: Bool { (land != nil || isLandless) && (scene.showing != nil || shelf.hasNoFilms) }
    /// Whether everything that is there from the first has been painted.
    var isPainted: Bool { cleared != nil }

    /// Makes ready what only the hunt is drawn from, a little in each frame of the room that is still looked into. None of
    /// it is anything that room is drawn from.
    mutating func prepare(for layout: ColosseumLayout, within other: inout ColosseumFrame) {
        frame.clear()
        frame.width = layout.screen.pixelWidth
        frame.height = layout.screen.pixelHeight
        stock(for: HuntSight.make(layout, agents: 1).painting, isGlimpse: layout.screen.isGlimpse)
        other.begin(with: frame)
    }

    private mutating func equip() { if scene.war.reels == nil { scene.war.equip(shelf.films()) } }

    /// Sees to it that the painting that fits this screen is there, a few rows a frame, or all at once where another is
    /// still seen, and that both of the pictures the tiger is seen between now are.
    private mutating func stock(for wanted: HuntShelf.Wanted, isGlimpse: Bool) {
        if (landing?.wanted ?? land)?.does(for: wanted) != true {
            landing = shelf.land(wanted).map { (wanted, $0, 0) }
            isLandless = shelf.isMissing(wanted)
        }
        if var one = landing {
            let all = shelf.isPatient || land != nil, stride = one.sheet.width * 4
            let rows = min(one.sheet.height - one.row, all ? one.sheet.height : max(1, RaidDressing.load * (cleared == nil ? 2 : 1) / stride)), ends = one.row + rows >= one.sheet.height
            frame.pictures.append(
                ColosseumPicture(
                    texture: .steppe, width: one.sheet.width, height: one.sheet.height, row: one.row, rows: rows, pixels: one.sheet.pixels.part(one.row * stride, rows * stride), ends: ends,
                    part: (0, one.sheet.width)))
            sheets[.steppe] = (one.sheet.width, one.sheet.height)
            one.row += rows
            landing = ends ? nil : one
            if ends { land = one.wanted }
        }
        equip()
        guard let reels = scene.war.reels else { return }
        film.isSmall = isGlimpse || isFar
        scene.war.tiger.play.most = isGlimpse ? 36 : 72
        let play = scene.war.tiger.play
        scene.showing = film.send(play.view(of: reels), of: reels, coming: play.coming(4, of: reels), into: &frame)
    }

    /// Whether the tiger is seen so small that the films for a small window are as fine as it, which it stays until it is
    /// clearly larger.
    private var isFar: Bool {
        guard frame.width > 0, scene.hand.board.page != nil else { return film.isSmall }
        return scene.sight.camera.sees(RaidPlace()).unit * HuntField.tiger < (film.isSmall ? 150 : 130)
    }

    /// The light of a night with the moon low over the steppe, whatever the hour is where the person sits.
    private mutating func light(_ page: ColosseumPage, at time: Double) {
        let screen = page.layout.screen, wide = Float(frame.width), tall = Float(frame.height), rest = scene.sight.camera, moon = scene.sight.moon
        page.look.apply(to: &frame.uniforms)
        frame.uniforms.screen = SIMD4(wide, tall, Float(screen.scale), Float(time - epoch))
        frame.uniforms.camera = SIMD4()
        frame.uniforms.wind = SIMD4(0, scene.hand.isStill ? 0 : 1, 0, 1)
        scene.hand.camera.apply(to: &frame.uniforms)
        let camera = scene.hand.camera, shift = camera.center - rest.center
        frame.uniforms.bowl = SIMD4(camera.center.x, camera.center.y, camera.focal, rest.eye.y / 21.4)
        frame.uniforms.mood = SIMD4(moon.x + shift.x, moon.y + shift.y, max(1, moon.z), 1)
        frame.uniforms.key = SIMD4(Self.moonlight, 0)
        frame.uniforms.ambient = SIMD4(Self.dusk, 0)
        frame.uniforms.sun = SIMD4(RaidPlace((moon.x - rest.center.x) / max(1, tall), 0.6, -0.5).way, 1)
    }

    private static let moonlight = SIMD3<Float>(1.05, 1.42, 1.44), dusk = SIMD3<Float>(0.62, 0.74, 0.80)

    private mutating func target(_ texture: ColosseumTexture, _ width: Int, _ height: Int, deep: Bool = false) {
        frame.targets.append(ColosseumFrame.Target(texture: texture, width: width, height: height, isDeep: deep, shrinks: false))
        sheets[texture] = (width, height)
    }

    private func whole(color: SIMD4<Float>, a: SIMD4<Float>) -> ColosseumQuad {
        let wide = Float(frame.width), tall = Float(frame.height)
        return ColosseumQuad(rect: SIMD4(wide / 2, tall / 2, wide, tall), m: SIMD4(), color: color, a: a, b: SIMD4())
    }

    private mutating func grind() {
        target(.grit, 257, 257)
        guard !isGround else { return }
        isGround = true
        let first = frame.batches.count
        ColosseumCanvas.batch([whole(color: SIMD4(), a: SIMD4())], program: .grit, blend: .replace, into: &frame)
        frame.passes.append(ColosseumPass(.grit, clears: true, first: first, count: 1))
    }

    private mutating func faces(at time: Double) {
        let size = scene.hand.faceSize, screen = scene.hand.board.screen
        let sheet = ColosseumFaceSheet(size: size, scale: screen.scale, seats: scene.hand.seats, helpers: 0), seating = scene.hand.seating
        let grew = sheet != scene.hand.sheet || sheets[.faces] == nil || seating != seated
        seated = seating
        scene.hand.sheet = sheet
        target(.faces, sheet.width, sheet.height)
        let hearth = ColosseumFireSheet(size: size, scale: screen.scale, seats: scene.hand.seats)
        burns = scene.hand.isStill || hearth != scene.hand.hearth || sheets[.fires] == nil
        scene.hand.hearth = hearth
        target(.fires, hearth.width, hearth.height)
        troupe.send(scene.hand.calls, into: &frame, hurries: cleared == nil, at: time)
        if scene.hand.wantsFaces(at: time) || grew || hands.turn != troupe.turn {
            burns = true
            scene.hand.drawFaces(at: time, from: troupe)
            hands.draw(scene.hand.outliner, scene.hand.casting, on: sheet, turn: troupe.turn, into: &frame)
        }
        if !scene.hand.casting.isEmpty { target(.casting, ColosseumCasting.width(on: sheet), sheet.height) }
    }

    private mutating func burn() {
        guard burns, !scene.hand.fires.isEmpty else { return }
        let first = frame.batches.count
        ColosseumCanvas.batch(scene.hand.fires, program: .aura, blend: .replace, textures: (.frame, .frame, .grit), into: &frame)
        frame.passes.append(ColosseumPass(.fires, clears: true, first: first, count: 1))
    }

    /// The world itself when it is all there is, else the world in its globe over whatever the client shows behind it.
    private mutating func reveal(_ screen: ColosseumScreen, at time: Double, shines: Bool) {
        let mist = mist(at: time)
        frame.isWhole = passage.isOpen(at: time) && (!passage.fades || mist == 0)
        if frame.isWhole {
            if mist > 0 {
                scene.hand.canvas.stand(
                    .top, .veil, textures: (.frame, .frame, .grit), Float(frame.width) / 2, Float(frame.height) / 2, Float(frame.width), Float(frame.height),
                    color: SIMD4(0.02, 0.05, 0.06, Float(mist)))
            }
            return scene.hand.canvas.write(into: &frame, target: .frame, shines: shines)
        }
        target(.world, frame.width, frame.height)
        guard !passage.isWaiting else { return frame.rest() }
        scene.hand.canvas.write(into: &frame, target: .world)
        let grown = blooms ? ColosseumMath.smooth((time - entered) / 0.24) : 1
        if let pane = passage.pane(at: time, on: screen, grown: grown), let window = passage.window {
            return frame.show(pane, of: window, on: screen, mist: mist, still: still)
        }
        let iris = passage.iris(at: time, on: screen, grown: grown), scale = Float(screen.scale)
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

    /// How much of it is still hidden: all of it until everything is painted, and nothing of a pane that set out after that.
    func mist(at time: Double) -> Double { cleared.map { isOutOfTheDark || (passage.window != nil && $0 <= passage.setsOut) ? 0 : 1 - ColosseumMath.smooth((time - $0) / (passage.window == nil ? 0.42 : 0.24)) } ?? 1 }

    /// Has what another room will be drawn from sent over with this frame.
    mutating func ready(_ body: (inout ColosseumFrame) -> Void) { body(&frame) }

    /// The last touches of a frame: the dark between two rooms, and what the other one leaves behind.
    mutating func finish(dark: Double, dropping leaves: [ColosseumTexture], laying still: ColosseumStill?) {
        frame.darken(dark)
        frame.drop(leaves)
        if let still { frame.lay(still) }
    }

    /// The very last of them: the round corners of the view it is drawn in and how much of its foot melts, in points.
    mutating func finish(round: Double, melt: Double) { frame.cut(round * Double(frame.uniforms.screen.z), melt: melt * Double(frame.uniforms.screen.z)) }

    /// How soon the next frame is worth drawing.
    func pace(at time: Double) -> ColosseumPace {
        if passage.moves(at: time) || cleared == nil || time - entered < 2 || !troupe.isSettled || scene.hand.board.held != nil || scene.hand.board.print.moves(at: time) { return .full }
        if dark.depth != dark.goal { return dark.goal == 0 ? .full : .calm }
        if scene.hand.isStill { return .still }
        let isAsleep = scene.war.tiger.mood == .asleep || scene.war.reels == nil
        if !scene.war.isAwake, isAsleep {
            if scene.hand.board.screen.isGlimpse, scene.war.isIdle(for: ColosseumPainter.glances) { return .still }
            return dark.goal == 1 ? .drowsy : .calm
        }
        if dark.goal == 1 { return .calm }
        return scene.war.isSwift(at: time) ? .full : .steady
    }
}
