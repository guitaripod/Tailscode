import Testing

@testable import TailscodeCore

@Suite struct DepthSlideMotionTests {
    @Test func thePageFollowsTheFingerAcrossTheWholeWidth() {
        let motion = DepthSlideMotion(width: 400)
        #expect(motion.travel == 400)
        #expect(motion.progress(translation: 0) == 0)
        #expect(motion.progress(translation: -10) == 0)
        #expect(motion.progress(translation: 100) == 0.25)
        #expect(motion.progress(translation: 400) == 1)
        #expect(motion.progress(translation: 520) == 1)
        #expect(DepthSlideMotion(width: 0).travel == 1)
    }

    @Test func aPageCaughtOnItsWayGoesOnFromWhereItWasCaught() {
        let motion = DepthSlideMotion(width: 400)
        #expect(motion.progress(translation: 0, from: 0.75) == 0.75)
        #expect(motion.progress(translation: -200, from: 0.75) == 0.25)
        #expect(motion.progress(translation: 200, from: 0.75) == 1)
    }

    @Test func aSlowReleaseLandsByWhereItStoodAndWhatItCarried() {
        let motion = DepthSlideMotion(width: 400)
        #expect(!motion.lands(progress: 0.3, velocity: 0))
        #expect(motion.lands(progress: 0.45, velocity: 0))
        #expect(motion.lands(progress: 0.3, velocity: 300))
        #expect(!motion.lands(progress: 0.45, velocity: -300))
    }

    @Test func aFlickWinsOverThePlace() {
        let motion = DepthSlideMotion(width: 400)
        #expect(motion.lands(progress: 0.02, velocity: DepthSlideMotion.flick))
        #expect(!motion.lands(progress: 0.98, velocity: -DepthSlideMotion.flick))
    }

    @Test func theSpringStartsAtTheFingersSpeedWhicheverWayItGoes() {
        let motion = DepthSlideMotion(width: 400)
        #expect(motion.springStart(from: 0.5, to: 1, velocity: 800) == 4)
        #expect(motion.springStart(from: 0.5, to: 0, velocity: -800) == 4)
        #expect(motion.springStart(from: 0.5, to: 1, velocity: -200) == -1)
        #expect(motion.springStart(from: 0.99, to: 1, velocity: 50_000) == DepthSlideMotion.fastestStart)
        #expect(motion.springStart(from: 1, to: 1, velocity: 800) == 0)
    }

    @Test(arguments: [0.05, 0.3, 0.6, 0.9, 0.99], [-300.0, 0, 340, 900, 3000, 9000])
    func everyFlightIsOverBeforeAnybodyWaitsForIt(progress: Double, velocity: Double) {
        let motion = DepthSlideMotion(width: 440)
        for (target, spring) in [(1.0, DepthSlideMotion.arriving), (0.0, DepthSlideMotion.leaving)] {
            let flight = motion.flight(
                from: progress, to: target, velocity: target == 1 ? velocity : -velocity, on: spring)
            #expect(flight.arrival <= flight.rest)
            #expect(flight.arrival < 0.3)
            #expect(flight.rest < 0.5)
        }
    }

    @Test func aFlickArrivesSoonerThanAPageLetGoOfStill() {
        let motion = DepthSlideMotion(width: 440)
        let still = motion.flight(from: 0.4, to: 1, velocity: 0, on: DepthSlideMotion.arriving)
        let thrown = motion.flight(from: 0.4, to: 1, velocity: 2500, on: DepthSlideMotion.arriving)
        #expect(thrown.arrival < still.arrival)
        #expect(motion.flight(from: 1, to: 1, velocity: 900, on: DepthSlideMotion.arriving).rest == 0)
    }

    @Test func aPageLeavingIsFeltLighterThanOneSnappingIn() {
        #expect(DepthSlideMotion.uncoverFeel < DepthSlideMotion.coverFeel)
        #expect(DepthSlideMotion.uncoverFeel > 0)
        #expect(HapticRecipe.beats(for: .land).count == 1)
    }
}
