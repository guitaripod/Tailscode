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

    @Test func aSlowReleaseLandsByWhereItStoodAndWhatItCarried() {
        let motion = DepthSlideMotion(width: 400)
        #expect(!motion.lands(progress: 0.3, velocity: 0))
        #expect(motion.lands(progress: 0.45, velocity: 0))
        #expect(motion.lands(progress: 0.3, velocity: 300))
        #expect(!motion.lands(progress: 0.5, velocity: -300))
    }

    @Test func aFlickWinsOverThePlace() {
        let motion = DepthSlideMotion(width: 400)
        #expect(motion.lands(progress: 0.02, velocity: DepthSlideMotion.flick))
        #expect(!motion.lands(progress: 0.98, velocity: -DepthSlideMotion.flick))
    }

    @Test func theSpringStartsAtTheFingersSpeedAndNeverBackwards() {
        let motion = DepthSlideMotion(width: 400)
        #expect(motion.springStart(from: 0.5, to: 1, velocity: 800) == 4)
        #expect(motion.springStart(from: 0.5, to: 0, velocity: -800) == 4)
        #expect(motion.springStart(from: 0.5, to: 1, velocity: -800) == 0)
        #expect(motion.springStart(from: 0.99, to: 1, velocity: 50_000) == DepthSlideMotion.fastestStart)
        #expect(motion.springStart(from: 1, to: 1, velocity: 800) == 0)
    }

    @Test func theLandingIsFeltWhenThePageArrives() {
        let motion = DepthSlideMotion(width: 400)
        #expect(motion.arrival(from: 0.5, to: 1, velocity: 2000) == 0.1)
        #expect(motion.arrival(from: 0.5, to: 1, velocity: 0) == 0.2)
        #expect(motion.arrival(from: 0.5, to: 1, velocity: -2000) == 0.2)
        #expect(motion.arrival(from: 0.999, to: 1, velocity: 2000) == 0.02)
    }

    @Test func aThrowLandsHarderThanASetDown() {
        #expect(DepthSlideMotion.landing(velocity: 0) == DepthSlideMotion.landBase)
        #expect(DepthSlideMotion.landing(velocity: 1200) > DepthSlideMotion.landBase)
        #expect(DepthSlideMotion.landing(velocity: -99_999) == 1)
    }
}
