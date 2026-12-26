import Foundation
import Testing

@testable import TailscodeCore

@Suite struct PortalTests {
    private let frame = ColosseumRect(x: 20, y: 100, width: 380, height: 570)
    private let room = ColosseumRect(x: 0, y: 100, width: 420, height: 500)

    private func reading(
        _ phase: PortalReading.Phase, seed: UInt64 = 7, progress: Double = 0, step: Int = 0, isStill: Bool = false
    ) -> PortalReading {
        PortalReading(
            phase: phase, seed: seed, progress: progress, step: step, frame: frame, corner: 28, room: room,
            well: ColosseumPoint(x: 210, y: 800), width: 420, height: 912, isStill: isStill)
    }

    /// Runs the portal from `start` for `seconds` at `rate` frames a second and says every frame.
    private func run(_ director: inout PortalDirector, from start: Double, for seconds: Double, rate: Double = 120) -> [PortalFrame] {
        (0...Int((seconds * rate).rounded())).map { director.frame(at: start + Double($0) / rate) }
    }

    @Test func aRenderKeepsItsCharacterAndNoTwoInARowLookAlike() {
        for seed in UInt64(0)..<400 {
            let first = PortalTemper(seed: seed)
            #expect(first == PortalTemper(seed: seed))
            let next = PortalTemper(seed: seed &* 31 &+ 5, after: first)
            #expect(next.edge != first.edge && next.depth != first.depth && next.birth != first.birth)
            #expect((2...7).contains(next.arms) && abs(next.hue) <= 0.12 && abs(next.spin) == 1)
        }
        let seen = (UInt64(0)..<400).map { PortalTemper(seed: $0) }
        #expect(Set(seen.map(\.edge)).count == PortalTemper.Edge.allCases.count)
        #expect(Set(seen.map(\.depth)).count == PortalTemper.Depth.allCases.count)
        #expect(Set(seen.map(\.birth)).count == PortalTemper.Birth.allCases.count)
    }

    @Test func itBreathesRoundWhileItWaitsAndTakesTheShapeOfWhatIsAskedFor() {
        var portal = PortalDirector(seed: 1)
        portal.read(reading(.calling), at: 0)
        let waiting = run(&portal, from: 0, for: 6)
        let widths = waiting.dropFirst(240).map(\.box.width)
        #expect(widths.max()! - widths.min()! > 8)
        #expect(waiting.allSatisfy { abs($0.box.width - $0.box.height) < 0.001 && abs($0.corner - $0.box.width / 2) < 0.001 })
        portal.read(reading(.framed), at: 6)
        let framed = run(&portal, from: 6, for: 3).last!
        #expect(abs(framed.box.width - 380) < 10 && abs(framed.box.height - 570) < 14)
        #expect(framed.corner < 30)
    }

    @Test func settingOutDrawsABreathInAndThenSpringsOpenInANewCharacter() {
        var portal = PortalDirector(seed: 1)
        portal.read(reading(.framed), at: 0)
        _ = run(&portal, from: 0, for: 2)
        let before = portal.temper
        portal.read(reading(.summoning, seed: 99), at: 2)
        let drawn = run(&portal, from: 2, for: PortalSummons.burst - 0.02)
        #expect(drawn.last!.box.width < drawn.first!.box.width * 0.75)
        #expect(portal.temper == before)
        let sprung = run(&portal, from: 2 + PortalSummons.burst, for: 1.2)
        #expect(portal.temper != before)
        #expect(sprung.first!.flash > 0.6 && !sprung.first!.ripples.isEmpty)
        let resting = sprung.last!.box.width
        #expect(sprung.map(\.box.width).max()! > resting * 1.04)
    }

    @Test func everyStepIsOneBeatAndAStepReadTwiceIsNot() {
        var portal = PortalDirector(seed: 1)
        portal.read(reading(.painting, progress: 0.1, step: 1), at: 0)
        _ = run(&portal, from: 0, for: 3)
        portal.read(reading(.painting, progress: 0.2, step: 2), at: 3)
        #expect(portal.frame(at: 3.001).pulse > 0.7)
        _ = run(&portal, from: 3, for: 2)
        portal.read(reading(.painting, progress: 0.2, step: 2), at: 5)
        #expect(portal.frame(at: 5.001).pulse < 0.05)
    }

    @Test func aPictureBreaksThroughOnceAndEndsExactlyWhereTheClientDrawsIt() {
        for rate in [30.0, 60, 120] {
            var portal = PortalDirector(seed: 1)
            var inset = reading(.painting, progress: 0.9, step: 9)
            inset.frame = ColosseumRect(x: 40, y: 140, width: 340, height: 510)
            portal.read(inset, at: 0)
            _ = run(&portal, from: 0, for: 2, rate: rate)
            portal.land(at: 2)
            portal.read(reading(.holding, progress: 1), at: 2)
            let show = run(&portal, from: 2, for: PortalLanding.done, rate: rate)
            #expect(show.first!.reveal == 0 && show.last!.reveal == 1)
            #expect(zip(show, show.dropFirst()).allSatisfy { $0.reveal <= $1.reveal })
            #expect(show.map(\.flash).max()! > 0.95)
            #expect(show.map(\.ripples.count).max()! == 1)
            let last = show.last!.box
            #expect(abs(last.x - frame.x) < 0.5 && abs(last.width - frame.width) < 1 && abs(last.height - frame.height) < 1)
        }
    }

    @Test func somebodyWhoWillNotWaitGetsThePictureAtOnce() {
        var portal = PortalDirector(seed: 1)
        portal.read(reading(.painting, progress: 0.9, step: 9), at: 0)
        _ = run(&portal, from: 0, for: 1)
        portal.land(at: 1)
        portal.read(reading(.holding), at: 1)
        _ = portal.frame(at: 1.1)
        portal.hasten()
        #expect(!portal.isLanding(at: 1.1))
        #expect(portal.frame(at: 1.11).reveal == 1)
    }

    @Test func itIsDrawnAtFullPaceWhileSomethingHappensAndNotAtAllOnceNothingDoes() {
        var portal = PortalDirector(seed: 1)
        portal.read(reading(.calling), at: 0)
        #expect(portal.pace(at: 1) == .full)
        #expect(portal.pace(at: 10) == .steady)
        portal.strike(ColosseumPoint(x: 10, y: 10), at: 10)
        #expect(portal.pace(at: 10.1) == .full)
        portal.read(reading(.painting, progress: 0.4, step: 4), at: 20)
        #expect(portal.pace(at: 600) == .full)
        portal.read(reading(.holding), at: 600)
        #expect(portal.pace(at: 700) == .still)
        portal.read(reading(.spent), at: 700)
        #expect(portal.pace(at: 720) == .still)
    }

    @Test func nothingMovesForSomebodyWhoAskedForThat() {
        var portal = PortalDirector(seed: 1)
        for (index, phase) in [PortalReading.Phase.calling, .framed, .summoning, .painting, .holding, .spent].enumerated() {
            let now = Double(index * 3)
            portal.read(reading(phase, progress: 0.5, isStill: true), at: now)
            let first = portal.frame(at: now)
            let second = portal.frame(at: now + 2)
            #expect(first == second && first.pulse == 0 && first.flash == 0 && first.ripples.isEmpty)
            #expect(portal.pace(at: now) == .still)
            #expect(first.reveal == (phase == .holding ? 1 : 0))
        }
    }

    /// Whatever it is told and however late a frame is, nothing it says is ever out of bounds.
    @Test func noOrderOfThingsEverBreaksIt() {
        let phases: [PortalReading.Phase] = [.calling, .framed, .summoning, .painting, .ripening, .holding, .spent, .closed]
        for seed in UInt64(0)..<60 {
            var dice = PortalDice(seed: seed), portal = PortalDirector(seed: seed), now = 0.0
            for _ in 0..<160 {
                now += dice.roll() < 0.05 ? 3 : dice.roll() * 0.05
                switch dice.roll() {
                case ..<0.2:
                    var next = reading(
                        phases[min(Int(dice.roll() * 8), 7)], seed: UInt64(dice.roll() * 4), progress: dice.roll() * 1.4 - 0.2,
                        step: Int(dice.roll() * 30), isStill: dice.roll() < 0.1)
                    next.frame.width *= dice.roll()
                    next.others = Int(dice.roll() * 20) - 2
                    portal.read(next, at: now)
                case ..<0.25: portal.land(at: now)
                case ..<0.3: portal.hasten()
                case ..<0.4: portal.strike(ColosseumPoint(x: dice.roll() * 400, y: dice.roll() * 900), at: now)
                default: break
                }
                let frame = portal.frame(at: now)
                let numbers = [
                    frame.time, frame.box.x, frame.box.y, frame.box.width, frame.box.height, frame.corner, frame.turn, frame.fallen,
                    frame.glow, frame.progress,
                ]
                #expect(numbers.allSatisfy { $0.isFinite })
                #expect(frame.box.width >= 0 && frame.box.height >= 0 && frame.corner >= 0)
                #expect(frame.corner <= min(frame.box.width, frame.box.height) / 2 + 0.001)
                #expect((0...1).contains(frame.reveal) && (0...1).contains(frame.pulse) && (0...1).contains(frame.flash))
                #expect(frame.ripples.count <= 4 && (0...7).contains(frame.beads) && frame.step <= 0.1)
            }
        }
    }

    @Test func whatTheHandFeelsKeepsTimeWithWhatIsSeen() {
        for seed in UInt64(0)..<60 {
            let temper = PortalTemper(seed: seed)
            let summons = PortalTouch.summons(temper), landing = PortalTouch.landing(temper)
            let heaviest = { (beats: [HapticBeat]) in beats.max { $0.intensity < $1.intensity }! }
            #expect(heaviest(summons).start == PortalSummons.burst)
            #expect(heaviest(landing).start == PortalLanding.impact)
            #expect((summons + landing).allSatisfy { (0...1).contains($0.intensity) && (0...1).contains($0.sharpness) && $0.start >= 0 })
            #expect(landing.allSatisfy { $0.start + $0.duration < PortalLanding.done + 0.1 })
            #expect(HapticRecipe.scaled(landing, strength: 0.25).count < landing.count / 2)
            #expect(HapticRecipe.scaled(landing, strength: 0).isEmpty)
        }
        #expect(PortalTouch.step(1)[0].intensity > PortalTouch.step(0)[0].intensity)
    }

    @Test func itsInksAreSeenOnEitherGround() {
        for theme in AppTheme.all {
            for isDark in [true, false] {
                let palette = theme.palette(dark: isDark)
                for seed in UInt64(0)..<20 {
                    let inks = PortalInks(
                        accent: PresenceRGB(hex: palette.accent)!, ground: PresenceRGB(hex: palette.canvas)!, isDark: isDark,
                        ember: PresenceRGB(red: 0.9, green: 0.3, blue: 0.3), temper: PortalTemper(seed: seed))
                    #expect(inks.streams.count == 3)
                    #expect(inks.streams.allSatisfy { $0.distance(to: inks.ground) > 0.2 })
                    #expect(inks.streams[0].distance(to: inks.streams[1]) > 0.05)
                }
            }
        }
    }

    @Test func itTakesTheColoursOfAPictureAndNoneFromOneWithoutAny() {
        let orange = PresenceRGB(red: 0.95, green: 0.5, blue: 0.1), blue = PresenceRGB(red: 0.1, green: 0.3, blue: 0.9)
        let grey = PresenceRGB(red: 0.5, green: 0.5, blue: 0.5)
        let taken = PortalPalette.colors(in: Array(repeating: orange, count: 6) + [blue, blue, grey, grey])
        #expect(taken.count == 2)
        #expect(taken.first.map { $0.distance(to: orange) < 0.02 } == true)
        #expect(taken.last.map { $0.distance(to: blue) < 0.02 } == true)
        #expect(PortalPalette.colors(in: [grey, grey]).isEmpty)
        #expect(PortalPalette.colors(in: []).isEmpty)
    }

    @Test func aRenderHasItsSeedFromItsName() {
        #expect(PortalTemper.seed(of: "one") == PortalTemper.seed(of: "one"))
        #expect(PortalTemper.seed(of: "one") != PortalTemper.seed(of: "two"))
    }
}
