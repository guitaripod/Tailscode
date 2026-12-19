import Testing

@testable import TailscodeCore

@Suite("Ask curtain")
struct AskCurtainTests {
    private let ask = "question:q1"

    @Test func anAskWhileNothingIsWrittenComesABeatLater() {
        var curtain = AskCurtain()
        let pass = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 10)
        #expect(pass.held == [ask])
        #expect(pass.wakeAt == 10 + AskCurtain.beat)
        let lifted = curtain.pass(
            asks: [ask], shown: [], opened: true, writing: false, at: 10 + AskCurtain.beat)
        #expect(lifted.held.isEmpty)
    }

    @Test func aChatBeingOpenedOpensOnItsAsk() {
        var curtain = AskCurtain()
        let pass = curtain.pass(asks: [ask], shown: [], opened: false, writing: true, at: 10)
        #expect(pass.held.isEmpty)
    }

    @Test func anAskWaitsForTheWordsThenABeat() {
        var curtain = AskCurtain()
        let writing = curtain.pass(asks: [ask], shown: [], opened: true, writing: true, at: 10)
        #expect(writing.held == [ask])
        #expect(writing.wakeAt == 10 + AskCurtain.patience)
        #expect(curtain.isWaitingOnWords)
        let written = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 11)
        #expect(written.held == [ask])
        #expect(written.wakeAt == 11 + AskCurtain.beat)
        #expect(!curtain.isWaitingOnWords)
        let early = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 11.1)
        #expect(early.held == [ask])
        #expect(early.wakeAt == 11 + AskCurtain.beat)
        let lifted = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 11.3)
        #expect(lifted.held.isEmpty)
        #expect(!curtain.isHolding)
    }

    @Test func moreWordsAfterAPauseStartTheBeatAgain() {
        var curtain = AskCurtain()
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: true, at: 10)
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 11)
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: true, at: 11.1)
        let again = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 12)
        #expect(again.held == [ask])
        #expect(again.wakeAt == 12 + AskCurtain.beat)
    }

    @Test func nothingIsHeldPastPatience() {
        var curtain = AskCurtain()
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: true, at: 10)
        let late = curtain.pass(
            asks: [ask], shown: [], opened: true, writing: true, at: 10 + AskCurtain.patience)
        #expect(late.held.isEmpty)
    }

    @Test func aLiftedAskIsNeverHeldAgain() {
        var curtain = AskCurtain()
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: true, at: 10)
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 11)
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: false, at: 12)
        let writingAgain = curtain.pass(asks: [ask], shown: [], opened: true, writing: true, at: 13)
        #expect(writingAgain.held.isEmpty)
    }

    @Test func anAskOnThePageStaysThere() {
        var curtain = AskCurtain()
        let pass = curtain.pass(asks: [ask], shown: [ask], opened: true, writing: true, at: 10)
        #expect(pass.held.isEmpty)
    }

    @Test func anAnsweredAskLetsGo() {
        var curtain = AskCurtain()
        _ = curtain.pass(asks: [ask], shown: [], opened: true, writing: true, at: 10)
        let gone = curtain.pass(asks: [], shown: [], opened: true, writing: true, at: 10.5)
        #expect(gone.held.isEmpty)
        #expect(gone.wakeAt == nil)
    }

    @Test func theBloomIsOverInAGlance() {
        typealias Bloom = AskCurtain.Bloom
        #expect(Bloom.response < AskCurtain.fall)
        #expect(Bloom.total <= 0.7)
        #expect(Bloom.rowDelay(0) == Bloom.rowLead)
        #expect(Bloom.rowDelay(1) > Bloom.rowDelay(0))
        #expect(Bloom.rowDelay(500) == Bloom.rowLead + Bloom.staggerCap)
        #expect(Bloom.rowDelay(500) + Bloom.rowResponse <= Bloom.total)
        #expect(Bloom.popScale < Bloom.seed && Bloom.seed < 1)
    }

    @Test func idsReadTheSameOnEveryClient() {
        #expect(AskCurtain.ids(permissions: ["p"], questions: ["q"]) == ["permission:p", "question:q"])
        #expect(AskCurtain.isAsk("permission:p"))
        #expect(AskCurtain.isAsk("question:q"))
        #expect(!AskCurtain.isAsk("thinking"))
    }
}
