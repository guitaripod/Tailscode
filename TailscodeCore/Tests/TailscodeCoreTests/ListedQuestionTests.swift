import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A chat that stopped at a question in a terminal waits on the person whether or not this device
/// ever opened it, and says so in the list and on the board until it is answered or skipped.
extension DeviceStores {
    @Suite("A question only the listing tells of", .serialized)
    struct ListedQuestionTests {
        private static let now = Date(timeIntervalSince1970: 1_800_000_000)
        private static let question = AskedQuestion(id: "toolu_1", text: "Which store should it use?")

        init() { UserDefaults.standard.removeObject(forKey: SkippedQuestions.storageKey) }

        private func entry(
            asks: AskedQuestion? = Self.question, active: Bool? = false, ago: TimeInterval = 600
        ) -> SessionEntry {
            let moved = Self.now.addingTimeInterval(-ago)
            return SessionEntry(
                profileID: "mac", profileName: "This Mac", host: "localhost", backendType: .claudeCode,
                session: AgentSession(
                    id: "s1", agentType: .claudeCode, title: "Add a cache", directory: "/tmp/app",
                    createdAt: moved, updatedAt: moved, isActive: active, asks: asks))
        }

        private func row(
            _ entry: SessionEntry, unreachable: Bool = false, presence: SessionPresence = .unobserved
        ) -> SessionRowModel {
            SessionRowModel(
                entry: entry, unreachable: unreachable, unread: false, saved: false, presence: presence,
                now: Self.now)
        }

        private func facts(asking: Bool) -> AgentFacts {
            AgentFacts.read(
                state: ConversationState(
                    messages: [], status: .idle,
                    pendingQuestions: asking
                        ? [
                            QuestionRequest(
                                id: "toolu_1", sessionID: "s1",
                                questions: [
                                    QuestionRequest.Item(
                                        question: "Which store should it use?", header: "Store",
                                        options: [QuestionRequest.Option(label: "Redis", description: "")])
                                ])
                        ] : [],
                    hasLoadedTranscript: true),
                agents: [], now: Self.now)
        }

        private func board(_ entry: SessionEntry, facts: AgentFacts? = nil) -> AgentBoard {
            AgentBoard.read(
                sources: [AgentSource(entry: entry, facts: facts, reachable: true, unread: false)],
                now: Self.now)
        }

        @Test("It files the chat under what needs the person, in the question's own words")
        func filesTheRow() {
            let waiting = row(entry())
            #expect(waiting.state == .awaitingApproval)
            #expect(groupIntoListSections([waiting], now: Self.now).map(\.0) == [.needsYou])
            #expect(ChatRowNews.reading(for: waiting)?.lead == "Which store should it use?")
            #expect(ChatRowNews.reading(for: waiting)?.voice == .asking)
            #expect(row(entry(active: true)).state == .awaitingApproval)
            #expect(row(entry(), unreachable: true).state == .offline)
            #expect(row(entry(asks: nil)).state == .idle)
        }

        @Test("What this device watches first-hand is believed over it")
        func firstHandWins() {
            #expect(row(entry(), presence: .running("Bash")).state == .live)
            let open = row(entry(), presence: .awaitingApproval)
            #expect(open.listedQuestion == nil)
            #expect(ChatRowNews.reading(for: open)?.lead == "Which store should it use?")
            #expect(
                ChatRowNews.reading(for: open, ask: ApprovalAsk(lead: "Wants to run", object: "make"))?.lead
                    == "Wants to run")
        }

        @Test("The archive may take a chat nobody is watching, and never one waiting here")
        func archive() {
            #expect(row(entry()).mayBeFiledAway)
            #expect(!row(entry(), presence: .awaitingApproval).mayBeFiledAway)
            #expect(!row(entry(active: true)).mayBeFiledAway)
        }

        @Test("A skip settles that question here, and the next one is raised again")
        func skipped() {
            var cache = SessionRowModelCache()
            func cached(_ entry: SessionEntry) -> SessionRowState {
                cache.model(
                    for: entry, unreachable: false, unread: false, saved: false, pinned: false,
                    presence: .unobserved, observedAt: nil, now: Self.now
                ).state
            }
            #expect(cached(entry()) == .awaitingApproval)
            SkippedQuestions.note("toolu_1")
            #expect(cached(entry()) == .idle)
            #expect(board(entry()).needsYou.isEmpty)
            #expect(cached(entry(asks: AskedQuestion(id: "toolu_2", text: "And how long?"))) == .awaitingApproval)
        }

        @Test("The skips kept are the newest two hundred")
        func bounded() {
            for number in 0..<(SkippedQuestions.limit + 5) { SkippedQuestions.note("toolu_\(number)") }
            SkippedQuestions.note("toolu_10")
            #expect(!SkippedQuestions.contains("toolu_4"))
            #expect(SkippedQuestions.contains("toolu_5"))
            #expect(SkippedQuestions.contains("toolu_10"))
            #expect(UserDefaults.standard.stringArray(forKey: SkippedQuestions.storageKey)?.count == SkippedQuestions.limit)
        }

        @Test("The board counts it as waiting and sends its answer to the chat")
        func onTheBoard() throws {
            let read = board(entry())
            #expect(read.sentence == "1 needs you")
            #expect(read.running == 1 && read.watched == 0)
            #expect(read.machines.map(\.running) == [1])
            let card = try #require(read.needsYou.first)
            #expect(card.ask.id == "toolu_1" && !card.ask.isApproval && card.ask.options.isEmpty)
            #expect(card.ask.lead == "Which store should it use?")
            #expect(card.ask.since == entry().session.updatedAt)
        }

        @Test("Once the board has read the chat, the chat is what it goes by")
        func theChatOutranksTheListing() {
            #expect(board(entry(), facts: facts(asking: false)).needsYou.isEmpty)
            #expect(board(entry(), facts: facts(asking: true)).needsYou.map(\.ask.options) == [["Redis"]])
        }
    }
}
