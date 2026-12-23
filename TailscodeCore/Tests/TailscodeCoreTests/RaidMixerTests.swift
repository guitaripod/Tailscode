import CHeapCount
import CRaidMix
import Foundation
import Testing

@testable import TailscodeCore

/// A track that is never there to be read, with beats as even as arithmetic makes them.
private func even(bpm: Double, bars: Int, intro: Int = 0) -> RaidPiece {
    let beat = 60 * RaidMixer.rate / bpm
    let beats = (0..<bars * 4).map { Int32((Double($0) * beat).rounded()) }
    return RaidPiece(
        bpm: bpm, key: "A minor", loopStart: Int(beats[intro * 4]), loopEnd: Int((Double(bars * 4) * beat).rounded()), beats: beats)
}

/// The mixer as it runs in an app, one buffer at a time, with nobody's thread but the test's.
private final class RaidBench {
    let mixer: RaidMixer
    private final class Time: @unchecked Sendable { var seconds = 0.0 }
    private let time = Time()
    private(set) var frames = 0
    private(set) var left: [Float] = []
    private(set) var right: [Float] = []
    var latency = 0.0

    init(pieces: [RaidTrack: RaidPiece] = RaidScore.pieces, families: [RaidFamily] = [], isLoud: Bool = true) {
        RaidArtForTests.register()
        mixer = RaidMixer(pieces: pieces, live: false, now: { [time] in time.seconds })
        mixer.set(score: isLoud ? 1 : 0, effects: isLoud ? 1 : 0)
        mixer.wake()
        for family in families { mixer.prepare(family) }
        while !mixer.isReady { _ = mixer.keepUp() }
    }

    var now: Double { time.seconds }

    func run(seconds: Double, buffer: Int = 512, jitter: (Int) -> Double = { _ in 0 }) {
        let goal = frames + Int(seconds * RaidMixer.rate)
        var l = [Float](repeating: 0, count: buffer)
        var r = l
        var turn = 0
        while frames < goal {
            _ = mixer.keepUp()
            let count = min(buffer, goal - frames)
            mixer.render(left: &l, right: &r, frames: count, at: Double(frames) / RaidMixer.rate + latency + jitter(turn))
            left += l[0..<count]
            right += r[0..<count]
            frames += count
            turn += 1
            time.seconds = Double(frames) / RaidMixer.rate
        }
    }
}

private func peak(_ samples: some Sequence<Float>) -> Float { samples.reduce(0) { max($0, abs($1)) } }

private func alike(_ one: ArraySlice<Float>, _ two: ArraySlice<Float>) -> Double {
    var both = 0.0
    var first = 0.0
    var second = 0.0
    for (a, b) in zip(one, two) {
        both += Double(a) * Double(b)
        first += Double(a) * Double(a)
        second += Double(b) * Double(b)
    }
    return both / max(1e-12, (first * second).squareRoot())
}

@Suite("The raid's mixer")
struct RaidMixerTests {
    @Test("a sound asked for at a moment is heard on that sample")
    func scheduling() throws {
        let bench = RaidBench(pieces: [:])
        bench.run(seconds: 0.1)
        let clip = try #require(RaidArt.bytes(RaidCue.uiMove.file).map { RaidClip.takes(of: $0, count: 1) }?.first)
        for at in [0.25, 0.6123, 1.00001] {
            bench.mixer.play(.uiMove, at: at)
            bench.run(seconds: 0.2 + at - bench.now)
            let frame = Int((at * RaidMixer.rate).rounded())
            let wanted = (0..<clip.frames).map { Float(clip.pcm[$0 * clip.channels]) }
            let best = (-40...40).max { one, two in
                let a = alike(bench.left[(frame + one)..<(frame + one + clip.frames)], wanted[...])
                let b = alike(bench.left[(frame + two)..<(frame + two + clip.frames)], wanted[...])
                return a < b
            }
            #expect(best == 0)
            #expect(alike(bench.left[frame..<(frame + clip.frames)], wanted[...]) > 0.999)
        }
    }

    @Test("a sink's own delay is taken off, so a blow is heard when it was meant")
    func latency() {
        let bench = RaidBench(pieces: [:])
        bench.latency = 0.06
        bench.run(seconds: 1)
        bench.mixer.play(.hitHeavy, at: 1.5)
        bench.run(seconds: 1)
        let heard = bench.left.firstIndex { abs($0) > 0.002 } ?? 0
        let meant = Int((1.5 - 0.06) * RaidMixer.rate)
        #expect(abs(heard - meant) < 96)
    }

    @Test("mixing asks for no memory, whatever is sounding")
    func heap() {
        let bench = RaidBench(families: [.stone])
        guard ts_heap_asked() >= 0 else { return }
        bench.mixer.score(.battle, entry: .now, fade: 0.2)
        bench.run(seconds: 1)
        for index in 0..<60 {
            bench.mixer.play(RaidCue.common[index % RaidCue.common.count], at: bench.now + 0.05 + Double(index) * 0.004, pan: 0.5, pitch: 1.1)
        }
        bench.mixer.duck()
        bench.mixer.muffle(1)
        bench.mixer.score(.clash, entry: .nextBeat, fade: 0.3)
        _ = bench.mixer.keepUp()
        var room = [Float](repeating: 0, count: 1024)
        var asked = 0
        room.withUnsafeMutableBufferPointer { both in
            for turn in 0..<100 {
                let host = bench.now + Double(turn * 512) / RaidMixer.rate
                let before = ts_heap_asked()
                bench.mixer.render(into: both.baseAddress!, frames: 512, at: host)
                asked += ts_heap_asked() - before
            }
        }
        #expect(asked == 0)
        #expect(ts_heap_asked() > 0)
    }

    @Test("nothing goes over the ceiling, with every blow of the raid at once over the score")
    func ceiling() {
        let bench = RaidBench(families: RaidFamily.allCases)
        bench.mixer.score(.battle, entry: .now, fade: 0.1)
        bench.run(seconds: 0.3)
        for round in 0..<6 {
            for cue in RaidCue.all { bench.mixer.play(cue, at: bench.now + 0.1 + Double(round) * 0.21, gain: 1.6) }
            bench.run(seconds: 0.22)
        }
        bench.run(seconds: 1)
        #expect(peak(bench.left) <= 0.8915)
        #expect(peak(bench.right) <= 0.8915)
        #expect(peak(bench.left) > 0.5)
    }

    @Test("with no voice left the quietest gives way, and the loud one is heard")
    func stealing() {
        let bench = RaidBench(pieces: [:], families: RaidFamily.allCases)
        bench.run(seconds: 0.1)
        let quiet = RaidCue.all.filter { ![.bombBlast, .staggerBreak].contains($0) }
        for cue in quiet + quiet { bench.mixer.play(cue, at: 0.2 + Double.random(in: 0...0.001), gain: 0.01) }
        bench.run(seconds: 0.2)
        let before = bench.mixer.reading
        #expect(before.voices <= Int(TS_MIX_VOICES))
        bench.mixer.play(.bombBlast, at: bench.now + 0.03)
        bench.run(seconds: 0.4)
        #expect(bench.mixer.reading.givenUp > 0)
        #expect(peak(bench.left.suffix(12_000)) > 0.05)
    }

    @Test("a crowd striking on one beat is a few blows, not all of them")
    func crowd() {
        let bench = RaidBench(pieces: [:])
        bench.run(seconds: 0.1)
        let begun = (0..<40).map { _ in bench.mixer.play(.hitLight, at: 0.3) }.count { $0 != .unheard }
        #expect(begun == RaidCue.hitLight.crowd)
    }

    @Test("a sound that was stopped before it began is not heard")
    func stopping() {
        let bench = RaidBench(pieces: [:])
        bench.run(seconds: 0.1)
        let voice = bench.mixer.play(.bombBlast, at: 0.4)
        bench.mixer.stop(voice)
        bench.run(seconds: 1)
        #expect(peak(bench.left) < 0.0001)
    }

    @Test("turned down to nothing it is silent, and the beat goes on")
    func silence() {
        let bench = RaidBench()
        bench.mixer.set(RaidSoundSetting(enabled: false, score: 1, effects: 1))
        bench.run(seconds: 0.2)
        bench.mixer.score(.battle, entry: .now)
        bench.mixer.play(.bombBlast)
        bench.run(seconds: 2)
        #expect(peak(bench.left) == 0)
        #expect(!bench.mixer.isAudible)
        #expect(bench.mixer.clock.beat(at: bench.now).track == .battle)
        #expect(bench.mixer.clock.beat(at: bench.now).bar >= 0)
    }

    @Test("the score never runs dry, whatever size the sink asks in")
    func ring() {
        for buffer in [64, 441, 480, 1024, 4096] {
            let bench = RaidBench()
            bench.mixer.score(.chrome, entry: .now)
            bench.run(seconds: 12, buffer: buffer)
            #expect(bench.mixer.reading.starved == 0)
        }
    }

    @Test("a track asked for on the next bar begins on it, and the one before has gone by its fade")
    func handover() {
        let bench = RaidBench()
        bench.mixer.score(.battle, entry: .now, fade: 0.1)
        bench.run(seconds: 3)
        let clock = bench.mixer.clock
        let bar = clock.nextBar(after: bench.now + 0.03)
        bench.mixer.score(.ascension, entry: .nextBar, fade: 0.3)
        #expect(clock.beat(at: bar - 0.01).track == .battle)
        let first = clock.beat(at: bar + 0.002)
        #expect(first.track == .ascension)
        #expect(first.bar == 0 && first.beat == 0)
        bench.run(seconds: 9)
        #expect(bench.mixer.reading.starved == 0)
    }

    @Test("the score comes round its loop with the sample after the end that follows it", arguments: RaidTrack.allCases)
    func seam(track: RaidTrack) throws {
        RaidArtForTests.register()
        let piece = try #require(RaidScore.pieces[track])
        let file = try #require(RaidArt.bytes(track.file))
        let stream = try #require(RaidStream(file, piece: piece))
        let lead = 24_000
        var over = [Float](repeating: 0, count: lead * 4)
        stream.seek(played: Int64(piece.loopEnd - lead))
        over.withUnsafeMutableBufferPointer { stream.read(into: $0.baseAddress!, frames: lead * 2) }
        var start = [Float](repeating: 0, count: lead * 2)
        stream.seek(played: Int64(piece.loopStart))
        start.withUnsafeMutableBufferPointer { stream.read(into: $0.baseAddress!, frames: lead) }
        #expect(Array(over[(lead * 2)...]) == start)
        for channel in 0..<2 {
            let steps = (1..<lead * 2).map { abs(over[$0 * 2 + channel] - over[($0 - 1) * 2 + channel]) }
            let typical = steps.sorted()[steps.count * 99 / 100]
            #expect(steps[lead - 1] <= 2 * typical + 0.001)
        }
        let rounds = 3
        var third = [Float](repeating: 0, count: lead * 2)
        stream.seek(played: Int64(piece.loopStart + rounds * (piece.loopEnd - piece.loopStart)))
        third.withUnsafeMutableBufferPointer { stream.read(into: $0.baseAddress!, frames: lead) }
        #expect(third == start)
    }

    @Test("ducked it steps back by what was asked, behind the wall its top is gone")
    func duckAndWall() {
        func level(_ change: (RaidMixer) -> Void) -> (all: Double, top: Double) {
            let bench = RaidBench()
            bench.mixer.score(.battle, entry: .now, fade: 0.05)
            bench.run(seconds: 4)
            change(bench.mixer)
            bench.run(seconds: 1)
            let last = Array(bench.left.suffix(24_000))
            let all = last.reduce(0.0) { $0 + Double($1 * $1) }
            let top = zip(last, last.dropFirst()).reduce(0.0) { $0 + Double(($1.1 - $1.0) * ($1.1 - $1.0)) }
            return (all, top)
        }
        let open = level { _ in }
        let ducked = level { $0.duck(12, attack: 0.02, hold: 2, release: 0.5) }
        let shut = level { $0.muffle(1, over: 0.1) }
        #expect(abs(10 * log10(ducked.all / open.all) + 12) < 0.5)
        #expect(10 * log10(shut.top / open.top) < -15)
    }

    @Test("a closed raid keeps nothing and answers silence")
    func rest() {
        let bench = RaidBench()
        bench.mixer.score(.battle, entry: .now)
        bench.run(seconds: 0.5)
        #expect(bench.mixer.reading.held > 0)
        bench.mixer.rest()
        #expect(bench.mixer.reading.held == 0)
        #expect(!bench.mixer.isAwake)
        bench.run(seconds: 0.2)
        #expect(peak(bench.left.suffix(9000)) == 0)
        bench.mixer.wake()
        #expect(bench.mixer.isAwake)
    }

    @Test("one that is turned down reads nothing, and has everything a moment after it is turned up")
    func turnedDown() {
        let bench = RaidBench(isLoud: false)
        bench.mixer.cast([.stone, .slime])
        bench.run(seconds: 0.5)
        #expect(bench.mixer.isReady && bench.mixer.reading.held == 0)
        #expect(bench.mixer.play(.bossStep(.stone)) == .unheard)
        bench.mixer.set(score: 0, effects: 1)
        #expect(!bench.mixer.isReady)
        bench.run(seconds: 1)
        #expect(bench.mixer.isReady && bench.mixer.reading.held > 0)
        #expect(bench.mixer.play(.bossStep(.stone)) != .unheard)
    }

    @Test("a boss is heard from its first step, and what it sounds like is let go of once nobody can hear it")
    func bossesOwn() {
        let bench = RaidBench()
        bench.mixer.cast([.stone, .slime])
        bench.run(seconds: 0.5)
        #expect(bench.mixer.play(.bossStep(.stone)) != .unheard)
        let two = bench.mixer.reading.held
        bench.mixer.cast([.slime, .dragon])
        bench.run(seconds: 5)
        let three = bench.mixer.reading.held
        bench.mixer.cast([.slime, .dragon])
        #expect(three > two && bench.mixer.reading.held == three)
        bench.run(seconds: 30)
        bench.mixer.cast([.slime, .dragon])
        #expect(bench.mixer.reading.held < three)
        #expect(bench.mixer.play(.bossRoar(.slime)) != .unheard)
        #expect(bench.mixer.play(.bossRoar(.stone)) == .unheard)
        bench.mixer.rest()
        bench.mixer.wake()
        while !bench.mixer.isReady { _ = bench.mixer.keepUp() }
        bench.run(seconds: 0.1)
        #expect(bench.mixer.play(.bossRoar(.dragon)) != .unheard)
    }

    @Test("a script written down and read again is the same fight")
    func script() throws {
        let calls: [RaidSoundCall] = [
            .score(.battle, at: 0, entry: .now, fade: 0.5, skipIntro: false),
            .play(.bossRoar(.dragon), at: 1.25, gain: 0.5, pan: -0.25, pitch: 1.5), .duck(6, at: 2, attack: 0.02, hold: 0.2, release: 0.45),
            .muffle(1, at: 3, over: 0.4), .score(nil, at: 4, entry: .nextBar, fade: 0.6, skipIntro: true),
        ]
        #expect(try RaidSoundScript.read(try RaidSoundScript.write(calls)) == calls)
        #expect(try RaidSoundScript.read("# a fight\n\n{\"at\": 2.5, \"cue\": \"hit-heavy\"}\n") == [.play(.hitHeavy, at: 2.5, gain: 1, pan: 0, pitch: 1)])
        #expect(throws: (any Error).self) { try RaidSoundScript.read("{\"at\": 1, \"cue\": \"no-such\"}") }
    }

    @Test("a mixdown is as long as its script and its tail")
    func mixdown() {
        RaidArtForTests.register()
        let down = RaidMixdown()
        down.run([.score(.battle, at: 0, entry: .now, fade: 0.1, skipIntro: false), .play(.hitHeavy, at: 1, gain: 1, pan: 0, pitch: 1)], tail: 1)
        #expect(abs(Double(down.samples.count / 2) / RaidMixer.rate - 2) < 0.01)
        #expect(down.wav().count == 44 + down.samples.count * 3)
    }

    @Test("what was set is kept under its keys and heard by ear")
    func setting() {
        #expect(RaidSoundSetting(reading: { _ in nil }) == .standard)
        #expect(RaidSoundSetting.standard.enabled)
        let held: [String: Any] = [RaidSoundSetting.enabledKey: false, RaidSoundSetting.scoreKey: 0.2, RaidSoundSetting.effectsKey: 1.0]
        let read = RaidSoundSetting(reading: { held[$0] })
        #expect(!read.enabled && read.score == 0.2 && read.effects == 1)
        #expect(read.scoreGain == 0 && read.effectsGain == 0)
        #expect(RaidSoundSetting(enabled: true, score: 1, effects: 0).scoreGain == 1)
    }
}

@Suite("The raid's clock")
struct RaidClockTests {
    @Test("it never goes back, however the sink's idea of its delay moves")
    func monotonic() {
        let bench = RaidBench(pieces: [.battle: even(bpm: 164, bars: 8, intro: 2)])
        bench.mixer.score(.battle, entry: .now)
        var last = -1.0
        var turns = 0
        for step in 0..<400 {
            bench.run(seconds: 0.02, jitter: { _ in step % 7 == 0 ? 0.004 : step % 5 == 0 ? -0.004 : 0 })
            let count = bench.mixer.clock.beat(at: bench.now).count
            #expect(count >= last)
            last = count
            turns += 1
        }
        #expect(last > 20)
    }

    @Test("the next beat is on the beat, and a quarter of one is a quarter on")
    func next() {
        let bench = RaidBench(pieces: [.battle: even(bpm: 150, bars: 8)])
        bench.mixer.score(.battle, entry: .now)
        bench.run(seconds: 2.03)
        let clock = bench.mixer.clock
        let beat = clock.nextBeat(after: bench.now)
        #expect(beat > bench.now)
        #expect(clock.beat(at: beat + 0.0002).share < 0.01)
        let quarter = clock.nextBeat(after: beat, division: 4)
        #expect(abs(quarter - beat - 0.1) < 0.001)
        #expect(abs(clock.nextBeat(after: beat) - beat - 0.4) < 0.001)
        #expect(clock.beat(at: clock.nextBar(after: beat) + 0.0002).isDownbeat)
    }

    @Test("round the loop the bars go on counting and the place comes back")
    func loops() {
        let piece = even(bpm: 120, bars: 6, intro: 2)
        #expect(piece.bars == 6 && piece.introBars == 2)
        let bench = RaidBench(pieces: [.battle: piece])
        bench.mixer.score(.battle, entry: .now)
        bench.run(seconds: 0.5)
        let origin = bench.mixer.clock.beat(at: 0.5)
        #expect(origin.track == .battle)
        bench.run(seconds: 15)
        let late = bench.mixer.clock.beat(at: bench.now)
        #expect(late.bar == 7)
        #expect(late.place == 3)
        #expect(piece.played(beat: 24) == Double(piece.loopEnd))
    }

    @Test("without a sink the beat keeps the time of the clock on the wall")
    func unheard() {
        RaidArtForTests.register()
        let mixer = RaidMixer(pieces: [.battle: even(bpm: 120, bars: 4)], live: true, now: RaidClock.hostNow)
        mixer.set(score: 0, effects: 0)
        mixer.wake()
        defer { mixer.rest() }
        mixer.score(.battle, entry: .now)
        let start = RaidClock.hostNow()
        let first = mixer.clock.beat(at: start + 0.5).count
        Thread.sleep(forTimeInterval: 1.2)
        let now = RaidClock.hostNow()
        let gone = mixer.clock.beat(at: now).count - first
        #expect(abs(gone - (now - start - 0.5) * 2) < 0.1)
    }

    @Test("every key takes a sound made of C, G and D with a semitone at most")
    func tuning() {
        for name in ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"] {
            for mode in ["major", "minor"] {
                let cents = 1200 * log2(Double(RaidPiece.tuning(for: "\(name) \(mode)")))
                #expect(abs(cents) < 100.1)
            }
        }
        #expect(RaidPiece.tuning(for: "A minor") == 1)
        #expect(RaidPiece.tuning(for: "") == 1)
    }
}
