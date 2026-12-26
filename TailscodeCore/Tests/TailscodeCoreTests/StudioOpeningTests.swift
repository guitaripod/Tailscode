import Testing

@testable import TailscodeCore

/// Where a picture stands on a phone's and a tablet's screen, with a keyboard up and without one.
struct StudioOpeningTests {
    private let phone = StudioOpening(
        clear: ColosseumRect(x: 0, y: 116, width: 402, height: 430),
        reach: ColosseumRect(x: 0, y: 0, width: 402, height: 720), hidden: 0.22)
    private let writing = StudioOpening(
        clear: ColosseumRect(x: 0, y: 116, width: 402, height: 270),
        reach: ColosseumRect(x: 0, y: 0, width: 402, height: 400), hidden: 0.45)
    private let tablet = StudioOpening(
        clear: ColosseumRect(x: 0, y: 74, width: 930, height: 560),
        reach: ColosseumRect(x: 0, y: 0, width: 930, height: 690), hidden: 0.22)
    private let sideways = StudioOpening(
        clear: ColosseumRect(x: 60, y: 44, width: 430, height: 300),
        reach: ColosseumRect(x: 0, y: 0, width: 500, height: 402), isTall: true)

    @Test func aPhoneShowsEveryUsualShapeFromEdgeToEdge() {
        for ratio in [9.0 / 16, 0.75, 1, 1.25, 4.0 / 3, 1.5, 16.0 / 9] {
            let place = phone.picture(ratio: ratio, over: 50)
            #expect(!place.isCard && place.rect.x == 0 && place.rect.width == 402)
            #expect(abs(place.rect.height - 402 * ratio) < 0.001)
            #expect(place.rect.y >= 0)
        }
    }

    @Test func aLowPictureStandsInTheMiddleOfWhatIsFreeAndATallOneStartsAtTheTop() {
        let wide = phone.picture(ratio: 0.5, over: 50).rect
        #expect(abs(wide.midY - phone.calm(over: 50).midY) < 0.001)
        #expect(phone.picture(ratio: 1.8, over: 50).rect.y == 0)
    }

    /// The keyboard comes up under a tall picture and moves no part of it.
    @Test func aTallPictureStaysWhereItIsWhileSomebodyWrites() {
        let before = phone.picture(ratio: 1.79, over: 50).rect
        let after = writing.picture(ratio: 1.79, over: 0).rect
        #expect(before.width == after.width && abs(before.y - after.y) < 1)
    }

    @Test func aPictureTooTallForAWideScreenStandsWholeAsACard() {
        let place = tablet.picture(ratio: 1, over: 40)
        #expect(place.isCard)
        #expect(place.rect.y >= tablet.clear.y && place.rect.maxY <= tablet.clear.maxY - 40 + 0.001)
        #expect(abs(place.rect.height - place.rect.width) < 0.001)
    }

    @Test func aScreenLyingDownGivesAPictureAllItsHeight() {
        let place = sideways.picture(ratio: 1)
        #expect(!place.isCard && place.rect.y == 0 && place.rect.height == 402)
        #expect(place.rect.midX == 250)
    }

    @Test func aFrameLeavesRoomForItsLightAndNeverLeavesTheClearPart() {
        for opening in [phone, writing, tablet, sideways] {
            for ratio in [0.4, 0.75, 1, 1.5, 2.4] {
                let frame = opening.frame(ratio: ratio, over: 40)
                #expect(frame.x >= opening.clear.x + StudioOpening.rim - 0.001)
                #expect(frame.maxX <= opening.clear.maxX - StudioOpening.rim + 0.001)
                #expect(frame.y >= opening.clear.y && frame.maxY <= opening.clear.maxY - 40 + 0.001)
                #expect(abs(frame.height - frame.width * ratio) < 0.001)
            }
        }
    }

    @Test func noRoomIsNoPictureAndNoTrouble() {
        let none = StudioOpening()
        #expect(none.picture(ratio: 1).rect.width == 0)
        #expect(none.picture(ratio: 0).rect.height == 0)
        #expect(none.frame(ratio: 1, over: 400).isEmpty)
    }
}
