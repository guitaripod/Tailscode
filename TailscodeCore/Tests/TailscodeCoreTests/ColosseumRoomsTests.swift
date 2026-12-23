import Foundation
import Testing

@testable import TailscodeCore

/// Going from one of the Colosseum's rooms to the other, with the raid's art read and sent over as slowly as it is on
/// a device.
@Suite("Colosseum rooms")
struct ColosseumRoomsTests {
    init() { RaidArtForTests.register() }

    /// A world on a phone whose frames are looked at one by one.
    private final class Visit {
        struct Seen {
            var time: Double
            var dark: Double
            var turned: Bool
            var targets: Set<ColosseumTexture>
            var drops: [ColosseumTexture]
            var isSound: Bool
        }

        let world = ColosseumWorld(scribe: CountingScribe(), ledger: RaidLedger(), isPatient: false)
        var time = 0.0
        private let isGlimpse: Bool

        init(isGlimpse: Bool) {
            self.isGlimpse = isGlimpse
        }

        /// One in which the board has been looked into for a while.
        static func begun(isGlimpse: Bool = false) async -> Visit {
            let visit = Visit(isGlimpse: isGlimpse)
            visit.read(.board)
            _ = await visit.go(2)
            return visit
        }

        func read(_ room: ColosseumRoom) {
            var style = ColosseumStyle.standard
            style.room = room
            let screen = isGlimpse
                ? ColosseumScreen(width: 268, height: 44, scale: 3, insets: .init(left: 10, right: 10), isGlimpse: true)
                : ColosseumScreen(width: 402, height: 874, scale: 3, insets: .init(top: 62, bottom: 34), touch: true)
            world.read(
                ColosseumReading(
                    wall: AgentDemo.colosseumWall(now: ColosseumGlass.day, beat: 3), hour: nil, theme: .farReach, screen: screen, style: style, now: ColosseumGlass.day),
                at: time)
        }

        /// Whether every batch is there and drawn once, and the raid's floor nowhere but in the texture it is laid in.
        private static func isSound(_ frame: ColosseumFrame) -> Bool {
            var draws = [Int](repeating: 0, count: frame.batches.count)
            for pass in frame.passes where pass.kind == 0 {
                guard pass.first >= 0, Int(pass.first + pass.count) <= frame.batches.count else { return false }
                for index in Int(pass.first)..<Int(pass.first + pass.count) {
                    draws[index] += 1
                    if frame.batches[index].program == ColosseumProgram.floor.rawValue, pass.target != ColosseumTexture.pit.rawValue { return false }
                }
            }
            return draws.allSatisfy { $0 == 1 } && frame.batches.allSatisfy { $0.buffer != 0 || Int($0.first + $0.count) <= frame.quads.count }
        }

        /// Draws sixty frames a second for so many seconds, or until `done`. A frame takes a moment to be drawn here
        /// too, so that what is read beside it has the time it would have.
        func go(_ seconds: Double, until done: (Seen) -> Bool = { _ in false }) async -> [Seen] {
            var out: [Seen] = []
            let ends = time + seconds
            while time < ends {
                time += 1.0 / 60
                var seen: Seen?
                world.draw(at: time) { frame in
                    let isSound = Self.isSound(frame)
                    seen = Seen(
                        time: time, dark: world.dark, turned: world.hasTurned, targets: Set(frame.targets.map(\.texture)), drops: frame.drops, isSound: isSound)
                }
                guard let seen else { continue }
                out.append(seen)
                if done(seen) { break }
                try? await Task.sleep(for: .milliseconds(1))
            }
            return out
        }
    }

    @Test("the board is looked into until the raid is all there, and it is dark between them for no longer than a blink")
    func waitsInTheLight() async throws {
        let visit = await Visit.begun()
        visit.read(.raid)
        let asked = visit.time, seen = await visit.go(60) { $0.targets.contains(.troops) || ($0.turned && $0.dark == 0) }
        let after = await visit.go(3), all = seen + after
        let turn = try #require(all.firstIndex(where: { $0.turned }))
        #expect(all.allSatisfy { $0.isSound })
        #expect(all[..<turn].allSatisfy { $0.targets.contains(.ground) })
        #expect(all[..<turn].filter { $0.dark > ColosseumDoor.waits }.count <= 13, "it goes dark only once the other is ready")
        #expect(all[min(6, turn - 1)].dark > 0.3 || turn < 14, "and says at once that it heard")
        #expect(all[turn...].allSatisfy { $0.targets.contains(.pit) && !$0.targets.contains(.ground) })
        let black = all.filter { $0.dark > 0.9 }.count
        #expect(black <= 12, "\(black) black frames, \(all[turn].time - asked) s of waiting")
        #expect(all.last?.dark == 0)
        #expect(all.flatMap(\.drops).filter { $0 == .ground }.count == 1)
    }

    @Test("back in the board it is dark for no longer either, and the next way in waits in the light again")
    func thereAndBack() async throws {
        let visit = await Visit.begun()
        for room in [ColosseumRoom.raid, .board, .raid, .board] {
            visit.read(room)
            let seen = await visit.go(60) { $0.turned } + visit.go(2)
            #expect(seen.contains(where: { $0.turned }) && seen.allSatisfy { $0.isSound })
            #expect(seen.filter { $0.dark > 0.9 }.count <= 14, "\(room)")
            #expect(seen.last?.dark == 0 && visit.world.room == room)
        }
    }

    @Test("whoever would rather stay stays, and what was made ready of the raid is let go of")
    func changesTheirMind() async {
        let visit = await Visit.begun()
        visit.read(.raid)
        let first = await visit.go(0.06)
        #expect(!first.contains(where: { $0.turned }))
        visit.read(.board)
        let seen = await visit.go(2)
        #expect(!seen.contains(where: { $0.turned }) && seen.allSatisfy { $0.targets.contains(.ground) && !$0.targets.contains(.pit) })
        #expect(Set(seen.flatMap(\.drops)).isSuperset(of: ColosseumRoom.raid.own) && seen.last?.dark == 0)
        visit.read(.raid)
        let again = await visit.go(60) { $0.turned }
        #expect(again.last?.turned == true)
    }

    @Test("a small window goes on as it was while its other room is made ready, and is never shown in the dark")
    func smallWindows() async {
        let visit = await Visit.begun(isGlimpse: true)
        #expect(visit.world.isPresentable(at: visit.time))
        visit.read(.raid)
        let seen = await visit.go(60) { seen in
            #expect(seen.dark == 0 || !visit.world.isPresentable(at: seen.time))
            return seen.turned
        }
        #expect(seen.last?.turned == true && !visit.world.isPresentable(at: visit.time))
        _ = await visit.go(2) { seen in
            #expect(seen.dark == 0 || !visit.world.isPresentable(at: seen.time))
            return false
        }
        #expect(visit.world.isPresentable(at: visit.time))
    }

    @Test("everything a GPU kept is gone on the way: it is all made again, and the way goes on")
    func losesOnTheWay() async {
        let visit = await Visit.begun()
        visit.read(.raid)
        _ = await visit.go(0.1)
        visit.world.lose()
        visit.read(.raid)
        let seen = await visit.go(60) { $0.turned } + visit.go(2)
        #expect(seen.contains(where: { $0.turned }) && seen.last?.dark == 0)
    }
}
