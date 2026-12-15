import Testing
@testable import TailscodeCore

@Suite struct TerminalRevealMotionTests {
    @Test func aDragFillsItsTravelAndStopsAtTheEnds() {
        let motion = TerminalRevealMotion(width: 400)
        #expect(motion.travel == 288)
        #expect(motion.progress(translation: 0) == 0)
        #expect(motion.progress(translation: -10) == 0)
        #expect(motion.progress(translation: 144) == 0.5)
        #expect(motion.progress(translation: 288) == 1)
        #expect(motion.progress(translation: 400) == 1)
    }

    @Test func narrowAndWideWindowsKeepTheTravelReasonable() {
        #expect(TerminalRevealMotion(width: 200).travel == 200)
        #expect(TerminalRevealMotion(width: 900).travel == 360)
    }

    @Test func aSlowReleaseSettlesByWhereItStood() {
        let motion = TerminalRevealMotion(width: 400)
        #expect(!motion.opens(progress: 0.2, velocity: 0))
        #expect(motion.opens(progress: 0.35, velocity: 0))
    }

    @Test func aFlickWinsOverThePlace() {
        let motion = TerminalRevealMotion(width: 400)
        #expect(motion.opens(progress: 0.05, velocity: TerminalRevealMotion.flick))
        #expect(!motion.opens(progress: 0.95, velocity: -TerminalRevealMotion.flick))
        #expect(motion.opens(progress: 0.24, velocity: 200))
        #expect(!motion.opens(progress: 0.31, velocity: -200))
    }
}
