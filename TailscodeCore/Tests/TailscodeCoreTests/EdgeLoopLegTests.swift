import Foundation
import Testing

@testable import TailscodeCore

@Suite("The legs of an edge")
struct EdgeLoopLegTests {
    private static let loops = [
        EdgeLoop(width: 1600, height: 1000, radius: 12), EdgeLoop(width: 900, height: 64, radius: 0),
        EdgeLoop(width: 300, height: 300, radius: 150),
    ]

    private func length(_ leg: EdgeLoop.Leg) -> Double {
        hypot(leg.to.x - leg.from.x, leg.to.y - leg.from.y)
    }

    @Test func theWholeEdgeIsEverySideAndCorner() {
        for loop in Self.loops {
            let legs = loop.legs(from: 0, to: 1, clockwise: true)
            #expect(legs.filter(\.turns).map(\.place) == [0, 1, 2, 3])
            let straight = legs.filter { !$0.turns }.reduce(0) { $0 + length($1) }
            #expect(abs(straight - 2 * (loop.width + loop.height - 4 * loop.radius)) < 1e-6)
        }
    }

    @Test func legsLieOnTheWalkAndAddUpToTheStretch() {
        for loop in Self.loops where loop.radius < 100 {
            for step in 0..<400 {
                let from = Double(step) * 0.0071 - 0.9, span = 0.02 + Double(step % 40) * 0.02
                for clockwise in [true, false] {
                    let legs = loop.legs(from: from, to: from + span, clockwise: clockwise)
                    let straight = legs.filter { !$0.turns }.reduce(0) { $0 + length($1) }
                    let arcs = 4 * .pi * loop.radius / 2
                    #expect(straight <= span * loop.perimeter + 1e-6)
                    #expect(straight >= span * loop.perimeter - arcs - 1e-6)
                    let walked = loop.points(from: from, to: from + span, clockwise: clockwise, step: 1)
                    for leg in legs where !leg.turns {
                        let middle = ((leg.from.x + leg.to.x) / 2, (leg.from.y + leg.to.y) / 2)
                        let near = walked.map { hypot($0.x - middle.0, $0.y - middle.1) }.min() ?? .infinity
                        #expect(near < 1)
                    }
                }
            }
        }
    }

    @Test func aStretchThatIsNoneHasNoLegs() {
        let loop = Self.loops[0]
        #expect(loop.legs(from: 0.4, to: 0.4, clockwise: true).isEmpty)
        #expect(loop.legs(from: 0.4, to: 0.1, clockwise: false).isEmpty)
        #expect(loop.legs(from: 0, to: .nan, clockwise: true).isEmpty)
        #expect(EdgeLoop(width: 0, height: 0, radius: 0).legs(from: 0, to: 1, clockwise: true).isEmpty)
    }
}
