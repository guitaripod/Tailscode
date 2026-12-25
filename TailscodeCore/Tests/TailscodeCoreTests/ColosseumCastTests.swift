import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The sculpted characters of the arena: who has a page on the GPU, how fine it is, and what is sent for it.
@Suite("Sculpted characters in the Colosseum")
struct ColosseumCastTests {
    init() { CastArtForTests.register() }

    private static let marks: [BrandMark] = BrandMark.allCases

    @Test("whoever is asked for has a page as fine as they are drawn, and it is sent once")
    func finds() throws {
        let cast = ColosseumCast(isPatient: true)
        var frame = ColosseumFrame()
        cast.send([(.claude, 16), (.openAI, 9), (.qwen, 3)], into: &frame, hurries: true, at: 0)
        #expect(cast.isReady && cast.isSettled)
        let wide = Dictionary(frame.pictures.map { ($0.texture, $0.width) }, uniquingKeysWith: { first, _ in first })
        for (mark, width) in [(BrandMark.claude, 1024), (.openAI, 512), (.qwen, 128)] {
            let page = try #require(cast.page(of: mark))
            #expect(wide[page.textures.0] == width)
            #expect(wide[page.textures.1] == width / 2)
        }
        frame.clear()
        cast.send([(.claude, 16), (.openAI, 9), (.qwen, 3)], into: &frame, hurries: true, at: 1)
        #expect(frame.pictures.isEmpty && frame.drops.isEmpty)
    }

    @Test("a page a little finer than is needed is kept, and one that is far too fine or too coarse is replaced and let go of")
    func refits() throws {
        let cast = ColosseumCast(isPatient: true)
        var frame = ColosseumFrame()
        func send(_ unit: Double, at time: Double) -> [Int] {
            frame.clear()
            cast.send([(.claude, unit)], into: &frame, hurries: false, at: time)
            return frame.pictures.map(\.width)
        }
        #expect(send(9, at: 0) == [512, 256])
        #expect(send(5, at: 1) == [])
        let before = try #require(cast.page(of: .claude))
        #expect(send(16, at: 2) == [1024, 512])
        #expect(Set(frame.drops) == [before.textures.0, before.textures.1])
        #expect(send(3, at: 3) == [128, 64])
        #expect(frame.drops.count == 2)
    }

    @Test("a frame that is watched is never sent more than it has time for, and nobody is drawn from half a page")
    func trickles() async throws {
        let cast = ColosseumCast()
        var time = 0.0, sent = 0, whole = false
        while !whole, time < 20 {
            var frame = ColosseumFrame()
            cast.send([(.claude, 20), (.openAI, 20)], into: &frame, hurries: false, at: time)
            let bytes = frame.pictures.reduce(0) { $0 + $1.width * $1.rows * 4 }
            #expect(bytes <= 1_600_000 + 1024 * 4)
            sent += bytes
            whole = cast.isSettled
            for mark in [BrandMark.claude, .openAI] where cast.page(of: mark) == nil { #expect(!cast.isReady) }
            time += 0.02
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(whole)
        #expect(sent > 4_000_000)
    }

    @Test("more characters than there are places take turns, the ones in sight first")
    func turns() {
        let cast = ColosseumCast(isPatient: true)
        var frame = ColosseumFrame()
        for (n, mark) in Self.marks.enumerated() {
            frame.clear()
            cast.send([(.claude, 5), (mark, 5)], into: &frame, hurries: true, at: Double(n) * 0.1)
            #expect(cast.page(of: mark) != nil && cast.page(of: .claude) != nil)
        }
        #expect(Self.marks.count { cast.page(of: $0) != nil } == ColosseumTexture.pages)
        frame.clear()
        cast.send([], into: &frame, hurries: false, at: 60)
        #expect(frame.drops.count == ColosseumTexture.pages * 2)
    }

    @Test("everybody in either room is drawn from their pages, and what is posed stays on its half of the sheet", arguments: [ColosseumRoom.board, .raid])
    func stands(_ room: ColosseumRoom) throws {
        MarkLookStore.pose(.automatic)
        let screen = ColosseumScreen(width: 1200, height: 800, scale: 2)
        let world = ColosseumWorld(scribe: CountingScribe(), ledger: RaidLedger(), isPatient: true)
        var style = ColosseumStyle.standard, previous: AgentWall?, faces = 0, posed = 0
        style.room = room
        for n in 0..<240 {
            let time = 100 + Double(n) / 30, now = ColosseumGlass.day.addingTimeInterval(time)
            if n % 60 == 0 {
                let wall = AgentDemo.colosseumWall(now: now, beat: n / 60, agents: 6, previous: previous)
                previous = wall
                world.read(ColosseumReading(wall: wall, hour: nil, theme: .farReach, screen: screen, style: style, now: now), at: time)
            }
            world.draw(at: time) { frame in
                for pass in frame.passes where pass.target == ColosseumTexture.casting.rawValue {
                    for batch in frame.batches[Int(pass.first)..<Int(pass.first + pass.count)] {
                        posed += Int(batch.count)
                        for quad in frame.quads[Int(batch.first)..<Int(batch.first + batch.count)] {
                            let across = [quad.m.x, quad.m.z, quad.a.x, quad.a.z], down = [quad.m.y, quad.m.w, quad.a.y, quad.a.w]
                            #expect(across.allSatisfy { (0...2.0 / 3).contains($0) } && down.allSatisfy { (-0.05...1.05).contains($0) })
                        }
                    }
                }
                for batch in frame.batches where batch.program == ColosseumProgram.face.rawValue && batch.buffer == 0 {
                    #expect(batch.texture2 == ColosseumTexture.casting.rawValue)
                    faces += frame.quads[Int(batch.first)..<Int(batch.first + batch.count)].count { $0.b.x < 0 }
                }
            }
        }
        #expect(posed > 1000)
        #expect(faces > 500)
    }

    @Test("whatever flies round a head is cut into slices that cover what its outline does, but for a z")
    func motes() {
        let map = ColosseumOutliner.Map(sx: 9, sy: 9, x: 40, y: 40), size = SIMD2<Float>(600, 400)
        var taken = 0, left = 0
        for pose in [FacePose.working, .thinking, .waiting, .done, .error, .asleep] {
            for mark in [BrandMark.claude, .groq, .qwen, .gemini] {
                var motion = FaceMotion(seed: "motes \(mark)", bare: true)
                for n in 0..<90 {
                    let face = motion.frame(at: 50 + Double(n) / 15, pose: pose, crest: AgentCrest(agent: nil, name: "Somebody", maker: mark), dark: true)
                    for spark in face.sparks where spark.alpha > 0.02 {
                        var motes = ColosseumMotes(), outliner = ColosseumOutliner()
                        guard motes.take(spark.outline, map: map, color: SIMD3(1, 1, 1), alpha: 1, on: size) else {
                            #expect(pose == .asleep)
                            left += 1
                            continue
                        }
                        taken += 1
                        outliner.paint(spark.outline, map: map, color: SIMD3(1, 1, 1), alpha: 1)
                        let wanted = Self.area(outliner.points.dropLast(outliner.fills.count > 1 ? 6 : 0)), got = Self.area(motes.quads, on: size)
                        #expect(abs(got - wanted) < wanted * 0.12 + 1.5, "\(pose) \(mark): \(got) for \(wanted)")
                    }
                }
            }
        }
        #expect(taken > 500 && left > 0)
    }

    private static func area(_ corners: ArraySlice<SIMD2<Float>>) -> Float {
        let all = Array(corners)
        return abs(stride(from: 0, to: all.count - 2, by: 3).reduce(Float(0)) { sum, n in
            let a = all[n + 1] - all[n], b = all[n + 2] - all[n]
            return sum + (a.x * b.y - a.y * b.x) / 2
        })
    }

    /// What slices and beads cover, their soft rims counted by half.
    private static func area(_ quads: [ColosseumQuad], on size: SIMD2<Float>) -> Float {
        quads.reduce(0) { sum, quad in
            if quad.b.x > 2.5 { return sum + .pi * (quad.b.z - 0.5) * (quad.b.z - 0.5) }
            let m = SIMD2(quad.m.x, quad.m.y) * size, a = SIMD2(quad.a.x, quad.a.y) * size - m, b = SIMD2(quad.a.z, quad.a.w) * size - m
            let whole = abs(a.x * b.y - a.y * b.x) / 2, inner = max(0, quad.b.y - 1) / quad.b.y
            return sum + whole * (1 + inner + inner * inner) / 3
        }
    }
}
