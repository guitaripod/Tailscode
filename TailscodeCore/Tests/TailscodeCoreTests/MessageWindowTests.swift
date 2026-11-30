import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Message window")
struct MessageWindowTests {
    @Test("a conversation shorter than the limit is folded whole")
    func short() {
        let messages = [NeuralTurnFixtures.user(1)] + (2...5).map {
            NeuralTurnFixtures.message($0, [NeuralTurnFixtures.bash("ls")])
        }
        #expect(MessageWindow.tail(of: messages, limit: 20).map(\.id) == messages.map(\.id))
        #expect(MessageWindow.tail(of: messages, limit: 5).map(\.id) == messages.map(\.id))
        #expect(MessageWindow.tail(of: messages, limit: 0).map(\.id) == messages.map(\.id))
    }

    @Test("a tail that lands on the person's message begins there")
    func landsOnUser() {
        let messages = [
            NeuralTurnFixtures.user(1), NeuralTurnFixtures.message(2, [NeuralTurnFixtures.bash("a")]),
            NeuralTurnFixtures.user(3), NeuralTurnFixtures.message(4, [NeuralTurnFixtures.bash("b")]),
            NeuralTurnFixtures.message(5, [NeuralTurnFixtures.bash("c")]),
        ]
        #expect(MessageWindow.tail(of: messages, limit: 3).map(\.id) == ["u3", "m4", "m5"])
        #expect(MessageWindow.tail(of: messages, limit: 4).map(\.id) == messages.map(\.id))
    }

    @Test("a tail that lands inside a turn moves back to the message that opened it")
    func landsInTurn() {
        let messages = [NeuralTurnFixtures.user(1)]
            + (2...9).map { NeuralTurnFixtures.message($0, [NeuralTurnFixtures.bash("x")]) }
        #expect(MessageWindow.tail(of: messages, limit: 3).map(\.id) == messages.map(\.id))
        let twoTurns = [NeuralTurnFixtures.user(1)]
            + (2...4).map { NeuralTurnFixtures.message($0, [NeuralTurnFixtures.bash("x")]) }
            + [NeuralTurnFixtures.user(5)]
            + (6...9).map { NeuralTurnFixtures.message($0, [NeuralTurnFixtures.bash("y")]) }
        #expect(MessageWindow.tail(of: twoTurns, limit: 3).map(\.id) == ["u5", "m6", "m7", "m8", "m9"])
        #expect(MessageWindow.tail(of: twoTurns, limit: 5).map(\.id) == ["u5", "m6", "m7", "m8", "m9"])
        #expect(MessageWindow.tail(of: twoTurns, limit: 6).map(\.id) == twoTurns.map(\.id))
    }

    @Test("a conversation with no message of the person's is folded whole, as the caller's own rule sees it")
    func noUser() {
        let messages = (1...6).map { NeuralTurnFixtures.message($0, [NeuralTurnFixtures.bash("x")]) }
        #expect(MessageWindow.tail(of: messages, limit: 2).map(\.id) == messages.map(\.id))
    }

    @Test("a turn longer than the limit keeps every step it has, so its brain is the whole turn")
    func longTurnIsAWholeBrain() {
        let messages = [NeuralTurnFixtures.user(1)]
            + (2...41).map { NeuralTurnFixtures.message($0, [NeuralTurnFixtures.bash("x")]) }
        let windowed = MessageWindow.tail(of: messages, limit: 10)
        #expect(windowed.count == messages.count)
        let turns = NeuralTurns.partition(messages: windowed, running: true)
        #expect(turns.count == 1)
        #expect(turns.first?.steps.count == 40)
        #expect(NeuralOpenPolicy.isBrain(turn: turns[0]))
    }
}
