import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Colosseum by key")
struct ColosseumWalkTests {
    private static func control(
        _ kind: ColosseumControl.Kind, _ agent: String, _ x: Double, _ y: Double, _ width: Double = 400, _ height: Double = 300
    ) -> ColosseumControl {
        ColosseumControl(
            kind: kind, agent: agent, ask: [.approve, .deny, .answer].contains(kind) ? "ask" : nil,
            rect: ColosseumRect(x: x, y: y, width: width, height: height), label: agent, value: "")
    }

    /// Two rows of three, the middle one below waiting on an approval, a chip in the stands and the corner's two.
    private static let page = [
        control(.more, "", 1300, 20, 24, 24), control(.close, "", 1336, 20, 24, 24), control(.agent, "1", 20, 80), control(.agent, "2", 440, 80),
        control(.agent, "3", 860, 80), control(.agent, "4", 20, 400), control(.agent, "5", 440, 400), control(.deny, "5", 460, 640, 120, 30),
        control(.approve, "5", 600, 640, 220, 30), control(.agent, "6", 860, 400), control(.chip, "7", 40, 740, 160, 30),
    ]

    private static func walk(from start: String?, _ ways: [ColosseumWalk.Way]) -> String {
        var at = page.first { "\($0.kind)\($0.agent)" == start }
        for way in ways { at = ColosseumWalk.beside(at?.id, way, in: page) ?? at }
        return at.map { "\($0.kind)\($0.agent)" } ?? "-"
    }

    @Test("an arrow goes to what stands that way")
    func arrows() {
        #expect(Self.walk(from: "agent1", [.right]) == "agent2")
        #expect(Self.walk(from: "agent1", [.down]) == "agent4")
        #expect(Self.walk(from: "agent6", [.up]) == "agent3")
        #expect(Self.walk(from: "agent3", [.right]) == "agent4", "past the end of a row is the row after it")
        #expect(Self.walk(from: "agent4", [.left]) == "agent3")
        #expect(Self.walk(from: "agent1", [.left]) == "agent1", "and nothing is before the first")
        #expect(Self.walk(from: "agent6", [.right]) == "agent6")
        #expect(Self.walk(from: "agent1", [.up]) == "more", "the corner is over all of them")
        #expect(Self.walk(from: "more", [.right]) == "close" && Self.walk(from: "close", [.left]) == "more")
        #expect(Self.walk(from: "close", [.down]) == "agent3")
        #expect(Self.walk(from: "agent4", [.down]) == "chip7" && Self.walk(from: "chip7", [.up]) == "agent4")
    }

    @Test("what an agent asks is under it")
    func asks() {
        #expect(Self.walk(from: "agent5", [.down]) == "approve5")
        #expect(Self.walk(from: "agent5", [.down, .left]) == "deny5")
        #expect(Self.walk(from: "agent5", [.down, .left, .right]) == "approve5")
        #expect(Self.walk(from: "agent5", [.down, .up]) == "agent5")
        #expect(Self.walk(from: "agent5", [.right]) == "agent6", "and is not in the way of the next agent")
        #expect(Self.walk(from: "approve5", [.right]) == "agent6")
        #expect(Self.walk(from: "deny5", [.left]) == "agent4")
        #expect(Self.walk(from: "approve5", [.down]) == "chip7")
    }

    @Test("from nowhere a walk begins at an end")
    func fromNowhere() {
        #expect(Self.walk(from: nil, [.down]) == "agent1")
        #expect(Self.walk(from: nil, [.right]) == "agent1")
        #expect(ColosseumWalk.next(after: nil, by: 1, in: Self.page)?.agent == "1")
        #expect(ColosseumWalk.next(after: nil, by: -1, in: Self.page)?.kind == .close)
        #expect(ColosseumWalk.next(after: nil, by: 1, in: []) == nil && ColosseumWalk.beside(nil, .down, in: []) == nil)
    }

    @Test("a control that leaves hands the keyboard to what it was about, or what stood nearest")
    func leaving() {
        let approve = Self.page.first { $0.kind == .approve }!
        #expect(ColosseumWalk.instead(of: approve, in: Self.page)?.id == approve.id)
        #expect(ColosseumWalk.instead(of: approve, in: Self.page.filter { !$0.asks })?.id == "agent|5")
        #expect(ColosseumWalk.instead(of: approve, in: Self.page.filter { $0.agent != "5" })?.agent == "6")
        #expect(ColosseumWalk.instead(of: approve, in: []) == nil)
    }

    @Test("on every page there is, the arrows alone reach everything from anywhere, and so does Tab", arguments: ColosseumGlass.all.map(\.name))
    func everythingIsReached(name: String) {
        let screen = ColosseumGlass.all.first { $0.name == name }!.screen, now = ColosseumGlass.day
        for scene in AgentDemo.wallScenes(now: now) {
            let controls = ColosseumComposer(scribe: CountingScribe())
                .compose(.of(scene.wall, on: screen, hour: AgentDemo.hour(now: now)), at: 0).controls
            let all = Set(controls.map(\.id))
            for from in controls {
                var reached: Set<String> = [from.id]
                var ahead = [from.id]
                while let at = ahead.popLast() {
                    for way in ColosseumWalk.Way.allCases {
                        guard let next = ColosseumWalk.beside(at, way, in: controls) else { continue }
                        #expect(next.id != at, "\(name) \(scene.name): \(way) from \(at) goes nowhere")
                        if reached.insert(next.id).inserted { ahead.append(next.id) }
                    }
                }
                #expect(reached == all, "\(name) \(scene.name): from \(from.id) never to \(all.subtracting(reached).sorted())")
            }
            var at: String?, seen: Set<String> = []
            for _ in controls {
                at = ColosseumWalk.next(after: at, by: 1, in: controls)?.id
                if let at { seen.insert(at) }
            }
            #expect(seen == all)
        }
    }
}
