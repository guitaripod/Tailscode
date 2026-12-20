import Foundation
import Testing

@testable import TailscodeCore

private let programs: [BrandMark] = [.claudeCode, .codex, .openCode, .ohMyPi, .hermes, .goose, .copilot, .kiro]

/// Which of `n`×`n` sample points across the 24-unit box a face's shapes cover, the way a client
/// draws them: ink adds by its own fill rule, a cut clears, and over is laid on after the cuts.
private func coverage(_ shapes: [FaceShape], n: Int = 120) -> [Bool] {
    let rings = shapes.map { rings(of: $0.outline) }
    var covered = Array(repeating: false, count: n * n)
    for row in 0..<n {
        for column in 0..<n {
            let x = (Double(column) + 0.5) / Double(n) * 24, y = (Double(row) + 0.5) / Double(n) * 24
            var on = false
            for (index, shape) in shapes.enumerated() where shape.role == .ink {
                if inside(rings[index], x, y, evenOdd: shape.evenOdd) { on = true }
            }
            for (index, shape) in shapes.enumerated() where shape.role == .cut {
                if inside(rings[index], x, y, evenOdd: shape.evenOdd) { on = false }
            }
            for (index, shape) in shapes.enumerated() where shape.role == .over {
                if inside(rings[index], x, y, evenOdd: shape.evenOdd) { on = true }
            }
            covered[row * n + column] = on
        }
    }
    return covered
}

private func rings(of outline: BrandOutline) -> [[(Double, Double)]] {
    var rings: [[(Double, Double)]] = []
    var pen = (0.0, 0.0)
    for step in outline.steps {
        switch step {
        case .move(let x, let y):
            pen = (x, y)
            rings.append([pen])
        case .line(let x, let y):
            pen = (x, y)
            if rings.isEmpty { rings.append([]) }
            rings[rings.count - 1].append(pen)
        case .curve(let x1, let y1, let x2, let y2, let x, let y):
            if rings.isEmpty { rings.append([]) }
            for index in 1...12 {
                let t = Double(index) / 12, u = 1 - t
                rings[rings.count - 1].append(
                    (
                        u * u * u * pen.0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t * x,
                        u * u * u * pen.1 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y
                    ))
            }
            pen = (x, y)
        case .close:
            break
        }
    }
    return rings
}

private func inside(_ rings: [[(Double, Double)]], _ x: Double, _ y: Double, evenOdd: Bool) -> Bool {
    var winding = 0
    for ring in rings where ring.count > 2 {
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[j], b = ring[i]
            if (a.1 > y) != (b.1 > y), x < (b.0 - a.0) * (y - a.1) / (b.1 - a.1) + a.0 {
                winding += b.1 > a.1 ? 1 : -1
            }
            j = i
        }
    }
    return evenOdd ? winding % 2 != 0 : winding != 0
}

private func points(_ outline: BrandOutline) -> [(Double, Double)] {
    outline.steps.flatMap { step -> [(Double, Double)] in
        switch step {
        case .move(let x, let y), .line(let x, let y): return [(x, y)]
        case .curve(let x1, let y1, let x2, let y2, let x, let y): return [(x1, y1), (x2, y2), (x, y)]
        case .close: return []
        }
    }
}

private func icon(_ kind: ActivityKind) -> ActivityIcon { kind.icon }

@Suite struct FaceTests {
    @Test func everyStateReadsAsTheFaceItActsOut() {
        #expect(FacePose.read(nil) == .idle)
        #expect(FacePose.read(nil, settled: true) == .asleep)
        #expect(FacePose.read(icon(.thinking)) == .thinking)
        for kind: ActivityKind in [
            .working, .writing, .usingTool(name: "Bash", kind: .shell), .delegating(active: 2),
            .inBackground(tasks: 1), .retrying(attempt: 2), .compacting, .reconnecting,
        ] {
            #expect(FacePose.read(icon(kind)) == .working, "\(kind)")
        }
        for kind: ActivityKind in [.needsApproval, .needsAnswer, .stalled(tasks: 1)] {
            #expect(FacePose.read(icon(kind)) == .waiting, "\(kind)")
        }
        #expect(FacePose.read(icon(.failed)) == .error)
        #expect(FacePose.read(.finished) == .done)
        #expect(FacePose.read(icon(.queued(2))) == .idle)
        #expect(FacePose.read(icon(.offline), settled: true) == .asleep)
        #expect(FacePose.read(.idle, settled: true) == .asleep)
    }

    @Test func everyMarkAtRestIsItsOwnOutlineExactly() {
        let scene = FaceScene(t: 0, weights: [1, 0, 0, 0, 0, 0, 0], seed: 1, spin: 0, beat: 0, doneAge: 9)
        for mark in BrandMark.allCases {
            for minor in [false, true] {
                var pen = FacePen()
                _ = MarkRig.draw(mark, MarkRig.Dials(), open: 1, scene: scene, minor: minor, into: &pen)
                let drawn = pen.shapes.flatMap { points($0.outline) }, outline = points(mark.outline)
                #expect(drawn.count == outline.count, "\(mark)")
                let worst = zip(drawn, outline).map { max(abs($0.0 - $1.0), abs($0.1 - $1.1)) }.max() ?? 0
                #expect(worst < 1e-9, "\(mark) strays \(worst)")
            }
        }
    }

    @Test func theCritterTheWindowAndPiAtRestCoverWhatTheirOutlinesDo() {
        var critter = FacePen(), window = FacePen(), pi = FacePen()
        let scene = FaceScene(t: 0, weights: [1, 0, 0, 0, 0, 0, 0], seed: 1, spin: 0, beat: 0, doneAge: 9)
        CritterRig.draw(CritterRig.Dials(), open: 1, into: &critter)
        WindowRig.draw(WindowRig.Dials(), open: 1, scene: scene, into: &window)
        PiRig.draw(PiRig.Dials(), open: 1, into: &pi)
        for (mark, pen, allowed) in [
            (BrandMark.claudeCode, critter, 0.01), (.openCode, window, 0.01), (.ohMyPi, pi, 0.02),
        ] {
            let rig = coverage(pen.shapes), outline = coverage(FaceRigs.rest(mark))
            let inked = outline.filter { $0 }.count
            let wrong = zip(rig, outline).filter { $0 != $1 }.count
            #expect(inked > 500, "\(mark)")
            #expect(Double(wrong) / Double(inked) < allowed, "\(mark) differs at \(wrong) of \(inked)")
        }
    }

    @Test func everyFaceInEveryPoseStaysFiniteAndOnItsTile() {
        let crests =
            BrandMark.allCases.map { AgentCrest(agent: .openCode, name: "opencode", maker: $0) }
            + programs.map { AgentCrest(agent: $0, name: $0.company, maker: nil) }
            + [AgentCrest(agent: nil, name: "zorblax", maker: .claude), AgentCrest(agent: nil, name: "?", maker: nil)]
        for crest in crests {
            for pose in FacePose.allCases {
                var motion = FaceMotion(seed: crest.name + "\(crest.hero.map { "\($0)" } ?? "")")
                for step in 0..<60 {
                    let frame = motion.frame(at: Double(step) * 0.29, pose: pose, crest: crest, dark: true)
                    let marks = (frame.hero + frame.corner).flatMap { points($0.outline) }
                    let stray = marks.first { !($0.0 > -9 && $0.0 < 33 && $0.1 > -9 && $0.1 < 33) }
                    #expect(stray == nil, "\(crest.hero.map { "\($0)" } ?? "-") \(pose) at \(String(describing: stray))")
                    let flying = frame.sparks.flatMap { points($0.outline) }
                    #expect(flying.allSatisfy { $0.0.isFinite && $0.1.isFinite })
                    #expect(frame.sparks.allSatisfy { $0.alpha > 0 && $0.alpha <= 1 })
                    #expect(abs(frame.tile.tint.values.reduce(0, +) - 1) < 1e-9)
                    #expect(frame.tile.opacity > 0.5 && frame.tile.opacity <= 1)
                    #expect(frame.heroAlpha > 0.8 && frame.heroAlpha <= 1)
                }
            }
        }
    }

    @Test func everyMainCharacterAndEveryCornerIsAlive() {
        for mark in BrandMark.allCases {
            let crest = AgentCrest(agent: mark == .openCode ? .ohMyPi : .openCode, name: "x", maker: mark)
            for pose in [FacePose.idle, .working, .done] {
                var motion = FaceMotion(seed: "alive")
                let first = motion.frame(at: 0, pose: pose, crest: crest, dark: false)
                var moved = false, cornerMoved = false
                for step in 1...40 {
                    let frame = motion.frame(at: Double(step) * 0.25, pose: pose, crest: crest, dark: false)
                    moved = moved || frame.hero != first.hero
                    cornerMoved = cornerMoved || frame.corner != first.corner
                }
                #expect(moved, "\(mark) holds still while \(pose)")
                #expect(cornerMoved, "the corner beside \(mark) holds still while \(pose)")
            }
        }
    }

    @Test func aFaceIsTheSameEveryTimeAndTwoFacesNeverMoveInStep() {
        let crest = AgentCrest(agent: .openCode, name: "opencode", maker: .deepSeek)
        var one = FaceMotion(seed: "ses_1"), again = FaceMotion(seed: "ses_1"), other = FaceMotion(seed: "ses_2")
        var differs = false
        for step in 0..<90 {
            let time = 100 + Double(step) / 30
            let pose: FacePose = step < 45 ? .idle : .working
            let a = one.frame(at: time, pose: pose, crest: crest, dark: true)
            #expect(a == again.frame(at: time, pose: pose, crest: crest, dark: true))
            differs = differs || a.hero != other.frame(at: time, pose: pose, crest: crest, dark: true).hero
        }
        #expect(differs)
    }

    @Test func aNewPoseIsEasedIntoAndABackwardsClockLandsAtOnce() {
        let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude)
        var motion = FaceMotion(seed: "ease")
        let first = motion.frame(at: 10, pose: .idle, crest: crest, dark: true)
        #expect(first.tile.tint == [.crest: 1])
        let next = motion.frame(at: 10 + 1.0 / 30, pose: .waiting, crest: crest, dark: true)
        #expect((next.tile.tint[.warn] ?? 0) > 0.1 && (next.tile.tint[.warn] ?? 0) < 0.5)
        #expect(next.tile.edgeWidth > 1 && next.tile.edgeWidth < 1.5)
        var later = next
        for step in 2...30 { later = motion.frame(at: 10 + Double(step) / 30, pose: .waiting, crest: crest, dark: true) }
        #expect((later.tile.tint[.warn] ?? 0) > 0.99)
        let back = motion.frame(at: 3, pose: .error, crest: crest, dark: true)
        #expect(back.tile.tint == [.danger: 1])
        #expect(back.tile.edgeWidth == 2)
    }

    @Test func reduceMotionHoldsTheMarksStillAndLetsTheTileSayThePose() {
        let crest = AgentCrest(agent: .openCode, name: "opencode", maker: .gemini)
        var motion = FaceMotion(seed: "still")
        for step in 0..<20 {
            let frame = motion.frame(at: Double(step) * 0.2, pose: .working, crest: crest, dark: false, reduceMotion: true)
            #expect(frame.hero == FaceRigs.rest(.gemini))
            #expect(frame.corner == FaceRigs.rest(.openCode))
            #expect(frame.sparks.isEmpty)
            #expect(frame.tile.sweep == 0)
            #expect(frame.tile.tint == [.accent: 1])
        }
        let still = FaceMotion.still(.asleep, crest: crest, dark: true)
        #expect(still.tile.tint == [.textDim: 1])
        #expect(still.tile.opacity < 0.6)
    }

    @Test func whatFliesRisesOnTheSideTheCornerLeavesFree() {
        for maker in [BrandMark.deepSeek, .gemini, .meta, .mistral] {
            let crest = AgentCrest(agent: .openCode, name: "opencode", maker: maker)
            for pose in [FacePose.thinking, .waiting, .error, .asleep] {
                var motion = FaceMotion(seed: "side")
                var seen = 0
                for step in 0..<60 {
                    let frame = motion.frame(at: Double(step) * 0.11, pose: pose, crest: crest, dark: true)
                    for spark in frame.sparks where [.accentDim, .warn, .textDim].contains(spark.ink)
                        || (spark.ink == .sweat && pose == .error)
                    {
                        let xs = points(spark.outline).map(\.0)
                        #expect(xs.max() ?? 0 < 12, "\(maker) \(pose)")
                        seen += 1
                    }
                }
                #expect(seen > 0, "\(maker) shows nothing while \(pose)")
            }
        }
    }

    @Test func theWhaleSpoutsAndTheStarsTwinkle() {
        func inks(_ maker: BrandMark, _ pose: FacePose) -> Set<FaceInk> {
            var motion = FaceMotion(seed: "sea")
            let crest = AgentCrest(agent: .openCode, name: "opencode", maker: maker)
            return Set(
                (0..<40).flatMap { motion.frame(at: Double($0) * 0.1, pose: pose, crest: crest, dark: true).sparks.map(\.ink) })
        }
        #expect(inks(.deepSeek, .working).contains(.sweat))
        #expect(!inks(.meta, .working).contains(.sweat))
        #expect(inks(.gemini, .working).contains(.crest))
        #expect(!inks(.mistral, .working).contains(.crest))
    }

    @Test func theSweepRunsAlongTheBorderBrightestAtItsHead() {
        var motion = FaceMotion(seed: "sweep")
        var frame = motion.frame(at: 0, pose: .working, crest: nil, dark: true)
        for step in 1...20 { frame = motion.frame(at: Double(step) / 30, pose: .working, crest: nil, dark: true) }
        #expect(frame.tile.sweep > 0.9)
        #expect(frame.tile.sweepAt > 0)
        let side = 40.0, radius = 12.0, inset = 1.0
        let glints = frame.tile.comet(side: side, radius: radius, inset: inset)
        #expect(glints.count > 20)
        for glint in glints {
            #expect(glint.alpha > 0 && glint.alpha <= frame.tile.sweep + 1e-9)
            for (x, y) in [(glint.x0, glint.y0), (glint.x1, glint.y1)] {
                let inner = side - 2 * inset, r = radius - inset
                let qx = min(max(x - inset, r), inner - r), qy = min(max(y - inset, r), inner - r)
                let reach = hypot(x - inset - qx, y - inset - qy)
                #expect(abs(reach - r) < 1e-6, "(\(x), \(y)) is off the border")
            }
        }
        let brightest = glints.max { $0.alpha < $1.alpha }!
        #expect(brightest.alpha > 0.85 * frame.tile.sweep)
        let idle = FaceMotion.still(.idle, crest: nil, dark: true)
        #expect(idle.tile.comet(side: side, radius: radius, inset: inset).isEmpty)
    }

    @Test func aFaceThatChangesWhoItIsPopsBackIn() {
        var motion = FaceMotion(seed: "pop")
        let opencode = AgentCrest(agent: .openCode, name: "opencode", maker: nil)
        let deep = AgentCrest(agent: .openCode, name: "opencode", maker: .deepSeek)
        _ = motion.frame(at: 1, pose: .asleep, crest: opencode, dark: true)
        let swapped = motion.frame(at: 1.05, pose: .asleep, crest: deep, dark: true)
        let settled = motion.frame(at: 2, pose: .asleep, crest: deep, dark: true)
        func width(_ frame: FaceFrame) -> Double {
            let xs = frame.hero.flatMap { points($0.outline).map(\.0) }
            return (xs.max() ?? 0) - (xs.min() ?? 0)
        }
        #expect(width(swapped) < width(settled) * 0.95)
        #expect(swapped.corner.isEmpty == false)
    }

    @Test func aRowOfLivingFacesCostsAlmostNothing() {
        let crests = BrandMark.allCases.map { AgentCrest(agent: .openCode, name: "opencode", maker: $0) }
        var motions = crests.map { FaceMotion(seed: $0.hero.map { "\($0)" } ?? "") }
        var frames = 0
        let start = Date()
        for step in 0..<12 {
            for pose in FacePose.allCases {
                for index in motions.indices {
                    _ = motions[index].frame(at: Double(step) / 30, pose: pose, crest: crests[index], dark: true)
                    frames += 1
                }
            }
        }
        let each = Date().timeIntervalSince(start) / Double(frames)
        #expect(each < 0.0005, "a frame takes \(each * 1e6) µs")
    }
}
