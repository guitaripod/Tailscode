import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private func outlinePoints(_ outline: BrandOutline) -> [(Double, Double)] {
    outline.steps.compactMap { step in
        switch step {
        case .move(let x, let y), .line(let x, let y): return (x, y)
        case .curve(_, _, _, _, let x, let y): return (x, y)
        case .close: return nil
        }
    }
}

private func crest(_ form: AuraForm) -> AgentCrest {
    AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, form: form)
}

/// How far above the face's box the aura's outermost flame reaches on average over two seconds of
/// work, in units of the 24-unit box.
private func crownHeight(_ form: AuraForm) -> Double {
    var motion = FaceMotion(seed: "crown")
    var total = 0.0, frames = 0
    for step in 0..<120 {
        let frame = motion.frame(at: Double(step) / 60, pose: .working, crest: crest(form), dark: true)
        guard step >= 30, let outer = frame.aura.behind.first else { continue }
        total += -(outlinePoints(outer.outline).map(\.1).min() ?? 0)
        frames += 1
    }
    return total / Double(max(1, frames))
}

@Suite struct AuraTests {
    @Test func everyEffortLevelChoosesItsForm() {
        let expected: [(String?, AuraForm)] = [
            (nil, .plain), ("none", .plain), ("minimal", .plain), ("low", .plain), ("medium", .gold),
            ("high", .charged), ("xhigh", .towering), ("max", .crimson), (Ultracode.effortLevel, .azure),
        ]
        for (effort, form) in expected {
            #expect(AuraForm.read(effort: effort) == form, "\(effort ?? "nil")")
        }
        #expect(AuraForm.allCases.sorted() == AuraForm.allCases)
        #expect(AuraForm.allCases.filter(\.isDivine) == [.crimson, .azure])
    }

    @Test func aChatWearsTheFormOfTheEffortItRunsAt() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var session = AgentSession(
            id: "aura-s", agentType: .claudeCode, title: "Fix it", createdAt: now, updatedAt: now, isActive: true,
            model: "claude-opus-5")
        session.reasoningEffort = "high"
        let entry = SessionEntry(
            profileID: "aura-p", profileName: "studio", host: "studio", backendType: .claudeCode, session: session)
        #expect(AgentCrest.read(entry).form == .charged)
        let header = AgentCrest.read(
            session, agent: .claudeCode, model: "claude-opus-5", providerID: "anthropic", effort: "max")
        #expect(header.form == .crimson)
        let summoned = AgentCrest.read(
            session, agent: .claudeCode, model: "claude-opus-5", providerID: "anthropic", effort: Ultracode.effortLevel)
        #expect(summoned.form == .azure)
    }

    @Test func anUntransformedAgentGivesOffKiOnlyWhileItWorks() {
        var motion = FaceMotion(seed: "plain")
        #expect(motion.frame(at: 0, pose: .idle, crest: crest(.plain), dark: true).aura.isEmpty)
        var working = FaceAura.none
        for step in 1...30 { working = motion.frame(at: Double(step) / 30, pose: .working, crest: crest(.plain), dark: true).aura }
        #expect(!working.behind.isEmpty)
    }

    @Test func aSleeperBurnsNothingAndMegatronNeverBurns() {
        for form in AuraForm.allCases {
            #expect(FaceMotion.still(.asleep, crest: crest(form), dark: true).aura.isEmpty, "\(form)")
        }
        var motion = FaceMotion(seed: "keeper")
        for step in 0..<30 {
            #expect(motion.frame(at: Double(step) / 30, pose: .working, cast: .megatron, dark: true).aura.isEmpty)
        }
    }

    @Test func eachGoldFormBurnsHigherThanTheOneBelowIt() {
        let gold = crownHeight(.gold), charged = crownHeight(.charged), towering = crownHeight(.towering)
        #expect(gold > 0)
        #expect(charged > gold)
        #expect(towering > charged)
    }

    @Test func noFlamePassesItsRoomAndATallerBlazeStillStandsTaller() {
        let room = AuraBounds(side: 48, heroShare: 0.7, above: 8, left: 8, right: 3)
        let makers: [BrandMark] = [.claude, .deepSeek, .gemini, .openAI, .mistral, .meta]
        for maker in makers {
            var crowns: [AuraForm: Double] = [:]
            for form in AuraForm.allCases {
                var motion = FaceMotion(seed: "room", room: room)
                let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: maker, form: form)
                var tops: [Double] = []
                for step in 0..<240 {
                    let aura = motion.frame(at: Double(step) / 12, pose: .working, crest: crest, dark: true).aura
                    let points = (aura.behind + aura.front).flatMap { outlinePoints($0.outline) }
                    #expect(points.allSatisfy { $0.0 > room.left && $0.0 < room.right && $0.1 > room.top }, "\(maker) \(form)")
                    if let crown = aura.behind.first.map({ outlinePoints($0.outline).map(\.1).min() ?? 0 }) { tops.append(-crown) }
                }
                crowns[form] = tops.reduce(0, +) / Double(max(1, tops.count))
            }
            #expect(crowns[.plain]! < crowns[.gold]! && crowns[.gold]! < crowns[.charged]!, "\(maker)")
            #expect(crowns[.charged]! < crowns[.towering]!, "\(maker)")
        }
    }

    @Test func aRoomLeavesAloneWhatFitsIt() {
        let room = AuraBounds(side: 48, heroShare: 0.7, above: 12, left: 12, right: 12)
        #expect(room.bring(12, 0) == (12, 0))
        #expect(room.bring(4, 24) == (4, 24))
        #expect(room.bring(20, -5) == (20, -5))
    }

    @Test func workingBurnsHigherThanResting() {
        func height(_ pose: FacePose) -> Double {
            var motion = FaceMotion(seed: "power")
            var frame = motion.frame(at: 0, pose: pose, crest: crest(.gold), dark: true)
            for step in 1...60 { frame = motion.frame(at: Double(step) / 30, pose: pose, crest: crest(.gold), dark: true) }
            return -(frame.aura.behind.first.map { outlinePoints($0.outline).map(\.1).min() ?? 0 } ?? 0)
        }
        #expect(height(.working) > height(.idle))
        #expect(height(.idle) > height(.error))
    }

    @Test func theAuraIsADozenDrawingsASecondAtWorkAndFewerAtRestWhateverTheFrameRate() {
        func drawings(_ pose: FacePose) -> Int {
            var motion = FaceMotion(seed: "cels")
            var seen: [Int] = []
            for step in 0..<120 {
                let aura = motion.frame(at: 5 + Double(step) / 60, pose: pose, crest: crest(.charged), dark: true).aura
                if seen.last != aura.drawing { seen.append(aura.drawing) }
            }
            return seen.count
        }
        #expect((22...26).contains(drawings(.working)), "\(drawings(.working)) drawings in two seconds at work")
        #expect((9...13).contains(drawings(.idle)), "\(drawings(.idle)) drawings in two seconds at rest")
        var again = FaceMotion(seed: "cels")
        let first = again.frame(at: 5, pose: .working, crest: crest(.charged), dark: true).aura
        let same = again.frame(at: 5 + 1.0 / 240, pose: .working, crest: crest(.charged), dark: true).aura
        #expect(first == same)
    }

    @Test func climbingToAHigherFormFlashesAndThrowsARing() {
        var motion = FaceMotion(seed: "climb")
        var before = FaceAura.none
        for step in 0...30 { before = motion.frame(at: Double(step) / 30, pose: .working, crest: crest(.gold), dark: true, transforms: true).aura }
        let climb = 1 + 1.0 / 30
        let impact = AuraTransformation.of(.towering)?.impact ?? 0
        let duration = AuraTransformation.of(.towering)?.duration ?? 0
        var time = climb
        while time < climb + impact {
            _ = motion.frame(at: time, pose: .working, crest: crest(.towering), dark: true, transforms: true)
            time += 1.0 / 30
        }
        let flash = motion.frame(at: climb + impact + 0.05, pose: .working, crest: crest(.towering), dark: true, transforms: true).aura
        let brightest = { (aura: FaceAura) in aura.glows.map(\.alpha).max() ?? 0 }
        #expect(brightest(flash) > brightest(before) + 0.2)
        #expect(flash.behind.count > before.behind.count)
        var settled = flash
        time = climb + impact + 0.1
        while time < climb + duration + 0.6 {
            settled = motion.frame(at: time, pose: .working, crest: crest(.towering), dark: true, transforms: true).aura
            time += 1.0 / 30
        }
        #expect(settled.glows.count == 1)
        let falling = motion.frame(at: 3, pose: .working, crest: crest(.gold), dark: true, transforms: true).aura
        #expect(brightest(falling) <= brightest(settled) + 1e-9)
    }

    @Test func godKiDriftsWithEmbersOrGlitterAndGoldCracklesAtTheTop() {
        func front(_ form: AuraForm) -> Int {
            var motion = FaceMotion(seed: "front")
            return (0..<180).map { motion.frame(at: Double($0) / 30, pose: .working, crest: crest(form), dark: true).aura.front.count }
                .reduce(0, +)
        }
        #expect(front(.gold) == 0)
        #expect(front(.charged) > 0)
        #expect(front(.towering) > front(.charged))
        #expect(front(.crimson) > 0)
        #expect(front(.azure) > 0)
    }
}

@Suite("Transformations")
struct AuraTransformationTests {
    @Test("only a climb transforms, and the plain form never does")
    func onlyAClimbTransforms() {
        #expect(AuraTransformation.climb(from: .plain, to: .gold)?.form == .gold)
        #expect(AuraTransformation.climb(from: .gold, to: .azure)?.form == .azure)
        #expect(AuraTransformation.climb(from: .azure, to: .crimson) == nil)
        #expect(AuraTransformation.climb(from: .charged, to: .charged) == nil)
        #expect(AuraTransformation.of(.plain) == nil)
        for form in AuraForm.allCases where form != .plain {
            let move = AuraTransformation.of(form)
            #expect(move != nil && move!.impact < move!.duration, "\(form)")
            #expect(move.map { $0.impact >= 0.8 && $0.impact <= 1.15 } == true, "\(form) charges for about a second, then hits")
            #expect(move.map { $0.duration >= 2.1 && $0.duration <= 2.6 } == true, "\(form) blazes long enough to enjoy")
        }
    }

    @Test("the god forms change the whole edge, the gold ones only the fighter, and the third shakes the box")
    func whatEachFormTouches() {
        #expect(AuraTransformation.of(.gold)?.edge == nil && AuraTransformation.of(.charged)?.edge == nil)
        #expect(AuraTransformation.of(.towering)?.quake != nil && AuraTransformation.of(.towering)?.edge == nil)
        let god = AuraTransformation.of(.crimson)?.edge
        let blue = AuraTransformation.of(.azure)?.edge
        #expect(god?.reach == 0.5 && god?.glitters == false)
        #expect(blue?.reach == 1 && blue?.glitters == true)
        for form in [AuraForm.crimson, .azure] {
            let move = AuraTransformation.of(form)
            let run = move?.edge?.run ?? 0
            #expect(move.map { $0.edgeStart > 0 && abs($0.edgeStart + run - $0.impact) < 1e-9 } == true, "the blow lands where the light meets")
        }
        #expect(blue?.metal.first == blue?.metal.last && god?.metal.first == god?.metal.last)
    }

    @Test("a streak leaves moving, hits the meeting at its fastest, and gives way to the ringing edge")
    func aStreakArrives() throws {
        let edge = try #require(AuraTransformation.of(.azure)?.edge)
        var last = -1.0, lastStep = 0.0
        for step in 0...60 {
            let head = edge.head(at: edge.run * Double(step) / 60)
            #expect(head >= last)
            if step > 0 { #expect(head - last >= lastStep - 1e-12, "never braking"); lastStep = head - last }
            last = head
        }
        #expect(edge.head(at: edge.run) == edge.reach)
        #expect(edge.head(at: edge.run * 0.1) > edge.reach * 0.04, "already moving when it leaves")
        #expect(edge.span(at: edge.run * 0.5) != nil && edge.span(at: edge.run + 0.01) == nil)
        let late = try #require(edge.span(at: edge.run * 0.98))
        #expect(late.to - late.from > edge.tail * 0.99, "the whole tail is there when it lands")
        for form in [AuraForm.crimson, .azure] {
            let move = try #require(AuraTransformation.of(form))
            #expect((move.edge?.run ?? 1) <= 0.3, "\(form)'s light slams round rather than crawls")
        }
        #expect(edge.ringing(at: edge.run) == 1 && edge.ringing(at: edge.run + edge.ring + 1e-9) == 0)
        let god = try #require(AuraTransformation.of(.crimson))
        #expect(god.glints(at: 0.2).isEmpty)
        #expect(!(AuraTransformation.of(.azure)?.glints(at: 0.2).isEmpty ?? true))
    }

    @Test("the edge is walked from the middle of the bottom, both ways, and meets at the top")
    func theEdgeLoop() {
        let loop = EdgeLoop(width: 400, height: 800, radius: 50)
        let start = loop.point(at: 0)
        #expect(abs(start.x - 200) < 1e-6 && abs(start.y - 800) < 1e-6)
        let top = loop.point(at: 0.5)
        #expect(abs(top.x - 200) < 1e-6 && abs(top.y) < 1e-6)
        let expected = 2 * 300.0 + 2 * 700.0 + 2 * Double.pi * 50
        #expect(abs(loop.perimeter - expected) < 1e-6)
        for share in stride(from: 0.0, through: 1.0, by: 0.05) {
            let one = loop.point(at: share), other = loop.point(at: share, clockwise: false)
            #expect(abs(one.x + other.x - 400) < 1e-6 && abs(one.y - other.y) < 1e-6, "mirrored at \(share)")
            #expect(one.x >= -1e-6 && one.x <= 400 + 1e-6 && one.y >= -1e-6 && one.y <= 800 + 1e-6)
        }
        #expect(loop.point(at: 0.1).x < 200, "clockwise leaves to the left along the bottom")
        #expect(loop.points(from: 0, to: 0.25, clockwise: true, step: 10).count > 2)
    }

    @Test("the window takes the blow from the third form up, thrown at once and still within a fifth of a second")
    func theJolt() throws {
        #expect(AuraTransformation.of(.gold)?.jolt == nil && AuraTransformation.of(.charged)?.jolt == nil)
        for form in [AuraForm.towering, .crimson, .azure] {
            let jolt = try #require(AuraTransformation.of(form)?.jolt, "\(form)")
            #expect(jolt.duration <= 0.2 && jolt.amplitude <= 4)
            #expect(jolt.offset(since: 0) == 0 && jolt.offset(since: jolt.duration) == 0)
            let swings = stride(from: 0.0, to: jolt.duration, by: 0.002).map { jolt.offset(since: $0) }
            let first = try #require(swings.firstIndex { abs($0) > jolt.amplitude * 0.5 })
            #expect(Double(first) * 0.002 < 0.03, "thrown at once")
            #expect(swings.allSatisfy { abs($0) <= jolt.amplitude })
            #expect(abs(swings.suffix(10).map(abs).max() ?? 1) < jolt.amplitude * 0.05, "still by the end")
        }
    }

    @Test("the box shudders only while the third gathers, never past its amplitude")
    func theQuake() throws {
        let quake = try #require(AuraTransformation.of(.towering)?.quake)
        #expect(quake.offset(at: 0) == 0 && quake.offset(at: quake.duration) == 0)
        let peak = stride(from: 0.0, to: quake.duration, by: 0.002).map { abs(quake.offset(at: $0)) }.max() ?? 0
        #expect(peak > quake.amplitude * 0.5 && peak <= quake.amplitude)
    }

    @Test("every transformation is felt, harder up the ladder, landing on its impact, and silenced by the setting")
    func theHandFeelsIt() throws {
        #expect(HapticRecipe.transformation(.plain).isEmpty)
        #expect(HapticRecipe.beats(for: .transform) == HapticRecipe.transformation(.gold))
        for form in AuraForm.allCases where form != .plain {
            let move = try #require(AuraTransformation.of(form))
            let beats = HapticRecipe.transformation(form)
            #expect(beats.contains { !$0.isContinuous && abs($0.start - move.impact) < 0.05 && $0.intensity >= 0.9 }, "\(form)")
            #expect(beats.allSatisfy { $0.start + $0.duration <= move.duration }, "\(form) is over when the moment is")
            #expect(move.beats(strength: 0).isEmpty)
        }
        #expect(HapticRecipe.transformation(.azure).count > HapticRecipe.transformation(.gold).count)
        #expect(HapticRecipe.transformation(.charged).contains { $0.sharpness > 0.9 }, "lightning is sharp")
        #expect(HapticRecipe.transformation(.crimson).allSatisfy { $0.sharpness < 0.2 }, "god ki is calm")
    }

    @Test("where a level is chosen, it leads with its form's name")
    func theNames() {
        #expect(ModelDial.caption("medium").hasPrefix(Localized.text("Super 1")))
        #expect(ModelDial.caption("high").hasPrefix(Localized.text("Super 2")))
        #expect(ModelDial.caption("xhigh").hasPrefix(Localized.text("Super 3")))
        #expect(ModelDial.caption("max").hasPrefix(Localized.text("Super God") + " · "))
        #expect(ModelDial.caption(Ultracode.effortLevel).hasPrefix(Localized.text("Super God Blue")))
        #expect(ModelDial.caption("low") == Localized.text("answers, not thinking"))
        #expect(AuraForm.allCases.compactMap(\.title).count == 5)
    }

    @Test("the prompt box wears every form but the plain one, quietly, with lightning only where it crackles")
    func theComposerRing() throws {
        #expect(ComposerAuraLook.of(.plain) == nil)
        for form in AuraForm.allCases where form != .plain {
            let look = try #require(ComposerAuraLook.of(form))
            #expect(look.metal.first == look.metal.last)
            var glows: [Double] = []
            for time in stride(from: 0.0, to: 6, by: 0.013) {
                let sample = look.sample(at: time)
                #expect(sample.phase >= 0 && sample.phase < 1 && sample.glow >= 0 && sample.glow <= 1)
                glows.append(sample.glow)
            }
            #expect((glows.max() ?? 1) <= look.strength + 1e-9, "\(form): the ring itself never flashes")
            #expect(look.crackling.isEmpty == !(form == .charged || form == .towering), "\(form)")
        }
        let charged = try #require(ComposerAuraLook.of(.charged))
        let towering = try #require(ComposerAuraLook.of(.towering))
        #expect(towering.crackling.count > charged.crackling.count, "the third crackles harder")
    }

    @Test("a bolt is a few points of the ring, struck and flickering out within its life, inside its loop")
    func theBolts() throws {
        let look = try #require(ComposerAuraLook.of(.towering))
        let loop = EdgeLoop(width: 360, height: 90, radius: 20)
        for spark in look.crackling + look.burst {
            #expect(spark.at >= 0 && spark.at < 1)
            #expect(spark.light(at: spark.born) == 1 && spark.light(at: spark.born + ComposerSpark.life + 1e-9) == 0)
            #expect(spark.light(at: spark.born - 0.001) == 0)
            #expect(spark.light(at: spark.born + 0.06) < 0.5, "it flickers")
            let strokes = spark.strokes(on: loop)
            #expect(strokes.count == (spark.reach > 0 ? 2 : 1))
            for point in strokes.joined() {
                #expect(point.x.isFinite && point.y.isFinite)
                #expect(point.x > -spark.reach - 6 && point.x < 360 + spark.reach + 6)
                #expect(point.y > -spark.reach - 6 && point.y < 90 + spark.reach + 6)
            }
            let ends = try #require(strokes.first)
            let span = hypot(ends.last!.x - ends.first!.x, ends.last!.y - ends.first!.y)
            #expect(span <= spark.length + 1e-6, "it crawls along the ring, never across the box")
        }
        for spark in look.crackling {
            #expect(spark.born > 0 && spark.born + ComposerSpark.life < ComposerAuraLook.crackleSeconds)
            let keys = spark.keys(period: ComposerAuraLook.crackleSeconds)
            #expect(keys.first?.time == 0 && keys.last?.time == 1 && keys.contains { $0.light == 1 })
            #expect(zip(keys, keys.dropFirst()).allSatisfy { $0.time <= $1.time })
        }
        let lit = stride(from: 0.0, to: 20, by: 0.01).map { look.crackling(at: $0).count }
        #expect(lit.contains { $0 > 0 } && (lit.max() ?? 0) <= 3, "a few bolts at a time, never the whole ring")
        let burst = look.burst
        #expect(burst.count == look.burstBolts && look.burstSeconds <= 0.3)
        let around = burst.map(\.at).sorted()
        #expect(zip(around, around.dropFirst()).allSatisfy { $1 - $0 < 2.0 / Double(burst.count) }, "all the way round")
        let paper = look.boltInk(dark: false), night = look.boltInk(dark: true)
        #expect(night.line == look.bolt && paper.line.blue < look.boltGlow.blue, "a light page gets a deeper line")
        let bottom = loop.outward(at: 0), left = loop.outward(at: 0.25)
        #expect(abs(bottom.y - 1) < 1e-6 && abs(left.x + 1) < 1e-6, "out of the box, whichever side")
    }
}

@Suite("Charging the effort")
struct EffortChargeTests {
    @Test("a hold climbs a rung at once and then faster and faster, never quicker than the floor")
    func aHoldBuilds() {
        #expect(EffortCharge.rungs(after: -0.1) == 0)
        #expect(EffortCharge.rungs(after: 0) == 1)
        #expect(EffortCharge.rungs(after: EffortCharge.firstPause - 0.001) == 1)
        #expect(EffortCharge.rungs(after: EffortCharge.firstPause) == 2)
        var changes: [Double] = []
        var last = 1
        for step in 0...400 {
            let time = Double(step) * 0.005
            let now = EffortCharge.rungs(after: time)
            #expect(now >= last && now - last <= 1)
            if now > last { changes.append(time) }
            last = now
        }
        let pauses = zip(changes, changes.dropFirst()).map { $1 - $0 }
        #expect(zip(pauses, pauses.dropFirst()).allSatisfy { $1 <= $0 + 0.006 }, "each pause no longer than the last")
        #expect(pauses.allSatisfy { $0 >= EffortCharge.quickestPause - 0.006 })
        #expect(EffortCharge.rungs(after: 1.5) >= 5, "the whole ladder from the bottom in a second and a half")
        #expect(EffortCharge.weight(of: 0) < EffortCharge.weight(of: 3) && EffortCharge.weight(of: 9) == 1)
    }
}
