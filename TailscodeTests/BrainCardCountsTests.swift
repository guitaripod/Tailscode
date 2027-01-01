import XCTest

@testable import Tailscode

@MainActor
final class BrainCardCountsTests: XCTestCase {
    private static let counts = "3 steps, 2 helpers, 12 tools"

    private func card() -> BrainCardView {
        let card = BrainCardView(frame: CGRect(x: 0, y: 0, width: 320, height: 120))
        card.liveCountSource = Self.counts
        return card
    }

    func testCountsWithoutRoomAreMeasuredAgainWithoutTrouble() {
        let card = card()
        card.fittedCounts(toWidth: 4)
        XCTAssertEqual(card.liveCounts.attributedText?.string ?? "", "")
        card.fittedCounts(toWidth: 4)
        XCTAssertEqual(card.liveCounts.attributedText?.string ?? "", "")
    }

    func testAWiderCardGetsItsCountsBackWhole() {
        let card = card()
        card.fittedCounts(toWidth: 90)
        XCTAssertLessThan(card.liveCounts.attributedText?.string.count ?? 0, Self.counts.count)
        XCTAssertEqual(card.wholeCounts?.string, Self.counts)
        card.fittedCounts(toWidth: 2_000)
        XCTAssertEqual(card.liveCounts.attributedText?.string, Self.counts)
    }
}
