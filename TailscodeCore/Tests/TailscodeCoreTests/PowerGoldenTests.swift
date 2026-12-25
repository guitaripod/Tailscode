import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// Everything a design draws, plays or taps, folded into a few numbers: how many there were, how
/// much they come to and how much weighed by their order, which any change to any one of them
/// moves.
struct PowerFold {
    private(set) var bits: UInt64 = 0xCBF2_9CE4_8422_2325
    private(set) var count = 0
    private(set) var size = 0.0
    private(set) var ordered = 0.0

    mutating func add(_ value: Double) {
        bits = (bits ^ value.bitPattern) &* 0x0000_0100_0000_01B3
        count += 1
        size += abs(value)
        ordered += abs(value) * Double(count % 97 + 1) / 97
    }

    mutating func add(_ value: Double?) {
        add(value == nil ? 0.0 : 1.0)
        if let value { add(value) }
    }

    mutating func add(_ flag: Bool) { add(flag ? 1.0 : 0.0) }

    mutating func add(_ words: String?) {
        for byte in (words ?? "\u{0}").utf8 { add(Double(byte)) }
    }

    mutating func add(_ color: FaceRGB) {
        add(color.red)
        add(color.green)
        add(color.blue)
    }

    mutating func add(_ outline: BrandOutline) {
        for step in outline.steps {
            switch step {
            case .move(let x, let y), .line(let x, let y):
                add(x)
                add(y)
            case .curve(let x1, let y1, let x2, let y2, let x, let y):
                for value in [x1, y1, x2, y2, x, y] { add(value) }
            case .close: add(-1.0)
            }
        }
    }

    mutating func add(_ aura: FaceAura) {
        for glow in aura.glows {
            for value in [glow.x, glow.y, glow.radius, glow.alpha] { add(value) }
            add(glow.color)
        }
        for light in aura.behind + aura.front {
            add(light.outline)
            add(light.color)
            add(light.alpha)
            add(light.line)
        }
    }

    mutating func add(_ frame: FaceFrame) {
        add(frame.aura)
        add(frame.burst)
        for shape in frame.hero + frame.corner { add(shape.outline) }
        for spark in frame.sparks {
            add(spark.outline)
            add(spark.alpha)
        }
        add(frame.opacity)
        add(frame.heroAlpha)
        add(frame.evolving)
        add(frame.flash?.alpha)
        if let flash = frame.flash { add(flash.color) }
    }

    mutating func add(_ beats: [HapticBeat]) {
        for beat in beats {
            for value in [beat.start, beat.duration, beat.intensity, beat.sharpness, beat.floor] { add(value) }
        }
    }
}

/// The names the design that shipped first goes by here, so what it was recorded as and what it is
/// now are told in the same words.
private enum Gold {
    static let tiers = PowerTier.allCases
    /// Power as it ships but for the sounds, which are off until they are asked for.
    static let power: Power = {
        var setting = PowerSetting.standard
        setting[.sound].isOn = true
        return Power(setting)
    }()

    static func name(_ tier: PowerTier) -> String { "\(tier.rawValue)" }

    static func crest(_ tier: PowerTier, _ mark: BrandMark = .claude) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: mark, tier: tier)
    }

    static func run(_ run: PowerMoment.EdgeRun?, into fold: inout PowerFold) {
        guard let run else { return fold.add(false) }
        for value in [run.run, run.reach, run.tail, run.ring, run.line, run.glowLine] { fold.add(value) }
        fold.add(run.glitters)
        for color in run.metal + [run.hot, run.glow] { fold.add(color) }
        for step in 0...40 {
            let time = Double(step) / 40 * (run.run + run.ring)
            fold.add(run.head(at: time))
            fold.add(run.span(at: time)?.from)
            fold.add(run.span(at: time)?.to)
            fold.add(run.ringing(at: time))
            for glint in run.glints(at: time) {
                fold.add(glint.at)
                fold.add(glint.light)
            }
        }
        for spark in run.sparks {
            fold.add(spark.born)
            fold.add(spark.at)
        }
    }

    static func jolt(_ jolt: PowerMoment.Jolt?, into fold: inout PowerFold) {
        guard let jolt else { return fold.add(false) }
        for step in 0...20 { fold.add(jolt.offset(since: jolt.duration * Double(step) / 20)) }
        fold.add(jolt.duration)
    }

    static func quake(_ quake: PowerMoment.Quake?, into fold: inout PowerFold) {
        guard let quake else { return fold.add(false) }
        for step in 0...40 { fold.add(quake.offset(at: quake.duration * Double(step) / 40)) }
        fold.add(quake.duration)
    }

    static func aura(_ tier: PowerTier, _ pose: FacePose) -> PowerFold {
        var fold = PowerFold()
        for (mark, dark) in [(BrandMark.claude, true), (.deepSeek, false)] {
            for room in [nil, AuraBounds(side: 48, heroShare: 0.7, above: 8, left: 8, right: 3)] {
                var motion = FaceMotion(seed: "gold", room: room, power: power)
                var drawing = -1
                for step in 0..<90 {
                    let frame = motion.frame(at: 3 + Double(step) / 30, pose: pose, crest: crest(tier, mark), dark: dark)
                    if frame.aura.drawing != drawing { fold.add(frame.aura) }
                    drawing = frame.aura.drawing
                }
            }
            fold.add(FaceMotion.still(pose, crest: crest(tier, mark), dark: dark, power: power))
        }
        return fold
    }

    static func show(_ from: PowerTier, _ to: PowerTier) -> PowerFold {
        var fold = PowerFold()
        for (mark, dark) in [(BrandMark.claude, true), (.openAI, false)] {
            var motion = FaceMotion(seed: "gold", area: .send, power: power)
            for step in 0..<220 {
                let time = 5 + Double(step) / 60
                fold.add(
                    motion.frame(
                        at: time, pose: .working, crest: crest(step < 10 ? from : to, mark), dark: dark))
            }
        }
        return fold
    }

    static func crossfade(_ from: PowerTier, _ to: PowerTier) -> PowerFold {
        var fold = PowerFold()
        var motion = FaceMotion(seed: "gold", power: power)
        for step in 0..<90 {
            fold.add(
                motion.frame(at: 5 + Double(step) / 30, pose: .working, crest: crest(step < 10 ? from : to), dark: true))
        }
        return fold
    }

    static func ring(_ tier: PowerTier) -> PowerFold {
        var fold = PowerFold()
        guard let ring = power.ring(tier) else { return fold }
        let loop = EdgeLoop(width: 340, height: 52, radius: 22), bolts = [0, 0, 1.3, 2.6, 0, 0]
        for color in ring.metal + [ring.bolt, ring.boltGlow] { fold.add(color) }
        for value in [ring.strength, ring.turn, ring.breath, ring.floor, bolts[tier.rawValue], ring.burstSeconds] { fold.add(value) }
        for dark in [true, false] {
            fold.add(ring.boltInk(dark: dark).line)
            fold.add(ring.boltInk(dark: dark).light)
        }
        for step in 0..<120 {
            let sample = ring.sample(at: Double(step) / 7)
            fold.add(sample.phase)
            fold.add(sample.glow)
            for lit in ring.crackling(at: Double(step) / 7) { fold.add(lit.light) }
        }
        for spark in ring.crackling + ring.burst {
            guard case .bolt(let length, let reach, _) = spark.figure else { continue }
            for value in [spark.born, spark.at, length, reach] { fold.add(value) }
            for stroke in spark.strokes(on: loop) + spark.strokes(on: loop, leaping: -0.6) {
                for point in stroke {
                    fold.add(point.x)
                    fold.add(point.y)
                }
            }
            for key in spark.keys(period: 5.3) {
                fold.add(key.time)
                fold.add(key.light)
            }
        }
        return fold
    }

    static func moment(_ tier: PowerTier) -> PowerFold {
        var fold = PowerFold()
        guard let move = power.moment(from: .rest, to: tier) else { return fold }
        fold.add(move.impact)
        fold.add(move.duration)
        fold.add(move.edgeStart)
        run(move.edge, into: &fold)
        jolt(move.jolt, into: &fold)
        quake(move.quake, into: &fold)
        for strength in [1, 0.6, 0.25] { fold.add(move.beats(strength: strength)) }
        return fold
    }

    static func shift(_ old: PowerTier, _ new: PowerTier, moved: Bool) -> PowerFold {
        var fold = PowerFold()
        guard let shift = power.shift(from: old, to: new, moved: moved) else { return fold }
        fold.add(shift.tier.rawValue == new.rawValue)
        run(shift.run, into: &fold)
        run(shift.edge, into: &fold)
        jolt(shift.jolt, into: &fold)
        quake(shift.quake, into: &fold)
        for value in [shift.origin, shift.swellAt, shift.meets, shift.duration, shift.swell.peak, shift.swell.duration] {
            fold.add(value)
        }
        fold.add(shift.bursts)
        fold.add(shift.sound?.start)
        for step in 0...40 {
            let stance = shift.stance(at: shift.duration * Double(step) / 40)
            fold.add(stance.offset)
            fold.add(stance.scale)
        }
        for strength in [1, 0.6, 0.25] { fold.add(shift.beats(strength: strength)) }
        fold.add(shift.gathering.duration)
        fold.add(shift.gathering.beats(strength: 1))
        return fold
    }

    static func sound(_ tier: PowerTier) -> PowerFold {
        var fold = PowerFold()
        guard let move = power.moment(from: .rest, to: tier) else { return fold }
        guard let cue = move.sound, let clip = PowerSoundBank().clip(cue) else { return fold }
        fold.add(clip.impact)
        fold.add(clip.duration)
        for sample in clip.samples { fold.add(Double(sample)) }
        return fold
    }

    static func words(_ tier: PowerTier) -> PowerFold {
        var fold = PowerFold()
        fold.add(power.title(tier))
        for dark in [true, false] {
            let light = power.wear(.send).style.aura.light(tier)
            fold.add(power.callout(tier, dark: dark)?.ink ?? (dark ? light.glow.mixed(with: .white, 0.35) : light.edge.light))
            fold.add(power.callout(tier, dark: dark)?.glow ?? light.glow)
        }
        return fold
    }

    /// Four seconds of the demo's Colosseum, whose fires are the agents' efforts.
    static func arena() -> PowerFold {
        var fold = PowerFold()
        let composer = ColosseumComposer(scribe: CountingScribe()), palette = WallPalette.current(theme: .farReach)
        CastArtForTests.register()
        var painter = ColosseumPainter(troupe: ColosseumCast(isPatient: true)), previous: AgentWall?, beat = 0
        let screen = ColosseumGlass.all[0].screen
        for n in 0..<48 {
            let time = Double(n) / 12
            while Double(beat) * AgentDemo.colosseumBeat <= time {
                let now = ColosseumGlass.day.addingTimeInterval(Double(beat) * AgentDemo.colosseumBeat)
                let wall = AgentDemo.colosseumWall(now: now, beat: beat, agents: 6, previous: previous)
                previous = wall
                painter.take(
                    composer.compose(.of(wall, on: screen, now: now), at: time), palette: palette,
                    source: AppTheme.farReach.dark, style: .standard, at: time)
                beat += 1
            }
            guard painter.paint(at: time) else { continue }
            for quad in painter.frame.quads {
                for value in [quad.rect.x, quad.rect.y, quad.rect.z, quad.rect.w, quad.color.x, quad.color.y, quad.color.z, quad.color.w] {
                    fold.add(Double(value))
                }
                for value in [quad.a.x, quad.a.y, quad.a.z, quad.a.w, quad.b.x, quad.b.y, quad.b.z, quad.b.w] { fold.add(Double(value)) }
            }
        }
        return fold
    }

    static func all() -> [(name: String, fold: PowerFold)] {
        var all: [(String, PowerFold)] = []
        for tier in tiers {
            for pose in [FacePose.working, .idle, .waiting, .error] { all.append(("aura \(name(tier)) \(pose)", aura(tier, pose))) }
            all.append(("ring \(name(tier))", ring(tier)))
            all.append(("moment \(name(tier))", moment(tier)))
            all.append(("words \(name(tier))", words(tier)))
            all.append(("sound \(name(tier))", sound(tier)))
            for other in tiers { all.append(("shift \(name(tier))-\(name(other))", shift(tier, other, moved: true))) }
            if tier != tiers[0] {
                all.append(("show \(name(tiers[0]))-\(name(tier))", show(tiers[0], tier)))
                all.append(("fade \(name(tier))-0", crossfade(tier, tiers[0])))
            }
        }
        for (lower, upper) in zip(tiers.dropFirst(), tiers.dropFirst(2)) {
            all.append(("show \(name(lower))-\(name(upper))", show(lower, upper)))
        }
        all.append(("shift held", shift(tiers[2], tiers[2], moved: false)))
        var cue = PowerFold()
        cue.add(HapticRecipe.beats(for: .transform))
        all.append(("cue", cue))
        all.append(("arena", arena()))
        return all
    }
}

/// What the design that shipped first draws, plays and taps, held to a record of it, so work on the
/// rest of the system can never move it unseen. When it is meant to change, write the record again
/// with `POWER_GOLD_RECORD=1 swift test --filter PowerGoldenTests` and read the difference.
@Suite struct PowerGoldenTests {
    private static let record = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("PowerGoldenRecord.swift")

    @Test func theFirstDesignIsWhatWasRecorded() throws {
        let now = Gold.all()
        guard ProcessInfo.processInfo.environment["POWER_GOLD_RECORD"] == nil else {
            let lines = now.map { "        \($0.name)\t\($0.fold.count)\t\(Self.short($0.fold.size))\t\(Self.short($0.fold.ordered))" }
            let text = """
                /// What `PowerGoldenTests` recorded: each part of the design, how many numbers it comes to, what they add
                /// up to, and that weighed by their order.
                enum PowerGoldenRecord {
                    static let text = \"""
                \(lines.joined(separator: "\n"))
                        \"""
                }

                """
            try text.write(to: Self.record, atomically: true, encoding: .utf8)
            return
        }
        let recorded = PowerGoldenRecord.text.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
        #expect(recorded.count == now.count)
        for (part, line) in zip(now, recorded) {
            let isWalked = part.name != "arena"
            let slack = part.name.hasPrefix("sound") ? 1e-3 : 1e-6
            #expect(part.name == line[0] && String(part.fold.count) == line[1], "\(part.name)")
            #expect(Self.agrees(part.fold.size, line[2], within: slack), "\(part.name): \(part.fold.size)")
            #expect(!isWalked || Self.agrees(part.fold.ordered, line[3], within: slack), "\(part.name): \(part.fold.ordered)")
        }
    }

    /// Bit for bit against a build of one's own, for a change that must move nothing at all:
    /// `POWER_GOLD_BITS=<file>` writes them the first time and compares with them after that.
    @Test func theFirstDesignIsBitForBitWhatItWas() throws {
        guard let path = ProcessInfo.processInfo.environment["POWER_GOLD_BITS"] else { return }
        let lines = Gold.all().map { "\($0.name)\t\(String($0.fold.bits, radix: 16))" }
        guard let written = try? String(contentsOfFile: path, encoding: .utf8) else {
            try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            return
        }
        for (now, before) in zip(lines, written.split(separator: "\n").map(String.init)) { #expect(now == before) }
    }

    private static func short(_ value: Double) -> String { String(format: "%.9g", value) }

    private static func agrees(_ value: Double, _ recorded: String, within slack: Double) -> Bool {
        guard let recorded = Double(recorded) else { return false }
        return abs(value - recorded) <= slack * max(1, abs(recorded))
    }
}
