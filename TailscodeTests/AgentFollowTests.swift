import AgentTestSupport
import CodingAgentKit
import Foundation
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// An agent at work moves one line of its card every second, and each agent on a beat of its own. The
/// line is written where the card stands, the list is told nothing, and a card made before its agent
/// moved says the newest line when it comes on screen.
@MainActor
struct AgentFollowTests {
    private static let count = 40
    private static let first = "8 tools · Read · 40s"
    private static let newest = "9 tools · Edit · 1m 02s"

    private func card(
        _ index: Int, says progress: String = first, isActive: Bool = true, expanded: Bool = false,
        title: String = "Translate the settings"
    ) -> SubagentCard {
        SubagentCard(
            agentID: "\(index)", title: title, agentType: "bulk", isActive: isActive, isCompleted: !isActive,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000), expanded: expanded, isLoading: false,
            steps: [], report: nil, progress: progress)
    }

    private func rowID(_ index: Int) -> String { "agent:\(index)" }

    private func row(_ card: SubagentCard) -> ChatRow {
        ChatRow(id: "agent:\(card.agentID)", messageID: "work", role: .assistant, content: .subagent(card))
    }

    private func labels(in view: UIView) -> [String] {
        view.subviews.flatMap { sub in ((sub as? UILabel)?.text.map { [$0] } ?? []) + labels(in: sub) }
    }

    @Test("Only the line under the title may move for a card to be followed")
    func whatCounts() {
        let earlier = card(0)
        #expect(card(0, says: Self.newest).isFurtherAlong(than: earlier))
        #expect(!card(0, isActive: false).isFurtherAlong(than: earlier))
        #expect(!card(0).isFurtherAlong(than: card(0, isActive: false)))
        #expect(!card(0, expanded: true).isFurtherAlong(than: earlier))
        #expect(!card(0, title: "Translate the store").isFurtherAlong(than: earlier))
        #expect(!card(1).isFurtherAlong(than: earlier))
    }

    @Test("The newest line leaves a card as tall as it was, however long it is")
    func keepsItsHeight() {
        let cell = SubagentCardCell(frame: CGRect(x: 0, y: 0, width: 390, height: 100))
        let place = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        place.size = CGSize(width: 390, height: 100)
        cell.configure(card(0)) {}
        let height = cell.preferredLayoutAttributesFitting(place).size.height
        for line in [Self.newest, String(repeating: "a very long tool name ", count: 12)] {
            cell.follow(card(0, says: line))
            #expect(labels(in: cell.contentView).contains(line))
            #expect(cell.preferredLayoutAttributesFitting(place).size.height == height)
        }
    }

    @Test("A page of agents takes each newest line where it stands, and the rest as they come on screen")
    func followed() async throws {
        let chat = makeChat()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = chat
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        await Task { @MainActor in }.value
        let ids = (0..<Self.count).map(rowID)
        for index in 0..<Self.count { chat.rowsByID[rowID(index)] = row(card(index)) }
        var snapshot = NSDiffableDataSourceSnapshot<ChatViewController.Section, String>()
        snapshot.appendSections([.main])
        snapshot.appendItems(ids, toSection: .main)
        chat.applyTranscript(snapshot, animatingDifferences: false)
        chat.collectionView.layoutIfNeeded()
        let standing = chat.collectionView.visibleCells.compactMap { $0 as? SubagentCardCell }
        let places = standing.map(\.frame)
        try #require(!standing.isEmpty && standing.count < Self.count)

        let previous = chat.rowsByID
        for index in 0..<Self.count { chat.rowsByID[rowID(index)] = row(card(index, says: Self.newest)) }
        #expect(ids.allSatisfy { chat.followAgentInPlace($0, since: previous) })
        chat.collectionView.layoutIfNeeded()
        #expect(standing.allSatisfy { labels(in: $0.contentView).contains(Self.newest) })
        #expect(standing.map(\.frame) == places)

        for index in stride(from: 5, to: Self.count, by: 5) {
            chat.collectionView.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredVertically, animated: false)
            chat.collectionView.layoutIfNeeded()
            let shown = chat.collectionView.visibleCells.compactMap { $0 as? SubagentCardCell }
            #expect(shown.allSatisfy { labels(in: $0.contentView).contains(Self.newest) })
        }

        let finished = chat.rowsByID
        chat.rowsByID[rowID(0)] = row(card(0, isActive: false))
        #expect(!chat.followAgentInPlace(rowID(0), since: finished))
    }

    @Test("A card made ahead of the scroll is dressed as it comes")
    func dressedAsItComes() {
        let chat = makeChat()
        chat.rowsByID[rowID(0)] = row(card(0, says: Self.newest))
        let cell = SubagentCardCell(frame: CGRect(x: 0, y: 0, width: 390, height: 100))
        cell.configure(card(0)) {}
        chat.dressIfBehind(cell, id: rowID(0))
        #expect(labels(in: cell.contentView).contains(Self.newest))
        #expect(!labels(in: cell.contentView).contains(Self.first))
    }

    @Test("The seconds agents count never push out the words a page keeps")
    func remembered() {
        let font = UIFont.systemFont(ofSize: 15)
        func measure(_ text: String) { _ = LabelFit.size(of: text, font: font, width: 300) }
        measure("a title that stays")
        for second in 0..<5_000 {
            measure("a title that stays")
            measure("counted \(second)")
        }
        let before = LabelFit.measurements
        measure("a title that stays")
        #expect(LabelFit.measurements == before)
        measure("counted 0")
        #expect(LabelFit.measurements == before + 1)
    }

    private func makeChat() -> ChatViewController {
        let session = AgentSession(
            id: "agent-follow-test", agentType: .claudeCode, title: "Agent follow test",
            directory: "/Users/demo/dev/agents", createdAt: Date(), updatedAt: Date(), model: "claude-fable-5")
        let backend = MockBackend(
            agentType: .claudeCode, scripts: [session.id: []], replyTurns: [], interactive: false, sessions: [session])
        return ChatViewController(
            viewModel: ChatViewModel(
                backend: backend, session: session, contextID: DemoWorld.claudeProfile.id, serverName: "test"))
    }
}
