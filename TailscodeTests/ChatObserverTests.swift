import AgentTestSupport
import CodingAgentKit
import Foundation
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// A picture a reply named turns out missing on whichever thread fetched it, and the chat hears it
/// through a selector. A main-actor selector traps when it is called off the main thread, the way
/// the board of agents did in 1.85 (Lifestream 368e8cc74f794763), so the chat's observer stays
/// nonisolated and hops.
@MainActor
struct ChatObserverTests {
    @Test func aMissedPictureHeardOffTheMainThreadDoesNotTrapTheChat() async {
        let session = AgentSession(
            id: "observer-test", agentType: .claudeCode, title: "Observer test",
            directory: "/Users/demo/dev/observer", createdAt: Date(), updatedAt: Date(), model: "claude-fable-5")
        let backend = MockBackend(
            agentType: .claudeCode, scripts: [session.id: []], replyTurns: [], interactive: false, sessions: [session])
        let chat = ChatViewController(
            viewModel: ChatViewModel(
                backend: backend, session: session, contextID: DemoWorld.claudeProfile.id, serverName: "test"))
        chat.loadViewIfNeeded()
        await Task.detached { NotificationCenter.default.post(name: MediaMisses.didChange, object: nil) }.value
        await Task { @MainActor in }.value
        #expect(chat.isViewLoaded)
    }
}
