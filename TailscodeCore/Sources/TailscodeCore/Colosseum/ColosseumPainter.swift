import CodingAgentKit
import Foundation

/// The side of the world that draws: it takes pages as they come, keeps what is painted once and
/// looked at often, and lays out each frame. It belongs to one thread.
struct ColosseumPainter {
    /// What one island was last painted as.
    private struct Baked: Equatable {
        var isle: ColosseumLayout.Isle
        var look: ColosseumLook
        var width: Int
        var height: Int
    }

    /// What the bank at the front was last painted as.
    private struct Banked: Equatable {
        var look: ColosseumLook
        var width: Int
        var height: Int
        var shape: SIMD4<Float>
    }

    /// A sky being painted a strip at a time.
    private struct Dawning: Equatable {
        var look: ColosseumLook
        var width: Int
        var height: Int
        var strips: Int
        var done = 0
        /// When it began to show through the old one, and how long that takes.
        var shows: Double?
        var lasts = ColosseumPainter.dawns
    }

    var scene = ColosseumScene()
    var passage = ColosseumPassage.open
    /// How large the picture is that the window it came out of left behind.
    var still: (width: Int, height: Int)?
    private(set) var frame = ColosseumFrame()
    /// A page whose islands are elsewhere, waiting for the old ones to have sunk.
    private var waiting: (page: ColosseumPage, at: Double)?
    private var ground: [Int: Baked] = [:]
    private var groundSize = (width: 0, height: 0)
    private var bank: Banked?
    private var sky: Dawning?
    private var next: Dawning?
    /// When the screen's size last changed.
    private var resized = -9.0
    private var epoch = 0.0
    private var hasStarted = false
    private var entered = -99.0
    /// Whether a finger had the globe some way out before there was anything to show in it.
    private var blooms = false
    /// When the sky and the ground were first all there, which is when the globe clears.
    private var cleared: Double?
    private var shining = ColosseumShining()
    /// Whether this frame works the lamps' light out anew.
    private var shines = true
    private var turf: [ColosseumLayout.Isle] = []
    /// Which plants stood on which island when they were last laid out, as a number.
    private var gardens: Int?
    private var counts: [ColosseumBuffer: Int] = [:]
    private var marks: [BrandMark] = []
    /// Who had which cell of the faces' sheet when it was last looked at.
    private var seated = 0
    private var sheets: [ColosseumTexture: (Int, Int)] = [:]
    private var patches: [ColosseumPatch] = []
    private var lean = (from: ColosseumPoint(x: 0, y: 0), at: 0.0)
    /// How far into the dark it is, where it is headed, and since when all has been quiet.
    private var dark = (depth: 0.0, goal: 0.0, at: 0.0)
    private var calmSince: Double?
    private var marksDirty = true
    private var isGround = false
    /// Whether the fires are painted in this frame.
    private var burns = false
    /// Whether nothing of this frame can be seen, which then has time to paint more of the sky.
    var isUnseen = false
    /// Everybody who is sculpted, as far as they are on the GPU.
    let troupe: ColosseumCast
    private var stage = ColosseumStageHand()

    /// The longest the world stays in the mist for somebody whose page is still being read.
    static let waits = 0.6

    /// How fast a sky gives way to the next, in seconds, and to one that only fits the glass better.
    private static let dawns = 1.4
    private static let fits = 0.4

    /// How many pixels of sky are painted in one frame.
    private static let strip = 90_000
    /// How many times as many while nobody can see it.
    private static let haste = 3
    /// The same with the button that was pressed waiting for it.
    private static let hurry = 6

    /// How many times as many pixels of sky a frame may paint as in one that is watched.
    static func haste(isUnseen: Bool, isAwaited: Bool) -> Int { isAwaited ? hurry : isUnseen ? haste : 1 }

    init(troupe: ColosseumCast = ColosseumCast()) { self.troupe = troupe }

    mutating func lose() {
        stage = ColosseumStageHand()
        ground = [:]
        groundSize = (0, 0)
        bank = nil
        cleared = nil
        sky = nil
        next = nil
        turf = []
        gardens = nil
        counts = [:]
        marks = []
        marksDirty = true
        isGround = false
        sheets = [:]
        scene.facesAt = -9
        scene.skyShare = 0
    }

    /// Eases the view toward where it is leant, so a jump of the pointer is a glide.
    mutating func leans(to goal: ColosseumPoint, at time: Double) {
        let k = 1 - exp(-max(0, min(0.1, time - lean.at)) * 5)
        lean = (ColosseumPoint.mix(lean.from, goal, k), time)
        scene.lean = lean.from
    }

    /// Goes dark when it is asked to, or once all has been quiet and nobody there for as long as the
    /// style says; and is light again as soon as somebody stirs or an agent comes in.
    mutating func dims(stirred: Double, rests: Double?, at time: Double) {
        let quiet = scene.style.dimAfter.flatMap { after in calmSince.map { max($0, stirred) + after } }
        let goal = (rests ?? quiet).map { time >= $0 ? 1.0 : 0.0 } ?? 0
        let eased = 1 - exp(-max(0, time - dark.at) * (goal > dark.depth ? (rests == nil ? 0.8 : 3) : 6))
        dark = (dark.depth + (goal - dark.depth) * eased, goal, time)
        if abs(dark.goal - dark.depth) < 0.004 { dark.depth = dark.goal }
        scene.dim = dark.depth * Self.darkest
        scene.attended = scene.isStill ? 1 : 1 - 0.62 * ColosseumMath.smooth((time - stirred - Self.lingers) / 0.8)
    }

    /// How long the fire burns in a small window with nobody in it before it stands still, which nobody looks at for longer.
    static let glances = 12.0

    /// How long the client's own buttons stay bright once nobody is near.
    private static let lingers = 6.0

    /// How much of its light the world loses in the dark.
    private static let darkest = 0.66
    /// How long the shaders' clock runs before it is set back, while a `Float` still tells one frame
    /// from the next, and by how much: a whole number of turns of every wave that has no more than
    /// three decimals to its speed, so nothing that sways is seen to jump.
    private static let longestEpoch = 6400.0
    private static let epochTurn = 2000 * Double.pi

    mutating func take(_ page: ColosseumPage, palette: WallPalette, source: Palette, style: ColosseumStyle, at time: Double) {
        calmSince = page.layout.isCamp ? calmSince ?? time : nil
        scene.palette = palette
        scene.source = source
        scene.look = page.look
        scene.style = style
        patches += page.patches
        guard hasStarted, let shown = scene.page else { return begin(page, at: time) }
        let standing = waiting?.page.layout ?? shown.layout
        if passage.isWaiting {
            waiting = nil
            scene.war.read(page, palette: palette, fight: style.fight, at: time)
            return adopt(page, at: time, cuts: true)
        }
        if standing.screen != page.layout.screen || style.fight == .still {
            if standing.screen != page.layout.screen { resized = page.layout.screen.isTurned(from: standing.screen) ? -9 : time }
            waiting = nil
            scene.war.read(page, palette: palette, fight: style.fight, at: time)
            return adopt(page, at: time, cuts: standing.screen != page.layout.screen)
        }
        let heaves = waiting == nil && page.layout.heaves(from: shown.layout)
        guard page.layout.isles != shown.layout.isles || page.layout.isCamp != shown.layout.isCamp, !heaves else {
            scene.war.read(page, palette: palette, fight: style.fight, at: time)
            waiting = nil
            return adopt(page, at: time, cuts: false)
        }
        let falls = waiting?.at ?? time + ColosseumStand.sinking
        scene.war.read(page, palette: palette, fight: style.fight, at: time, lands: falls + 0.50)
        waiting = (page, falls)
        let next = Dictionary(page.layout.isles.map { ($0.slot, $0) }, uniquingKeysWith: { first, _ in first })
        for (slot, stand) in scene.stands where stand.isle != next[slot] && stand.sinks == nil {
            scene.stands[slot]?.sinks = falls - ColosseumStand.sinking
        }
    }

    /// The first page: the islands come up out of the dark one after another, and the agents down on
    /// to them once the way in is most of the way open. Out of a window they were seen in already, all of them
    /// simply stand there.
    private mutating func begin(_ page: ColosseumPage, at time: Double) {
        hasStarted = true
        entered = time
        blooms = passage.openness(at: time) > 0.04 && passage.openness(at: time) < 1
        epoch = time - 16
        let still = scene.isStill || passage.window != nil
        for (n, isle) in page.layout.isles.enumerated() {
            scene.stands[isle.slot] = ColosseumStand(isle: isle, rises: still ? -9 : time + 0.10 + Double(n) * 0.055, sinks: nil)
        }
        scene.war.read(page, palette: scene.palette, fight: scene.style.fight, at: time, enters: passage.window == nil ? time + 0.46 : time - 4)
        scene.page = page
        scene.print.read(page, at: time, cuts: true)
    }

    /// Makes a page the one that is shown; islands that are elsewhere now rise where they are, and one
    /// whose plate is of another height has its ground glide there.
    private mutating func adopt(_ page: ColosseumPage, at time: Double, cuts: Bool) {
        let heaves = !cuts && !scene.isStill && scene.page.map { page.layout.heaves(from: $0.layout) } ?? false
        var ways: [Int: Double] = [:]
        let next = Dictionary(page.layout.isles.map { ($0.slot, $0) }, uniquingKeysWith: { first, _ in first })
        for slot in scene.stands.keys where next[slot] == nil { scene.stands[slot] = nil }
        for isle in page.layout.isles {
            guard let stand = scene.stands[isle.slot] else {
                scene.stands[isle.slot] = ColosseumStand(isle: isle, rises: scene.isStill || cuts ? -9 : time, sinks: nil)
                continue
            }
            if stand.isle != isle, heaves, stand.sinks == nil {
                ways[isle.slot] = isle.ground - stand.isle.ground
                scene.stands[isle.slot]?.heave(to: isle, at: time)
            } else if stand.isle != isle {
                scene.stands[isle.slot] = ColosseumStand(isle: isle, rises: scene.isStill || cuts ? -9 : time, sinks: nil)
            } else if stand.sinks != nil {
                scene.stands[isle.slot]?.sinks = nil
            }
        }
        scene.page = page
        scene.print.read(page, at: time, cuts: cuts, heaved: ways)
    }

    /// Lays out the frame of `time`; false while no page has come.
    mutating func paint(at time: Double) -> Bool {
        if let waiting, time >= waiting.at {
            self.waiting = nil
            adopt(waiting.page, at: time, cuts: false)
        }
        guard let page = scene.page else { return false }
        if time - epoch > Self.longestEpoch {
            epoch += Self.epochTurn
            gardens = nil
        }
        scene.war.advance(to: time)
        frame.clear()
        let screen = page.layout.screen
        frame.width = screen.pixelWidth
        frame.height = screen.pixelHeight
        light(page, at: time)
        frame.patches = patches
        patches = []
        target(.words, page.sheet.width, page.sheet.height)
        grind()
        dress()
        settle(page, at: time)
        heap(page)
        paintSky(page, at: time)
        grow(page, at: time)
        faces(at: time)
        let coarse = Self.coarseness(scale: page.layout.screen.scale)
        let lit = (max(8, frame.width / coarse), max(8, frame.height / coarse))
        shines = shining.take(at: time, isBusy: scene.facesAt == time, isNew: sheets[.light].map { $0 != lit } ?? true, isGlimpse: screen.isGlimpse)
        target(.light, lit.0, lit.1, deep: true)
        scene.draw(at: time)
        burn()
        scene.apply(to: &frame.uniforms, at: time)
        if cleared == nil, sky.map({ $0.done >= $0.strips }) ?? false, ground.count >= scene.stands.count, passage.isWaiting || troupe.isReady || time - entered > Self.waits { cleared = passage.window == nil ? max(time, entered + 0.10) : time }
        reveal(screen, at: time)
        return true
    }

    /// What every program is told: the size of things, the hour's light and how the view leans.
    private mutating func light(_ page: ColosseumPage, at time: Double) {
        let screen = page.layout.screen
        let wide = Float(frame.width), tall = Float(frame.height), scale = Float(screen.scale)
        page.look.apply(to: &frame.uniforms)
        frame.uniforms.screen = SIMD4(wide, tall, scale, Float(time - epoch))
        frame.uniforms.camera = SIMD4(Float(scene.lean.x) * 14 * scale, Float(scene.lean.y) * 9 * scale, 0, 0)
        frame.uniforms.wind = SIMD4(0, scene.isStill ? 0 : 1, 0, 1)
        let focal = max(tall * 0.98, wide * 0.62)
        let horizon = tall * 0.66
        frame.uniforms.bowl = SIMD4(wide * 0.5, horizon, focal, 0.16)
        frame.uniforms.mood = SIMD4(page.look.lampX * wide, horizon + page.look.lampY * focal, min(0.047, 0.062 * wide / focal), 1)
    }

    /// How many pixels each way share one of the lamps' light. A lamp has no edge anywhere, so what
    /// counts is the size of the light's own pixels to the eye, and that is under three points
    /// whatever the screen's scale.
    static func coarseness(scale: Double) -> Int { max(4, min(8, Int(scale * 8 / 3))) }

    private mutating func target(_ texture: ColosseumTexture, _ width: Int, _ height: Int, deep: Bool = false) {
        frame.targets.append(ColosseumFrame.Target(texture: texture, width: width, height: height, isDeep: deep))
        sheets[texture] = (width, height)
    }

    /// The grit flames and clouds are torn by, painted once: noise worked out where it is needed is most
    /// of what a flame costs a GPU, and read from a texture it is a single look.
    private mutating func grind() {
        target(.grit, 257, 257)
        guard !isGround else { return }
        isGround = true
        let first = frame.batches.count
        ColosseumCanvas.batch([whole(color: SIMD4(), a: SIMD4())], program: .grit, blend: .replace, into: &frame)
        frame.passes.append(ColosseumPass(.grit, clears: true, first: first, count: 1))
    }

    /// The makers' marks the banners are dyed through, painted when the makers change.
    private mutating func dress() {
        let wanted = scene.war.fighters.compactMap(\.guise.mark).reduce(into: [BrandMark]()) { if !$0.contains($1) { $0.append($1) } }
        let side = 144
        target(.marks, side * 3, side * 2)
        guard wanted.contains(where: { !marks.contains($0) }) || marksDirty else { return }
        marks = Array(wanted.prefix(6))
        marksDirty = false
        var outliner = ColosseumOutliner()
        scene.marks = [:]
        for (n, mark) in marks.enumerated() {
            let cell = (x: n % 3 * side, y: n / 3 * side, side: side)
            outliner.mark(mark, in: cell)
            scene.marks[mark] = SIMD4(Float(n % 3) / 3, Float(n / 3) / 2, 1.0 / 3, 0.5)
        }
        fill(.marks, outliner)
    }

    private mutating func fill(_ texture: ColosseumTexture, _ outliner: ColosseumOutliner) {
        outliner.write(into: &frame, filling: texture)
    }

    /// Paints the islands that are not as they were last painted: all at once when the screen is
    /// another or nobody can see it yet, at once too for one that is in full view, else one a frame, unseen until it is done.
    /// What stood elsewhere before is wiped first and together, for its place may be another's now.
    private mutating func settle(_ page: ColosseumPage, at time: Double) {
        let screen = page.layout.screen
        let fresh = groundSize != (frame.width, frame.height)
        if fresh {
            groundSize = (frame.width, frame.height)
            ground = [:]
        }
        target(.ground, frame.width, frame.height)
        target(.relief, max(8, frame.width / 2), max(8, frame.height / 2))
        let gone = ground.filter { page.layout.isle($0.key) != $0.value.isle }
        wipe(gone.sorted { $0.key < $1.key }.map(\.value.isle.painted), scale: screen.scale)
        for slot in gone.keys { ground[slot] = nil }
        let first = time - entered < 1.5 && passage.opens
        var painted = 0
        for isle in page.layout.isles {
            let wanted = Baked(isle: isle, look: page.look, width: frame.width, height: frame.height)
            guard ground[isle.slot] != wanted else { continue }
            let isSeen = ground[isle.slot] == nil && scene.stands[isle.slot].map { $0.shift(at: time) != 0 || (!first && $0.presence(at: time).alive == 1) } ?? false
            guard painted == 0 || (fresh && !first) || isSeen || passage.isWaiting else {
                if ground[isle.slot] == nil, passage.window == nil, let stand = scene.stands[isle.slot] { scene.stands[isle.slot]?.rises = max(stand.rises, time + 0.02) }
                continue
            }
            bake(isle, scale: Float(screen.scale), clearing: fresh && painted == 0)
            ground[isle.slot] = wanted
            painted += 1
        }
    }

    /// Takes what was painted in `boxes` off the ground and its relief.
    private mutating func wipe(_ boxes: [ColosseumRect], scale: Double) {
        guard !boxes.isEmpty else { return }
        for texture in [ColosseumTexture.ground, .relief] {
            let first = frame.batches.count
            blank(boxes, scale: Float(scale))
            frame.passes.append(ColosseumPass(texture, clears: false, first: first, count: frame.batches.count - first))
        }
    }

    private mutating func blank(_ boxes: [ColosseumRect], scale: Float) {
        let quads = boxes.map { box in
            ColosseumQuad(
                rect: SIMD4(Float(box.midX), Float(box.midY), Float(box.width), Float(box.height)) * scale, m: SIMD4(), color: SIMD4(), a: SIMD4(), b: SIMD4())
        }
        ColosseumCanvas.batch(quads, program: .veil, blend: .replace, into: &frame)
    }

    /// Paints the bank of earth at the front when its light or its shape is another: it is the same
    /// earth in every frame between, and only the lamps on it move.
    private mutating func heap(_ page: ColosseumPage) {
        let layout = page.layout, scale = layout.screen.scale, front = layout.front
        let wanted = Banked(
            look: page.look, width: max(8, frame.width), height: max(8, Int((front.height * scale).rounded())),
            shape: SIMD4(Float(layout.frontUnit * scale), Float(layout.bank.middle * scale), Float(layout.bank.ends * scale), 0))
        target(.bank, wanted.width, wanted.height)
        guard bank != wanted else { return }
        bank = wanted
        var quad = whole(color: SIMD4(1, 1, 1, 1), a: wanted.shape)
        quad.b = SIMD4(Float(wanted.width), Float(wanted.height), Float(front.y * scale), 0)
        let first = frame.batches.count
        ColosseumCanvas.batch([quad], program: .earth, blend: .replace, into: &frame)
        frame.passes.append(ColosseumPass(.bank, clears: true, first: first, count: 1))
    }

    private mutating func bake(_ isle: ColosseumLayout.Isle, scale: Float, clearing: Bool) {
        let box = isle.painted
        let quad = ColosseumQuad(
            rect: SIMD4(Float(box.midX), Float(box.midY), Float(box.width), Float(box.height)) * scale, m: SIMD4(0, 0, 0.92, 0),
            color: SIMD4(Float(isle.cell.x), Float(isle.ground), Float(isle.cell.width), Float(isle.depth)) * scale,
            a: SIMD4(Float(isle.unit) * scale, Float(isle.lawn) * scale, Float(isle.home.x - isle.cell.x) * scale, Float(isle.seed)), b: SIMD4())
        for (texture, program) in [(ColosseumTexture.ground, ColosseumProgram.isle), (.relief, .relief)] {
            let first = frame.batches.count
            if !clearing { blank([box], scale: scale) }
            ColosseumCanvas.batch([quad], program: program, blend: texture == .ground ? .over : .replace, into: &frame)
            frame.passes.append(ColosseumPass(texture, clears: clearing, first: first, count: frame.batches.count - first))
        }
    }

    /// The sky is painted a strip a frame beside the one that is up and shows through it when it is
    /// whole; the first one has nothing to stand beside and is painted in place.
    private mutating func paintSky(_ page: ColosseumPage, at time: Double) {
        let wide = max(8, frame.width / 2), tall = max(8, frame.height / 2)
        let strips = max(1, min(16, Int((Double(wide * tall) / Double(Self.strip * Self.haste(isUnseen: isUnseen, isAwaited: passage.isWaiting))).rounded(.up))))
        func wants(_ one: Dawning?) -> Bool { one.map { $0.look != page.look || $0.width != wide || $0.height != tall } ?? true }
        if sky == nil {
            sky = Dawning(look: page.look, width: wide, height: tall, strips: strips)
        } else if var up = sky, up.done < up.strips, wants(up) {
            up = Dawning(look: page.look, width: wide, height: tall, strips: strips)
            sky = up
        }
        if let up = sky {
            target(.sky, up.width, up.height)
            let across = Double(wide) / Double(up.width), down = Double(tall) / Double(up.height), most = max(across, down)
            scene.skyShown = SIMD2(Float(across / most), Float(down / most))
        }
        if var up = sky, up.done < up.strips {
            strip(up.done, of: up.strips, into: .sky, up.width, up.height)
            up.done += 1
            sky = up
            return
        }
        if wants(sky), time - resized > 0.25 || resized > time {
            if wants(next) {
                next = Dawning(look: page.look, width: wide, height: tall, strips: strips, lasts: sky?.look == page.look ? Self.fits : Self.dawns)
            }
        } else if !wants(sky), next?.shows == nil {
            next = nil
        }
        guard var coming = next else {
            scene.skyShare = 0
            return
        }
        target(.dawn, coming.width, coming.height)
        if coming.done < coming.strips {
            strip(coming.done, of: coming.strips, into: .dawn, coming.width, coming.height)
            coming.done += 1
            if coming.done == coming.strips { coming.shows = time }
            next = coming
            return
        }
        let k = ColosseumMath.unit((time - (coming.shows ?? time)) / coming.lasts)
        scene.skyShare = Float(ColosseumMath.smooth(k))
        guard k >= 1 else { return }
        frame.targets.removeAll { $0.texture == .sky }
        target(.sky, coming.width, coming.height)
        let first = frame.batches.count
        ColosseumCanvas.batch(
            [whole(color: SIMD4(1, 1, 1, 1), a: SIMD4(0, 0, 1, 1))], program: .word, blend: .replace, textures: (.dawn, .frame, .frame), into: &frame)
        frame.passes.append(ColosseumPass(.sky, clears: false, first: first, count: 1))
        coming.shows = nil
        sky = coming
        next = nil
        scene.skyShare = 0
        scene.skyShown = SIMD2(1, 1)
    }

    private func whole(color: SIMD4<Float>, m: SIMD4<Float> = SIMD4(), a: SIMD4<Float>) -> ColosseumQuad {
        let wide = Float(frame.width), tall = Float(frame.height)
        return ColosseumQuad(rect: SIMD4(wide / 2, tall / 2, wide, tall), m: m, color: color, a: a, b: SIMD4())
    }

    private mutating func strip(_ index: Int, of count: Int, into texture: ColosseumTexture, _ wide: Int, _ tall: Int) {
        let first = frame.batches.count
        let lap: Float = 0.04
        ColosseumCanvas.batch(
            [
                whole(
                    color: SIMD4(), m: SIMD4(0, 0, 1.0, 0),
                    a: SIMD4(1.1 * frame.uniforms.screen.z, -Float(frame.width) * lap / 2, -Float(frame.height) * lap / 2, 1 + lap))
            ], program: .sky, blend: .replace, into: &frame)
        let top = tall * index / count, bottom = tall * (index + 1) / count
        frame.passes.append(
            ColosseumPass(texture, clears: false, first: first, count: 1, scissor: (0, Int32(top), Int32(wide), Int32(max(1, bottom - top)))))
    }

    /// Grass where the islands are, and a plant for every file; kept until one or the other changes.
    private mutating func grow(_ page: ColosseumPage, at time: Double) {
        let isles = page.layout.isles, scale = page.layout.screen.scale
        let moved = turf != isles
        if moved {
            turf = isles
            var back: [ColosseumQuad] = [], front: [ColosseumQuad] = []
            for isle in isles {
                let grass = ColosseumGrower.grass(isle, scale: scale)
                back += grass.back
                front += grass.front
            }
            let bank = ColosseumGrower.front(page.layout, epoch: epoch)
            keep(.grass, back)
            keep(.fringe, front + bank.blades)
            keep(.fore, bank.leaves)
        }
        var turns = Hasher()
        for fighter in scene.war.fighters where fighter.leaving == nil {
            turns.combine(fighter.seed)
            turns.combine(fighter.slot)
            turns.combine(fighter.gardenTurn)
        }
        let grown = turns.finalize()
        guard moved || grown != gardens else { return }
        gardens = grown
        var stems: [ColosseumQuad] = [], leaves: [ColosseumQuad] = []
        for isle in isles {
            guard let fighter = scene.war.fighter(in: isle.slot) else { continue }
            var grower = ColosseumGrower(isle: isle, scale: scale, epoch: epoch, now: time)
            let quads = grower.quads(fighter.garden)
            stems += quads.stems
            leaves += quads.leaves
        }
        keep(.stems, stems)
        keep(.leaves, leaves)
    }

    private mutating func keep(_ buffer: ColosseumBuffer, _ quads: [ColosseumQuad]) {
        counts[buffer] = quads.count
        frame.uploads.append(ColosseumFrame.Upload(buffer: buffer, quads: quads))
    }

    /// Every face on its own sheet, drawn anew as often as it is seen to move and kept between.
    private mutating func faces(at time: Double) {
        guard let isle = scene.page?.layout.isles.first else { return }
        let sheet = ColosseumFaceSheet(size: isle.size, scale: scene.screen.scale, seats: scene.seats, helpers: scene.helperCount)
        let seating = scene.seating(at: time)
        let grew = sheet != scene.sheet || sheets[.faces] == nil || seating != seated
        seated = seating
        scene.sheet = sheet
        target(.faces, sheet.width, sheet.height)
        let hearth = ColosseumFireSheet(size: isle.size, scale: scene.screen.scale, seats: scene.seats)
        burns = scene.isStill || hearth != scene.hearth || sheets[.fires] == nil
        scene.hearth = hearth
        target(.fires, hearth.width, hearth.height)
        troupe.send(scene.calls, into: &frame, hurries: cleared == nil, at: time)
        if scene.wantsFaces(at: time) || grew || stage.turn != troupe.turn {
            burns = true
            scene.drawFaces(at: time, from: troupe)
            stage.draw(scene.outliner, scene.casting, on: sheet, turn: troupe.turn, into: &frame)
        }
        if !scene.casting.isEmpty { target(.casting, ColosseumCasting.width(on: sheet), sheet.height) }
    }

    /// Every fire on its own sheet, painted anew whenever the faces are.
    private mutating func burn() {
        guard burns, !scene.fires.isEmpty else { return }
        let first = frame.batches.count
        ColosseumCanvas.batch(scene.fires, program: .aura, blend: .replace, textures: (.frame, .frame, .grit), into: &frame)
        frame.passes.append(ColosseumPass(.fires, clears: true, first: first, count: 1))
    }

    /// The world itself when it is all there is, else the world in its globe over whatever the
    /// client shows behind it.
    private mutating func reveal(_ screen: ColosseumScreen, at time: Double) {
        let mist = mist(at: time)
        frame.isWhole = passage.isOpen(at: time) && (!passage.fades || mist == 0)
        guard !frame.isWhole else {
            return scene.canvas.write(into: &frame, target: .frame, counts: counts, shines: shines)
        }
        target(.world, frame.width, frame.height)
        guard !passage.isWaiting else { return frame.rest() }
        scene.canvas.write(into: &frame, target: .world, counts: counts)
        let grown = blooms ? ColosseumMath.smooth((time - entered) / 0.24) : 1
        if let pane = passage.pane(at: time, on: screen, grown: grown), let window = passage.window {
            return frame.show(pane, of: window, on: screen, mist: mist, still: still)
        }
        let iris = passage.iris(at: time, on: screen, grown: grown)
        let scale = Float(screen.scale)
        frame.uniforms.iris = SIMD4(Float(iris.center.x) * scale, Float(iris.center.y) * scale, Float(iris.radius) * scale, Float(iris.glass))
        let first = frame.batches.count
        ColosseumCanvas.batch(
            [whole(color: SIMD4(0, 0, 0, Float(iris.dusk)), a: SIMD4())], program: .veil, blend: .replace, into: &frame)
        ColosseumCanvas.batch(
            [
                whole(
                    color: SIMD4(1, 1, 1, Float(passage.fades ? iris.alpha * (1 - mist) : iris.alpha)),
                    a: SIMD4(passage.fades ? 0 : Float(mist), Float(iris.halo), 0, 0))
            ], program: .globe, blend: .over, textures: (.world, .frame, .grit), into: &frame)
        frame.passes.append(ColosseumPass(.frame, clears: true, first: first, count: frame.batches.count - first))
    }

    /// How much the globe is still clouded: until the sky and the ground are painted, and a moment
    /// longer so the world comes out of the mist rather than on. With less motion there is no globe to
    /// cloud, and the world only starts to fade in then. A pane that set out with everything painted has none.
    func mist(at time: Double) -> Double {
        cleared.map { passage.window != nil && $0 <= passage.setsOut ? 0 : 1 - ColosseumMath.smooth((time - $0) / (passage.window == nil ? 0.42 : 0.24)) } ?? 1
    }

    /// Whether everything that is there from the first has been painted.
    var isPainted: Bool { cleared != nil }

    /// Has this frame make ready what `raid` is drawn from as well, which this room is left for. It comes after the last
    /// touches, which go on where the frame's own last pass ends.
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
        if passage.moves(at: time) || waiting != nil || next != nil || scene.held != nil || scene.print.moves(at: time)
            || scene.stands.values.contains(where: { $0.moves(at: time) }) || !troupe.isSettled
        { return .full }
        if (sky.map { $0.done < $0.strips } ?? true) || time - entered < 2 { return .full }
        if dark.depth != dark.goal { return dark.goal == 0 ? .full : .calm }
        if scene.isStill { return .still }
        if scene.page?.layout.isCamp == true {
            if scene.screen.isGlimpse, time - max(entered, calmSince ?? entered) > Self.glances { return .still }
            return dark.goal == 1 ? .drowsy : .calm
        }
        guard scene.war.isLively(at: time), dark.goal == 0 else { return .calm }
        return (scene.screen.isGlimpse ? scene.war.isSwiftFromAfar(at: time) : scene.war.isSwift(at: time)) ? .full : .steady
    }
}
