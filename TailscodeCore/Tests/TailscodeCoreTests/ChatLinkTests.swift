import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let mac = PeerServerRef(id: "mac-id", name: "mac")
private let arch = PeerServerRef(id: "arch-id", name: "arch", address: "http://arch:4098")
private let old = PeerServerRef(id: "old-id", name: "old", address: "http://old:4098")
private let noon = Date(timeIntervalSince1970: 1_800_000_000)

private let filmID = "2F3B43A7-48F6-4FF5-AD6F-DED284F0D7D7"

private func entry(
    _ id: String, _ title: String, on server: PeerServerRef = mac, model: String? = "claude-opus-4-8",
    minutesAgo: Double = 10, working: Bool = false, archived: Bool = false, askedBy: PeerAskedBy? = nil
) -> SessionEntry {
    var session = AgentSession(
        id: id, agentType: .claudeCode, title: title, directory: "/w", createdAt: noon,
        updatedAt: noon.addingTimeInterval(-minutesAgo * 60), isActive: working, model: model,
        modelProviderID: "anthropic")
    session.archived = archived
    session.askedBy = askedBy
    return SessionEntry(
        profileID: server.id, profileName: server.name, host: server.name, backendType: .claudeCode, session: session)
}

private let servers = [
    PeerServerCatalog(server: mac, models: [], takesCalls: true, takesChats: true),
    PeerServerCatalog(server: arch, models: [], takesCalls: true, takesChats: true),
    PeerServerCatalog(server: old, models: [], takesCalls: true),
]

private let entries = [
    entry("self", "Write the store page"),
    entry(filmID, "Pixie marketing film", on: arch, minutesAgo: 120),
    entry("b0000000", "Pixie store page", minutesAgo: 30),
    entry("c0000000", "Fix the parser", minutesAgo: 5),
    entry("d0000000", "Pixel shaders for the lake", minutesAgo: 60, working: true),
    entry("e0000000", "Pick a font", minutesAgo: 1, archived: true),
    entry("f0000000", "Pitch deck", on: old, minutesAgo: 2),
    entry("a1000000", "", minutesAgo: 3),
    entry("a2000000", "Pixie helper", askedBy: PeerAskedBy(machine: "mac", sessionID: "x", title: "t", model: "Opus", run: "r")),
    entry("a3000000", "Pine on a stranger", on: PeerServerRef(id: "gone", name: "gone")),
]

private let chats = PeerCandidates.chats(entries, servers: servers, asking: "self")

private func titles(_ query: String) -> [String] {
    PeerMention.answer(query, in: [], chats: chats).chats.map(\.candidate.title)
}

private func chat(_ title: String) -> PeerCandidate { chats.first { $0.title == title }! }

@Suite struct ChatLinkTests {
    @Test func aChatIsNeverOfferedToItselfNorFromAServerNobodyHolds() {
        #expect(!chats.contains { $0.chip.chat?.sessionID == "self" || $0.title.hasPrefix("Pine") })
        #expect(chats.count == entries.count - 2)
        let device = entry("dev", "Private", on: PeerServerRef(id: DeviceChat.profileID, name: "Phone"))
        let catalog = PeerServerCatalog(
            server: PeerServerRef(id: DeviceChat.profileID, name: "Phone"), models: [], takesCalls: true, takesChats: true)
        #expect(PeerCandidates.chats([device], servers: [catalog], asking: nil).isEmpty)
    }

    @Test func aloneOffersTheOnesAtWorkThenTheOnesThatMovedLast() {
        #expect(titles("") == ["Pixel shaders for the lake", "Fix the parser", "Pixie store page"])
    }

    @Test func lettersFindTheStartOfAnyWordInATitle() {
        #expect(titles("pixie") == ["Pixie store page", "Pixie marketing film"])
        #expect(titles("mark") == ["Pixie marketing film"])
        #expect(titles("pixie-mark") == ["Pixie marketing film"])
        #expect(titles("arser").isEmpty)
        #expect(titles("src/pixie").isEmpty)
        #expect(titles("pi").count == PeerMention.chatGlance)
        #expect(titles("pick") == ["Pick a font"])
        #expect(titles("new").isEmpty)
        #expect(titles("helper").isEmpty)
    }

    @Test func aServerThatCannotLinkSaysSoAndIsNotPicked() {
        let row = PeerMention.answer("pitch", in: [], chats: chats).chats.first?.candidate
        #expect(row?.pickable == false && row?.tone == .dimmed)
        #expect(row?.note(now: noon) == "old's server needs 1.96 to link chats")
        #expect(chat("Pixie marketing film").note(now: noon) == "2h ago · Opus 4.8 · arch" || chat("Pixie marketing film").note(now: noon).hasSuffix("arch"))
        #expect(chat("Pixel shaders for the lake").note(now: noon).hasPrefix("Working"))
    }

    @Test func aFileWhoseNameTheLettersBeginStaysFirst() {
        func files(_ names: String...) -> MentionAnswer {
            MentionAnswer(sections: [
                MentionSection(title: .files, rows: names.map { MentionRow(entry: MentionEntry(path: $0, isDirectory: false)) })
            ])
        }
        let film = PeerMention.answer("mark", in: [], chats: chats)
        #expect(!film.chatsLead(over: files("docs/Markdown.swift"), query: "mark"))
        #expect(film.chatsLead(over: files("docs/Bookmarks.swift"), query: "mark"))
        let pixie = PeerMention.answer("pixie", in: [], chats: chats)
        #expect(pixie.chatsLead(over: files("Pixie.swift"), query: "pixie"))
        #expect(PeerMention.answer("", in: [], chats: chats).chatsLead(over: files("a.swift"), query: ""))
    }

    @Test func theChipShowsAShortTitleAndSendsTheWholeOne() {
        let long = "A very long conversation about the marketing film for Pixie"
        #expect(PeerChip.cut("Pixie marketing film") == "Pixie marketing film")
        #expect(PeerChip.cut(long) == "A very long conversation…")
        #expect(PeerChip.cut(String(repeating: "x", count: 60)).count == PeerChip.titleLimit)
        var chip = chat("Pixie marketing film").chip
        #expect(PeerChip.handles([chip]) == ["pixie-marketing-film"])
        chip.name = long
        chip.chat?.title = long
        #expect(PeerChip.handles([chip]) == ["a-very-long-conversation"])
        #expect(PeerChip.handles([PeerChip(name: "!!", model: "m", label: "m", server: mac, chat: PeerChatRef(sessionID: "1", title: "!!"))]) == ["peer"])
        let roster = PeerChip.roster([chip], grants: ["arch-id": "g"])
        #expect(roster[0].name == long && roster[0].chat?.sessionID == filmID && roster[0].role == .ask)
        #expect(roster[0].grant == "g" && roster[0].copies == nil)
        #expect(chip.faceName == chip.label)
    }

    @Test func aChatPickedTwiceIsOneChip() {
        let film = chat("Pixie marketing film").chip
        let again = PeerChip.adding(film, to: [film])
        #expect(again.chips == [film] && again.merged == 0)
        #expect(PeerChip.adding(chat("Fix the parser").chip, to: [film]).chips.count == 2)
    }

    @Test func aServerIsAskedOnceForItsRunsAndItsChats() {
        let model = PeerChip(name: "Astra", model: "codex/astra", label: "Astra", server: arch)
        let roster = PeerChip.roster([model, chat("Pixie marketing film").chip, chat("Fix the parser").chip])
        let asks = PeerChip.chatsByServer(roster)
        #expect(asks.map(\.server.id) == ["arch-id"])
        #expect(asks.first?.chats == [filmID])
    }

    @Test func aDraftKeepsItsChats() {
        let film = chat("Pixie marketing film").chip
        let kept = PeerMark.draft("Look at @pixie-marketing-film please", chips: [film])
        let opened = PeerMark.undraft(kept)
        #expect(opened.words == "Look at @pixie-marketing-film please")
        #expect(opened.chips.first?.chip == film && opened.chips.first?.start == 8)
    }

    @Test func oneLineSaysWhatMayBeDone() {
        let film = chat("Pixie marketing film").chip
        let parser = chat("Fix the parser").chip
        func lines(_ chips: [PeerChip], working: Set<String> = []) -> [String] {
            PeerLine.lines(chips, facts: PeerLineFacts(lead: "Opus", chips: chips, catalogs: servers, working: working)).map(\.text)
        }
        #expect(lines([film]) == ["⇄ Opus can read and ask Pixie marketing film"])
        #expect(lines([film], working: [filmID]) == ["⇄ Opus can read and ask Pixie marketing film · a question waits until it is free"])
        #expect(lines([film, parser]) == ["⇄ Opus can read and ask Pixie marketing film and Fix the parser"])
        let astra = PeerChip(name: "Astra", model: "codex/astra", label: "Astra", server: arch)
        #expect(lines([film, astra]) == ["◆ Opus leads · Astra on arch · this message only", "⇄ Opus can read and ask Pixie marketing film"])
        let facts = PeerLineFacts(lead: "Opus", chips: [film], catalogs: servers)
        #expect(!PeerLine.blocksSend(facts))
    }
}

@Suite struct ChatLinkPasteTests {
    private func read(_ text: String) -> String? {
        ChatLinkPaste.read(text, chats: chats)?.map { piece in
            switch piece {
            case .words(let words): words
            case .chat(let chat): "[\(chat.title)]"
            }
        }.joined(separator: "|")
    }

    @Test func anIDBecomesTheChatItNames() {
        #expect(read(filmID) == "[Pixie marketing film]")
        #expect(read("  \(filmID.lowercased())\n") == "[Pixie marketing film]")
        #expect(read("tailscode://session/\(filmID)") == "[Pixie marketing film]")
        #expect(read("tailscode://session/\(filmID)?profile=arch-id") == "[Pixie marketing film]")
        #expect(read("use what session \(filmID), made") == "use what session |[Pixie marketing film]|, made")
        #expect(read("(see `\(filmID)`).") == "(see |[Pixie marketing film]|).")
        #expect(read("\(filmID) c0000000") == "[Pixie marketing film]| |[Fix the parser]")
        #expect(read("a1000000") == "[New conversation]")
    }

    @Test func anythingElseStaysWords() {
        #expect(read("~/.tailscode-server/conversations/\(filmID)") == nil)
        #expect(read("id=\(filmID)") == nil)
        #expect(read("\(filmID)-copy") == nil)
        #expect(read("9F3B43A7-48F6-4FF5-AD6F-DED284F0D7D7") == nil)
        #expect(read("self") == nil)
        #expect(read("f0000000") == nil)
        #expect(read("one\n\(filmID)") == nil)
        #expect(read(String(repeating: "word ", count: 90) + filmID) == nil)
        #expect(read("") == nil)
        #expect(ChatLinkPaste.read(filmID, chats: []) == nil)
    }

    @Test func onlyAPasteWithAKnownIDWaitsForTheServers() {
        #expect(ChatLinkPaste.mayName("session \(filmID.lowercased())", among: entries))
        #expect(!ChatLinkPaste.mayName("9F3B43A7-48F6-4FF5-AD6F-DED284F0D7D7", among: entries))
        var asked = false
        func listed() -> [SessionEntry] {
            asked = true
            return entries
        }
        #expect(!ChatLinkPaste.mayName("fix it now", among: listed()) && !asked)
    }

    @Test func aChatsLinkOpensThatChatAndNothingElse() {
        let film = PeerChatRef(sessionID: filmID, title: "Pixie film")
        #expect(PeerChatRef.sessionID(in: URL(string: film.link)!) == filmID)
        #expect(PeerChatRef.sessionID(in: URL(string: film.link + "?profile=a")!) == filmID)
        for other in ["https://session/x", "tailscode://pair?key=x", "tailscode://session/", "tailscode://session"] {
            #expect(PeerChatRef.sessionID(in: URL(string: other)!) == nil)
        }
    }
}

@Suite struct ChatLinkReadingTests {
    @Test func aSentMessageShowsTheTitleWhereTheChipStood() {
        let split = PeerMark.split("""
            Use the stills from @pixie-marketing-film and ask @opus.

            <peers lead="Opus" machine="mac">
            @pixie-marketing-film: the chat "Pixie "on" film, session two" on arch, run by Opus, folder /w, session \(filmID)
            @opus: Opus on mac, role work
            </peers>
            """)
        #expect(split.spans.map(\.shown) == ["Pixie \"on\" film, session…", "@opus"] || split.spans.first?.chat?.sessionID == filmID)
        #expect(split.spans.map(\.chat?.sessionID) == [filmID, nil])
        #expect(split.roster.map { $0.chat?.title } == ["Pixie \"on\" film, session two", nil])
    }

    @Test func aQuestionNamesTheChatThatAsks() {
        let split = PeerMark.split("""
            <peer-task lead="Opus" chat="Pixie store page" machine="mac" role="ask" run="film#1" kind="chat" session="s-1">
            Another conversation asks.
            </peer-task>

            Where are the stills?
            """)
        #expect(split.task?.isAsk == true && split.task?.session == "s-1")
        #expect(split.words == "Where are the stills?")
        #expect(split.task.map(PeerReading.asks) == "Opus asks from “Pixie store page”")
        for (id, name) in [("claude-haiku-4-5", "Haiku"), ("haiku", "Haiku"), ("Opus", "Opus")] {
            let asked = PeerTaskHeader(lead: id, chat: "Pixie", machine: "mac", role: .ask, run: "r")
            #expect(PeerReading.asks(asked) == "\(name) asks from “Pixie”")
        }
        #expect(PeerMark.split("<peer-task lead=\"Opus\" run=\"r\">\nx\n</peer-task>\n\nGo").task?.isAsk == false)
    }

    @Test func aClientThatDrawsTheWordsItselfIsToldWhereTheTitlesAre() {
        let roster = [
            PeerRosterLine(handles: ["film"], facts: "", chat: PeerChatRef(sessionID: "s-1", title: "Pixie film 🎬")),
            PeerRosterLine(handles: ["opus"], facts: ""),
        ]
        let linked = PeerMark.linked("Ask @film, then @opus, then @film again. @films", roster: roster)
        #expect(linked.words == "Ask Pixie film 🎬, then @opus, then Pixie film 🎬 again. @films")
        let letters = Array(linked.words)
        #expect(linked.chats.count == 2)
        #expect(linked.chats.allSatisfy { String(letters[$0.start..<$0.start + $0.length]) == "Pixie film 🎬" })
        #expect(PeerMark.linked("@opus go", roster: [roster[1]]).words == "@opus go")
        let line = PeerRosterLine(
            handles: ["film"], facts: "the chat \"Film\" on arch, run by GPT-6.3 Astra, session s-1",
            chat: PeerChatRef(sessionID: "s-1", title: "Film"))
        #expect(line.chatChip?.shownName == "Film" && line.chatChip?.faceName == "GPT-6.3 Astra")
        #expect(roster[1].chatChip == nil)
        let sonnet = PeerRosterLine(
            handles: ["film"], facts: "the chat \"Film\" on arch, run by Sonnet, session s-1",
            chat: PeerChatRef(sessionID: "s-1", title: "Film"))
        #expect(sonnet.chatChip.flatMap { BrandMark.maker(id: $0.model, name: $0.faceName) } == .claude)
    }

    @Test func aWaitingQuestionIsReadableAndIsNotTheirsToRewrite() {
        let ask = """
            <peer-task lead="Opus" chat="Store page" machine="mac" role="ask" run="film#1" kind="chat" session="s-1">
            Another conversation asks.
            </peer-task>

            Where are the stills?
            """
        #expect(PeerMark.isAsk(ask) && !PeerMark.isAsk("Where are the stills?"))
        #expect(PeerMark.glance(ask) == "Opus asks from “Store page”: Where are the stills?")
        #expect(PeerMark.glance("Go on") == "Go on")
        let named = """
            Use @film for it.

            <peers lead="Opus" machine="mac">
            @film: the chat "Launch clip" on mac, run by Opus, session s-2
            </peers>
            """
        #expect(PeerMark.glance(named) == "Use Launch clip for it.")
        var state = ConversationState()
        state.queue = [QueuedPrompt(id: "q1", text: ask, kind: .prompt), QueuedPrompt(id: "q2", text: "Mine", kind: .prompt)]
        let display = QueueDisplay.make(
            state: state, local: SendQueue(), routing: QueueRouting(serverQueue: true, canEdit: true))
        #expect(display.rows.map(\.canEdit) == [false, true])
        #expect(display.rows.first?.title == PeerMark.glance(ask))
    }

    @Test func aCallToAChatIsSaidInWords() {
        func call(_ name: String, output: String?) -> ToolCall {
            ToolCall(
                id: "c", name: "mcp__tailscode__" + name, status: output == nil ? .running : .completed,
                input: .object(["chat": .string("@pixie-film")]), output: output)
        }
        #expect(PeerCallWords.reading(call("chat_read", output: nil)) == "Reading “pixie film”")
        #expect(PeerCallWords.reading(call("chat_read", output: "The chat \"Pixie film\" on arch, run by Opus.")) == "Read “Pixie film”")
        #expect(PeerCallWords.reading(call("chat_ask", output: "pixie-film#1: \"Pixie film\" has your question.")) == "Asked “Pixie film”")
        #expect(PeerCallWords.reading(call("peer_wait", output: nil)) == nil)
        #expect(AgentPlain.humanName("chat_read") == "chat read")
    }

    private func run(_ id: String, state: PeerRunState, chat: PeerChatRef?) -> PeerRun {
        PeerRun(
            run: id, handle: String(id.split(separator: "#")[0]), name: chat?.title ?? id, role: .ask, model: "claude-opus-4-8",
            machine: "mac", server: "mac-id", state: state, startedAt: noon, chat: chat)
    }

    @Test func aQuestionSitsAtTheAskThatNamesItsChat() {
        func call(_ id: String, _ name: String, chat: String? = nil, output: String? = nil) -> ToolCall {
            ToolCall(
                id: id, name: "mcp__tailscode__" + name, status: output == nil ? .running : .completed,
                input: chat.map { .object(["chat": .string($0)]) }, output: output)
        }
        let film = PeerChatRef(sessionID: filmID, title: "Pixie film")
        let store = PeerChatRef(sessionID: "s-2", title: "Store")
        let calls = [
            call("done", "chat_ask", chat: "@pixie-film", output: "pixie-film#1: \"Pixie film\" has your question."),
            call("refused", "chat_ask", chat: "@pixie-film", output: "pixie-film#3: \"Pixie film\" was not asked: it is stopped."),
            call("film", "chat_ask", chat: "Pixie film"),
            call("store", "chat_ask", chat: "@store"),
            call("start", "peer_start"),
        ]
        let seating = PeerSeat.seat(
            [
                run("pixie-film#1", state: .done, chat: film), run("pixie-film#2", state: .working, chat: film),
                run("pixie-film#3", state: .failed, chat: film), run("store#1", state: .starting, chat: store),
                run("astra#1", state: .starting, chat: nil),
            ], calls: calls)
        #expect(seating.byCall.mapValues { $0.map(\.run) } == [
            "done": ["pixie-film#1"], "refused": ["pixie-film#3"], "film": ["pixie-film#2"], "store": ["store#1"],
            "start": ["astra#1"],
        ])
        #expect(seating.unseated.isEmpty)
        #expect(PeerSeat.reads(call("r", "chat_read", chat: "@store")) && !PeerSeat.folds(call("r", "chat_read")))
        #expect(PeerSeat.starts(call("a", "chat_ask")) && PeerSeat.chat(of: call("a", "chat_ask", chat: "@store")) == "store")
    }

    @Test func aQuestionIsCountedAsOne() {
        let film = PeerChatRef(sessionID: filmID, title: "Pixie film")
        let asking = run("a#1", state: .working, chat: film)
        #expect(PeerReading.header(lead: "Opus", runs: [asking]) == "Opus · asking 1 chat")
        #expect(PeerReading.header(lead: "Opus", runs: [asking, run("b#1", state: .working, chat: nil)]) == "Opus · 2 peers working")
        #expect(PeerReading.group([asking, asking]) == "2 chats · 2 working")
        #expect(PeerReading.line(run("a#1", state: .waitingForTurn, chat: film), now: noon) == "Waits until this chat is free")
        #expect(PeerReading.chip(asking).family == ModelTint.family("claude-opus-4-8"))
    }

    @Test(.enabled(if: DemoWorld.linksDemoEnabled)) func theDemoStagesBothSides() async throws {
        let runs = try await DemoWorld.claude.subagents(for: DemoWorld.linkAskingID).compactMap(\.peer)
        let calls = try await DemoWorld.claude.messages(for: DemoWorld.linkAskingID).flatMap(\.parts).compactMap { part -> ToolCall? in
            if case .tool(let call) = part.kind { return call }
            return nil
        }
        let seating = PeerSeat.seat(runs, calls: calls)
        #expect(seating.byCall[DemoWorld.linkFirstCall]?.count == 1 && seating.byCall[DemoWorld.linkSecondCall]?.count == 1)
        #expect(seating.unseated.isEmpty)
    }
}
