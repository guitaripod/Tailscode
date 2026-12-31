import CodingAgentKit
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The panel that hangs from a chat's face: that every pane has a place of its own in whatever window it opens in,
/// what the turn offers, and what a finger on the turn's beats picks out.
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

    private func pulse(_ count: Int) throws -> TurnPulse {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let steps = (0..<count).map {
            NeuralStep(
                id: "s\($0)", index: $0, zone: .shell, group: $0, messageID: "m\($0)", at: start.addingTimeInterval(Double($0)),
                title: "Bash")
        }
        let turn = NeuralTurn(id: "t", steps: steps, answerPartIDs: ["a"], startedAt: start, endedAt: start.addingTimeInterval(99))
        return try #require(TurnPulse.read(turn, line: NeuralReading.line(for: turn)))
    }

    @Test func aFingerOnThePulsePicksTheStepUnderItAndItStaysPicked() throws {
        let view = FacePulse(frame: CGRect(x: 0, y: 0, width: 320, height: FacePulse.height))
        var picked: [String?] = []
        view.onPick = { picked.append($0?.id) }
        view.show(try pulse(40), face: .unknown)
        #expect(picked == [nil])
        view.slide(to: -20)
        view.slide(to: 161)
        view.slide(to: 900)
        #expect(picked == [nil, "s0", "s20", "s39"])
        view.show(try pulse(38), face: .unknown)
        #expect(view.picked == nil)
    }

    @Test func aShortTurnBeginsAtTheEdgeAndIsStillFound() throws {
        let view = FacePulse(frame: CGRect(x: 0, y: 0, width: 320, height: FacePulse.height))
        view.show(try pulse(3), face: .unknown)
        view.slide(to: 70)
        #expect(view.picked?.id == "s1")
        view.slide(to: 300)
        #expect(view.picked?.id == "s2")
    }

    @Test func aPlanNearItsWallIsNotDrawnAsRoomToSpare() {
        func plan(_ share: Double) -> FacePanelReading.Gauge {
            .plan(UsageQuota.Gauge(key: "k", label: "5-hour", fraction: share, resetsAt: nil, trustedReset: false))
        }
        #expect(plan(0.4).arcs.first?.tone == .plan)
        #expect(plan(0.9).arcs.first?.tone == .close)
        #expect(plan(1.02).arcs == [.init(share: 1, tone: .full)])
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

    @Test func onePanelStandsReadyAndIsShownAgain() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        window.isHidden = false
        let face = HeaderFaceButton(face: AgentFaceView(size: .bar(44)))
        window.addSubview(face)
        window.layoutIfNeeded()
        let panel = ChatSpares.facePanel(for: face)
        var reading = FacePanelReading()
        reading.turn = [[.stop]]
        reading.mind.pulse = try pulse(40)
        panel.hang(in: window)
        panel.belong(to: face, reading: reading, verbs: .nothing)
        panel.layoutIfNeeded()
        #expect(panel.isAway && panel.superview === panel.owner?.view && panel.owner?.view?.superview === window)
        #expect(panel.mind.pulse.subviews.isEmpty)
        let rests = panel.allPanes.map { $0.rest }

        panel.pour()
        #expect(!panel.isAway && panel.isUserInteractionEnabled)
        #expect(panel.allPanes.map { $0.rest } == rests)
        for (pane, rest) in zip(panel.allPanes, rests) {
            #expect(abs(pane.glass.frame.minY - rest.minY) < 0.01 && abs(pane.glass.frame.height - rest.height) < 0.01)
        }
        panel.mind.pulse.slide(to: 100)
        #expect(panel.mind.pulse.picked != nil)
        panel.close()
        #expect(!panel.isUserInteractionEnabled)
        panel.pour()
        #expect(panel.isUserInteractionEnabled && !panel.isLeaving)
        try await Task.sleep(for: .seconds(0.4))
        #expect(!panel.isAway)

        panel.close()
        try await Task.sleep(for: .seconds(0.4))
        #expect(panel.isAway && panel.superview === panel.owner?.view && panel.owner?.view?.superview === window && panel.mind.pulse.picked == nil)
        #expect(ChatSpares.facePanel(for: face) === panel)
        ChatSpares.releaseFacePanel(of: face)
        #expect(panel.superview == nil && panel.owner == nil)
        window.isHidden = true
    }
}

extension FacePanelView.Verbs {
    fileprivate static let nothing = Self(
        turn: { _ in }, step: { _ in }, gauge: { _ in }, find: {}, copy: {}, share: {}, models: { [] }, catalog: {}, place: { _ in [] })
}
