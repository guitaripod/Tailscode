import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// A finger on the keyboard's row of levels: what it takes by resting on a key, by a tap and by letting go, and
/// what it gives back by leaving the row.
@MainActor
struct PowerDeckFingerTests {
    private static let claude = ["low", "medium", "high", "xhigh", "max", Ultracode.effortLevel]

    /// A row in a window, over a chat that takes every level it is asked for but the ones it `refuses`.
    @MainActor
    private final class Chat {
        let deck = PowerDeckView()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 300))
        private(set) var asked: [String?] = []
        private(set) var rested: [String?] = []
        private(set) var effort: String?
        var refuses: Set<String> = []

        init(at effort: String?) {
            self.effort = effort
            deck.frame = CGRect(x: 0, y: 200, width: 402, height: 48)
            window.addSubview(deck)
            window.isHidden = false
            show()
            deck.layoutIfNeeded()
            deck.onPick = { [unowned self] level in
                asked.append(level)
                if let level, refuses.contains(level) { return }
                self.effort = level
                show()
                _ = deck.answer(gathering: false)
            }
            deck.onRest = { [unowned self] level in rested.append(level) }
        }

        private func show() {
            deck.show(PowerDeck.read(options: PowerDeckFingerTests.claude, effort: effort).map { .init(deck: $0, seed: "chat", effort: effort) })
        }

        /// Lets a finger stay on the key it is on for as long as its level needs.
        func rest() async {
            try? await Task.sleep(for: .seconds(PowerDeck.rest(isFirst: true) + 0.15))
        }
    }

    @Test func aKeyRestedOnHasItsLevelTakenUnderTheFinger() async {
        let chat = Chat(at: "low")
        chat.deck.hold(2)
        #expect(chat.asked.isEmpty)
        await chat.rest()
        #expect(chat.effort == "high" && chat.deck.held == 2 && chat.deck.balloon.isOpen)
        chat.deck.hold(4)
        await chat.rest()
        #expect(chat.effort == "max" && chat.rested.isEmpty)
        chat.deck.release()
        #expect(chat.asked == ["high", "max"] && chat.rested == ["low"])
        #expect(chat.deck.stands == 4 && chat.deck.held == nil && !chat.deck.balloon.isOpen)
    }

    @Test func aKeyOnlyPassedOverIsNotTaken() async {
        let chat = Chat(at: "low")
        for key in 1...4 { chat.deck.hold(key) }
        await chat.rest()
        #expect(chat.asked == ["max"])
    }

    @Test func aTapTakesItsLevelAsTheFingerLifts() async {
        let chat = Chat(at: "low")
        chat.deck.hold(3)
        chat.deck.release()
        #expect(chat.asked == ["xhigh"] && chat.deck.stands == 3 && chat.rested == ["low"])
        await chat.rest()
        #expect(chat.asked == ["xhigh"])
    }

    @Test(arguments: ["medium", nil])
    func aFingerThatLeavesTheRowGivesBackWhatItTook(_ found: String?) async {
        let chat = Chat(at: found)
        chat.deck.hold(4)
        await chat.rest()
        #expect(chat.effort == "max")
        chat.deck.takeBack()
        #expect(chat.effort == found && chat.deck.held == nil)
        #expect(chat.deck.stands == (found == nil ? nil : 1))
        chat.deck.hold(5)
        await chat.rest()
        #expect(chat.effort == Ultracode.effortLevel)
        chat.deck.takeBack()
        #expect(chat.effort == found)
        chat.deck.release()
        #expect(chat.asked == ["max", found, Ultracode.effortLevel, found] && chat.rested.isEmpty)
    }

    @Test func aLevelNobodyGivesLeavesTheAgentWhereItIs() async {
        let chat = Chat(at: "low")
        chat.refuses = ["max"]
        chat.deck.hold(4)
        await chat.rest()
        chat.deck.release()
        #expect(chat.asked == ["max"] && chat.effort == "low" && chat.deck.stands == 0)
    }

    @Test func aFaceHeldUpIsDrawnWithEveryFrameAndOneOnAKeyIsNot() async {
        let chat = Chat(at: "high")
        #expect(!chat.deck.agent.isHeldUp)
        chat.deck.hold(4)
        #expect(chat.deck.agent.isHeldUp)
        await chat.rest()
        chat.deck.release()
        try? await Task.sleep(for: .seconds(1.6))
        #expect(!chat.deck.agent.isHeldUp)
    }
}
