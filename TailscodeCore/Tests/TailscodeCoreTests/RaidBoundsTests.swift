import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// What is left out of a frame because nobody would see it: never anything that somebody would.
@Suite("Raid bounds")
struct RaidBoundsTests {
    init() { RaidArtForTests.register() }

    /// A boss with the skin it has and hardly a pixel of paint.
    private static func model(_ boss: RaidBoss) -> RaidModel? {
        let sheet = RaidPictures.Sheet(width: 1, height: 1, pixels: ColosseumBytes(Data([0, 0, 0, 255])))
        return RaidArt.bytes("boss/\(boss.rawValue).rbm").flatMap { bytes in
            RaidFigure(ColosseumBytes(base: bytes.raw.baseAddress!, count: bytes.raw.count, keeper: bytes))
        }.map { RaidModel(name: boss.rawValue, figure: $0, coat: sheet, carving: sheet, stuff: sheet) }
    }

    /// Every few of a skin's corners, where its joints take them now.
    private static func corners(_ figure: RaidFigure, _ frames: [RaidFrame], every: Int) -> [RaidPlace] {
        stride(from: 0, to: figure.corners.count, by: ColosseumMold.stride * every).map { corner in
            func number(_ n: Int) -> Float { Float(figure.corners.base.loadUnaligned(fromByteOffset: corner + n * 2, as: Int16.self)) / 32767 * figure.extent }
            func byte(_ n: Int) -> Int { Int(figure.corners.base.load(fromByteOffset: corner + ColosseumMold.bones + n, as: UInt8.self)) }
            let place = RaidPlace(number(0), number(1), number(2))
            return (0..<4).reduce(RaidPlace()) { $0 + frames[byte($1)].apply(place - figure.joints[byte($1)].place) * (Float(byte(4 + $1)) / 255) }
        }
    }

    @Test("all of a boss and its shadow is drawn, whatever it does", arguments: RaidBoss.allCases)
    func bossIsWhole(_ boss: RaidBoss) throws {
        let model = try #require(Self.model(boss))
        var run = RaidRun(boss, life: 0.3) { $0 == boss ? model : Self.model($0) }, seen = 0, tight = 0, shadows = 0
        run.go(36, rate: 7, paints: true) { run in
            let scene = run.painter.scene
            guard let rig = scene.rig, scene.standing.gone < 1 else { return }
            let places = Self.corners(rig.figure, scene.standing.frames, every: 23), box = scene.sight.frame
            let size = SIMD2(Float(box.width), Float(box.height)), low = SIMD2(Float(box.x), Float(box.y)) + scene.room.part.low * size
            let high = SIMD2(Float(box.x), Float(box.y)) + scene.room.part.high * size
            seen += 1
            tight += scene.room.part.area < 0.9 ? 1 : 0
            for at in places where scene.camera.depth(at) > RaidCamera.near {
                let on = scene.camera.sees(at)
                #expect(scene.room.part.low.x == 0 || on.x > low.x, "\(boss) is cut on the left")
                #expect(scene.room.part.high.x == 1 || on.x < high.x, "\(boss) is cut on the right")
                #expect(scene.room.part.low.y == 0 || on.y > low.y, "\(boss) is cut above")
                #expect(scene.room.part.high.y == 1 || on.y < high.y, "\(boss) is cut below")
            }
            guard run.painter.frame.passes.contains(where: { $0.target == ColosseumTexture.shadow.rawValue }) else { return }
            shadows += 1
            let sun = run.painter.frame.uniforms.sun, dusk = run.painter.frame.uniforms.dusk
            for at in places {
                let falls = SIMD2(at.x, at.z) - SIMD2(sun.x, sun.z) * (max(at.y, 0) / max(sun.y, 0.25)) - SIMD2(dusk.x, dusk.y)
                let share = falls * dusk.z * 0.5 + 0.5
                guard share.x > 0, share.y > 0, share.x < 1, share.y < 1 else { continue }
                #expect(share.x >= scene.shade.low.x && share.x <= scene.shade.high.x && share.y >= scene.shade.low.y && share.y <= scene.shade.high.y, "\(boss)'s shadow is cut")
            }
        }
        #expect(seen > 60 && shadows > 60 && tight > seen / 4, "\(seen) frames, \(shadows) shadows, \(tight) of less than all")
    }

    @Test("the floor's box holds all of the pit, and what it hides of the bowl is the pit's alone", arguments: ColosseumGlass.all.map(\.screen))
    func pitIsWhole(_ screen: ColosseumScreen) {
        var run = RaidRun(.sudo)
        run.screen = screen
        var covered = 0
        for push in [ColosseumPoint(x: 0, y: 0), ColosseumPoint(x: 1, y: 1), ColosseumPoint(x: -1, y: -1), ColosseumPoint(x: 0.4, y: -1)] {
            run.go(1, rate: 10, paints: true) { $0.painter.scene.isWalked ? () : () }
            run.painter.walks(push, resets: false, at: run.time)
            let camera = run.painter.scene.camera, all = camera.holds(disc: RaidScene.pit)
            for step in 0..<720 {
                let turn = Float(step) * .pi / 360, at = RaidPlace(cos(turn), 0, sin(turn)) * RaidScene.pit
                guard camera.depth(at) > RaidCamera.near else { continue }
                let on = camera.sees(at)
                guard on.x > 0, on.y > 0, on.x < camera.size.x, on.y < camera.size.y else { continue }
                #expect(on.x >= all.low.x && on.x <= all.high.x && on.y >= all.low.y && on.y <= all.high.y)
            }
            guard let inner = camera.fills(disc: RaidScene.pit) else { continue }
            covered += 1
            for across in 0...24 {
                for down in 0...24 where across % 24 == 0 || down % 24 == 0 {
                    let at = inner.low + inner.size * SIMD2(Float(across), Float(down)) / 24
                    guard let ground = camera.ground(at.x, at.y) else {
                        Issue.record("the box reaches over the horizon")
                        continue
                    }
                    #expect((ground.x * ground.x + ground.z * ground.z).squareRoot() < RaidScene.pit + 0.01)
                }
            }
        }
        #expect(covered > 0 || screen.width < 340)
    }

    @Test("the faces, the glow and the shadow take turns on a fast screen and miss none on a slow one", arguments: [60.0, 90, 120, 144, 240])
    func turnsAreTaken(_ rate: Double) {
        var rota = RaidRota(), faces = -9.0, glow = 0.0, shadow = 0.0, all = 0, glows = 0, shadows = 0
        let frames = Int(rate) * 4
        #expect(rota.take(at: 0, isBusy: true, isNew: true) == RaidRota.Duty(glow: true, shadow: true))
        for frame in 1...frames {
            let time = Double(frame) / rate + sin(Double(frame) * 12.9898) * 0.0004, isBusy = time - faces > 1 / 66
            if isBusy { faces = time }
            let duty = rota.take(at: time, isBusy: isBusy, isNew: false)
            #expect(time - glow < 0.035 && time - shadow < 0.035)
            if duty.glow { (glow, glows) = (time, glows + 1) }
            if duty.shadow { (shadow, shadows) = (time, shadows + 1) }
            if duty.glow && duty.shadow { all += 1 }
        }
        if rate < 76 {
            #expect(glows == frames && shadows == frames)
        } else {
            #expect(all <= 1 && glows < frames * 6 / 10 && shadows < frames * 6 / 10, "\(glows) and \(shadows) of \(frames), \(all) at once")
        }
    }

    @Test("everything there is to press has a name of its own", arguments: [0, 1, 4, 9])
    func controlsAreTold(_ agents: Int) {
        for glass in ColosseumGlass.all {
            let now = ColosseumGlass.day, wall = agents == 0 ? AgentWall.empty : AgentDemo.colosseumWall(now: now, beat: 3, agents: agents, helpers: 0, previous: nil)
            let brief = ColosseumBrief.of(wall, on: glass.screen, style: .standard, now: now)
            for page in [ColosseumComposer(scribe: CountingScribe()).raid(brief, bosses: [.sudo], at: 0), ColosseumComposer(scribe: CountingScribe()).compose(brief, at: 0)] {
                #expect(Set(page.controls.map(\.id)).count == page.controls.count, "\(glass.name)")
            }
        }
    }
}
