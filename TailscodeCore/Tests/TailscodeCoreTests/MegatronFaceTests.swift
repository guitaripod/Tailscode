import Foundation
import Testing

@testable import TailscodeCore

private func points(_ outlines: [BrandOutline]) -> [(Double, Double)] {
    outlines.flatMap { outline in
        outline.steps.flatMap { step -> [(Double, Double)] in
            switch step {
            case .move(let x, let y), .line(let x, let y): return [(x, y)]
            case .curve(let x1, let y1, let x2, let y2, let x, let y): return [(x1, y1), (x2, y2), (x, y)]
            case .close: return []
            }
        }
    }
}

private func brightestVisor(_ frame: FaceFrame) -> Double {
    frame.sparks.filter { $0.ink == .visor }.map(\.alpha).max() ?? 0
}

@Suite struct MegatronFaceTests {
    @Test func megatronInEveryPoseStaysFiniteAndOnHisTile() {
        for pose in FacePose.allCases {
            var motion = FaceMotion(seed: "megatron")
            for step in 0..<80 {
                let frame = motion.frame(at: Double(step) * 0.23, pose: pose, cast: .megatron, dark: step % 2 == 0)
                let stray = points(frame.hero.map(\.outline)).first { !($0.0 > -9 && $0.0 < 33 && $0.1 > -9 && $0.1 < 33) }
                #expect(stray == nil, "\(pose) at \(String(describing: stray))")
                #expect(!frame.hero.isEmpty)
                #expect(frame.corner.isEmpty)
                #expect(frame.heroInk == .steel)
                #expect(points(frame.sparks.map(\.outline)).allSatisfy { $0.0.isFinite && $0.1.isFinite })
                #expect(frame.sparks.allSatisfy { $0.alpha > 0 && $0.alpha <= 1 })
                #expect(abs(frame.tile.tint.values.reduce(0, +) - 1) < 1e-9)
                #expect(frame.tile.tint[.crest] == nil)
            }
        }
    }

    @Test func hisTileAtRestIsSteelAndEveryOtherPoseLightsItAsAnAgentsWouldBe() {
        var motion = FaceMotion(seed: "tile")
        var frame = motion.frame(at: 0, pose: .idle, cast: .megatron, dark: true)
        #expect(frame.tile.tint == [.steel: 1])
        for step in 1...30 { frame = motion.frame(at: Double(step) / 30, pose: .working, cast: .megatron, dark: true) }
        #expect((frame.tile.tint[.accent] ?? 0) > 0.99)
    }

    @Test func megatronIsAliveInEveryPoseHeActsOut() {
        for pose in FacePose.allCases {
            var motion = FaceMotion(seed: "alive")
            let first = motion.frame(at: 0, pose: pose, cast: .megatron, dark: false)
            var moved = false
            for step in 1...60 {
                moved = moved || motion.frame(at: Double(step) * 0.25, pose: pose, cast: .megatron, dark: false).hero != first.hero
            }
            #expect(moved, "Megatron holds still while \(pose)")
        }
    }

    @Test func heIsTheSameEveryTimeForTheSameSeed() {
        var one = FaceMotion(seed: "keeper"), again = FaceMotion(seed: "keeper")
        for step in 0..<90 {
            let pose: FacePose = step < 45 ? .asleep : .done
            let time = 50 + Double(step) / 30
            #expect(
                one.frame(at: time, pose: pose, cast: .megatron, dark: true)
                    == again.frame(at: time, pose: pose, cast: .megatron, dark: true))
        }
    }

    @Test func hisVisorBurnsAwakeAndDimsAsleep() {
        var awake = FaceMotion(seed: "visor"), asleep = FaceMotion(seed: "visor")
        var lit = 0.0, dim = 0.0
        for step in 0..<90 {
            let time = Double(step) / 15
            lit = max(lit, brightestVisor(awake.frame(at: time, pose: .idle, cast: .megatron, dark: true)))
            dim = max(dim, brightestVisor(asleep.frame(at: time, pose: .asleep, cast: .megatron, dark: true)))
        }
        #expect(lit > 0.6)
        #expect(dim < lit / 2)
    }

    @Test func reduceMotionHoldsHimStill() {
        var motion = FaceMotion(seed: "still")
        let first = motion.frame(at: 0, pose: .working, cast: .megatron, dark: false, reduceMotion: true)
        for step in 1..<20 {
            let frame = motion.frame(at: Double(step) * 0.2, pose: .working, cast: .megatron, dark: false, reduceMotion: true)
            #expect(frame.hero == first.hero)
            #expect(frame.tile.sweep == 0)
            #expect(frame.sparks == first.sparks)
        }
        #expect(FaceMotion.still(.asleep, cast: .megatron, dark: true).heroInk == .steel)
    }

    @Test func steelAndTheVisorStayReadableOnEveryCanvas() {
        for canvas in ["#000000", "#1e1e1e", "#ffffff", "#f4ecd8", "#2a0a0a"] {
            for ink in [FaceInk.steel, .visor] {
                let held = ink.held(onCanvas: canvas)
                #expect(held != nil)
                #expect((Contrast.ratio(held ?? "", on: canvas) ?? 0) >= Contrast.readable - 0.05, "\(ink) on \(canvas)")
            }
        }
        #expect(FaceInk.accent.held(onCanvas: "#000000") == nil)
    }
}
