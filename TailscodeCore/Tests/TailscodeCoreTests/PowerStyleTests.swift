import Foundation
import Testing

@testable import TailscodeCore

/// The rules every design of power keeps, whoever drew it, asked of each style there is: what the
/// clients have room for, what a hand, an ear and a battery can take, and that whatever is seen,
/// heard and felt lands on one blow. A style added to `PowerStyle.all` is held to all of it without
/// a line here, and so is the example beside these tests (`RuneStyle`), which shares nothing with the
/// one that ships.
@Suite("Every style keeps the rules of power")
struct PowerStyleTests {
    static let styles = PowerStyle.all + [.runes]
    private static let strengths = [0.2, 0.6, 1, 1.4, 2]

    /// Power worn in one style from end to end, sounds and all, every area turned to `strength`.
    private static func worn(_ style: PowerStyle, at strength: Double = 1) -> Power {
        var setting = PowerSetting(style: style.id)
        for area in PowerArea.allCases {
            setting[area].isOn = true
            if area.isGraded { setting[area].strength = strength }
        }
        return Power(setting, among: styles)
    }

    private static func crest(_ tier: PowerTier, _ maker: BrandMark? = .claude) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: maker, tier: tier)
    }

    private static func points(_ outline: BrandOutline) -> [(x: Double, y: Double)] {
        outline.steps.compactMap { step in
            switch step {
            case .move(let x, let y), .line(let x, let y), .curve(_, _, _, _, let x, let y): return (x, y)
            case .close: return nil
            }
        }
    }

    /// How far from the middle of a face's box the lines in `aura` reach, and how far its glow does.
    private static func reach(_ aura: FaceAura) -> (lines: Double, glow: Double) {
        let glows = aura.glows.map { hypot($0.x - 12, $0.y - 12) + $0.radius }
        let lights = (aura.behind + aura.front).flatMap { points($0.outline) }.map { hypot($0.x - 12, $0.y - 12) }
        return (lights.max() ?? 0, glows.max() ?? 0)
    }

    /// How many lights there are to paint and how many strokes they are drawn in, which is what a
    /// drawing costs a client that paints it on its processor.
    private static func cost(_ aura: FaceAura) -> (lights: Int, strokes: Int) {
        let lights = aura.behind + aura.front
        return (lights.count, lights.reduce(0) { $0 + $1.outline.steps.count })
    }

    private static func isLawful(_ aura: FaceAura) -> Bool {
        aura.glows.allSatisfy { (0...1).contains($0.alpha) && $0.radius.isFinite }
            && (aura.behind + aura.front).allSatisfy { light in
                (0...1).contains(light.alpha) && points(light.outline).allSatisfy { $0.x.isFinite && $0.y.isFinite }
            }
    }

    @Test("it has a name of its own, and one for every tier but rest", arguments: styles)
    func words(_ style: PowerStyle) {
        #expect(!style.id.rawValue.isEmpty && !style.name.isEmpty && !style.detail.isEmpty)
        #expect(Self.styles.filter { $0.id == style.id || $0.name == style.name }.count == 1)
        #expect(PowerStyle.named(style.id, among: Self.styles) == style)
        #expect(style.title(.rest) == nil)
        let titles = PowerTier.lit.compactMap(style.title)
        #expect(titles.count == PowerTier.lit.count && Set(titles).count == titles.count)
        #expect(PowerTier.lit.allSatisfy { !style.sound($0).isEmpty })
        for tier in PowerTier.lit {
            #expect(Self.worn(style).title(tier) == style.title(tier))
            #expect(Self.worn(style).callout(tier, dark: true)?.title == style.title(tier))
        }
    }

    @Test("its ring turns without a seam, never flashes whole and lights a few points at a time", arguments: styles)
    func ring(_ style: PowerStyle) throws {
        let loop = EdgeLoop(width: 360, height: 52, radius: 22)
        for strength in Self.strengths {
            let power = Self.worn(style, at: strength)
            #expect(power.ring(.rest) == nil)
            for tier in PowerTier.lit {
                let ring = try #require(power.ring(tier)), name = "\(style.id.rawValue) \(tier) at \(strength)"
                #expect(ring.metal.count > 2 && ring.metal.first == ring.metal.last, "\(name): ends where it began")
                #expect(ring.strength > 0 && ring.strength <= 1 && (0...1).contains(ring.floor), "\(name)")
                let beat = ring.turn / ring.breath
                #expect(abs(beat - beat.rounded()) > 0.02, "\(name): the turn and the breath never lock into a beat")
                let glows = stride(from: 0.0, to: 8, by: 0.02).map { ring.sample(at: $0).glow }
                #expect(glows.allSatisfy { $0 >= 0 && $0 <= ring.strength + 1e-9 }, "\(name)")
                #expect(
                    zip(glows, glows.dropFirst()).allSatisfy { abs($1 - $0) < 0.06 }, "\(name): it breathes and never blinks")
                #expect(ring.crackling.allSatisfy { $0.born > 0 && $0.born + $0.life < ring.period }, "\(name)")
                let lit = stride(from: 0.0, to: ring.period, by: 0.01).map { ring.crackling(at: $0).count }
                #expect((lit.max() ?? 0) <= 6, "\(name): a few points at a time")
                #expect(!ring.burst.isEmpty && ring.burstSeconds <= 0.4, "\(name): a burst is over at once")
                for mark in ring.crackling + ring.burst {
                    #expect((0..<1).contains(mark.at) && mark.life > 0)
                    #expect(mark.flicker.allSatisfy { (0...1).contains($0.light) } && mark.flicker.last?.light == 0)
                    for point in mark.strokes(on: loop).joined() {
                        #expect(
                            point.x > -24 && point.x < 384 && point.y > -24 && point.y < 76,
                            "\(name): a mark stays by its ring")
                    }
                    guard case .lines = mark.figure else { continue }
                    #expect(
                        mark.strokes(on: loop, leaping: -1).joined().allSatisfy {
                            $0.x > -1 && $0.x < 361 && $0.y > -1 && $0.y < 53
                        }, "\(name): a figure stands whole inside a drawing that ends at the edge")
                }
            }
        }
    }

    @Test("a climb gathers for about a second and lands everything it throws on one blow", arguments: styles)
    func moment(_ style: PowerStyle) throws {
        let power = Self.worn(style)
        #expect(style.moment.moment(.rest) == nil)
        for tier in PowerTier.lit {
            let move = try #require(power.moment(from: .rest, to: tier)), name = "\(style.id.rawValue) \(tier)"
            #expect(move.tier == tier && move.lifts)
            #expect((0.8...1.15).contains(move.impact), "\(name) gathers for about a second")
            #expect((2.1...2.6).contains(move.duration), "\(name) blazes long enough to enjoy")
            if let edge = move.edge {
                #expect(edge.run <= 0.3 && [0.5, 1].contains(edge.reach), "\(name): its light slams round and meets")
                #expect(edge.metal.count > 2 && edge.metal.first == edge.metal.last)
                #expect(abs(move.edgeStart + edge.run - move.impact) < 1e-9 && move.edgeStart >= 0, "\(name)")
                #expect(move.edgeStart + edge.over <= move.duration, "\(name): gone when the moment is")
                #expect(edge.marks.count <= 24 && edge.marks.allSatisfy { (0..<1).contains($0.at) && $0.born >= 0 })
            }
            if let jolt = move.jolt {
                #expect(jolt.duration <= 0.2 && jolt.amplitude <= 4, "\(name): one knock, soon still")
            }
            if let quake = move.quake { #expect(quake.duration <= move.impact + 1e-9 && quake.amplitude <= 3, "\(name)") }
        }
    }

    @Test("a level picked is answered at once and over in under a second", arguments: styles)
    func pick(_ style: PowerStyle) throws {
        for strength in Self.strengths {
            let power = Self.worn(style, at: strength)
            for old in PowerTier.allCases {
                #expect(power.shift(from: old, to: old, moved: false) == nil)
                for new in PowerTier.allCases {
                    let shift = try #require(power.shift(from: old, to: new, moved: true))
                    let name = "\(style.id.rawValue) \(old) to \(new) at \(strength)"
                    #expect(shift.way == (new > old ? .up : new < old ? .down : .across) && shift.tier == new, "\(name)")
                    #expect(shift.duration < 1, "\(name): \(shift.duration)")
                    #expect((0.9...1.1).contains(shift.swell.peak) && (0..<1).contains(shift.origin), "\(name)")
                    #expect(shift.swellAt <= shift.meets + 1e-9, "\(name)")
                    #expect((shift.quake?.duration ?? 0) <= shift.swellAt + 1e-9, "\(name)")
                    #expect(shift.stance(at: 0) == (0, 1) && shift.stance(at: shift.duration) == (0, 1), "\(name): it comes home")
                    #expect(shift.run.map { $0.metal.first == $0.metal.last } ?? true, "\(name)")
                    #expect((shift.sound != nil) == (new > old), "\(name): only a climb is heard")
                    if new > old { #expect(shift.run != nil && shift.bursts, "\(name): a climb runs round the box and cracks") }
                }
            }
        }
    }

    /// A person types over it, so what it does at rest is nothing, and what it does on a blow is a band
    /// of light passing under the keys and never the whole keyboard lit at once.
    @Test("the keyboard it lights is still at rest, never lit whole, and quiet again in under a second", arguments: styles)
    func keys(_ style: PowerStyle) throws {
        #expect(style.keys.backlight(.rest) == nil)
        #expect(Set(PowerTier.lit.compactMap(style.keys.backlight).map { "\($0)" }).count == PowerTier.lit.count, "no two tiers light it alike")
        for strength in Self.strengths {
            let power = Self.worn(style, at: strength)
            for tier in PowerTier.lit {
                let light = try #require(power.backlight(tier)), name = "\(style.id.rawValue) \(tier) at \(strength)", wave = light.wave
                #expect(light.metal.count > 2 && light.metal.first == light.metal.last, "\(name): closes on itself")
                #expect(light.strength > 0 && light.strength <= 1 && light.reach > 0 && light.reach <= 1.7, "\(name)")
                #expect(wave.light > 0 && wave.light <= 1 && (0.2...0.6).contains(wave.depth), "\(name): a band and not a flash")
                #expect((1...2).contains(wave.rings.count) && wave.rings.first == 0 && wave.over < 0.95, "\(name): \(wave.over)")
                let fronts = stride(from: 0.0, through: wave.run, by: 0.01).map { wave.front(at: $0) }
                #expect(zip(fronts, fronts.dropFirst()).allSatisfy { $1.out > $0.out }, "\(name): it only goes out")
                #expect(fronts.allSatisfy { (0...wave.light).contains($0.light) } && wave.front(at: wave.run).light == 0, "\(name)")
                let figures = wave.sparks.filter { $0.lines.contains { $0.count > 1 } }
                #expect(figures.count <= 5 && wave.sparks.count <= 14, "\(name): a few figures, or a few more points of light")
                for spark in wave.sparks {
                    #expect(spark.born >= 0 && spark.life > 0 && spark.life <= 0.45 && spark.flicker.last?.light == 0, "\(name)")
                    #expect(spark.flicker.allSatisfy { (0...1).contains($0.light) } && !spark.lines.joined().isEmpty, "\(name)")
                    #expect(
                        spark.lines.joined().allSatisfy { ($0 * $0).sum().squareRoot() <= PowerBacklight.Wave.way && $0.y > -0.06 },
                        "\(name): under the keys and not over the words")
                }
                for old in PowerTier.allCases where old < tier {
                    let press = power.press(from: old, to: tier, moved: true)
                    let shift = try #require(power.shift(from: old, to: tier, moved: true))
                    #expect(press.breaks && press.way == .up && press.lands == shift.swellAt, "\(name): it lands with everything else")
                    #expect(press.duration(light) < 1.5 && (press.quake?.duration ?? 0) <= press.lands + 1e-9, "\(name)")
                }
                let fall = power.press(from: tier, to: .rest, moved: true)
                #expect(!fall.breaks && fall.lands == 0 && fall.quake == nil && fall.jolt == nil, "\(name): a fall is soft")
            }
        }
    }

    @Test("the hand is given a blow on the blow, and never more than it can take", arguments: styles)
    func touch(_ style: PowerStyle) throws {
        for strength in Self.strengths {
            let power = Self.worn(style, at: strength)
            for tier in PowerTier.lit {
                let move = try #require(power.moment(from: .rest, to: tier)), name = "\(style.id.rawValue) \(tier) at \(strength)"
                let shift = try #require(power.shift(from: .rest, to: tier, moved: true))
                for (beats, blow, end) in [(move.touch, move.impact, move.duration), (shift.touch, shift.swellAt, shift.duration)] {
                    #expect(
                        beats.allSatisfy {
                            (0...1).contains($0.intensity) && (0...1).contains($0.sharpness) && $0.start >= 0
                                && $0.duration >= 0 && $0.start + $0.duration <= end
                        }, "\(name)")
                    let hardest = beats.filter { !$0.isContinuous && abs($0.start - blow) < 0.01 }.map(\.intensity).max() ?? 0
                    #expect(hardest == beats.map(\.intensity).max(), "\(name): nothing is felt harder than the blow")
                    if strength == 1 { #expect(hardest >= 0.9, "\(name)") }
                }
                let fall = try #require(power.shift(from: tier, to: .rest, moved: true))
                #expect(strength > 1 || fall.touch.allSatisfy { $0.intensity <= 0.6 }, "\(name): a fall is soft")
            }
        }
    }

    @Test("its sound swells, holds its breath and lands with the blow, and never clips", arguments: styles)
    func voice(_ style: PowerStyle) throws {
        let power = Self.worn(style), bank = PowerSoundBank()
        var heard = Set<[Int16]>()
        for tier in PowerTier.lit {
            let move = try #require(power.moment(from: .rest, to: tier)), name = "\(style.id.rawValue) \(tier)"
            let cue = try #require(move.sound)
            let clip = try #require(bank.clip(cue))
            #expect(clip.sampleRate == PowerSound.sampleRate && clip.impact == move.impact)
            #expect(abs(clip.duration - (move.duration + PowerSound.tail)) < 0.001, "\(name)")
            let held = Self.loudness(clip, from: move.impact - 0.01, to: move.impact)
            let blow = Self.loudness(clip, from: move.impact, to: move.impact + 0.06)
            #expect(blow > 4 * held, "\(name) is cut to silence before the blow")
            let peaks = clip.peaks(Int(clip.duration * 100))
            let loudest = Double(peaks.indices.max { peaks[$0] < peaks[$1] } ?? 0) / 100
            #expect(loudest >= move.impact - 0.02 && loudest < move.impact + 0.25, "\(name) is loudest at \(loudest)")
            let peak = peaks.max() ?? 0
            #expect((0.7...0.96).contains(peak), "\(name) peaks at \(peak)")
            #expect(clip.samples.suffix(2).allSatisfy { abs($0) < 64 }, "\(name) dies away")
            #expect(style.voice.clip(move, sampleRate: PowerSound.sampleRate) == clip, "\(name) sounds the same every time")
            heard.insert(clip.samples)
            let shift = try #require(power.shift(from: .rest, to: tier, moved: true))
            let joined = try #require(shift.sound)
            #expect(abs(joined.start + shift.swellAt - move.impact) < 0.05, "\(name): a pick joins it on its blow")
        }
        #expect(heard.count == PowerTier.lit.count, "no two tiers sound alike")
    }

    /// A client leaves a face about its own height of room all round and `AuraBounds` bends what would
    /// pass it, so a design a little too tall is fitted, one far too tall is squashed, and a glow,
    /// which nothing bends, has to fit as it is.
    @Test("its fire fits a face however strongly it burns, costs no more than a list can draw, and is out asleep", arguments: styles)
    func aura(_ style: PowerStyle) {
        #expect(PowerTier.allCases.allSatisfy { (0...PowerWear.flames).contains(style.aura.light($0).reach) })
        for strength in Self.strengths {
            let power = Self.worn(style, at: strength)
            for tier in PowerTier.allCases {
                for dark in [true, false] {
                    #expect(FaceMotion.still(.asleep, crest: Self.crest(tier), dark: dark, power: power).aura.isEmpty)
                }
                for (pose, maker) in [(FacePose.working, BrandMark.claude), (.idle, .openAI), (.waiting, .deepSeek), (.done, .gemini)] {
                    var motion = FaceMotion(seed: "rules", power: power)
                    for step in 0..<36 {
                        let aura = motion.frame(
                            at: Double(step) / 12, pose: pose, crest: Self.crest(tier, maker), dark: step.isMultiple(of: 2)
                        ).aura
                        let name = "\(style.id.rawValue) \(tier) \(pose) at \(strength)"
                        let reach = Self.reach(aura), cost = Self.cost(aura)
                        #expect(Self.isLawful(aura), "\(name)")
                        #expect(reach.lines <= 34 && reach.glow <= FaceEvolution.reach + 1, "\(name): \(reach)")
                        #expect(aura.glows.count <= 3 && cost.lights <= 26 && cost.strokes <= 450, "\(name): \(cost)")
                    }
                }
            }
        }
    }

    @Test("a show ends at once when shows are switched off in the middle of it")
    func switchedOff() {
        var off = PowerSetting.standard
        off[.send].isOn = false
        var motion = FaceMotion(seed: "rules", area: .send, power: Power(.standard))
        _ = motion.frame(at: 10, pose: .working, crest: Self.crest(.rest, .claude), dark: true)
        let during = motion.frame(at: 10.1, pose: .working, crest: Self.crest(.top, .claude), dark: true)
        motion.held = Power(off)
        let after = motion.frame(at: 10.2, pose: .working, crest: Self.crest(.top, .claude), dark: true)
        #expect(during.evolving && !after.evolving && after.flash == nil)
    }

    @Test("the lifted agent leaves from itself, stays in its room and comes home", arguments: styles)
    func show(_ style: PowerStyle) throws {
        for strength in Self.strengths {
            let power = Self.worn(style, at: strength), wear = power.wear(.send)
            for tier in PowerTier.lit {
                let move = try #require(power.moment(from: .rest, to: tier)), name = "\(style.id.rawValue) \(tier) at \(strength)"
                for (maker, dark) in [(BrandMark.claude, true), (.openAI, false)] {
                    var motion = FaceMotion(seed: "rules", area: .send, power: power)
                    _ = motion.frame(at: 9.98, pose: .working, crest: Self.crest(.rest, maker), dark: dark)
                    for step in 0...Int(move.duration * 60) + 3 {
                        let since = Double(step) / 60
                        let frame = motion.frame(at: 10 + since, pose: .working, crest: Self.crest(tier, maker), dark: dark)
                        #expect(frame.evolving == (since < move.duration), "\(name) at \(since)")
                        #expect(Self.isLawful(frame.burst) && Self.isLawful(frame.aura), "\(name) at \(since)")
                        let thrown = Self.reach(frame.burst), burning = Self.reach(frame.aura)
                        #expect(max(thrown.lines, thrown.glow) <= FaceEvolution.reach + 1e-9, "\(name) at \(since): \(thrown)")
                        #expect(burning.lines <= 42 && burning.glow <= 32, "\(name) at \(since): \(burning)")
                        #expect((0...1).contains(frame.flash?.alpha ?? 0), "\(name) at \(since)")
                        let cost = Self.cost(frame.aura + frame.burst)
                        #expect(cost.lights <= 140 && cost.strokes <= 1600, "\(name) at \(since): \(cost)")
                    }
                }
                let evolution = FaceEvolution(from: .rest, to: tier, began: 0, move: move)
                for time in [0, move.duration] {
                    let hero = wear.hero(wear.instant(evolution, at: time), x: 12)
                    #expect(
                        abs(hero.a - 1) < 0.05 && abs(hero.d - 1) < 0.05 && abs(hero.b) < 0.02 && abs(hero.c) < 0.02
                            && hypot(hero.tx + (hero.a - 1) * 12, hero.ty + (hero.d - 1) * 12) < 0.6,
                        "\(name) stands as itself at \(time)")
                }
                let called = FaceLift.shouted(over: move, wear: wear)
                #expect(called.filter { $0.time < move.impact }.allSatisfy { $0.alpha == 0 }, "\(name) is not named before it lands")
                #expect(called.contains { $0.alpha == 1 } && called.last?.alpha == 0 && called.allSatisfy { (0.3...3).contains($0.scale) }, "\(name)")
            }
        }
    }

    @Test("dimmed flashes never strobe", arguments: styles)
    func dimmed(_ style: PowerStyle) throws {
        let power = Self.worn(style), wear = power.wear(.send)
        for tier in PowerTier.lit {
            let move = try #require(power.moment(from: .rest, to: tier))
            let evolution = FaceEvolution(from: .rest, to: tier, began: 0, move: move)
            let alphas = stride(from: 0.0, to: move.impact, by: 1.0 / 240).map {
                wear.flash(wear.instant(evolution, at: $0), dark: true, dimmed: true)?.alpha ?? 0
            }
            #expect(zip(alphas, alphas.dropFirst()).allSatisfy { $1 >= $0 - 1e-9 }, "\(style.id.rawValue) \(tier)")
        }
    }

    @Test("any area may wear another style and everything still lands together", arguments: PowerArea.allCases)
    func mixed(_ area: PowerArea) throws {
        for style in Self.styles {
            for other in Self.styles where other != style {
                var setting = PowerSetting(style: style.id)
                setting[.sound].isOn = true
                setting[area].style = other.id
                #expect(setting.isMixed(among: Self.styles))
                let power = Power(setting, among: Self.styles), bank = PowerSoundBank()
                for tier in PowerTier.lit {
                    let move = try #require(power.moment(from: .rest, to: tier)), name = "\(other.id.rawValue)'s \(area) \(tier)"
                    #expect(move.edgeStart >= 0 && (move.edge.map { abs(move.edgeStart + $0.run - move.impact) < 1e-9 } ?? true), "\(name)")
                    #expect(move.touch.contains { !$0.isContinuous && abs($0.start - move.impact) < 0.01 && $0.intensity >= 0.9 }, "\(name)")
                    #expect(move.sound.flatMap(bank.clip)?.impact == move.impact, "\(name)")
                    let shift = try #require(power.shift(from: .rest, to: tier, moved: true))
                    #expect(shift.duration < 1 && shift.run != nil, "\(name)")
                    #expect(shift.touch.contains { !$0.isContinuous && abs($0.start - shift.swellAt) < 0.01 && $0.intensity >= 0.9 }, "\(name)")
                }
            }
        }
    }

    private static func loudness(_ clip: PowerClip, from start: Double, to end: Double) -> Double {
        let first = max(0, Int(start * Double(clip.sampleRate))), last = min(clip.frames, Int(end * Double(clip.sampleRate)))
        guard last > first else { return 0 }
        let sum = (2 * first..<2 * last).reduce(0.0) { $0 + pow(Double(clip.samples[$1]) / 32767, 2) }
        return (sum / Double(2 * (last - first))).squareRoot()
    }
}
