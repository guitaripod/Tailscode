import AgentTestSupport
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// Work an agent left running can be ended from every menu that shows the chat, and only while
/// there is such work and a server that can end it.
@MainActor
struct BackgroundStopTests {
    private func world(stops: Bool) -> (SessionListViewModel, SessionEntry, MockBackend) {
        let session = AgentSession(
            id: "bgstop", agentType: .claudeCode, title: "Left a build running", directory: "/Users/demo/dev/build",
            createdAt: Date(), updatedAt: Date(), model: "claude-fable-5")
        let backend = MockBackend(
            agentType: .claudeCode, scripts: [session.id: []], replyTurns: [], interactive: false, sessions: [session],
            capabilities: BackendCapabilities(
                supportsFileBrowsing: false, supportsDiffs: false, supportsPermissions: false,
                supportsMultipleSessions: true, supportsModelSelection: false, supportsAttachments: false,
                supportsBackgroundStop: stops))
        let profile = DemoWorld.claudeProfile
        let entry = SessionEntry(
            profileID: profile.id, profileName: "test", host: "test", backendType: .claudeCode, session: session)
        return (SessionListViewModel(sources: [.init(profile: profile, backend: backend)]), entry, backend)
    }

    @Test func offeredOnlyWhereWorkIsCarried() {
        let (list, entry, _) = world(stops: true)
        for state in [SessionRowState.background(tasks: 1), .stalled(tasks: 2)] {
            #expect(list.backgroundStopAction(for: entry, in: state, stop: { _ in }) != nil)
        }
        for state in [SessionRowState.live, .awaitingApproval, .idle, .offline, .failed] {
            #expect(list.backgroundStopAction(for: entry, in: state, stop: { _ in }) == nil)
        }
        #expect(list.backgroundStopAction(for: entry, in: nil, stop: { _ in }) == nil)
    }

    @Test func neverOfferedByAServerThatCannotEndIt() {
        let (list, entry, _) = world(stops: false)
        #expect(list.backgroundStopAction(for: entry, in: .background(tasks: 1), stop: { _ in }) == nil)
    }

    @Test func theListAndTheChatBothAskTheServer() async {
        let (list, entry, backend) = world(stops: true)
        #expect(await list.stopBackgroundWork(entry))
        let chat = ChatViewModel(backend: backend, session: entry.session, contextID: entry.profileID, serverName: "test")
        #expect(chat.stoppableWork == nil)
        #expect(await chat.stopBackgroundWork())
        #expect(backend.backgroundStops == ["bgstop", "bgstop"])
    }
}
