import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a screen reader hears for a chat row")
struct SessionRowSpokenTests {
    typealias F = ChatListFixtures

    private func spoken(
        _ row: SessionRowModel, preset: ChatRowPreset = .standard, vocabulary: ChatListVocabulary = .full,
        section: SessionSection? = .recent, master: String? = nil
    ) -> SessionRowSpoken {
        let plan = SessionRowPlan.eligible(
            row, preset: preset, vocabulary: vocabulary, section: section,
            news: ChatRowNews.reading(for: row), chip: ModelChip(name: "Opus 5", family: nil, effort: "xhigh"))
        return SessionRowSpoken(row: row, plan: plan, master: master)
    }

    @Test("The title, the news, unread, the marks, then where, who, with what and when, in that order")
    func order() {
        let row = F.row(F.entry("a", title: "Fix the reconnect test", said: "Shipped it."), unread: true, pinned: true)
        let sentence = spoken(row).sentence(now: F.now)
        let parts = sentence.components(separatedBy: ", ")
        #expect(parts.first == "Fix the reconnect test")
        #expect(parts.contains("Shipped it."))
        #expect(parts.contains("Unread"))
        #expect(parts.contains(ChatRowInk.TitleMark.pinned.spoken))
        let place = ["pulse", "studio", "Claude Code", "Opus 5"].compactMap { parts.firstIndex(of: $0) }
        #expect(place == place.sorted() && place.count == 4, "project, machine, agent and model, in the row's order")
        #expect(parts.firstIndex(of: "Unread")! < place[0])
        #expect(parts.last == SessionRowSpoken.when(row.entry.session.updatedAt, now: F.now))
    }

    @Test("A mark the heading already says is still said: a reader may never hear the heading")
    func marksUnderTheirHeading() {
        let row = F.row(F.entry("a"), saved: true, pinned: true)
        let plan = SessionRowPlan.eligible(
            row, preset: .standard, vocabulary: .full, section: .pinned, news: nil, chip: nil)
        #expect(!plan.marks.contains(.pinned), "the row does not draw the pin under PINNED")
        let said = SessionRowSpoken(row: row, plan: plan, master: nil)
        #expect(said.marks == [.pinned, .saved])
    }

    @Test("What a narrow list drops is still said; what the vocabulary leaves out is not")
    func widthNeverSilences() {
        let row = F.row(F.entry("a"))
        let full = spoken(row).sentence(now: F.now)
        #expect(full.contains("studio") && full.contains("pulse"))
        let quiet = spoken(row, vocabulary: ChatListVocabulary(namesServer: false, namesBackend: false))
        #expect(quiet.server == nil && quiet.agent == nil, "a list on one machine does not say it on every row")
        #expect(quiet.project == "pulse")
    }

    @Test("The state and news are said once when they are the same words")
    func stateNotTwice() {
        let same = SessionRowSpoken(title: "t", state: "Working", news: "Working", updatedAt: F.now)
        #expect(same.sentence(now: F.now).components(separatedBy: "Working").count - 1 == 1)
        let both = SessionRowSpoken(title: "t", state: "Working", news: "Running swift test", updatedAt: F.now)
        #expect(both.sentence(now: F.now).contains("Working, Running swift test"))
    }

    @Test("A master is said by name only where the row wears its mark")
    func master() {
        let row = F.row(F.entry("a", expertID: "e1"))
        #expect(spoken(row, master: "Atlas").sentence(now: F.now).contains("Atlas"))
        #expect(spoken(row, preset: .compact, master: "Atlas").master == nil, "Compact gives the mark up")
        #expect(spoken(F.row(F.entry("b")), master: "Atlas").master == nil, "a chat no master runs")
    }

    @Test("The age is words, never the column's letters, and moves with the clock")
    func age() {
        let date = F.now.addingTimeInterval(-600)
        let words = SessionRowSpoken.when(date, now: F.now)
        #expect(words != SessionRowModel.age(of: date, asOf: F.now))
        #expect(!words.isEmpty)
        #expect(SessionRowSpoken.when(date, now: F.now.addingTimeInterval(7200)) != words)
    }

    @Test("A filter's announcement is its line and the waiting chats it hides; no filter says so")
    func announcement() {
        let status = ChatListStatus.reading(
            filter: ChatListFilter(unreadOnly: true), scopeTitle: nil, matched: 42, candidates: 1204,
            outsideNeedsYou: 2)
        let said = ChatListStatus.announcement(status)
        #expect(said.hasPrefix(status!.line))
        #expect(said.contains(status!.outsideLine!))
        #expect(ChatListStatus.announcement(nil) == Localized.text("Showing every chat"))
    }
}
