import Testing

@testable import TailscodeCore

@Suite("Keys held on glass") struct TerminalKeyHoldTests {
    @Test func onePressHoldsForOneKey() {
        var hold = TerminalKeyHold()
        hold.press(.control, at: 1)
        #expect(hold.hold(of: .control) == .next)
        #expect(hold.spend() == .control)
        #expect(hold.spend() == [])
    }

    @Test func aQuickSecondPressKeepsItHeldUntilItIsPressedAgain() {
        var hold = TerminalKeyHold()
        hold.press(.control, at: 1)
        hold.press(.control, at: 1.2)
        #expect(hold.hold(of: .control) == .locked)
        #expect(hold.spend() == .control)
        #expect(hold.spend() == .control)
        hold.press(.control, at: 9)
        #expect(hold.spend() == [])
    }

    @Test func aSlowSecondPressLetsGo() {
        var hold = TerminalKeyHold()
        hold.press(.alt, at: 1)
        hold.press(.alt, at: 2)
        #expect(hold.hold(of: .alt) == .off)
    }

    @Test func bothAreHeldTogether() {
        var hold = TerminalKeyHold()
        hold.press(.alt, at: 1)
        hold.press(.control, at: 1.1)
        #expect(hold.spend() == [.control, .alt])
    }
}
