import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// What a raid may say of the sessions in it, and that it is a fight worth watching.
@Suite("Raid battle")
struct RaidBattleTests {
    @Test("nobody at work leaves the boss sealed, whoever is asked how long")
    func campIsQuiet() {
        var run = RaidRun()
        run.wall = { _, _ in .empty }
        run.go(30) { #expect($0.battle.stage == .camp && $0.battle.strikes.isEmpty && $0.battle.casts.isEmpty) }
        #expect(!run.heard.contains { if case .play = $0 { true } else { false } })
    }

    @Test("every boss goes down to an army at work, none of them at once and none of them never", arguments: RaidBoss.allCases)
    func fightsEnd(_ boss: RaidBoss) {
        var run = RaidRun(boss), began: Double?, ended: Double?
        run.go(330, rate: 30) {
            if began == nil, $0.battle.stage == .fighting { began = $0.time }
            if ended == nil, $0.battle.stage == .spoils { ended = $0.time }
        }
        guard let began, let ended else {
            Issue.record("\(boss) stood for \(run.battle.life) at \(run.battle.stage)")
            return
        }
        #expect((45...260).contains(ended - began), "\(boss) took \(Int(ended - began)) s")
    }

    @Test("everything the boss does lands on the beat, with its name shown long enough to read")
    func castsKeepTime() {
        var run = RaidRun(.sudo), seen: [UInt64: RaidCast] = [:]
        run.go(120, rate: 60) { for cast in $0.battle.casts { seen[cast.seed] = cast } }
        #expect(seen.count > 6)
        for cast in seen.values {
            for lands in cast.lands {
                let beats = lands / (run.tempo.beat / 2)
                #expect(abs(beats - beats.rounded()) < 0.02, "\(cast.attack.name) lands at \(beats)")
            }
            #expect((cast.lands.first ?? 0) - cast.begins > 0.6)
        }
    }

    @Test("the army can be called on once in twelve beats, only in a fight, and strikes together on a beat")
    func ralliesKeepTime() {
        var run = RaidRun(.daemon), called: [RaidRally] = [], tries = 0
        run.go(20, rate: 60)
        #expect(run.battle.stage == .fighting)
        let steps = 60
        for _ in 0..<steps * 12 {
            run.go(1.0 / 60, rate: 60)
            tries += 1
            let came = run.calls()
            if came, let rally = run.battle.rally { called.append(rally) }
        }
        #expect(called.count >= 2 && called.count < 6, "\(called.count) of \(tries)")
        for rally in called {
            let beats = rally.lands / run.tempo.beat
            #expect(abs(beats - beats.rounded()) < 0.02)
            #expect(rally.lands > rally.called + RaidBattle.ahead)
        }
        for (a, b) in zip(called, called.dropFirst()) { #expect(b.called >= a.rested) }
    }

    @Test("nobody comes when called on in a camp or with movement off")
    func ralliesNeedAFight() {
        var camp = RaidRun()
        camp.wall = { _, _ in .empty }
        camp.go(8)
        let cameToCamp = camp.calls()
        #expect(!cameToCamp)
        var still = RaidRun()
        still.style.fight = .still
        still.go(14)
        let cameStill = still.calls()
        #expect(!cameStill && still.battle.strikes.isEmpty)
    }

    @Test("a blow lands on a hero for a call or a turn that failed and for nothing else")
    func onlyFailuresHurt() {
        var run = RaidRun(.daemon), lashed = Set<String>(), failed = Set<String>(), out = Set<String>(), falls = 0
        run.go(90, rate: 30) { now in
            for lash in now.battle.lashes { lashed.insert("\(lash.hero) \(lash.begins)") }
            for tile in now.walls.last?.tiles ?? [] {
                for step in tile.steps where step.outcome == .failed { failed.insert(step.id) }
                if ColosseumStance(tile.state) == .knockout { if out.insert(tile.id).inserted { falls += 1 } } else { out.remove(tile.id) }
            }
        }
        #expect(lashed.count <= failed.count + falls, "\(lashed.count) blows for \(failed.count) failed calls and \(falls) failed turns")
        #expect((failed.count + falls == 0) == lashed.isEmpty)
    }

    @Test("what is counted at the end was all really done")
    func spoilsAreReal() {
        var run = RaidRun(.creep), most = 0, calls = Set<String>()
        run.go(100, rate: 30) { now in
            most = max(most, now.battle.spoils.calls)
            for tile in now.walls.last?.tiles ?? [] { for step in tile.steps { calls.insert(tile.id + step.id) } }
        }
        #expect(most > 0 && most <= calls.count, "\(most) of \(calls.count)")
    }

    @Test("the life of one that is fought only goes down, but for what mends and what rises")
    func lifeGoesDown() {
        var run = RaidRun(.panic), last = 1.0
        run.go(80, rate: 30) {
            #expect($0.battle.life <= last + 0.0001 && $0.battle.life >= 0)
            last = $0.battle.stage == .spoils || $0.battle.stage == .entering ? 1 : $0.battle.life
        }
        #expect(last < 0.9)
    }

    @Test("asked for still, nothing is struck, thrown or heard")
    func stillIsStill() {
        var run = RaidRun(.panic)
        run.style.fight = .still
        run.go(40, rate: 20) { #expect($0.battle.casts.isEmpty && $0.battle.knocks.isEmpty && $0.battle.volleys.isEmpty) }
        #expect(!run.heard.contains { if case .play = $0 { true } else { false } })
        #expect(run.battle.life < 0.95 || run.battle.kills > 0, "work still tells")
        run.go(260, rate: 2) { #expect($0.battle.casts.isEmpty && $0.battle.stage != .falling) }
        #expect(run.battle.kills > 0, "and brings it down")
    }

    @Test("the same sessions at the same times fight the same fight")
    func isTheSameEachTime() {
        var one = RaidRun(.zeroday), other = RaidRun(.zeroday)
        one.go(45, rate: 60)
        other.go(45, rate: 60)
        #expect(one.battle.life == other.battle.life && one.battle.strikes == other.battle.strikes && one.battle.casts == other.battle.casts)
    }

    @Test("frames that come late change nothing of what lands")
    func slowFramesFightTheSame() {
        var fast = RaidRun(.zeroday), slow = RaidRun(.zeroday)
        fast.go(60, rate: 120)
        slow.go(60, rate: 24)
        #expect(abs(fast.battle.life - slow.battle.life) < 0.12, "\(fast.battle.life) against \(slow.battle.life)")
    }

    @Test("what is kept is what comes back")
    func ledgerKeeps() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("raid-\(UUID().uuidString)/raid.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let ledger = RaidLedger(file: file)
        #expect(ledger.record == RaidRecord())
        var run = RaidRun(.legacy, life: 0.6)
        run.go(12, rate: 30)
        ledger.keep(run.battle, at: run.time)
        for _ in 0..<200 where !FileManager.default.fileExists(atPath: file.path) { usleep(10_000) }
        let again = RaidLedger(file: file)
        #expect(again.record.boss == .legacy && abs(again.record.life - run.battle.life) < 0.0001)
        try Data("not a record".utf8).write(to: file)
        #expect(RaidLedger(file: file).record == RaidRecord())
        try Data(#"{"boss":"nobody","life":7}"#.utf8).write(to: file)
        #expect(RaidLedger(file: file).record == RaidRecord())
    }

    @Test("a sound is asked for before it is due, never after")
    func soundsComeInTime() {
        var run = RaidRun(.conflict), late = 0, count = 0
        run.go(60, rate: 60) { _ in }
        for call in run.heard { if case .play(_, let at, _, _, _) = call { count += 1; if at < 0 { late += 1 } } }
        #expect(count > 100 && late == 0)
    }
}
