import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A chat with an open pull request sits IN REVIEW until GitHub closes it")
struct PullRequestReviewTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func pull(
        _ number: Int, _ state: PullRequest.State = .open, draft: Bool = false,
        checks: PullRequest.Checks? = nil, review: PullRequest.Review? = nil
    ) -> PullRequest {
        PullRequest(
            url: "https://github.com/a/b/pull/\(number)", repository: "a/b", number: number, state: state,
            draft: draft, checks: checks, review: review)
    }

    private func row(
        _ id: String, pulls: [PullRequest]? = nil, active: Bool = false, pinned: Bool = false,
        saved: Bool = false
    ) -> SessionRowModel {
        let entry = SessionEntry(
            profileID: "one", profileName: "one", host: "one", backendType: .claudeCode,
            session: AgentSession(
                id: id, agentType: .claudeCode, title: "chat \(id)", createdAt: now,
                updatedAt: now.addingTimeInterval(-600), isActive: active, pullRequests: pulls))
        return SessionRowModel(
            entry: entry, unreachable: false, unread: false, saved: saved, pinned: pinned,
            presence: .unobserved, observedAt: now, now: now)
    }

    @Test("below what waits, works and is pinned, above what is saved; merged and closed go back to RECENT")
    func section() {
        let grouped = groupIntoSections([
            row("plain"), row("merged", pulls: [pull(1, .merged)]), row("closed", pulls: [pull(2, .closed)]),
            row("review", pulls: [pull(1, .merged), pull(3)]), row("saved", saved: true),
            row("pinned", pulls: [pull(4)], pinned: true), row("busy", pulls: [pull(5)], active: true),
        ])
        #expect(grouped.map(\.0) == [.working, .pinned, .review, .saved, .recent])
        #expect(grouped[2].1.map(\.entry.session.id) == ["review"])
        #expect(grouped[4].1.map(\.entry.session.id) == ["plain", "merged", "closed"])
    }

    @Test("the full list and Home file it the same, and its heading keeps its total")
    func everyList() {
        let rows = [row("review", pulls: [pull(3)]), row("plain")]
        let listed = groupIntoListSections(rows, now: now)
        #expect(listed.first?.0 == .review && listed.first?.0.key == "review")
        #expect(SectionHeading(section: .review, rows: 2, fresh: 1).total == 2)
        let board = HomeBoard.bands(rows: rows, limits: HomeBandLimits(working: 5, pinned: 5, saved: 5, recent: 5))
        #expect(board.map(\.section) == [.review, .recent])
    }

    @Test("the row wears the mark under every heading, in the face of the newest open one")
    func mark() throws {
        let reviewed = row("review", pulls: [pull(3, checks: .passing), pull(7, checks: .failing)])
        #expect(reviewed.titleMarks(under: .review) == [.pullRequest])
        #expect(row("merged", pulls: [pull(1, .merged)]).titleMarks(under: nil).isEmpty)
        let plan = SessionRowPlan.eligible(
            reviewed, preset: .standard, vocabulary: .full, section: .review, news: nil, chip: nil)
        let face = try #require(plan.pullRequest)
        #expect(face.number == 7 && face.tone == .blocked && face.glyph == "#7")
        #expect(SessionRowSpoken(row: reviewed, plan: plan, master: nil).sentence(now: now).contains("Pull request #7, needs changes"))
    }

    @Test("something to fix outranks a run, a run outranks a review, and approved with every check through is ready")
    func tones() {
        #expect(PullRequestFace(pull(1, draft: true, checks: .failing)).tone == .draft)
        #expect(PullRequestFace(pull(1, checks: .failing, review: .approved)).tone == .blocked)
        #expect(PullRequestFace(pull(1, checks: .passing, review: .changes)).tone == .blocked)
        #expect(PullRequestFace(pull(1, checks: .pending, review: .approved)).tone == .pending)
        #expect(PullRequestFace(pull(1, checks: .passing, review: .approved)).tone == .ready)
        #expect(PullRequestFace(pull(1, review: .approved)).tone == .ready)
        #expect(PullRequestFace(pull(1, checks: .passing, review: .required)).tone == .open)
        #expect(PullRequestFace.Tone.ready.symbol == "arrow.triangle.merge")
        #expect(PullRequestFace.Tone.allCases.filter { $0 != .ready }.allSatisfy { $0.symbol == "arrow.triangle.pull" })
    }

    @Test("the mark is never given up as the row narrows")
    func keepsItsMark() {
        let plan = SessionRowPlan.eligible(
            row("review", pulls: [pull(3)]), preset: .standard, vocabulary: .full, section: nil, news: nil,
            chip: nil)
        #expect(plan.titleLadder.allSatisfy { $0.marks.contains(.pullRequest) })
    }
}
