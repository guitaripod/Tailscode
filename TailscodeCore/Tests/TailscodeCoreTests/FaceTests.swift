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
    /// A set of dials is mixed as a row of numbers, so it may hold nothing that is not one.
    @Test func everyDialIsANumber() {
        func check<Dials: FaceDials>(_ dials: Dials) {
            let children = Array(Mirror(reflecting: dials).children)
            #expect(children.allSatisfy { $0.value is Double } && children.count == Dials.count, "\(Dials.self)")
        }
        check(IronwitRig.Dials())
        check(MarkRig.Dials())
    }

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

    /// One that floats apart does so whenever it is awake, and sits down on its outline to sleep.
    @Test func everyCharacterAtRestIsItsOwnOutlineExactly() {
        for mark in BrandMark.allCases {
            let rest: FacePose = BrandMark.faceless.contains(mark) ? .asleep : .idle
            let scene = FaceScene(t: 0, weights: PoseWeights(rest), seed: 1, beat: 0, doneAge: 9)
            for minor in [false, true] {
                var pen = FacePen()
                _ = MarkRig.draw(mark, MarkRig.Dials(), open: 1, scene: scene, minor: minor, into: &pen)
                let drawn = points(pen.shapes[0].outline), outline = points(mark.outline)
                #expect(pen.shapes.count == 1, "\(mark)")
                #expect(drawn.count == outline.count, "\(mark)")
                let worst = zip(drawn, outline).map { max(abs($0.0 - $1.0), abs($0.1 - $1.1)) }.max() ?? 0
                #expect(worst < 1e-9, "\(mark) strays \(worst)")
            }
        }
    }

    @Test func everyCharacterHasEyesInItsOwnDrawingThatSeeShutAndFeel() {
        let scene = FaceScene(t: 0, weights: PoseWeights(.idle), seed: 1, beat: 0, doneAge: 9)
        #expect(BrandMark.faceless.allSatisfy { MarkAnatomy.of($0).eyes.isEmpty })
        for mark in BrandMark.allCases where !BrandMark.faceless.contains(mark) {
            let anatomy = MarkAnatomy.of(mark)
            #expect(anatomy.eyes.count == (BrandMark.inProfile.contains(mark) ? 1 : 2), "\(mark)")
            for index in anatomy.eyes {
                let eye = anatomy.parts[index]
                #expect(eye.width > 1.7 && eye.height > 1.8 && eye.width < 4 && eye.height < 4, "\(mark) \(eye.width)")
                #expect(eye.parent != nil, "\(mark) has an eye outside its body")
            }
            func inked(_ change: (inout MarkRig.Dials) -> Void, open: Double = 1) -> [FaceShape] {
                var pen = FacePen(), dials = MarkRig.Dials()
                change(&dials)
                _ = MarkRig.draw(mark, dials, open: open, scene: scene, minor: false, into: &pen)
                return pen.shapes
            }
            let rest = inked { _ in }
            #expect(inked({ $0.lx = 1 }) != rest, "\(mark) cannot glance")
            #expect(inked({ _ in }, open: 0) != rest, "\(mark) cannot blink")
            for feeling in [inked { $0.happy = 1 }, inked { $0.cross = 1 }] {
                let felt = feeling.filter { $0.role != .ink }
                #expect(felt.count >= anatomy.eyes.count, "\(mark)")
                #expect(felt.allSatisfy { $0.role == (anatomy.isHole(anatomy.eyes.lowerBound) ? .cut : .over) }, "\(mark)")
            }
        }
    }

    @Test func everyLimbNamesPartsItsDrawingHasAndNeverAnEye() {
        for mark in BrandMark.allCases {
            let anatomy = MarkAnatomy.of(mark)
            for limb in MarkCharacter.of(mark).limbs {
                #expect(!anatomy.carried(by: limb.runs).isEmpty, "\(mark)")
                #expect(limb.runs.allSatisfy { anatomy.parts.indices.contains($0) && !anatomy.eyes.contains($0) }, "\(mark)")
                #expect(limb.x > -2 && limb.x < 26 && limb.y > -2 && limb.y < 26, "\(mark)")
            }
        }
    }

    @Test func aHandIsRaisedToThinkAndWavedToAsk() {
        func top(_ change: (inout MarkRig.Dials) -> Void) -> Double {
            var pen = FacePen(), dials = MarkRig.Dials()
            change(&dials)
            let scene = FaceScene(t: 0, weights: PoseWeights(.idle), seed: 1, beat: 0, doneAge: 9)
            _ = MarkRig.draw(.claudeCode, dials, open: 1, scene: scene, minor: false, into: &pen)
            let hands = points(pen.shapes[0].outline).filter { $0.0 > 20.6 }
            return hands.map(\.1).min() ?? 24
        }
        #expect(top { $0.aR = 2.3 } < top { _ in } - 2)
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
                    #expect(frame.opacity > 0.5 && frame.opacity <= 1)
                    let lit = frame.aura.behind + frame.aura.front
                    #expect(lit.allSatisfy { $0.alpha > 0 && $0.alpha <= 1 })
                    #expect(lit.flatMap { points($0.outline) }.allSatisfy { $0.0.isFinite && $0.1.isFinite })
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
        #expect(first.opacity == 1)
        let next = motion.frame(at: 10 + 1.0 / 30, pose: .asleep, crest: crest, dark: true)
        #expect(next.opacity < 1 && next.opacity > 0.9)
        var later = next
        for step in 2...30 { later = motion.frame(at: 10 + Double(step) / 30, pose: .asleep, crest: crest, dark: true) }
        #expect(abs(later.opacity - 0.8) < 0.01)
        #expect(later.heroAlpha == 1)
        let back = motion.frame(at: 3, pose: .working, crest: crest, dark: true)
        #expect(back.opacity == 1)
    }

    @Test func reduceMotionHoldsTheMarksAndTheAuraStill() {
        let crest = AgentCrest(agent: .openCode, name: "opencode", maker: .gemini, tier: .three)
        var motion = FaceMotion(seed: "still")
        let first = motion.frame(at: 0, pose: .working, crest: crest, dark: false, reduceMotion: true)
        #expect(!first.aura.behind.isEmpty)
        #expect(first.aura.front.isEmpty)
        for step in 1..<20 {
            let frame = motion.frame(at: Double(step) * 0.2, pose: .working, crest: crest, dark: false, reduceMotion: true)
            #expect(frame.hero == FaceRigs.rest(.gemini))
            #expect(frame.corner == FaceRigs.rest(.openCode))
            #expect(frame.sparks.isEmpty)
            #expect(frame.aura == first.aura)
        }
        let still = FaceMotion.still(.asleep, crest: crest, dark: true)
        #expect(still.aura.isEmpty)
        #expect(abs(still.opacity - 0.8) < 0.01)
        let stove = FaceMotion.still(.asleep, crest: nil, dark: true)
        #expect(stove.opacity < 0.6)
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

    @Test func theKettleSteamsTheDiverBubblesAndStarsTwinkleRoundTheWizard() {
        func inks(_ maker: BrandMark, _ pose: FacePose) -> Set<FaceInk> {
            var motion = FaceMotion(seed: "sea")
            let crest = AgentCrest(agent: .goose, name: "goose", maker: maker)
            return Set(
                (0..<40).flatMap { motion.frame(at: Double($0) * 0.1, pose: pose, crest: crest, dark: true).sparks.map(\.ink) })
        }
        #expect(inks(.ollama, .working).contains(.textDim))
        #expect(inks(.openCode, .working).contains(.info))
        #expect(!inks(.meta, .working).contains(.info))
        #expect(inks(.hermes, .working).contains(.crest))
        #expect(!inks(.mistral, .working).contains(.crest))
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

    /// How many of ten seconds' frames in `pose` a client that paints only what looks different
    /// paints, on a face drawn a little over three pixels to the unit.
    private func painted(_ pose: FacePose, crest: AgentCrest, within units: Double = 0.077) -> (painted: Int, furthest: Double) {
        var motion = FaceMotion(seed: "looks")
        var last: FaceFrame?, painted = 0, furthest = 0.0
        for step in 0..<300 {
            let frame = motion.frame(at: 40 + Double(step) / 30, pose: pose, crest: crest, dark: true)
            if let last, frame.looksLike(last, within: units) {
                for (mine, theirs) in zip(frame.hero, last.hero) {
                    for (a, b) in zip(points(mine.outline), points(theirs.outline)) {
                        furthest = max(furthest, abs(a.0 - b.0), abs(a.1 - b.1))
                    }
                }
                continue
            }
            last = frame
            painted += 1
        }
        return (painted, furthest)
    }

    @Test func aFaceThatOnlyBreathesIsPaintedFarLessThanItMovesAndNeverFallsBehind() {
        for maker in [BrandMark.claude, .deepSeek, .openAI] {
            let crest = AgentCrest(agent: .openCode, name: "opencode", maker: maker)
            let resting = painted(.idle, crest: crest), working = painted(.working, crest: crest)
            #expect(resting.painted < 200, "\(maker) at rest was painted \(resting.painted) of 300 times")
            #expect(working.painted > resting.painted, "\(maker)")
            #expect(resting.furthest < 0.077 && working.furthest < 0.077, "\(maker)")
        }
    }

    @Test func anythingThatChangesAFaceMakesItLookDifferent() {
        let claude = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude)
        var motion = FaceMotion(seed: "same")
        let frame = motion.frame(at: 5, pose: .working, crest: claude, dark: true)
        #expect(frame.looksLike(frame, within: 0.01))
        var faded = frame, flashing = frame, bare = frame, moved = frame
        faded.opacity -= 0.1
        flashing.evolving = true
        bare.corner = []
        bare.sparks = []
        moved.hero[0].outline = BrandOutline(steps: moved.hero[0].outline.steps.map {
            if case .move(let x, let y) = $0 { return .move(x: x + 0.2, y: y) }
            return $0
        })
        #expect(!frame.looksLike(faded, within: 0.1))
        #expect(!flashing.looksLike(flashing, within: 0.1))
        #expect(frame.sparks.isEmpty && frame.corner.isEmpty || !frame.looksLike(bare, within: 0.1))
        #expect(!frame.looksLike(moved, within: 0.1))
    }

    @Test func aRowOfLivingFacesCostsAlmostNothing() {
        let crests = BrandMark.allCases.map { AgentCrest(agent: .openCode, name: "opencode", maker: $0) }
        var motions = crests.map { FaceMotion(seed: $0.hero.map { "\($0)" } ?? "") }
        var frames = 0
        let spent = Bench.cheapest(of: 3) {
            frames = 0
            for step in 0..<12 {
                for pose in FacePose.allCases {
                    for index in motions.indices {
                        _ = motions[index].frame(at: Double(step) / 30, pose: pose, crest: crests[index], dark: true)
                        frames += 1
                    }
                }
            }
        }
        let each = spent.milliseconds / 1000 / Double(frames)
        #expect(each < 0.0005, "a frame takes \(each * 1e6) µs")
    }
}
