import CoreGraphics
import Foundation
import QuartzCore
import TailscodeCore
import Testing

@testable import TailscodeMetal

@Suite @MainActor struct MeterStageTests {
    /// A list resizing a meter several times before anything is committed: each synchronous frame
    /// holds a drawable until the commit, so a fourth would wait a whole second for one.
    @Test
    func resizingAMeterAgainAndAgainInOneTransactionNeverWaitsForADrawable() throws {
        try #require(MeterSurface.isAvailable)
        let surface = MeterSurface(shape: .bar)
        let spectrum = UsageSpectrum(canvas: "#1c1c1e")
        let style = UsageBarStyle(fill: 0.5, tone: .quiet)
        surface.look = MeterLook(
            spectrum: spectrum, style: style,
            track: PresenceRGB(red: 0.33, green: 0.33, blue: 0.35), trackAlpha: 0.6,
            ground: PresenceRGB(hex: "#1c1c1e")!, tickInk: PresenceRGB(red: 1, green: 1, blue: 1))
        surface.show(MeterReading(fill: 0.5, state: style.state), id: "resized-in-one-transaction")

        let before = MeterStage.shared.stats.draws
        CATransaction.begin()
        for step in 0..<8 {
            let width = CGFloat(200 + step * 10)
            surface.place(
                frame: CGRect(x: 0, y: 0, width: width, height: 26),
                body: CGRect(x: 10, y: 10, width: width - 20, height: 6), scale: 3)
        }
        let presented = MeterStage.shared.stats.draws - before
        CATransaction.commit()

        #expect(presented == 1)
        #expect(surface.dirty)
    }
}
