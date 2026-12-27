#if DEBUG
    import CodingAgentKit
    import TailscodeCore
    import UIKit

    /// A chat that sent work to many agents, put in place of a demo transcript so the page can be
    /// measured and photographed with no server behind it. `TAILSCODE_STAGE_AGENTS=<count>[:<kind>]`
    /// writes that many `Agent` calls, eight to a turn, each with the long prompt it was sent with
    /// and what it answered, and lists the agents they started, in one of the ways of ``Kind``.
    @MainActor
    enum ChatAgentStaging {
        enum Kind: String {
            /// All finished, which is what a stage with no kind named is.
            case done
            /// Every third one still at work, each sent off at its own moment, so each counts its seconds
            /// on its own beat.
            case live
            /// `live`, with each of those taking a step every second, as often as a server tells of them.
            case working
            /// `done`, with an answer being written under the cards, thirty words a second.
            case growing
            /// `working`, with the answer written in the message that sent the last eight, which is how
            /// a server of Claude Code hands over a turn that is running.
            case writing

            var isLive: Bool { self == .live || self == .working || self == .writing }
            var takesSteps: Bool { self == .working || self == .writing }
            var isWritten: Bool { self == .growing || self == .writing }
        }

        private static let plan: (count: Int, kind: Kind)? = {
            guard let raw = ProcessInfo.processInfo.environment["TAILSCODE_STAGE_AGENTS"] else { return nil }
            let parts = raw.split(separator: ":").map(String.init)
            guard let count = parts.first.flatMap(Int.init), count > 0 else { return nil }
            return (count, parts.count > 1 ? Kind(rawValue: parts[1]) ?? .done : .done)
        }()

        private static let perTurn = 8
        private static let origin = Date().addingTimeInterval(-6 * 3600 - 900)
        private static let messages: [ChatMessage] =
            plan.map { conversation(of: $0.count, live: $0.kind.isLive) } ?? []
        private static let began = Date()

        static func agents() -> [SubagentSummary]? {
            guard let plan else { return nil }
            let taken = plan.kind.takesSteps ? Int(Date().timeIntervalSince(began)) : 0
            return (0..<plan.count).map { index in
                let live = plan.kind.isLive && index % 3 == 2
                return SubagentSummary(
                    id: "staged-agent-\(index)", title: title(index), agentType: index % 5 == 4 ? "Explore" : "bulk",
                    toolUseID: "staged-call-\(index)",
                    updatedAt: live ? Date() : origin.addingTimeInterval(Double(index) * 20),
                    isActive: live, isCompleted: !live,
                    startedAt: live
                        ? began.addingTimeInterval(-60 - Double(index) * 7.31)
                        : origin.addingTimeInterval(Double(index) * 20 - 240),
                    toolCount: 14 + index % 9 + (live ? taken : 0),
                    currentTool: live ? tools[(index + taken) % tools.count] : nil)
            }
        }

        static func staged(_ state: ConversationState) -> ConversationState {
            guard let plan else { return state }
            var staged = state
            staged.messages = messages
            staged.pendingPermissions = []
            staged.pendingQuestions = []
            staged.hasLoadedTranscript = true
            staged.status = plan.kind.isLive || plan.kind.isWritten ? .running : .idle
            switch plan.kind {
            case .growing: staged.messages.append(answer(id: "staged-answer-growing", under: [], at: began))
            case .writing:
                if let work = messages.dropLast().last {
                    staged.messages = messages.dropLast(2) + [answer(id: work.id, under: work.parts, at: work.createdAt)]
                }
            case .done, .live, .working: break
            }
            return staged
        }

        /// Offers the chat its state thirty times a second while an answer is being written, which is
        /// what a stream's words do to it, and hands it the agents again every second while they are at
        /// work.
        static func drive(_ chat: ChatViewController) {
            guard let plan else { return }
            if plan.kind.isWritten { repeating(every: .milliseconds(33), on: chat) { $0.offer($0.viewModel.state) } }
            guard plan.kind.takesSteps else { return }
            repeating(every: .seconds(1), on: chat) { chat in
                guard let agents = agents() else { return }
                chat.viewModel.trackedSubagents = agents
                chat.viewModel.onSubagentsChange?()
            }
        }

        private static func repeating(
            every pause: Duration, on chat: ChatViewController, _ act: @escaping @MainActor (ChatViewController) -> Void
        ) {
            Task { [weak chat] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: pause)
                    guard let chat else { return }
                    act(chat)
                }
            }
        }

        /// The answer as far as the clock has written it, after what its message already holds.
        private static func answer(id: String, under parts: [MessagePart], at date: Date) -> ChatMessage {
            let words = min(900, Int(Date().timeIntervalSince(began) * 30))
            let written = (0..<max(1, words)).map { index in
                prose[index % prose.count] + (index % 40 == 39 ? "\n\n" : " ")
            }.joined()
            return ChatMessage(
                id: id, role: .assistant, agentType: .claudeCode,
                parts: parts + [MessagePart(id: "written", kind: .text(written))], createdAt: date,
                isStreaming: true, modelID: "claude-fable-5")
        }

        private static func conversation(of count: Int, live: Bool) -> [ChatMessage] {
            var messages: [ChatMessage] = []
            var next = 0
            var turn = 0
            while next < count {
                let at = origin.addingTimeInterval(Double(turn) * 900)
                messages.append(
                    ChatMessage(
                        id: "staged-ask-\(turn)", role: .user, agentType: .claudeCode,
                        parts: [MessagePart(id: "t", kind: .text(asks[turn % asks.count]))], createdAt: at,
                        completedAt: at))
                let calls = (next..<min(count, next + perTurn)).map { index in
                    MessagePart(id: "c\(index)", kind: .tool(call(index, live: live && index % 3 == 2)))
                }
                messages.append(
                    ChatMessage(
                        id: "staged-work-\(turn)", role: .assistant, agentType: .claudeCode,
                        parts: [MessagePart(id: "t", kind: .text(openings[turn % openings.count]))] + calls,
                        createdAt: at.addingTimeInterval(6), completedAt: at.addingTimeInterval(300),
                        modelID: "claude-fable-5"))
                messages.append(
                    ChatMessage(
                        id: "staged-answer-\(turn)", role: .assistant, agentType: .claudeCode,
                        parts: [MessagePart(id: "t", kind: .text(closings[turn % closings.count]))],
                        createdAt: at.addingTimeInterval(310), completedAt: at.addingTimeInterval(330),
                        modelID: "claude-fable-5"))
                next += perTurn
                turn += 1
            }
            return messages
        }

        private static func call(_ index: Int, live: Bool) -> ToolCall {
            ToolCall(
                id: "staged-call-\(index)", name: "Agent", status: live ? .running : .completed,
                input: .object([
                    "description": .string(title(index)), "subagent_type": .string("bulk"),
                    "prompt": .string(String(repeating: brief, count: 12)),
                ]),
                output: live ? nil : index % 4 == 3 ? report(index) : receipt(index))
        }

        private static func title(_ index: Int) -> String {
            "Translate onboarding: \(languages[index % languages.count])"
        }

        private static func receipt(_ index: Int) -> String {
            """
            The catalog holds all 214 keys in both languages, the plural forms follow each language's own \
            rules, and scripts/check-catalog.sh passes. (Agent \(index + 1) of the fan-out, file \
            /Users/demo/dev/pulse-ios/Localizable.xcstrings.)
            """
        }

        private static func report(_ index: Int) -> String {
            let table = (0..<40).map { "| onboarding.step\($0).title | translated | 0 warnings |" }.joined(separator: "\n")
            return "## Done\n\n\(brief)\n\n| Key | State | Notes |\n| --- | --- | --- |\n\(table)\n\n"
                + String(repeating: brief + "\n\n", count: 10)
        }

        private static let languages = [
            "Danish, Norwegian", "Swedish, Icelandic", "German, Dutch", "French, Italian", "Finnish, Polish",
            "Japanese, Korean", "both Chinese scripts", "Spanish, Portuguese", "Turkish, Greek", "Czech, Hungarian",
        ]
        private static let tools = ["Read", "Edit", "Bash", "Grep"]
        private static let brief =
            "Translate every key under onboarding into the two languages named, keep placeholders and markdown as "
            + "they are, follow the glossary in docs/glossary.md, and run the catalog check before reporting back. "
        private static let asks = [
            "Translate the onboarding into every language we ship.", "Do the same for the settings screen.",
            "Now the store listing, all of it.", "One more pass over the plurals, please.",
        ]
        private static let openings = [
            "I'll split the catalog by language pair and send one agent to each, then check the merged file.",
            "Same split as before. Each agent gets the glossary and its own two languages.",
        ]
        private static let closings = [
            """
            All eight are back. The merged catalog has **214 keys in 16 languages** and `check-catalog.sh` passes.

            - Two strings were too long for the smallest phone in German, so I shortened them.
            - Polish needed a third plural form for `onboarding.days`.
            """,
            "Every pair reported back clean, and the merged file is committed.",
        ]
        private static let prose = [
            "The", "merged", "catalog", "keeps", "every", "placeholder", "where", "it", "was,", "and", "the",
            "check", "reads", "both", "plural", "forms", "before", "it", "passes.",
        ]
    }

    extension ChatViewController {
        /// Sets a staged page going once the chat is up.
        func driveStaging() {
            ChatPictureStaging.drive(self)
            ChatAgentStaging.drive(self)
        }
    }
#endif
