import Testing

@testable import TailscodeCore

@Suite("A scroll does not move the hover")
struct NeuralScrollHoverTests {
    @Test("a hover is believed while nothing has scrolled")
    func idle() {
        var gate = NeuralScrollHover()
        #expect(!gate.holds(.list, at: 10))
        #expect(!gate.isMoving(at: 10))
        #expect(gate.release(at: 10) == nil)
        #expect(!gate.isKeeping)
    }

    @Test("a row that slides under the pointer waits for the scroll to rest")
    func keepsBack() {
        var gate = NeuralScrollHover()
        gate.scrolled(.list, at: 10)
        #expect(gate.holds(.list, at: 10.05))
        gate.keep("a", on: .list)
        gate.scrolled(.list, at: 10.1)
        gate.keep("b", on: .list)
        #expect(gate.isKeeping)
        #expect(gate.release(at: 10.2) == nil)
        let handed = gate.release(at: 10.1 + NeuralScrollHover.rest)
        #expect(handed?.id == "b")
        #expect(handed?.surface == .list)
        #expect(!gate.isKeeping)
        #expect(gate.release(at: 11) == nil)
    }

    @Test("the pointer over no step is kept back too, and handed over as that")
    func keepsNothing() {
        var gate = NeuralScrollHover()
        gate.scrolled(.account, at: 4)
        gate.keep("a", on: .account)
        gate.keep(nil, on: .account)
        let handed = gate.release(at: 5)
        #expect(handed != nil)
        #expect(handed?.id == nil)
    }

    @Test("a hover after the rest is believed at once")
    func restEnds() {
        var gate = NeuralScrollHover()
        gate.scrolled(.list, at: 2)
        #expect(gate.holds(.list, at: 2 + NeuralScrollHover.rest - 0.01))
        #expect(!gate.holds(.list, at: 2 + NeuralScrollHover.rest))
    }

    @Test("the account easing to a step leaves a pointer on the head believed")
    func surfacesMoveApart() {
        var gate = NeuralScrollHover()
        gate.scrolled(.account, at: 7)
        #expect(gate.holds(.account, at: 7.05))
        #expect(!gate.holds(.stage, at: 7.05))
        #expect(!gate.holds(.list, at: 7.05))
        #expect(gate.isMoving(at: 7.05))
    }

    @Test("the page moves every surface")
    func pageMovesAll() {
        var gate = NeuralScrollHover()
        gate.scrolled(nil, at: 3)
        for surface in NeuralScrollHover.Surface.allCases { #expect(gate.holds(surface, at: 3.1)) }
        #expect(!gate.isMoving(at: 3 + NeuralScrollHover.rest))
    }

    @Test("a hover kept from one surface waits for that surface, not for another")
    func releaseFollowsItsSurface() {
        var gate = NeuralScrollHover()
        gate.scrolled(.list, at: 1)
        gate.keep("row", on: .list)
        gate.scrolled(.account, at: 1.15)
        #expect(gate.release(at: 1.2)?.id == "row")
    }

    @Test("a clock that ran backwards holds nothing")
    func backwards() {
        var gate = NeuralScrollHover()
        gate.scrolled(.list, at: 9)
        #expect(!gate.holds(.list, at: 8))
    }
}
