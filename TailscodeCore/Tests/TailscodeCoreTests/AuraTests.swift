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
        for step in 0...30 { before = motion.frame(at: Double(step) / 30, pose: .working, crest: crest(.gold), dark: true).aura }
        _ = motion.frame(at: 1 + 1.0 / 30, pose: .working, crest: crest(.towering), dark: true)
        let flash = motion.frame(at: 1 + 1.0 / 30 + 0.05, pose: .working, crest: crest(.towering), dark: true).aura
        let brightest = { (aura: FaceAura) in aura.glows.map(\.alpha).max() ?? 0 }
        #expect(brightest(flash) > brightest(before) + 0.2)
        #expect(flash.behind.count > before.behind.count)
        var settled = flash
        for step in 3...45 { settled = motion.frame(at: 1 + Double(step) / 30, pose: .working, crest: crest(.towering), dark: true).aura }
        #expect(settled.glows.count == 1)
        let falling = motion.frame(at: 3, pose: .working, crest: crest(.gold), dark: true).aura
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
        #expect(AuraTransformation.of(.crimson)?.impact == god?.run, "the blow lands where the light meets")
        #expect(AuraTransformation.of(.azure)?.impact == blue?.run)
        #expect(blue?.metal.first == blue?.metal.last && god?.metal.first == god?.metal.last)
    }

    @Test("a streak races out, brakes into the meeting, and gives way to the ringing edge")
    func aStreakArrives() throws {
        let edge = try #require(AuraTransformation.of(.azure)?.edge)
        var last = -1.0
        for step in 0...60 {
            let head = edge.head(at: edge.run * Double(step) / 60)
            #expect(head >= last)
            last = head
        }
        #expect(edge.head(at: edge.run) == edge.reach)
        #expect(edge.head(at: edge.run * 0.5) > edge.reach * 0.75, "out of the blocks fast")
        #expect(edge.span(at: edge.run * 0.5) != nil && edge.span(at: edge.run + 0.01) == nil)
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
            for time in stride(from: 0.0, to: 6, by: 0.013) {
                let sample = look.sample(at: time)
                #expect(sample.phase >= 0 && sample.phase < 1 && sample.glow >= 0 && sample.glow <= 1)
            }
            let flashes = stride(from: 0.0, to: 6, by: 0.005).map(look.strike(at:)).filter { $0 > 0.5 }.count
            #expect((flashes > 0) == (form == .charged || form == .towering), "\(form)")
        }
        let keys = try #require(ComposerAuraLook.of(.towering)).strikeKeys(period: 4)
        #expect(keys.first?.time == 0 && keys.last?.time == 1 && keys.contains { $0.flash > 0.5 })
    }
}
