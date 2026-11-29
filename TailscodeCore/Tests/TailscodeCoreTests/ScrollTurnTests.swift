import Testing

@testable import TailscodeCore

@Suite("A scroll's turn on a page of scrollers")
struct ScrollTurnTests {
    /// A pause of the wheel long enough to end its turn.
    private let rest = ScrollHandoff.wheelTurnGap + 0.01

    private func list(_ offset: Double, content: Double = 600, viewport: Double = 200)
        -> ScrollHandoff.Metrics
    {
        ScrollHandoff.Metrics(offset: offset, content: content, viewport: viewport)
    }

    /// One notch over an open Megatron's list standing at `offset`: whether the list took it, and
    /// if it did not, whether the Megatron stopped it short of the page.
    private func notchOverList(
        _ turn: inout ScrollTurn, delta: Double, offset: Double, at clock: Double
    ) -> (taken: Bool, stopped: Bool) {
        turn.arrived(at: clock)
        turn.passedInside()
        if turn.claims(delta, in: list(offset)) { return (true, false) }
        return (false, turn.stopsInside())
    }

    @Test("a wheel over a list that can move is the list's, and stops at its end")
    func insideTurnEndsAtTheEdge() {
        var turn = ScrollTurn()
        #expect(notchOverList(&turn, delta: -50, offset: 350, at: 1.0) == (true, false))
        #expect(notchOverList(&turn, delta: -50, offset: 400, at: 1.1) == (true, false))
        #expect(notchOverList(&turn, delta: -50, offset: 400, at: 1.2) == (true, false))
    }

    @Test("a turn that begins at the edge it moves past is the page's, and stays the page's")
    func edgeTurnIsThePages() {
        var turn = ScrollTurn()
        #expect(notchOverList(&turn, delta: -50, offset: 400, at: 1.0) == (false, false))
        #expect(notchOverList(&turn, delta: 50, offset: 400, at: 1.1) == (false, false))
    }

    @Test("the wheel resting ends the turn, and the next one decides again")
    func restEndsTheTurn() {
        var turn = ScrollTurn()
        #expect(notchOverList(&turn, delta: -50, offset: 350, at: 1.0).taken)
        #expect(notchOverList(&turn, delta: -50, offset: 400, at: 1.1).taken)
        let later = 1.1 + rest
        #expect(notchOverList(&turn, delta: -50, offset: 400, at: later) == (false, false))
    }

    @Test("a chat being scrolled is not caught by a list that slides under the pointer")
    func pageTurnIsNotCaught() {
        var turn = ScrollTurn()
        turn.arrived(at: 5.0)
        turn.arrived(at: 5.1)
        #expect(notchOverList(&turn, delta: -50, offset: 100, at: 5.2) == (false, false))
        #expect(turn.standing == .page)
        #expect(notchOverList(&turn, delta: -50, offset: 100, at: 5.3) == (false, false))
        #expect(notchOverList(&turn, delta: -50, offset: 100, at: 5.3 + rest).taken)
    }

    @Test("something inside that takes an event without asking still makes the turn the Megatron's")
    func aNativeScrollerInside() {
        var turn = ScrollTurn()
        turn.arrived(at: 2.0)
        turn.passedInside()
        turn.arrived(at: 2.1)
        turn.passedInside()
        #expect(turn.standing == .inside)
        let stopped = turn.stopsInside()
        #expect(stopped)
    }

    @Test("an event nothing inside can use, at the start of a turn, goes on to the page")
    func nothingToScrollInside() {
        var turn = ScrollTurn()
        turn.arrived(at: 2.0)
        turn.passedInside()
        let taken = turn.claims(-50, in: list(0, content: 150))
        let stopped = turn.stopsInside()
        #expect(!taken)
        #expect(!stopped)
        turn.arrived(at: 2.1)
        turn.passedInside()
        #expect(turn.standing == .page)
        let takenNext = turn.claims(-50, in: list(100))
        #expect(!takenNext)
    }

    @Test("a pointer that leaves the Megatron takes the rest of the turn to the page")
    func leavingTakesTheTurn() {
        var turn = ScrollTurn()
        #expect(notchOverList(&turn, delta: -50, offset: 100, at: 1.0).taken)
        turn.arrived(at: 1.1)
        #expect(notchOverList(&turn, delta: -50, offset: 150, at: 1.2) == (false, false))
    }

    @Test("a gesture of the fingers is one turn however long it lasts, and its lift keeps the owner for the glide")
    func phasedGesture() {
        var turn = ScrollTurn()
        turn.began(at: 10)
        turn.arrived(at: 10.0)
        turn.passedInside()
        let first = turn.claims(-4, in: list(396))
        #expect(first)
        turn.arrived(at: 11.5)
        turn.passedInside()
        let atTheEnd = turn.claims(-4, in: list(400))
        #expect(atTheEnd)
        turn.ended(at: 11.6)
        let glide = notchOverList(&turn, delta: -50, offset: 400, at: 11.7)
        #expect(glide.taken)
        turn.began(at: 12)
        turn.arrived(at: 12)
        turn.passedInside()
        let next = turn.claims(-4, in: list(400))
        let nextStopped = turn.stopsInside()
        #expect(!next)
        #expect(!nextStopped)
    }

    @Test("a reset forgets the turn")
    func reset() {
        var turn = ScrollTurn()
        #expect(notchOverList(&turn, delta: -50, offset: 350, at: 1.0).taken)
        turn.reset()
        #expect(notchOverList(&turn, delta: -50, offset: 400, at: 1.05) == (false, false))
    }
}
