import Testing

@testable import TailscodeCore

@Suite struct ForgeTitleTests {
    @Test func theFirstLineWithoutTheRoomAroundIt() {
        #expect(ForgeTitle.of("\n  a red fox  \nin snow") == "a red fox")
    }

    @Test func aLineThatFitsIsWholeAndALongerOneIsCut() {
        let fits = String(repeating: "a", count: 72)
        #expect(ForgeTitle.of(fits) == fits)
        #expect(ForgeTitle.of(fits + "   ") == fits)
        #expect(ForgeTitle.of(fits + "b") == String(repeating: "a", count: 71) + "…")
    }

    @Test func noWordsIsANewVideo() {
        #expect(ForgeTitle.of("  \n ") == ForgeTitle.of(""))
    }
}
