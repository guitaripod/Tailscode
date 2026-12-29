import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct CleanUpdatesTests {
    private func message(
        _ id: String, _ text: String, role: MessageRole = .assistant, tools: Int = 0
    ) -> ChatMessage {
        var parts = (0..<tools).map { index in
            MessagePart(id: "\(id)-t\(index)", kind: .tool(ToolCall(id: "\(id)-c\(index)", name: "Bash", status: .completed)))
        }
        parts.append(MessagePart(id: "\(id)-x", kind: .text(text)))
        return ChatMessage(id: id, role: role, agentType: .claudeCode, parts: parts, createdAt: Date())
    }

    private var answer: ChatMessage {
        message(
            "answer", Array(repeating: "The sync now retries a dropped link with a capped backoff.", count: 8)
                .joined(separator: " "), tools: 12)
    }

    private func pings(_ prefix: String, _ count: Int) -> [ChatMessage] {
        (1...count).map { message("\(prefix)\($0)", "The builder's tests are at \($0) of 9; still waiting on its report.") }
    }

    private func read(
        _ messages: [ChatMessage], at level: CleanLevel = .briefing, turnOpen: Bool = false, workIsHeld: Bool = false
    ) -> CleanUpdates {
        CleanUpdates.read(messages, level: level, name: level.title, turnOpen: turnOpen, workIsHeld: workIsHeld)
    }

    private func note(_ id: String, _ outcome: TranscriptNote.Outcome = .completed) -> ChatMessage {
        ChatMessage(
            id: id, role: .system, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "\(id)/note",
                    kind: .note(TranscriptNote(.workFinished("Tour builder", work: .agent, outcome: outcome))))
            ], createdAt: Date())
    }

    @Test func wordsIronwitHoldsAreNeitherFoldedNorCounted() {
        let glanced = message("i2", "The rerun passes; three proofs left before the commit.", tools: 2)
        let messages = [message("q", "Go.", role: .user), answer, message("i1", "Waiting on the rerun."), glanced]
        #expect(read(messages).bars["i2"]?.folded == 1)
        #expect(read(messages, workIsHeld: true) == .none)
    }

    @Test func aRunSkipsTheLinesIronwitHoldsAndKeepsTheirNotes() {
        let glanced = message("p3", "Builder at 9 of 9.", tools: 2)
        let messages = [
            message("q", "Go.", role: .user), answer, note("n1"), message("p1", "Builder at 3 of 9."), note("n2"),
            message("p2", "Reading its output."), glanced,
        ]
        let updates = read(messages, workIsHeld: true)
        #expect(updates.hidden == ["n1", "p1", "n2"])
        #expect(updates.bars.keys.sorted() == ["p3"])
        #expect(updates.bars["p3"]?.folded == 1)
    }

    @Test func aMarkNeverHangsOnWordsThatWorkInTheSameTurnTakes() {
        let work = message("work", "Fixed the stall.", tools: 9)
        let messages = [
            message("q", "Go.", role: .user), answer, note("n1"), message("p1", "Builder at 3 of 9."), note("n2"),
            message("p2", "Now the fix."), work,
        ]
        #expect(read(messages).bars["p2"] != nil)
        #expect(read(messages, workIsHeld: true) == .none)
    }

    @Test func theReplyToThePersonStaysWhenItsTurnCameInSeveralMessages() {
        let messages = [
            message("q", "Go.", role: .user), message("m1", "Looking.", tools: 1),
            message("m2", "Done, the sync retries now.", tools: 2), note("n1"), message("p1", "Builder at 3 of 9."),
        ]
        #expect(read(messages, workIsHeld: true) == .none)
    }

    @Test func aTurnStillOpenKeepsTheNewestSettledLineOnThePage() {
        let messages = [
            message("q", "Go.", role: .user), answer, note("n1"), message("p1", "Builder at 3 of 9."), note("n2"),
            message("p2", "Reading its output."), message("p3", "Next"),
        ]
        #expect(read(messages, turnOpen: true, workIsHeld: true) == .none)
        #expect(read(messages, workIsHeld: true).hidden == ["n1", "p1", "n2", "p2"])
    }

    @Test func wordsAStepFollowedAreNoStatusLine() {
        let trailing = ChatMessage(
            id: "t", role: .assistant, agentType: .claudeCode,
            parts: [
                MessagePart(id: "x", kind: .text("Checking the build.")),
                MessagePart(id: "c", kind: .tool(ToolCall(id: "c", name: "Bash", status: .completed))),
            ], createdAt: Date())
        #expect(!CleanUpdates.isStatusLine(trailing))
        #expect(CleanUpdates.isStatusLine(message("s", "The build passes.", tools: 1)))
    }

    @Test func oneMarkOpensATidiedLineAndTheRunAboveIt() {
        let run = pings("z\(UUID().uuidString)", 3)
        let messages = [message("q", "Go.", role: .user), answer] + run
        let newest = run[2]
        let key = CleanUpdates.lastWords(of: newest) ?? ""
        let reading = { () -> CleanReading in
            CleanReading(
                chat: nil, surface: .regular, eligible: [], open: nil, isOn: true, staysHere: false,
                updates: self.read(messages), superseded: [])
        }
        let plain = reading().bar(under: .plain("words"), key: key, of: newest)
        #expect(plain?.line == "2 earlier updates")
        #expect(reading().bar(under: .plain("words"), key: "elsewhere", of: newest) == nil)
        #expect(reading().bar(under: .plain("words"), key: key, of: run[0]) == nil)

        func tidied() -> CleanBar? {
            let own = CleanBar(
                key: key, chat: "chat", level: .briefing, name: "Briefing", wordsBefore: 55, wordsAfter: 20,
                writer: nil, place: nil, unfolded: CleanUnfold.isOpen(key), writing: false, suggestion: nil, folded: 0)
            let shown = CleanShown(text: "words", bar: own, decisions: [])
            return reading().bar(under: shown, key: key, of: newest)
        }
        let folded = reading().stamp(of: newest)
        let both = tidied()
        #expect(both?.line == "Briefing · 55 → 20 words · 2 earlier updates")
        #expect(both.map(CleanMark.fits) == true)
        #expect(both.map { CleanMark.press(CleanMark.address($0)) } == true)
        #expect(CleanUnfold.isOpen(key))
        #expect(read(messages).hidden.isEmpty)
        #expect(tidied()?.unfolded == true)
        #expect(reading().stamp(of: newest) != folded)

        CleanUnfold.toggle(key, chat: nil, level: .briefing)
        #expect(tidied()?.unfolded == false)
        tidied()?.toggle()
        #expect(tidied()?.unfolded == true)
        tidied()?.toggle()
        #expect(!CleanUnfold.isOpen(key))
        #expect(read(messages).hidden.count == 2)
    }

    @Test func aFinishedReplyIsNeverTidiedToNothing() {
        let lines = [
            "Let me know if you want anything else.", "Done.", "Great, all good!",
            Array(repeating: "Let me know if you want anything else.", count: 7).joined(separator: " "),
            Array(repeating: "Great, happy to help with that!", count: 9).joined(separator: "\n\n"),
        ]
        for level in CleanLevel.allCases {
            let chat = "never-empty-\(level.rawValue)"
            CleanChatLevels.set(level, for: chat)
            defer { CleanChatLevels.set(nil, for: chat) }
            for (index, line) in lines.enumerated() {
                let shown = CleanTranscript.shown(
                    line, key: "\(chat):\(index)", chat: chat, surface: .small, isAnswer: true, sealed: true,
                    eligible: false)
                #expect(!shown.text.isEmpty, "\(level) \(index)")
            }
        }
    }

    @Test func aNoteThatJustLandedLeavesTheOpenTurnBeforeItAlone() {
        let messages = [
            message("q", "Go.", role: .user), answer, note("n1"), message("p1", "Builder at 3 of 9."), note("n2"),
            message("p2", "Reading its output."), note("n3"),
        ]
        #expect(read(messages, turnOpen: true, workIsHeld: true) == .none)
        #expect(read(messages, workIsHeld: true).hidden == ["n1", "p1", "n2"])
    }

    @Test func aRunOfStatusLinesReadsAsItsNewestLine() {
        let lines = pings("a", 5)
        let updates = read([message("q", "Rebuild the sync.", role: .user), answer] + lines)
        #expect(updates.hidden == Set(lines.dropLast().map(\.id)))
        let bar = updates.bars["a5"]
        #expect(bar?.folded == 4)
        #expect(bar?.line == "4 earlier updates")
        #expect(bar?.toggleTitle == "Show all")
        #expect(bar?.chat == nil)
        #expect(updates.bars.count == 1)
    }

    @Test func everyWordAndEditedFoldNothing() {
        let messages = [message("q", "Go.", role: .user), answer] + pings("b", 4)
        #expect(read(messages, at: .everyWord) == .none)
        #expect(read(messages, at: .edited) == .none)
        #expect(read(messages, at: .telegram).hidden.count == 3)
    }

    @Test func theReplyToThePersonNeverFolds() {
        let updates = read([message("q", "Status?", role: .user), message("short", "Still building."), message("c1", "Done building.")])
        #expect(updates == .none)
    }

    @Test func aQuestionALongReplyOrRealWorkEndsTheRun() {
        let asking = message("ask", "Both builds pass. Should I merge it into master now?")
        let long = message("long", Array(repeating: "The walk tests pass on every device I tried.", count: 8).joined(separator: " "))
        let work = message("work", "Fixed the stall.", tools: 9)
        let picture = ChatMessage(
            id: "pic", role: .assistant, agentType: .claudeCode,
            parts: [
                MessagePart(id: "pic-f", kind: .file(FileReference(path: "/tmp/shot.png"))),
                MessagePart(id: "pic-x", kind: .text("Here it is.")),
            ], createdAt: Date())
        let messages = [message("q", "Go.", role: .user), answer] + pings("d", 2) + [asking] + pings("e", 2) + [long]
            + pings("f", 2) + [work] + pings("g", 2) + [picture] + pings("h", 2)
        let updates = read(messages)
        #expect(updates.hidden == ["d1", "e1", "f1", "g1", "h1"])
        #expect(Set(updates.bars.keys) == ["d2", "e2", "f2", "g2", "h2"])
        #expect(updates.bars.values.allSatisfy { $0.folded == 1 && $0.line == "1 earlier update" })
    }

    @Test func aLineAfterAGlanceAtTheOutputStillFolds() {
        let glanced = message("i2", "The rerun passes; three proofs left before the commit.", tools: CleanUpdates.glances)
        let updates = read([message("q", "Go.", role: .user), answer, message("i1", "Waiting on the rerun."), glanced])
        #expect(updates.hidden == ["i1"])
    }

    @Test func theLineStillBeingWrittenStaysOut() {
        let lines = pings("j", 3)
        let updates = read([message("q", "Go.", role: .user), answer] + lines, turnOpen: true)
        #expect(updates.hidden == ["j1"])
        #expect(updates.bars["j2"]?.folded == 1)
    }

    @Test func anOpenedFoldShowsEveryLineAndOffersToCloseAgain() {
        let lines = pings("k", 3)
        let messages = [message("q", "Go.", role: .user), answer] + lines
        let key = read(messages).bars["k3"]?.key ?? ""
        #expect(key == "updates:k1")
        CleanUnfold.toggle(key, chat: nil, level: .briefing)
        defer { CleanUnfold.toggle(key, chat: nil, level: .briefing) }
        let opened = read(messages)
        #expect(opened.hidden.isEmpty)
        #expect(opened.bars["k3"]?.unfolded == true)
        #expect(opened.bars["k3"]?.toggleTitle == "Show less")
    }

    @Test func theNotesThatSetOffFoldedLinesFoldWithThemAndTheLastOneStays() {
        let messages = [message("q", "Go.", role: .user), answer, note("n0"), message("p1", "Builder at 3 of 9."), note("n1"),
            message("p2", "Builder at 6 of 9."), note("n2"), message("p3", "Builder at 9 of 9; reviewing next."), note("n3"),
            message("report", Array(repeating: "The review found nothing to change in the tour.", count: 8).joined(separator: " "))]
        let updates = read(messages)
        #expect(updates.hidden == ["n0", "p1", "n1", "p2", "n2"])
        #expect(updates.bars["p3"]?.folded == 2)
        #expect(read([message("q", "Go.", role: .user), answer, note("n0"), message("p1", "Builder at 3 of 9.")]) == .none)
    }

    @Test func aFailureAmongTheLinesIsNeverFolded() {
        let messages = [
            message("q", "Go.", role: .user), answer, note("n1"), message("p1", "Builder at 3 of 9."),
            note("n2", .failed), message("p2", "The builder failed; starting it again."),
        ]
        for workIsHeld in [false, true] {
            let updates = read(messages, workIsHeld: workIsHeld)
            #expect(updates.hidden == ["n1", "p1"])
            #expect(updates.bars["p2"]?.folded == 1)
        }
    }

    @Test func theRunKeepsItsKeyAsNewLinesArrive() {
        let before = read([message("q", "Go.", role: .user), answer] + pings("m", 2)).bars["m2"]?.key
        let after = read([message("q", "Go.", role: .user), answer] + pings("m", 4)).bars["m4"]?.key
        #expect(before == after)
    }
}
