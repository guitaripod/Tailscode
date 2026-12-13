import AgentTestSupport
import CodingAgentKit
import Foundation
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// Build 307 aborted while a reader scrolled a chat: a row drawn as one kind of cell was
/// reconfigured after its content became another kind, and UIKit's reconfigure of the prefetched
/// cell refused the new reuse identifier. Every transcript apply now reloads such a row instead.
@MainActor
struct TranscriptCellKindTests {
    @Test func aRowThatChangesCellKindIsReloadedRatherThanReconfigured() async {
        let chat = makeChat()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = chat
        window.makeKeyAndVisible()
        await Task { @MainActor in }.value

        let id = "kind-change:0"
        chat.rowsByID[id] = ChatRow(id: id, messageID: "kind-change", role: .assistant, content: .text("Hello"))
        var first = NSDiffableDataSourceSnapshot<ChatViewController.Section, String>()
        first.appendSections([.main])
        first.appendItems([id], toSection: .main)
        chat.applyTranscript(first, animatingDifferences: false)
        chat.collectionView.layoutIfNeeded()
        #expect(chat.drawnCellKinds[id] == TextBubbleCell.reuseID)

        chat.rowsByID[id] = ChatRow(
            id: id, messageID: "kind-change", role: .assistant,
            content: .code(CodeBlock(language: "swift", source: "let a = 1")))
        var second = chat.dataSource.snapshot()
        second.reconfigureItems([id])
        let safe = chat.kindSafe(second)
        #expect(safe.reconfiguredItemIdentifiers.isEmpty)
        #expect(safe.reloadedItemIdentifiers == [id])

        chat.applyTranscript(second, animatingDifferences: false)
        chat.collectionView.layoutIfNeeded()
        #expect(chat.drawnCellKinds[id] == CodeBlockCell.reuseID)
        window.isHidden = true
    }

    @Test func aRowThatKeepsItsCellKindIsStillReconfigured() async {
        let chat = makeChat()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = chat
        window.makeKeyAndVisible()
        await Task { @MainActor in }.value

        let id = "kind-keep:0"
        chat.rowsByID[id] = ChatRow(id: id, messageID: "kind-keep", role: .assistant, content: .text("Hello"))
        var first = NSDiffableDataSourceSnapshot<ChatViewController.Section, String>()
        first.appendSections([.main])
        first.appendItems([id], toSection: .main)
        chat.applyTranscript(first, animatingDifferences: false)
        chat.collectionView.layoutIfNeeded()

        chat.rowsByID[id] = ChatRow(id: id, messageID: "kind-keep", role: .assistant, content: .text("Hello there"))
        var second = chat.dataSource.snapshot()
        second.reconfigureItems([id])
        let safe = chat.kindSafe(second)
        #expect(safe.reconfiguredItemIdentifiers == [id])
        #expect(safe.reloadedItemIdentifiers.isEmpty)
        window.isHidden = true
    }

    private func makeChat() -> ChatViewController {
        let session = AgentSession(
            id: "cell-kind-test", agentType: .claudeCode, title: "Cell kind test",
            directory: "/Users/demo/dev/cells", createdAt: Date(), updatedAt: Date(), model: "claude-fable-5")
        let backend = MockBackend(
            agentType: .claudeCode, scripts: [session.id: []], replyTurns: [], interactive: false, sessions: [session])
        return ChatViewController(
            viewModel: ChatViewModel(
                backend: backend, session: session, contextID: DemoWorld.claudeProfile.id, serverName: "test"))
    }
}
