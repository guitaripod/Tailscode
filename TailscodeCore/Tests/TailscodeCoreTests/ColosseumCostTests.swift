import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// What a frame of the Colosseum is spared, and that nobody can see it was.
@Suite("Colosseum costs")
struct ColosseumCostTests {
    /// Runs the demo's war on `screen` and hands over every painted moment of it.
    private func paint(
        on screen: ColosseumScreen, agents: Int, seconds: Double, rate: Double = 60, _ look: (_ painter: inout ColosseumPainter, _ time: Double) throws -> Void
    ) rethrows {
        let composer = ColosseumComposer(scribe: CountingScribe()), palette = WallPalette.current(theme: .farReach)
        var painter = ColosseumPainter(), previous: AgentWall?, beat = 0
        for n in 0..<Int(seconds * rate) {
            let time = Double(n) / rate
            while Double(beat) * AgentDemo.colosseumBeat <= time {
                let now = ColosseumGlass.day.addingTimeInterval(Double(beat) * AgentDemo.colosseumBeat)
                let wall = AgentDemo.colosseumWall(now: now, beat: beat, agents: agents, previous: previous)
                previous = wall
                painter.take(
                    composer.compose(.of(wall, on: screen, now: now), at: time), palette: palette, source: AppTheme.farReach.dark, style: .standard, at: time)
                beat += 1
            }
            guard painter.paint(at: time) else { continue }
            try look(&painter, time)
        }
    }

    private func quads(_ program: ColosseumProgram, in frame: ColosseumFrame) -> [ColosseumQuad] {
        frame.batches.filter { $0.program == program.rawValue && $0.buffer == 0 }.flatMap { frame.quads[Int($0.first)..<Int($0.first + $0.count)] }
    }

    private func box(_ quad: ColosseumQuad) -> ColosseumRect {
        ColosseumRect(
            x: Double(quad.rect.x - quad.rect.z / 2), y: Double(quad.rect.y - quad.rect.w / 2), width: Double(quad.rect.z), height: Double(quad.rect.w))
    }

    @Test("what is left round any holes covers all that is not hole, once")
    func holesAreCutCleanly() {
        var chance = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            let whole = ColosseumRect(x: 0, y: 0, width: 24, height: 18)
            let holes = (0..<Int.random(in: 0...5, using: &chance)).map { _ in
                ColosseumRect(
                    x: Double(Int.random(in: -4...22, using: &chance)), y: Double(Int.random(in: -4...16, using: &chance)),
                    width: Double(Int.random(in: 1...12, using: &chance)), height: Double(Int.random(in: 1...9, using: &chance)))
            }
            let parts = whole.without(holes)
            for x in 0..<24 {
                for y in 0..<18 {
                    let at = ColosseumPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
                    let isHole = holes.contains { $0.contains(at) }
                    #expect(parts.filter { $0.contains(at) }.count == (isHole ? 0 : 1), "\(at) of \(holes)")
                }
            }
        }
    }

    @Test("no pixel is left without a sky, a plate or the earth on it", arguments: ColosseumGlass.all.map(\.name))
    func theSkyIsLeftOutOnlyWhereItIsHidden(_ name: String) throws {
        let screen = try #require(ColosseumGlass.all.first { $0.name == name }).screen
        var spared = 0.0
        paint(on: screen, agents: 6, seconds: 4, rate: 12) { painter, time in
            let frame = painter.frame, glass = quads(.glass, in: frame).map(box), sky = quads(.far, in: frame).map(box)
            for pane in glass {
                for edge in [pane.x, pane.y, pane.maxX, pane.maxY] {
                    #expect(abs(edge - edge.rounded()) < 0.02, "a plate's middle ends between two pixels at \(time)")
                }
                #expect(!sky.contains { $0.inset(0.1, 0.1).intersects(pane.inset(0.1, 0.1)) }, "sky is drawn behind a plate at \(time)")
            }
            let whole = Double(frame.width * frame.height), seen = sky.reduce(0) { $0 + $1.width * $1.height }
            let plates = glass.reduce(0) { $0 + $1.width * $1.height }
            let layout = painter.scene.layout!
            let earth = Double(frame.width) * (Double(frame.height) - (sky.map(\.maxY).max() ?? 0))
            #expect(earth <= (layout.bank.middle - 9 * layout.frontUnit) * screen.scale * Double(frame.width) + 1, "the sky ends over the earth's edge")
            #expect(abs(seen + plates + earth - whole) < whole * 0.0005, "\(name) has a hole at \(time)")
            spared = max(spared, 1 - seen / whole)
        }
        #expect(spared > 0.08, "\(name) spares only \(spared) of its sky")
    }

    @Test("the faces' sheet has a cell for everybody and none for nobody", arguments: 1...6)
    func theSheetFitsWhoIsThere(seats: Int) {
        for helpers in 0...12 {
            let sheet = ColosseumFaceSheet(size: 80, scale: 3, seats: seats, helpers: helpers)
            let cells = (0..<seats).map(sheet.cell) + (0..<helpers).map(sheet.helper)
            for (n, cell) in cells.enumerated() {
                #expect(cell.x >= 0 && cell.y >= 0 && cell.x + cell.side <= sheet.width && cell.y + cell.side <= sheet.height)
                for other in cells[(n + 1)...] {
                    #expect(cell.x + cell.side <= other.x || other.x + other.side <= cell.x || cell.y + cell.side <= other.y || other.y + other.side <= cell.y)
                }
            }
            #expect(sheet.width * sheet.height <= sheet.big * sheet.big * (seats + 2) + sheet.width * sheet.small * (helpers + 1), "\(seats) seats, \(helpers) helpers")
        }
    }

    @Test("a face the Colosseum draws is worked out without the fire it never shows, and is the same face", arguments: [false, true])
    func aBareFaceIsTheSameFace(hasCorner: Bool) {
        let crest = AgentCrest(
            agent: .claudeCode, name: "Claude Code", maker: .claude, dress: MarkDress(hero: .hermes, corner: hasCorner ? .mark(.byteDance) : .none))
        var whole = FaceMotion(seed: "a"), bare = FaceMotion(seed: "a", bare: true)
        for n in 0..<240 {
            let pose = FacePose.allCases[n / 40 % FacePose.allCases.count], time = Double(n) / 30
            let one = whole.frame(at: time, pose: pose, crest: crest, dark: true), other = bare.frame(at: time, pose: pose, crest: crest, dark: true)
            #expect(one.hero == other.hero && one.corner == other.corner && one.opacity == other.opacity && one.heroAlpha == other.heroAlpha)
            #expect(crest.corner != nil || one.sparks == other.sparks)
            #expect(other.aura == .none)
        }
    }

    @Test("a character that is stood up from its sculpture stands as it would have been drawn, without the drawing", arguments: [false, true])
    func aStoodFaceIsTheSameFace(standsCorner: Bool) {
        let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, dress: MarkDress(hero: .hermes, corner: .mark(.byteDance)))
        var drawn = FaceMotion(seed: "a", bare: true), stood = drawn
        for n in 0..<240 {
            let pose = FacePose.allCases[n / 40 % FacePose.allCases.count], time = Double(n) / 30
            let one = drawn.frame(at: time, pose: pose, crest: crest, dark: true)
            let other = stood.frame(at: time, pose: pose, crest: crest, dark: true, stands: { standsCorner || $0 == .hermes })
            #expect(one.sculpt == other.sculpt && one.cornerSculpt == other.cornerSculpt && one.sparks.count == other.sparks.count)
            for (drawn, stood) in zip(one.sparks, other.sparks) {
                #expect(drawn.ink == stood.ink && drawn.alpha == stood.alpha && (stood.round != nil || drawn.outline == stood.outline))
                guard let round = stood.round, case .move(let x, let y) = drawn.outline.steps.first else { continue }
                #expect(abs(x - round.x) < 1e-9 && abs(y - (round.y - round.z)) < 1e-9)
            }
            #expect(other.hero.isEmpty && other.corner.isEmpty == standsCorner)
            #expect(standsCorner || one.corner == other.corner)
        }
    }

    @Test("while it is drawn sixty times a second nobody in it moves far between two frames", arguments: [1, 2, 3])
    func onlyWhatIsSlowIsDrawnAtSixty(agents: Int) {
        let screen = ColosseumScreen(width: 393, height: 852, scale: 3, insets: .init(top: 59, bottom: 34), touch: true)
        var last: [String: ColosseumPoint] = [:], wasSteady = false, steady = 0, all = 0
        paint(on: screen, agents: agents, seconds: 60) { painter, time in
            let isSteady = painter.pace(at: time) == .steady
            all += 1
            steady += isSteady ? 1 : 0
            var here: [String: ColosseumPoint] = [:]
            for fighter in painter.scene.war.fighters {
                guard let isle = painter.scene.war.isle(fighter.slot) else { continue }
                let head = painter.scene.body(of: fighter, on: isle).at(0, 1)
                here[fighter.id] = head
                guard isSteady, wasSteady, let was = last[fighter.id] else { continue }
                #expect(head.distance(to: was) < 1.5, "\(fighter.id) at \(fighter.act.move) moves \(head.distance(to: was)) points at \(time)")
            }
            last = here
            wasSteady = isSteady
        }
        #expect(steady > 0 && steady < all, "\(steady) of \(all) frames are steady")
    }

    @Test("the grit is ground once, and once more when what a GPU kept is gone")
    func theGritIsGroundOnce() {
        let screen = ColosseumScreen(width: 393, height: 852, scale: 3, insets: .init(top: 59, bottom: 34), touch: true)
        var ground: [Double] = [], isLost = false
        paint(on: screen, agents: 2, seconds: 4, rate: 10) { painter, time in
            let frame = painter.frame
            #expect(frame.targets.contains { $0.texture == .grit }, "the frame at \(time) does not name the sheet")
            if frame.passes.contains(where: { $0.target == ColosseumTexture.grit.rawValue }) { ground.append(time) }
            guard time > 2, !isLost else { return }
            isLost = true
            painter.lose()
        }
        #expect(ground.count == 2 && ground[0] < 0.5 && ground[1] > 2, "ground at \(ground)")
    }

    @Test("every fire shown was painted, in a cell of its own, and no oftener than the faces are", arguments: [60.0, 120.0])
    func firesArePaintedAsOftenAsFaces(rate: Double) {
        let screen = ColosseumScreen(width: 393, height: 852, scale: 3, insets: .init(top: 59, bottom: 34), touch: true)
        var painted = 0, frames = 0, kept: [SIMD4<Float>] = [], size = SIMD2<Int>()
        paint(on: screen, agents: 6, seconds: 6, rate: rate) { painter, time in
            let frame = painter.frame, sheet = painter.scene.hearth
            #expect(frame.targets.contains { $0.texture == .fires && $0.width == sheet.width && $0.height == sheet.height })
            let isPainted = frame.passes.contains { $0.target == ColosseumTexture.fires.rawValue }
            let shown = frame.batches.filter { $0.texture0 == ColosseumTexture.fires.rawValue }.flatMap { frame.quads[Int($0.first)..<Int($0.first + $0.count)] }
            #expect(shown.isEmpty || isPainted || size == SIMD2(sheet.width, sheet.height), "the sheet is another one at \(time) and nothing is on it")
            size = SIMD2(sheet.width, sheet.height)
            let cells = quads(.aura, in: frame)
            #expect(cells.isEmpty != isPainted)
            if isPainted {
                painted += 1
                kept = cells.map { SIMD4($0.rect.x / Float(frame.width), $0.rect.y / Float(frame.height), $0.rect.z / Float(frame.width), $0.rect.w / Float(frame.height)) }
            }
            for (n, fire) in shown.enumerated() where fire.color.w > 0.2 {
                let middle = SIMD2(fire.a.x + fire.a.z / 2, fire.a.y + fire.a.w / 2)
                #expect(kept.contains { abs($0.x - middle.x) < 0.001 && abs($0.y - middle.y) < 0.001 && $0.z >= fire.a.z && $0.w >= fire.a.w }, "a fire is shown at \(time) that was not painted")
                #expect(!shown[(n + 1)...].contains { $0.a == fire.a }, "two fires share a cell at \(time)")
            }
            frames += 1
        }
        #expect(painted > 0 && Double(painted) < Double(frames) * 34 / rate + 8, "\(painted) of \(frames)")
    }

    @Test("an outline comes out the same whichever way it is spared being counted", .serialized, arguments: stride(from: 0, to: BrandMark.allCases.count, by: 5).map { BrandMark.allCases[$0] })
    func outlinesFillAlike(mark: BrandMark) {
        var motion = FaceMotion(seed: "a", bare: true), chance = SystemRandomNumberGenerator(), spared = 0
        for (n, pose) in FacePose.allCases.enumerated() {
            for step in 0..<6 {
                let time = Double(n) + Double(step) * 0.17
                let frame = motion.frame(at: time, pose: pose, crest: AgentCrest(agent: mark, name: "a", maker: nil), dark: true)
                guard step == 5 else { continue }
                let side = 260, unit = Double(side) / ColosseumFaceSheet.room * ColosseumFaceSheet.hero / 24, shift = Double(side) / 2 - 12 * unit
                var inks = ColosseumOutliner.Inks(crest: nil, palette: AppTheme.farReach.dark), outliner = ColosseumOutliner(), casting = ColosseumCasting()
                outliner.face(frame, in: (0, 0, side), inks: &inks, casting: &casting, from: ColosseumCast())
                spared += outliner.fills.filter { $0.step == ColosseumFill.Step.paint.rawValue }.count
                let hero = (frame.hero.isEmpty ? ColosseumOutliner.helm : frame.hero).map { Contours($0, unit: unit, shift: shift) }
                let sparks = frame.sparks.filter { $0.alpha > 0.02 && $0.alpha * frame.opacity > 0.004 }.map { Contours(FaceShape(outline: $0.outline, role: .ink, evenOdd: false), unit: unit, shift: shift) }
                for _ in 0..<30 {
                    let at = SIMD2(Double.random(in: 0...Double(side), using: &chance), Double.random(in: 0...Double(side), using: &chance))
                    guard (hero + sparks).allSatisfy({ $0.distance(to: at) > 0.5 }) else { continue }
                    var isIn = false
                    for role in [FaceShape.Role.ink, .cut, .over] {
                        for layer in hero where layer.role == role && layer.holds(at) { isIn = role != .cut }
                    }
                    let wanted = (isIn && frame.opacity * frame.heroAlpha > 0.004 ? 1 : 0) + sparks.filter { $0.holds(at) }.count
                    #expect(paints(outliner, at: at) == wanted, "\(mark) \(pose) at \(at)")
                }
            }
        }
        #expect(spared > 0)
    }

    /// How often `outliner` paints the pixel at `at`, its steps carried out as a GPU carries them out.
    private func paints(_ outliner: ColosseumOutliner, at: SIMD2<Double>) -> Int {
        var count = 0, isMarked = false, painted = 0
        for fill in outliner.fills {
            var net = 0, hits = 0
            for corner in stride(from: Int(fill.start), to: Int(fill.start + fill.count), by: 3) {
                let sides = (0..<3).map { index -> Double in
                    let a = SIMD2<Double>(outliner.points[corner + index]), b = SIMD2<Double>(outliner.points[corner + (index + 1) % 3])
                    return (b.x - a.x) * (at.y - a.y) - (b.y - a.y) * (at.x - a.x)
                }
                guard sides.allSatisfy({ $0 > 0 }) || sides.allSatisfy({ $0 < 0 }) else { continue }
                hits += 1
                net += sides[0] > 0 ? 1 : -1
            }
            switch ColosseumFill.Step(rawValue: fill.step)! {
            case .wind: count += net
            case .flip: count = (count + hits) % 2
            case .add, .cut:
                if hits > 0, count != 0 { isMarked = fill.step == ColosseumFill.Step.add.rawValue }
                if hits > 0 { count = 0 }
            case .paintMarked:
                if hits > 0, isMarked { painted += 1 }
                if hits > 0 { isMarked = false }
            case .paintCounted:
                if hits > 0, count != 0 { painted += 1 }
                if hits > 0 { count = 0 }
            case .paint: painted += hits
            }
        }
        return painted
    }

    /// An outline as the lines it is made of, to be asked what it holds in the plainest way there is.
    private struct Contours {
        var role: FaceShape.Role
        var evenOdd: Bool
        var lines: [(SIMD2<Double>, SIMD2<Double>)] = []

        init(_ shape: FaceShape, unit: Double, shift: Double) {
            role = shape.role
            evenOdd = shape.evenOdd
            var start = SIMD2<Double>(), here = SIMD2<Double>()
            func at(_ x: Double, _ y: Double) -> SIMD2<Double> { SIMD2(x, y) * unit + shift }
            for step in shape.outline.steps {
                switch step {
                case .move(let x, let y):
                    lines.append((here, start))
                    (start, here) = (at(x, y), at(x, y))
                case .line(let x, let y):
                    lines.append((here, at(x, y)))
                    here = at(x, y)
                case .curve(let x1, let y1, let x2, let y2, let x, let y):
                    let a = here, b = at(x1, y1), c = at(x2, y2), d = at(x, y)
                    for index in 1...24 {
                        let t = Double(index) / 24, s = 1 - t
                        let near = a * (s * s * s) + b * (3 * s * s * t), next = near + c * (3 * s * t * t) + d * (t * t * t)
                        lines.append((here, next))
                        here = next
                    }
                case .close:
                    lines.append((here, start))
                    here = start
                }
            }
            lines.append((here, start))
        }

        func holds(_ at: SIMD2<Double>) -> Bool {
            var turns = 0, crossings = 0
            for (a, b) in lines where (a.y > at.y) != (b.y > at.y) && at.x < a.x + (at.y - a.y) / (b.y - a.y) * (b.x - a.x) {
                turns += b.y > a.y ? 1 : -1
                crossings += 1
            }
            return evenOdd ? crossings % 2 == 1 : turns != 0
        }

        func distance(to at: SIMD2<Double>) -> Double {
            lines.map { a, b in
                let along = b - a, reach = (along * along).sum()
                let t = reach > 0 ? min(1, max(0, ((at - a) * along).sum() / reach)) : 0
                let off = at - a - along * t
                return (off * off).sum().squareRoot()
            }.min() ?? .infinity
        }
    }

    @Test func eachPaceHasItsRate() {
        #expect([ColosseumPace.calm, .steady, .full].map { $0.rate(most: 120, calm: 30) } == [30, 60, 120])
        #expect([ColosseumPace.calm, .steady, .full].map { $0.rate(most: 30, calm: 60) } == [30, 30, 30])
    }
}
