import Foundation
import Testing

@testable import TailscodeCore

@Suite("Quick ask terminal")
struct QuickAskTerminalTests {
    @Test("The drawer is half the list when the list can spare it")
    func halfOfAList() {
        #expect(QuickAskTerminal.height(room: 600) == 300)
        #expect(QuickAskTerminal.height(room: 420) == 210)
    }

    @Test("A short list gives the drawer its minimum when there is room for one")
    func minimumHeight() {
        #expect(QuickAskTerminal.height(room: 300) == QuickAskTerminal.minimumHeight)
    }

    @Test("The list keeps its edge and a list with nothing to give raises nothing")
    func neverTheWholeList() {
        #expect(QuickAskTerminal.height(room: 120) == 118)
        #expect(QuickAskTerminal.height(room: 2) == 0)
        #expect(QuickAskTerminal.height(room: 0) == 0)
        #expect(QuickAskTerminal.height(room: -40) == 0)
    }

    @Test("The drawer has a face to open it and a way to say it closed")
    func words() {
        #expect(!QuickAskTerminal.chip.isEmpty)
        #expect(!QuickAskTerminal.close.isEmpty)
        #expect(!QuickAskTerminal.usage.isEmpty)
    }
}
