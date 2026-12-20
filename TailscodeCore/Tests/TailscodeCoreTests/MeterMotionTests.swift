import Foundation
import Testing

@testable import TailscodeCore

@Suite struct MeterMotionTests {
    private func reading(_ fill: Double, tail: Bool = false) -> MeterReading {
        MeterReading(
            fill: fill, state: UsageBarStyle.state(fill: fill, tone: .quiet, tailTone: .quiet),
            hasTail: tail)
    }

    private func run(
        _ motion: inout MeterMotion, from start: Double, seconds: Double, rate: Double = 30,
        liveliness: MeterLiveliness = .live
    ) -> [MeterFrame] {
        var frames: [MeterFrame] = []
        var time = start
        while time <= start + seconds {
            frames.append(motion.frame(at: time, liveliness: liveliness))
            time += 1 / rate
        }
        return frames
    }

    @Test func stillShowsTheReadingAtOnceAndAsksForNoClock() {
        var motion = MeterMotion(id: "claude.week", reading: reading(1.02), from: 0)
        let frame = motion.frame(at: 10, liveliness: .still)
        #expect(frame.fill == 1)
        #expect(frame.tempo == .rest)
        #expect(frame.sparks.isEmpty)
        #expect(frame.glint == nil)
        #expect(frame.breath == 1)
        #expect(frame.overload == 0)
        #expect(frame.march == 0)
    }

    @Test func aMeterSeenForTheFirstTimeChargesUpAndArrives() {
        var motion = MeterMotion(id: "claude.session", reading: reading(0.62), from: 0)
        let frames = run(&motion, from: 100, seconds: 2)
        #expect(frames.first?.tempo == .brisk)
        #expect(frames.contains { $0.fill > 0.62 })
        let last = frames.last!
        #expect(abs(last.fill - 0.62) < 0.000_6)
        #expect(last.tempo == .drift || last.tempo == .ambient)
        #expect(frames.allSatisfy { $0.fill <= 1.04 && $0.fill >= 0 })
    }

    @Test func aMeterStartedOnItsReadingDoesNotMove() {
        var motion = MeterMotion(id: "grok", reading: reading(0.4))
        let frame = motion.frame(at: 5, liveliness: .live)
        #expect(frame.fill == 0.4)
        #expect(frame.tempo == .drift || frame.tempo == .ambient)
    }

    @Test func aRiseFlashesTheStretchItAddedAndTheFlashFades() {
        var motion = MeterMotion(id: "claude.week", reading: reading(0.3))
        _ = motion.frame(at: 0, liveliness: .live)
        motion.set(reading(0.5), at: 0.1)
        let landing = motion.frame(at: 0.15, liveliness: .live)
        #expect(landing.chipFrom == 0.3)
        #expect(landing.chipTo == 0.5)
        #expect(landing.chip > 0.8)
        #expect(landing.tempo == .brisk)
        #expect(landing.glint != nil)
        let frames = run(&motion, from: 0.2, seconds: MeterTuning.chipLife + 0.2)
        #expect(frames.last!.chip == 0)
        #expect(frames.last!.tempo == .drift || frames.last!.tempo == .ambient)
        #expect(abs(frames.last!.fill - 0.5) < 0.000_6)
    }

    @Test func aResetSpringsDownWithoutAFlash() {
        var motion = MeterMotion(id: "claude.session", reading: reading(0.9))
        _ = motion.frame(at: 0, liveliness: .live)
        motion.set(reading(0.05), at: 0.1)
        let frame = motion.frame(at: 0.2, liveliness: .live)
        #expect(frame.chip == 0)
        #expect(frame.tempo == .brisk)
        #expect(frame.fill < 0.9)
    }

    @Test func hushedMeterFlowsButNeverThrowsSparksOrCrackles() {
        var motion = MeterMotion(id: "wall", reading: reading(1))
        let frames = run(&motion, from: 0, seconds: 12, liveliness: .hushed)
        #expect(frames.allSatisfy { $0.sparks.isEmpty && $0.overload == 0 })
        #expect(frames.contains { $0.flowPhase > 0 })
        #expect(frames.allSatisfy { $0.tempo == ($0.glint == nil ? .drift : .ambient) })
        #expect(frames.contains { $0.tempo == .drift })
    }

    @Test func aSpentMeterBreathesCracklesAndThrowsSparks() {
        var motion = MeterMotion(id: "wall", reading: reading(1))
        let frames = run(&motion, from: 0, seconds: 3)
        #expect(frames.allSatisfy { $0.overload == 1 })
        let breaths = frames.map(\.breath)
        #expect(breaths.min()! < 0.5)
        #expect(breaths.max()! > 0.95)
        #expect(frames.contains { !$0.sparks.isEmpty })
        #expect(frames.allSatisfy { $0.sparks.count <= MeterTuning.maxSparks })
    }

    @Test func sparksAreAFunctionOfTheSeedAndTheClock() {
        var first = MeterMotion(id: "claude.week", reading: reading(0.92))
        var second = MeterMotion(id: "claude.week", reading: reading(0.92))
        var other = MeterMotion(id: "grok.month", reading: reading(0.92))
        let one = run(&first, from: 40, seconds: 2)
        let two = run(&second, from: 40, seconds: 2)
        let three = run(&other, from: 40, seconds: 2)
        #expect(one == two)
        #expect(one.map(\.sparks) != three.map(\.sparks))
        for spark in one.flatMap(\.sparks) {
            #expect(spark.alpha >= 0 && spark.alpha <= 1)
            #expect(spark.radius > 0)
            #expect(spark.back >= 0)
        }
    }

    @Test func aGlintCrossesEveryMeterWithinItsPeriodAndMetersDoNotSweepTogether() {
        var first = MeterMotion(id: "a", reading: reading(0.2))
        var second = MeterMotion(id: "b", reading: reading(0.2))
        let one = run(&first, from: 0, seconds: 10)
        let two = run(&second, from: 0, seconds: 10)
        #expect(one.contains { $0.glint != nil })
        #expect(two.contains { $0.glint != nil })
        #expect(one.map { $0.glint == nil } != two.map { $0.glint == nil })
        for frame in one { if let glint = frame.glint { #expect(glint >= -0.2 && glint <= 1.2) } }
    }

    @Test func anEmptyMeterRestsUnlessItHasATail() {
        var empty = MeterMotion(id: "empty", reading: reading(0))
        #expect(empty.frame(at: 1, liveliness: .live).tempo == .rest)
        var tailed = MeterMotion(id: "tail", reading: reading(0, tail: true))
        let frame = tailed.frame(at: 1, liveliness: .live)
        #expect(frame.tempo == .drift)
        #expect(frame.march > 0)
        #expect(frame.sparks.isEmpty)
    }

    @Test func aReadingThatIsNotANumberShowsEmpty() {
        var motion = MeterMotion(id: "nan", reading: reading(.nan))
        #expect(motion.frame(at: 0, liveliness: .live).fill == 0)
    }

    @Test func liveFramesAreCheapEnoughToRunEveryMeterEveryFrame() {
        var motion = MeterMotion(id: "bench", reading: reading(1))
        let clock = ContinuousClock()
        let frames = 30 * 60
        let spent = clock.measure {
            for index in 0..<frames {
                _ = motion.frame(at: Double(index) / 30, liveliness: .live)
            }
        }
        let perFrame = Double(spent.components.attoseconds) / 1e12 / Double(frames)
            + Double(spent.components.seconds) * 1e6 / Double(frames)
        #expect(perFrame < 20, "a frame cost \(perFrame) µs")
    }

    @Test func cellsFollowTheMetersSize() {
        #expect(MeterCells.bar(length: 300, thickness: 6) == 10)
        #expect(MeterCells.bar(length: 100, thickness: 6) == 5)
        #expect(MeterCells.bar(length: 40, thickness: 6) == 0)
        #expect(MeterCells.bar(length: 300, thickness: 3) == 0)
        #expect(MeterCells.ring(diameter: 104, thickness: 10) == 20)
        #expect(MeterCells.ring(diameter: 28, thickness: 3) == 0)
    }

    @Test func liveliness() {
        #expect(MeterLiveliness.resolve(calm: false, holdsStill: false) == .live)
        #expect(MeterLiveliness.resolve(calm: true, holdsStill: false) == .hushed)
        #expect(MeterLiveliness.resolve(calm: false, holdsStill: true) == .still)
        #expect(MeterTempo.brisk > MeterTempo.ambient)
        #expect(MeterTempo.ambient > MeterTempo.drift)
        #expect(MeterTempo.drift > MeterTempo.rest)
        #expect(MeterTempo.rest.framesPerSecond == 0)
        #expect(MeterTempo.drift.framesPerSecond * 2 == MeterTempo.ambient.framesPerSecond)
    }

    @Test func aCalmMeterDriftsBetweenItsGlintsAndPuffsEmbersAsEachReachesTheHead() {
        var motion = MeterMotion(
            id: "claude.week", reading: MeterReading(fill: 0.3, state: .calm))
        let frames = run(&motion, from: 1000, seconds: 36)
        for frame in frames {
            let quick = frame.glint != nil || !frame.sparks.isEmpty
            #expect(frame.tempo == (quick ? .ambient : .drift))
        }
        let drifting = Double(frames.filter { $0.tempo == .drift }.count) / Double(frames.count)
        #expect(drifting > 0.6, "drifted \(drifting) of the time")
        #expect(frames.contains { $0.sparks.count >= 2 })
        var puffs = 0
        var inPuff = false
        for frame in frames {
            if !frame.sparks.isEmpty, !inPuff { puffs += 1 }
            if !frame.sparks.isEmpty { inPuff = true }
            if frame.glint == nil, frame.sparks.isEmpty { inPuff = false }
        }
        #expect(puffs >= 3 && puffs <= 5, "\(puffs) puffs in 36 s of a 9 s glint")
    }

    @Test func aHotMeterNeverDropsToTheDrift() {
        for state in [UsageBarStyle.State.tight, .critical, .wall] {
            var motion = MeterMotion(id: "hot", reading: MeterReading(fill: 0.9, state: state))
            let frames = run(&motion, from: 50, seconds: 12)
            #expect(frames.allSatisfy { $0.tempo == .ambient })
        }
    }

    @Test func anEmberOnceLitBurnsOutRatherThanVanishing() {
        for state in [UsageBarStyle.State.calm, .building, .tight] {
            var motion = MeterMotion(id: "embers.\(state)", reading: MeterReading(fill: 0.2, state: state))
            _ = motion.frame(at: 0, liveliness: .live)
            motion.set(MeterReading(fill: 0.5, state: state), at: 0.5)
            let frames = run(&motion, from: 0.5, seconds: 4, rate: 240)
            for (before, after) in zip(frames, frames.dropFirst()) {
                for spark in before.sparks where spark.alpha > 0.15 {
                    let followed = after.sparks.contains {
                        abs($0.back - spark.back) < 0.08 && abs($0.rise - spark.rise) < 0.08
                    }
                    #expect(followed, "an ember at alpha \(spark.alpha) vanished in \(state)")
                }
            }
        }
    }

    @Test func aSlowMeterDrawsOnASharedGridAndAMeterAsFastAsTheClockOnEveryTick() {
        let drift = MeterTempo.drift
        #expect(drift.owesFrame(at: 10, lastDrawn: nil, clockRate: 30))
        #expect(!MeterTempo.rest.owesFrame(at: 10, lastDrawn: 9, clockRate: 30))
        #expect(MeterTempo.rest.owesFrame(at: 10, lastDrawn: nil, clockRate: 30))
        #expect(MeterTempo.ambient.owesFrame(at: 10.001, lastDrawn: 10, clockRate: 30))
        var drawn: Double?
        var draws = 0
        for tick in 0..<300 {
            let time = 500 + Double(tick) / 30
            if drift.owesFrame(at: time, lastDrawn: drawn, clockRate: 30) {
                draws += 1
                drawn = time
            }
        }
        #expect(draws >= 148 && draws <= 152, "\(draws) drift frames in 10 s of a 30 Hz clock")
        let a = ActivityTuning.frameSlot(at: 500.04, rate: 15)
        let b = ActivityTuning.frameSlot(at: 500.05, rate: 15)
        #expect(drift.owesFrame(at: 500.05, lastDrawn: 500.04, clockRate: 30) == (a != b))
    }

    @Test func memoryRemembersHeadsAndForgetsTheLeastRecentlySeen() {
        let memory = MeterMemory()
        #expect(memory.start(for: "never") == 0)
        memory.remember(0.4, for: "seen")
        #expect(memory.start(for: "seen") == 0.4)
        for index in 0..<(MeterMemory.capacity + 20) {
            memory.remember(Double(index) / 1000, for: "row.\(index)")
            if index % 50 == 0 { _ = memory.start(for: "seen") }
        }
        #expect(memory.count == MeterMemory.capacity)
        #expect(memory.start(for: "seen") == 0.4)
        #expect(memory.start(for: "row.0") == 0)
    }
}
