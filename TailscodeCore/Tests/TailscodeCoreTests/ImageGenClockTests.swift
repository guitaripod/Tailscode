import Foundation
import Testing

@testable import TailscodeCore

@Suite struct ImageGenClockTests {
    private let arch = ImageGenEndpoint(host: "arch")
    private let fox = ImageGenAsk(prompt: "a fox")

    @Test func nothingIsSaidBeforeAnythingIsMeasured() {
        let clock = ImageGenClock()
        #expect(clock.measured(fox, on: arch) == nil && clock.guess(fox, on: arch) == nil)
        #expect(clock.line(fox, on: arch) == nil && clock.line(fox, on: arch, count: 4) == nil)
    }

    @Test func aColdStartDoesNotMoveWhatIsSaid() {
        var clock = ImageGenClock()
        for seconds in [12.0, 95, 11, 13] { clock.learn(fox, on: arch, seconds: seconds) }
        #expect(clock.measured(fox, on: arch) == 12)
        #expect(clock.measured(fox, on: ImageGenEndpoint(host: "studio")) == nil)
    }

    @Test func theSecondOneAfterAColdStartIsAlreadyBelieved() {
        var clock = ImageGenClock()
        for seconds in [95.0, 12] { clock.learn(fox, on: arch, seconds: seconds) }
        #expect(clock.measured(fox, on: arch) == 12)
    }

    @Test func severalTakeAsLongAsSeveral() {
        var clock = ImageGenClock()
        clock.learn(fox, on: arch, seconds: 12)
        #expect(clock.line(fox, on: arch) == "about \(ForgeClock.words(12)) on arch")
        #expect(clock.line(fox, on: arch, count: 4) == "about \(ForgeClock.words(48)) on arch")
    }

    @Test func aSizeNobodyHasPaintedIsGuessedAndNeverSaid() throws {
        var clock = ImageGenClock()
        clock.learn(ImageGenAsk(prompt: "a fox", size: .standard), on: arch, seconds: 10)
        let larger = ImageGenAsk(prompt: "a fox", size: try #require(ImageGenSize.allCases.max { $0.megapixels < $1.megapixels }))
        #expect(clock.measured(larger, on: arch) == nil && clock.line(larger, on: arch) == nil)
        #expect(try #require(clock.guess(larger, on: arch)) > 10)
    }

    @Test func aRunThatSaidNoTimeTeachesNothing() {
        var clock = ImageGenClock()
        clock.learn(fox, on: arch, seconds: 0)
        clock.learn(fox, on: arch, seconds: .infinity)
        #expect(clock.measured(fox, on: arch) == nil)
    }
}
