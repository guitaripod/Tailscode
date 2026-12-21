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
