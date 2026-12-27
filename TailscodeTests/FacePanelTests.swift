import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The panel that hangs from a chat's face: that every pane has a place of its own in whatever window it opens in,
/// what the turn offers, and what a finger on the ladder takes.
@MainActor
struct FacePanelTests {
    private static let heights = FacePanelLayout.Heights(turn: [60], mind: 166, quick: 46, places: 124)

    private func layout(_ window: CGSize, face: CGRect, heights: FacePanelLayout.Heights = heights) -> FacePanelLayout {
        let area = CGRect(origin: .zero, size: window)
        return FacePanelLayout(
            heights: heights, face: face, in: area, isShort: FacePanelLayout.isShort(heights, face: face, in: area))
    }

    @Test(arguments: [
        CGSize(width: 320, height: 568), CGSize(width: 375, height: 812), CGSize(width: 420, height: 912),
        CGSize(width: 874, height: 402), CGSize(width: 744, height: 1133), CGSize(width: 1376, height: 1032),
    ])
    func everyPaneStandsApartInTheWindow(_ window: CGSize) {
        let face = CGRect(x: window.width / 2 - 32, y: 50, width: 64, height: 64)
        let layout = layout(window, face: face)
        let panes = layout.turn + [layout.mind, layout.quick, layout.places]
        for (index, pane) in panes.enumerated() {
            #expect(CGRect(origin: .zero, size: layout.content).contains(pane))
            for other in panes.dropFirst(index + 1) { #expect(!pane.insetBy(dx: -4, dy: -4).intersects(other)) }
        }
        #expect(layout.frame.minX >= FacePanelLayout.margin && layout.frame.maxX <= window.width - FacePanelLayout.margin)
        #expect(layout.frame.maxY <= window.height)
        #expect(!layout.scrolls || window.height < 600)
    }

    @Test func aWindowTooShortForOneColumnHasTwo() {
        let layout = layout(CGSize(width: 874, height: 402), face: CGRect(x: 405, y: 4, width: 64, height: 54))
        #expect(layout.quick.minX > layout.mind.maxX)
        #expect(!layout.scrolls)
    }

    @Test func aFaceAtTheEdgeKeepsThePanelInTheWindow() {
        let layout = layout(CGSize(width: 1100, height: 800), face: CGRect(x: 20, y: 30, width: 40, height: 40))
        #expect(layout.frame.minX == FacePanelLayout.margin)
    }

    @Test func theTurnOffersOneThingWhileItRuns() {
        let running = FacePanelReading.turn(isBusy: true, canStop: true, hasWork: false, nudges: ["resume"], canRegenerate: true)
        #expect(running == [[.stop]])
        let quiet = FacePanelReading.turn(isBusy: false, canStop: true, hasWork: true, nudges: ["resume", "status"], canRegenerate: true)
        #expect(quiet == [[.stopWork], [.nudge("resume"), .nudge("status"), .regenerate]])
        #expect(FacePanelReading.turn(isBusy: false, canStop: false, hasWork: false, nudges: [], canRegenerate: false).isEmpty)
    }

    @Test func aRowIsSharedWithoutAGapLost() {
        let row = CGRect(x: 10, y: 0, width: 372, height: 60)
        for (count, circle) in [(1, false), (2, false), (3, true), (2, true)] {
            let slots = FaceTurnKey.slots(count, in: row, circleLast: circle)
            #expect(slots.count == count)
            #expect(slots.first?.minX == row.minX && abs((slots.last?.maxX ?? 0) - row.maxX) < 0.5)
            #expect(zip(slots, slots.dropFirst()).allSatisfy { abs($1.minX - $0.maxX - FacePanelLayout.gap) < 0.5 })
            if circle { #expect(slots.last?.width == row.height) }
        }
    }

    @Test func theLadderTakesTheLevelTheFingerLeftFrom() {
        let ladder = FaceLadder(frame: CGRect(x: 0, y: 0, width: 350, height: 58))
        var taken: [String?] = []
        ladder.onSet = { taken.append($0) }
        ladder.show(options: ["low", "medium", "high", "xhigh", "max", "ultracode"], model: nil, effort: "high")
        ladder.slide(to: 60)
        ladder.slide(to: 230)
        #expect(taken.isEmpty)
        ladder.settle()
        #expect(taken == ["xhigh"])
        ladder.slide(to: 5)
        ladder.letGo()
        #expect(taken == ["xhigh"])
        ladder.slide(to: 5)
        ladder.settle()
        #expect(taken == ["xhigh", nil])
    }

    @Test func aMenuSaysWhatWasChosenAndNothingElse() {
        var said: [String] = []
        let action = UIAction(title: "a") { _ in said.append("did") }
        let menu = UIMenu(title: "m", options: .displayInline, children: [action]).telling { said.append("told") }
        let inner = (menu as? UIMenu)?.children.first as? UIAction
        #expect(said.isEmpty)
        inner?.performWithSender(nil, target: nil)
        #expect(said == ["told", "did"])
    }
}
