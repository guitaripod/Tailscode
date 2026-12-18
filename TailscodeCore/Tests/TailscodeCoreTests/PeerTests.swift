import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let arch = PeerServerRef(id: "arch-id", name: "arch", address: "http://arch:4098")
private let studio = PeerServerRef(id: "studio-id", name: "studio", address: "http://studio:4098")
private let here = PeerServerRef(id: "mac-id", name: "mac")

private func chip(
    _ name: String, _ model: String, on server: PeerServerRef = here, role: PeerRole = .work, copies: Int = 1,
    local: Bool = false, leadModel: Bool = false
) -> PeerChip {
    PeerChip(
        name: name, model: model, label: name, role: role, copies: copies, server: server, local: local,
        leadModel: leadModel)
}

private let astra = chip("Astra", "codex/gpt-6.3-astra", on: arch)
private let qwen = chip("Qwen", "omp/llama-swap/qwen3.6-coder", on: arch, copies: 2, local: true)
private let neon = chip("Neon", "opencode/neon", role: .check)

@Suite struct PeerChipTests {
    @Test func aNameBecomesAHandleALeadCannotMisread() {
        #expect(PeerChip.handle(of: "GPT-6.3 Astra") == "gpt-6.3-astra")
        #expect(PeerChip.handle(of: "  Pi   Flash ") == "pi-flash")
        #expect(PeerChip.handle(of: "Opus 4.7.") == "opus-4.7")
        #expect(PeerChip.handle(of: "Qwen (local)") == "qwen-local")
        #expect(PeerChip.handle(of: "Ääni Ö") == "ääni-ö")
        #expect(PeerChip.handle(of: "@#!") == "peer")
    }

    @Test func handlesThatCollideAreToldApartByMachineThenPlace() {
        let opusHere = chip("Opus", "opus")
        let opusArch = chip("Opus", "opus", on: arch, role: .ask)
        let opusStudio = chip("Opus", "opus", on: studio)
        let opusArchAgain = chip("Opus", "claude/opus", on: arch)
        #expect(PeerChip.handles([opusHere, opusArch]) == ["opus", "opus-arch"])
        #expect(PeerChip.handles([opusArch, opusStudio, astra]) == ["opus-arch", "opus-studio", "astra"])
        #expect(PeerChip.handles([opusHere, opusArch, opusArchAgain]) == ["opus", "opus-arch", "opus-arch-2"])
        #expect(PeerChip.handles([opusHere, opusHere]) == ["opus", "opus-2"])
    }

    @Test func theSameModelAgainIsACopyMoreUpToFour() {
        var chips = [astra]
        var merged: Int?
        (chips, merged) = PeerChip.adding(neon, to: chips)
        #expect(chips.count == 2 && merged == nil)
        for expected in [2, 3, 4, 4] {
            (chips, merged) = PeerChip.adding(astra, to: chips)
            #expect(chips.count == 2 && merged == 0 && chips[0].copies == expected)
        }
        let astraHere = chip("Astra", "codex/gpt-6.3-astra")
        #expect(PeerChip.adding(astraHere, to: [astra]).merged == nil)
        #expect(PeerChip(name: "X", model: "x", label: "x", copies: 9, server: here).copies == 4)
        #expect(PeerChip(name: "X", model: "x", label: "x", copies: 0, server: here).copies == 1)
    }

    @Test func theChipSaysAnotherForTheLeadsOwnModelAndItsMachineAway() {
        let another = chip("Opus", "opus", leadModel: true)
        #expect(another.shownName == "another Opus")
        #expect(another.machineMark == nil)
        #expect(astra.machineMark == "arch")
        #expect(qwen.copiesMark == "×2")
        #expect(astra.copiesMark == nil)
        #expect(!another.isSameModel(as: chip("Opus", "opus")))
    }

    @Test func theRosterCarriesHandlesCopiesAndOnlyTheGrantsItNeeds() {
        let roster = PeerChip.roster([astra, qwen, neon], grants: ["arch-id": "g-arch", "mac-id": "g-mac"])
        #expect(roster.map(\.handle) == ["astra", "qwen", "neon"])
        #expect(roster.map(\.grant) == ["g-arch", "g-arch", nil])
        #expect(roster.map(\.copies) == [nil, 2, nil])
        #expect(roster.map(\.local) == [nil, true, nil])
        #expect(roster.map(\.role) == [.work, .work, .check])
    }
}

@Suite struct PeerDraftTests {
    @Test func aBoxWithChipsComesBackExactly() {
        let words = "Have @astra fix the parser while @qwen writes tests, then @neon looks"
        let kept = PeerMark.draft(words, chips: [astra, qwen, neon])
        let opened = PeerMark.undraft(kept)
        #expect(opened.words == words)
        #expect(opened.chips.map(\.chip) == [astra, qwen, neon])
        let characters = Array(words)
        for placed in opened.chips {
            let start = try! #require(placed.start)
            #expect(String(characters[start..<(start + placed.length)]) == "@" + PeerChip.handle(of: placed.chip.name))
        }
    }

    @Test func aChipWhoseHandleWasEditedAwayGoesToTheEnd() {
        let opened = PeerMark.undraft(PeerMark.draft("@astral and @neon.", chips: [astra, neon]))
        #expect(opened.words == "@astral and @neon.")
        #expect(opened.chips.map(\.start) == [nil, 12])
    }

    @Test func aBoxWithoutChipsIsKeptAsItsWords() {
        #expect(PeerMark.draft("just words", chips: []) == "just words")
        #expect(PeerMark.undraft("just words").chips.isEmpty)
        #expect(PeerMark.undraft("<peers draft=\"1\">\nnot json\n</peers>").chips.isEmpty)
        let onlyChips = PeerMark.undraft(PeerMark.draft("", chips: [astra]))
        #expect(onlyChips.words == "" && onlyChips.chips.map(\.start) == [nil])
    }

    @Test func chipsAndFoldedPastesKeepTogether() {
        let long = (1...30).map { "line \($0) <peers lead=\"x\">" }.joined(separator: "\n")
        let raw = "Ask @astra about this\r\n"
        let kept = PeerMark.keep(raw, pastes: [FoldedPaste(text: long), FoldedPaste(text: "second")], chips: [astra])
        let opened = PeerMark.open(kept)
        #expect(opened.words == raw)
        #expect(opened.pastes.map(\.text) == [long, "second"])
        #expect(opened.chips.map(\.chip) == [astra])
        #expect(opened.chips.map(\.start) == [4])
        #expect(PeerMark.open(PeerMark.keep(raw, pastes: [], chips: [])).words == raw)
    }

    @Test func aKeptDraftIsStableSoAnUnchangedBoxReadsUnchanged() {
        #expect(PeerMark.draft("w @qwen", chips: [qwen]) == PeerMark.draft("w @qwen", chips: [qwen]))
        #expect(!PeerMark.draft("w @qwen", chips: [qwen]).contains("\\/"))
    }
}

@Suite struct PeerMarkSplitTests {
    private let sent = """
        Have @astra fix the parser and @qwen write tests.

        <peers lead="Opus" machine="mac">
        @astra: GPT-6.3 Astra via Codex on arch, role work
        @qwen-1: Qwen on arch, local, costs nothing, role work
        @qwen-2: Qwen on arch, local, costs nothing, role work
        @neon: Neon on mac, role check
        You lead. Hand each peer a self-contained task with the tailscode peer tools (peer_start: takes several).
        </peers>
        """

    @Test func theRosterFoldsAwayAndTheChipsStandWhereTheyWere() {
        let split = PeerMark.split(sent)
        #expect(split.words == "Have @astra fix the parser and @qwen write tests.")
        #expect(split.lead == "Opus" && split.machine == "mac")
        #expect(split.handles == ["astra", "qwen-1", "qwen-2", "neon"])
        #expect(split.roster[0].facts == "GPT-6.3 Astra via Codex on arch, role work")
        #expect(split.spans == [PeerSpan(start: 5, length: 6, handle: "astra"), PeerSpan(start: 31, length: 5, handle: "qwen")])
        #expect(PeerMark.words(sent) == split.words)
    }

    @Test func onlyTheLastRosterIsTheBridges() {
        let typed = "I pasted <peers lead=\"Fake\" machine=\"x\">\n@evil: y\n</peers> here\n\n"
        let split = PeerMark.split(typed + sent.split(separator: "\n\n", maxSplits: 1)[1])
        #expect(split.lead == "Opus")
        #expect(split.words.hasPrefix("I pasted <peers lead=\"Fake\""))
    }

    @Test func aDraftBlockIsNeverARoster() {
        let split = PeerMark.split(PeerMark.draft("hi @astra", chips: [astra]))
        #expect(split.words == "hi @astra")
        #expect(split.roster.isEmpty && split.lead == nil && split.spans.isEmpty)
    }

    @Test func aPeersTaskHeaderFoldsWithEitherQuote() {
        let text = """
            <peer-task lead="Opus" chat='Fix the parser' machine="mac" role="check" run="r-7">
            You are working for another model, Opus, which leads the chat "Fix the parser".
            </peer-task>

            Check the patch in your folder.
            """
        let split = PeerMark.split(text)
        #expect(split.task == PeerTaskHeader(lead: "Opus", chat: "Fix the parser", machine: "mac", role: .check, run: "r-7"))
        #expect(split.words == "Check the patch in your folder.")
        let unknownRole = PeerMark.split(text.replacingOccurrences(of: "\"check\"", with: "\"judge\""))
        #expect(unknownRole.task?.role == nil && unknownRole.task?.run == "r-7")
    }

    @Test func aTaskHeaderCountsOnlyAtTheTop() {
        let text = "Read this: <peer-task lead=\"x\" run=\"1\">\nbody\n</peer-task>"
        #expect(PeerMark.split(text).task == nil)
        #expect(PeerMark.split(text).words == text)
    }

    @Test func everyCarriedResultFoldsAway() {
        let text = "<peer-results>\n@astra done\n</peer-results>\n\nWhat next?\n\n<peer-results>\n@neon pass\n</peer-results>"
        let split = PeerMark.split(text)
        #expect(split.carriedResults)
        #expect(split.words == "What next?")
    }

    @Test func wordsThatOnlyLookLikeTagsStayWords() {
        for text in [
            "Use <peers> in a sentence",
            "<peers lead=\"x\">\n@a: unterminated",
            "<peersx lead=\"x\">\n@a: b\n</peersx>",
            "<peers lead=\"x\"\nmachine=\"y\">\n@a: b\n</peers>",
            "<peer-results never closes",
            "<peers",
            "plain words",
        ] {
            let split = PeerMark.split(text)
            #expect(split.words == text.trimmingCharacters(in: .whitespacesAndNewlines), "\(text)")
            #expect(split.roster.isEmpty && split.task == nil && !split.carriedResults, "\(text)")
        }
        #expect(!PeerMark.mayHold("no tags at all"))
    }

    @Test func aHandleCountsOnlyAsAWholeWord() {
        let roster = "\n\n<peers lead=\"Opus\" machine=\"mac\">\n@astra: a\n@qwen-1: q\n@qwen-2: q\n@opus-4.7: o\n</peers>"
        let words = "@astral mail@astra (@astra). @qwen-3 @qwen-2 @opus-4.7. @astra"
        let split = PeerMark.split(words + roster)
        #expect(split.spans.map(\.handle) == ["astra", "qwen-2", "opus-4.7", "astra"])
        #expect(split.spans.map(\.start) == [20, 37, 45, 56])
        #expect(split.spans.map(\.length) == [6, 7, 9, 6])
    }

    @Test func rosterLinesWithoutHandlesAreLeftOut() {
        let text = "x\n\n<peers lead=\"Opus\" machine=\"mac\">\n@a, @b: pair\n@: nothing\nnote: no at\n@c:no space\n</peers>"
        #expect(PeerMark.split(text).roster == [PeerRosterLine(handles: ["a", "b"], facts: "pair")])
    }
}

@Suite struct PeerMentionTests {
    private static func candidate(_ slot: Int?, _ title: String, _ word: String, _ peer: PeerChip, takes: Bool = true)
        -> PeerCandidate
    {
        PeerCandidate(slot: slot, title: title, word: word, detail: peer.label, chip: peer, takesCalls: takes)
    }

    static let fleet: [PeerCandidate] = {
        var list = [
            candidate(2, "Pi Flash", "Pi Flash", chip("Pi Flash", "omp/llama-swap/optimus-crime", on: arch, local: true)),
            candidate(1, "Astra", "Astra", astra),
            candidate(nil, "GPT-6.3 Astra", "Astra", astra),
            candidate(nil, "Opus", "Opus", chip("Opus", "opus")),
            candidate(nil, "Sonnet", "Sonnet", chip("Sonnet", "sonnet")),
            candidate(nil, "Haiku", "Haiku", chip("Haiku", "haiku")),
            candidate(nil, "Qwen 3.6 Coder", "Qwen", qwen),
            candidate(nil, "DeepSeek V4", "DeepSeek", chip("DeepSeek", "omp/deepseek/v4", on: arch)),
            candidate(nil, "Flint", "Flint", chip("Flint", "opencode/opencode/flint-v1.1-free")),
            candidate(nil, "Opus", "Opus", chip("Opus", "opus", on: arch)),
            candidate(nil, "Opus", "Opus", chip("Opus", "opus", on: studio), takes: false),
        ]
        for index in 0..<50 {
            list.append(candidate(nil, "Mistral Large \(index)", "Mistral", chip("Mistral", "omp/mistral/large-\(index)", on: studio)))
        }
        return list
    }()

    @Test func atAloneIsThePartyInSlotOrder() {
        let answer = PeerMention.answer("", in: Self.fleet)
        #expect(answer.party.map(\.candidate.title) == ["Astra", "Pi Flash"])
        #expect(answer.models.isEmpty)
    }

    @Test func lettersFindModelsAtTheStartOfAWordSlotsFirst() {
        let astraRows = PeerMention.answer("ast", in: Self.fleet).models
        #expect(astraRows.map(\.candidate.title) == ["Astra"])
        #expect(astraRows[0].highlight == [0, 1, 2])
        #expect(PeerMention.answer("op", in: Self.fleet).models.map(\.candidate.chip.server.name) == ["mac", "arch", "studio"])
        #expect(PeerMention.answer("qw", in: Self.fleet).models.map(\.candidate.title) == ["Qwen 3.6 Coder"])
        #expect(PeerMention.answer("coder", in: Self.fleet).models.map(\.candidate.title) == ["Qwen 3.6 Coder"])
        #expect(PeerMention.answer("fl", in: Self.fleet).models.map(\.candidate.title) == ["Pi Flash", "Flint"])
        #expect(PeerMention.answer("lash", in: Self.fleet).models.isEmpty)
        #expect(PeerMention.answer("mistral", in: Self.fleet).models.count == PeerMention.modelLimit)
    }

    @Test func filesAndPathsFindNoModel() {
        for query in ["MainActor", "Sources/", "./", ".env", "~/x", "zz", "readme"] {
            #expect(PeerMention.answer(query, in: Self.fleet) == .empty, "\(query)")
        }
    }

    @Test func aLeadThatCannotLeadSaysSoOnlyWhenAModelMatched() {
        #expect(PeerMention.answer("op", in: Self.fleet, leadTakesCalls: false) == PeerMentionAnswer(party: [], models: [], leadCannotLead: true))
        #expect(PeerMention.answer("MainActor", in: Self.fleet, leadTakesCalls: false) == .empty)
    }

    @Test func aServerThatCannotTakeCallsStaysInTheListToBeDimmed() {
        let rows = PeerMention.answer("opus", in: Self.fleet).models
        #expect(rows.map(\.candidate.takesCalls) == [true, true, false])
    }

    @MainActor @Test func mainActorOnASixThousandFileTreeFindsNoModelInUnderTwentyMilliseconds() {
        var shelf = MentionShelf(root: "/srv/big")
        let stems = ["Bridge", "Stream", "Session", "Chat", "Composer", "Mention", "Theme", "Store", "Main", "Actor"]
        for folder in 0..<150 {
            let path = folder == 0 ? "" : "Sources/Module\(folder / 10)/Part\(folder)"
            shelf.shelve(
                (0..<40).map { index in
                    (name: "\(stems[(index + folder) % stems.count])\(stems[(index * 3) % stems.count])\(index).swift",
                        isDirectory: false)
                }, in: path)
        }
        let fleet = Self.fleet
        _ = shelf.answer("MainActor")
        var timings: [Double] = []
        var files = 0
        for _ in 0..<7 {
            let clock = ContinuousClock.now
            let found = shelf.answer("MainActor")
            let models = PeerMention.answer("MainActor", in: fleet)
            timings.append(Double((ContinuousClock.now - clock).components.attoseconds) / 1e15)
            #expect(models == .empty)
            files = found.rows.count
        }
        let median = timings.sorted()[timings.count / 2]
        #expect(files > 0)
        #expect(median < 20, "median \(median) ms")
        print("peer-mention-bench median=\(String(format: "%.2f", median))ms files=\(files)")
    }
}

@Suite struct PeerLineTests {
    @Test func theLinesForAFixtureRosterReadAsTheSpecSays() {
        let lines = PeerLine.lines([astra, qwen, neon], facts: PeerLineFacts(lead: "Opus", uncommitted: 3))
        #expect(lines.map(\.text) == [
            "◆ Opus leads · Astra and 2 Qwen on arch, Neon here",
            "✓ Neon checks every change before Opus applies it",
            "⇢ Your 3 uncommitted files go with them to arch",
        ])
        #expect(lines[0].pieces.filter(\.strong).map(\.text) == ["Opus", "Astra", "Qwen", "Neon"])
        #expect(!PeerLine.blocksSend(PeerLineFacts(lead: "Opus")))
    }

    @Test func oneUncommittedFileAndSeveralCheckersReadInTheirOwnWords() {
        let flint = chip("Flint", "opencode/flint", on: studio, role: .check)
        let lines = PeerLine.lines([astra, chip("Neon", "opencode/neon", role: .check, copies: 2), flint],
            facts: PeerLineFacts(lead: "Sonnet", uncommitted: 1))
        #expect(lines.map(\.text) == [
            "◆ Sonnet leads · Astra on arch, Flint on studio, 2 Neon here",
            "✓ 2 Neon and Flint check every change before Sonnet applies it",
            "⇢ Your uncommitted file goes with them to arch",
        ])
    }

    @Test func nothingIsCarriedWithoutWorkAwayOrUncommittedFiles() {
        #expect(PeerLine.lines([neon, chip("Opus", "opus", role: .ask, leadModel: true)], facts: PeerLineFacts(lead: "Opus", uncommitted: 5)).map(\.text)
            == ["◆ Opus leads · Neon and another Opus here"])
        #expect(PeerLine.lines([astra], facts: PeerLineFacts(lead: "Opus")).map(\.text) == ["◆ Opus leads · Astra on arch"])
        #expect(PeerLine.lines([], facts: PeerLineFacts(lead: "Opus")).isEmpty)
    }

    @Test func aMachineWithNoCopyTurnsWorkIntoAskBeforeSending() {
        let facts = PeerLineFacts(lead: "Opus", uncommitted: 2, noCheckout: ["arch-id"])
        let lines = PeerLine.lines([astra, qwen], facts: facts)
        #expect(lines.map(\.text) == [
            "◆ Opus leads · Astra and 2 Qwen on arch",
            "⚠ arch has no copy of this project: Astra and 2 Qwen can only answer",
        ])
        #expect(PeerLine.sent([astra, qwen, neon], facts: facts).map(\.role) == [.ask, .ask, .check])
    }

    @Test func aMachineAwayWaitsAndAnUnreadyModelBlocksTheSend() {
        let facts = PeerLineFacts(lead: "Opus", away: ["arch-id"], unready: [2: .needsKey])
        let flint = chip("Flint", "opencode/flint", on: studio)
        let lines = PeerLine.lines([astra, qwen, flint], facts: facts)
        #expect(lines.map(\.text) == [
            "◆ Opus leads · Astra and 2 Qwen on arch, Flint on studio",
            "◌ arch doesn't answer: Astra and 2 Qwen wait up to 10 minutes for it",
            "✕ Flint needs a key on studio",
        ])
        #expect(PeerLine.blocksSend(facts))
        #expect(PeerLine.lines([astra], facts: PeerLineFacts(lead: "Opus", away: ["arch-id"])).last?.text
            == "◌ arch doesn't answer: Astra waits up to 10 minutes for it")
        #expect(PeerLine.lines([flint], facts: PeerLineFacts(lead: "Opus", unready: [0: .signedOut])).last?.text
            == "✕ Flint is not signed in on studio")
        #expect(PeerLine.lines([flint], facts: PeerLineFacts(lead: "Opus", unready: [0: .missing])).last?.text
            == "✕ Flint is not on studio")
    }

    @Test func pastThreeLinesTheOnesThatStopASendWin() {
        let facts = PeerLineFacts(lead: "Opus", uncommitted: 4, away: ["arch-id"], unready: [1: .signedOut])
        let lines = PeerLine.lines([astra, chip("Flint", "opencode/flint", on: studio), neon], facts: facts)
        #expect(lines.count == PeerLine.limit)
        #expect(lines.map(\.kind) == [.leads, .away, .unready])
    }

    @Test func aTranslationMayPutItsPlacesTheOtherWayRound() {
        let line = PeerLine.line(.checks, "✓", "%2$@ odottaa, kunnes %1$@ tarkistaa", [
            [PeerLine.Piece(text: "Neon", strong: true)], [PeerLine.Piece(text: "Opus", strong: true)],
        ])
        #expect(line.text == "✓ Opus odottaa, kunnes Neon tarkistaa")
    }
}

@Suite struct PeerReadingTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func run(_ state: PeerRunState, _ change: (inout PeerRun) -> Void = { _ in }) -> PeerRun {
        var run = PeerRun(
            run: "astra#1", handle: "astra", name: "Astra", role: .work, model: "codex/gpt-6.3-astra", machine: "arch",
            server: "arch-id", state: state, startedAt: start)
        change(&run)
        return run
    }

    @Test func aCardCountsItsTimeAndSaysWhenItWaitsForYou() {
        #expect(PeerReading.elapsed(42.9) == "42s")
        #expect(PeerReading.elapsed(187) == "3:07")
        #expect(PeerReading.elapsed(3727) == "1:02:07")
        #expect(PeerReading.clock(run(.working), now: start.addingTimeInterval(65)) == "1:05")
        #expect(PeerReading.clock(run(.done) { $0.settledAt = self.start.addingTimeInterval(30) }, now: start.addingTimeInterval(900)) == "30s")
        #expect(PeerReading.clock(run(.waitsForPerson), now: start) == "waits for you")
        #expect(PeerReading.clock(run(.working), now: start.addingTimeInterval(-5)) == "0s")
    }

    @Test func everyStateHasItsLine() {
        let now = start.addingTimeInterval(200)
        #expect(PeerReading.line(run(.starting), now: now) == "Starting on arch")
        #expect(PeerReading.line(run(.working) { $0.step = "Editing Parser.swift" }, now: now) == "Editing Parser.swift")
        #expect(PeerReading.line(run(.waitsForPerson) { $0.asks = [PeerAsk(id: "a", title: "rm -rf build")] }, now: now) == "rm -rf build")
        #expect(PeerReading.line(run(.waitsForPerson) { $0.asks = [PeerAsk(id: "a", title: "q", question: true)] }, now: now) == "Astra asks you")
        #expect(PeerReading.line(run(.waitingForMachine) { $0.awaySince = self.start.addingTimeInterval(70) }, now: now) == "Waiting for arch · 2:10 of 10:00")
        #expect(PeerReading.line(run(.waitingForMachine) { $0.awaySince = self.start }, now: start.addingTimeInterval(4000)) == "Waiting for arch · 10:00 of 10:00")
        #expect(PeerReading.line(run(.done) { $0.headline = "Fixed the median" }, now: now) == "Fixed the median")
        #expect(PeerReading.line(run(.failed), now: now) == "Astra stopped with an error")
        #expect(PeerReading.line(run(.failed) { $0.failure = "402 Insufficient Balance" }, now: now) == "402 Insufficient Balance")
        #expect(PeerReading.line(run(.stopped), now: now) == "Stopped")
    }

    @Test func aPatchItsApplyingAndItsChecksReadAsTheCardShows() {
        let files = PeerPatch(files: [PeerPatchFile(path: "a/Parser.swift", added: 200, removed: 10), PeerPatchFile(path: "b/LevelLoader.swift", added: 12, removed: 8)])
        let done = run(.done) { $0.files = files }
        #expect(PeerReading.patch(done) == "+212 −18 · 2 files")
        #expect(PeerReading.patch(run(.done)) == nil)
        #expect(PeerReading.applied(done, lead: "Opus") == nil)
        #expect(PeerReading.applied(run(.done) { $0.files = files; $0.applied = PeerApplied(applied: ["a/Parser.swift", "b/LevelLoader.swift"]) }, lead: "Opus") == "Applied by Opus")
        #expect(PeerReading.applied(run(.done) { $0.files = files; $0.applied = PeerApplied(applied: ["a/Parser.swift"]) }, lead: "Opus") == "Applied 1 of 2 files")
        #expect(PeerReading.applied(run(.done) { $0.files = files; $0.applied = PeerApplied(applied: [], conflicts: ["b/LevelLoader.swift"]) }, lead: "Opus") == "Conflicts in LevelLoader.swift")
        #expect(PeerReading.applied(run(.done) { $0.applied = PeerApplied(applied: [], refused: "checks failed") }, lead: "Opus") == "Not applied")
        #expect(PeerReading.verdict(PeerCheck(handle: "neon", run: "neon#1", verdict: .pass)) == "neon passes it")
        #expect(PeerReading.verdict(PeerCheck(handle: "neon", run: "neon#1")) == "neon gave no verdict")
        #expect(PeerReading.ran(run(.done) { $0.ran = "gpt-6.3-astra" }) == nil)
        #expect(PeerReading.ran(run(.done) { $0.ran = "gpt-5-mini" }) == "answered by gpt-5-mini")
        #expect(PeerReading.todos(done: 3, total: 7, current: "Write tests") == "3 of 7 · Write tests")
        #expect(PeerReading.todos(done: nil, total: 0, current: nil) == nil)
    }

    @Test func aLocalRunIsFreeAndAPaidOneWaitsForItsFirstFigure() {
        #expect(PeerReading.spend(run(.working) { $0.local = true; $0.spendUSD = 3 }) == "free")
        #expect(PeerReading.spend(run(.working)) == nil)
        #expect(PeerReading.spend(run(.working) { $0.spendUSD = 0.41 })?.hasPrefix("~") == true)
        #expect(PeerReading.peersSpend([run(.working)]) == nil)
    }

    @Test func theGroupHeaderAndStopNameWhatIsGoingOn() {
        let runs = [run(.working), run(.working), run(.waitsForPerson), run(.failed), run(.done)]
        #expect(PeerReading.group(runs) == "5 peers · 2 working · 1 waits for you · 1 failed")
        #expect(PeerReading.group([run(.done), run(.stopped)]) == "2 peers · all done")
        #expect(PeerReading.floats(run(.waitsForPerson)) && !PeerReading.floats(run(.working)))
        #expect(PeerReading.header(lead: "Opus", runs: runs) == "1 peer waits for you")
        #expect(PeerReading.header(lead: "Opus", runs: [run(.waitsForPerson), run(.waitsForPerson)]) == "2 peers wait for you")
        #expect(PeerReading.header(lead: "Opus", runs: [run(.working), run(.checking), run(.done)]) == "Opus · 2 peers working")
        #expect(PeerReading.header(lead: "Opus", runs: [run(.starting)]) == "Opus · 1 peer working")
        #expect(PeerReading.header(lead: "Opus", runs: [run(.done)]) == nil)
        #expect(PeerReading.stopped(lead: "Opus", runs: []) == "Stopped Opus")
        #expect(PeerReading.stopped(lead: "Opus", runs: ["Astra"]) == "Stopped Opus and Astra")
        #expect(PeerReading.stopped(lead: "Opus", runs: ["Astra", "Qwen 1", "Qwen 2"]) == "Stopped Opus, Astra, Qwen 1 and Qwen 2")
    }

    @Test func aPeerChatSaysWhoAskedAndDeletingALeadAsksFirst() {
        let asked = PeerAskedBy(machine: "mac", sessionID: "s1", title: "Mushroom game", model: "Opus", run: "astra#1")
        #expect(PeerReading.askedBy(asked) == "Asked by Opus in “Mushroom game”")
        #expect(PeerReading.forLead(asked) == "for Mushroom game on mac")
        #expect(PeerReading.seenBy(asked) == "Opus sees what you say")
        #expect(PeerReading.deleteQuestion(title: "Mushroom game", peerChats: 1).question == "Delete Mushroom game and its peer chat?")
        #expect(PeerReading.deleteQuestion(title: "Mushroom game", peerChats: 3).question == "Delete Mushroom game and its 3 peer chats?")
        #expect(PeerReading.peers(1) == "1 peer" && PeerReading.peers(4) == "4 peers")
        #expect(PeerReading.message(lead: "Opus") == "Message Opus")
    }
}
