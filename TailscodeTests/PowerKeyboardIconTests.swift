import CodingAgentKit
import GameController
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The agent on the keyboard's levels and on the Power page's stage wears the icon the person chose, at every
/// level, and a choice made while either is up is worn there without another key being pressed.
@MainActor
@Suite(.serialized)
struct PowerKeyboardIconTests {
    private static let claude = ["low", "medium", "high", "xhigh", "max", Ultracode.effortLevel]

    /// Wears `choice` for all of Claude while `body` runs, and gives the device back the icons it had.
    private func wearing(_ choice: MarkChoice, _ body: () async throws -> Void) async rethrows {
        let before = MarkLooks.current
        MarkLookStore.update {
            $0 = .automatic
            $0.set(choice, for: .house(.claude))
        }
        defer { MarkLookStore.update { $0 = before } }
        try await body()
    }

    private func crest() -> AgentCrest { AgentCrest.read(agent: .claudeCode, model: "claude-opus-5-6", providerID: "anthropic") }

    @Test func theAgentOnTheLevelsWearsTheChosenIconAtEveryLevel() async throws {
        try await wearing(MarkChoice(mark: .hermes, badge: .mark(.byteDance))) {
            let deck = PowerDeckView()
            deck.frame = CGRect(x: 0, y: 0, width: 402, height: 48)
            for level in Self.claude {
                let read = try #require(PowerDeck.read(options: Self.claude, effort: level))
                deck.show(.init(deck: read, crest: crest(), seed: "chat", effort: level))
                #expect(deck.agent.crest?.hero == .hermes && deck.agent.crest?.corner == .byteDance, "\(level)")
            }
        }
    }

    @Test func aChoiceMadeWhileTheRowStandsIsWornAtOnce() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let box = UITextView(), window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.addSubview(box)
        window.isHidden = false
        KeyboardPlace.noteHardware(connected: false)
        defer { KeyboardPlace.noteHardware(connected: GCKeyboard.coalesced != nil) }
        let keys = PowerKeyboard(of: box)
        keys.agent = { [self] in (crest(), "chat") }
        try await wearing(MarkChoice(mark: .hermes)) {
            keys.show(options: Self.claude, effort: "high")
            keys.ready()
            let deck = try #require(keys.staged)
            #expect(deck.agent.crest?.hero == .hermes)
            MarkLookStore.update { $0.set(MarkChoice(mark: .kiro), for: .house(.claude)) }
            try await Task.sleep(for: .milliseconds(400))
            #expect(deck.agent.crest?.hero == .kiro)
        }
    }

    @Test func thePowerPagesStageWearsItToo() async {
        await wearing(MarkChoice(mark: .hermes)) {
            for tier in PowerTier.allCases { #expect(PowerBoard.crest(tier).hero == .hermes && PowerBoard.crest(tier).tier == tier) }
        }
    }
}
