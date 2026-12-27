import AgentTestSupport
import CodingAgentKit
import Foundation
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// A reply Clean holds counts its words, so its row changes with every one that arrives. The row is
/// written where it stands, and the list is asked to measure it again only when it grew.
@MainActor
struct CleanHoldingCellTests {
    private static let id = "held-reply"

    private func held(_ words: Int) -> CleanHolding {
        CleanHolding(
            key: Self.id, phase: .arriving, name: "Briefing", level: .briefing, words: words, writer: nil,
            since: Date(timeIntervalSince1970: 0))
    }

    private func row(_ content: ChatRow.Content) -> ChatRow {
        ChatRow(id: Self.id, messageID: Self.id, role: .assistant, content: content)
    }

    @Test("Only a word that opens a line makes a held reply taller")
    func growsByTheLine() {
        let cell = CleanHoldingCell(frame: CGRect(x: 0, y: 0, width: 393, height: 100))
        let grew = (1...300).filter { cell.configure(held($0)) }
        #expect(grew.first == 1)
        #expect(grew.count == CleanHolding.mostLines)
        #expect(cell.accessibilityLabel == held(300).spoken)
    }

    @Test("A word of a held reply is written into its row, which the list then gives its new height")
    func isWrittenWhereItStands() async throws {
        let chat = makeChat()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = chat
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        await Task { @MainActor in }.value
        chat.rowsByID[Self.id] = row(.cleanHolding(held(1)))
        var snapshot = NSDiffableDataSourceSnapshot<ChatViewController.Section, String>()
        snapshot.appendSections([.main])
        snapshot.appendItems([Self.id], toSection: .main)
        chat.applyTranscript(snapshot, animatingDifferences: false)
        chat.collectionView.layoutIfNeeded()
        let place = IndexPath(item: 0, section: 0)
        let cell = try #require(chat.collectionView.cellForItem(at: place) as? CleanHoldingCell)
        let short = cell.frame.height

        chat.rowsByID[Self.id] = row(.cleanHolding(held(200)))
        #expect(chat.rewriteLiveTextInPlace(Self.id))
        chat.collectionView.layoutIfNeeded()
        #expect(chat.collectionView.cellForItem(at: place) === cell)
        #expect(cell.accessibilityLabel == held(200).spoken)
        #expect(cell.frame.height == short * CGFloat(CleanHolding.mostLines))

        chat.rowsByID[Self.id] = row(.text("The reply, tidied."))
        #expect(!chat.rewriteLiveTextInPlace(Self.id))
    }

    private func makeChat() -> ChatViewController {
        let session = AgentSession(
            id: "held-reply-test", agentType: .claudeCode, title: "Held reply test",
            directory: "/Users/demo/dev/held", createdAt: Date(), updatedAt: Date(), model: "claude-fable-5")
        let backend = MockBackend(
            agentType: .claudeCode, scripts: [session.id: []], replyTurns: [], interactive: false, sessions: [session])
        return ChatViewController(
            viewModel: ChatViewModel(
                backend: backend, session: session, contextID: DemoWorld.claudeProfile.id, serverName: "test"))
    }
}
