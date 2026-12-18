import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let reply = """
    Sure! Yes, and the iPad can share most of it. Today every detail page on Linux and iPad is one long column: the hero takes 36% of the window on desktop, then actions, then the sections stack down the page. On a wide monitor that means a lot of scrolling past empty space on both sides. The model picker solves the same problem by deciding the layout in shared code, drawing several columns at once, and adding a side pane.

    **The layout: a "board" for wide windows**
    - **Header that stays put:** a short band, about 22% of the height, holding the title, meta, ratings and actions. Only the columns below it scroll, each on its own.
    - **Show page, three columns:**
      - Seasons as a list, each with its watched count. This replaces the season chip.
      - A side pane for the episode under the pointer: a big still, the full summary and Play.
    - **Person page:** portrait and biography fixed on the left, the filmography as one grid on the right.
    - **Goal I'd hold it to:** at 2560×1440 the median show page needs no page scrolling at all. I'd prove it with captures in `Gallery/DetailBoard.swift`.

    ```swift
    let columns = DetailBoard.columns(for: width)
    ```

    In summary, the board removes most scrolling on wide windows. Let me know if you want me to change anything.

    **Decisions I need from you:**
    - Show page: three columns (seasons, episodes, side pane), or seasons kept in a menu and two wider columns?
    - Person page: one filmography grid with department tabs instead of a shelf per department?
    - Order: Linux first and judge it in daily use, then the iPad on the shared Core layout?
    """

@Suite struct CleanTextTests {
    @Test func blocksKnowHeadingsItemsCodeAndBoldLines() {
        let blocks = CleanText.blocks(reply)
        #expect(blocks.contains { $0.kind == .heading(0) && $0.body.hasPrefix("The layout") })
        #expect(blocks.contains { $0.kind == .code })
        #expect(blocks.filter { $0.depth == 1 }.count == 2)
        #expect(blocks.filter { $0.isItem }.count == 9)
    }

    @Test func sentencesDoNotEndAtAFileNameAnAbbreviationOrAVersion() {
        let said = CleanText.sentences("Edit docs/clean.md first, e.g. the table. Then ship 2.0.1 today. Done!")
        #expect(said == ["Edit docs/clean.md first, e.g. the table.", "Then ship 2.0.1 today.", "Done!"])
    }

    @Test func wordsCountOnlyWhatHasLettersOrDigits() {
        #expect(CleanText.words("Ship it — now, 2 times · ok") == 6)
    }
}

@Suite struct CleanDecisionTests {
    @Test func questionsBecomeButtonsWithTheirOwnOptions() {
        let (decisions, rest) = CleanDecisions.read(CleanText.blocks(reply))
        #expect(decisions.count == 3)
        #expect(decisions[0].topic == "Show page")
        #expect(decisions[0].options.map(\.label) == ["Three columns", "Seasons kept in a menu and two wider columns"])
        #expect(decisions[0].options[0].answer == "three columns (seasons, episodes, side pane)")
        #expect(decisions[1].isYesNo && decisions[1].topic == "Person page")
        #expect(decisions[2].isYesNo && decisions[2].topic == "Order")
        #expect(!rest.contains { $0.body.contains("Decisions I need") })
        #expect(!CleanText.markdown(rest).contains("?"))
    }

    @Test func listsOfThreeSplitOnTheirCommas() {
        let decision = CleanDecisions.decision("Ship to TestFlight, the App Store, or both?", topic: nil)
        #expect(decision?.options.map(\.answer) == ["Ship to TestFlight", "the App Store", "both"])
    }

    @Test("a list after like, such as or a colon is the options, every one of them, and the stem is none")
    func aListAfterItsStemIsTheOptions() {
        let changed = CleanDecisions.decision(
            "Did anything change in the setup, like a new router, cable, adapter or switch, or nothing at all?",
            topic: nil)
        #expect(changed?.options.map(\.label) == ["A new router", "Cable", "Adapter", "Switch", "Nothing at all"])
        let often = CleanDecisions.decision("How often does the sync fail for you: every launch, or only after sleep?", topic: nil)
        #expect(often?.options.map(\.answer) == ["every launch", "only after sleep"])
        let console = CleanDecisions.decision(
            "Do you see errors in the console, such as timeouts, refusals or resets, or does the log look clean?",
            topic: nil)
        #expect(console?.options.map(\.label) == ["Timeouts", "Refusals", "Resets", "The log looks clean"])
    }

    @Test("clauses answer as what the person would say, and a stem shared with things comes off")
    func clausesAnswerInThePersonsVoice() {
        let power = CleanDecisions.decision("Are you on battery, or is the laptop plugged in?", topic: nil)
        #expect(power?.options.map(\.label) == ["I'm on battery", "The laptop is plugged in"])
        #expect(CleanDecisions.decision("Do you have a backup, or a snapshot?", topic: nil)?.options.map(\.answer) == ["a backup", "a snapshot"])
        #expect(CleanDecisions.decision("Should I use Redis, Postgres, or SQLite?", topic: nil)?.options.map(\.answer) == ["Redis", "Postgres", "SQLite"])
        #expect(CleanDecisions.decision("Should I restart it or wait?", topic: nil)?.options.map(\.answer) == ["restart it", "wait"])
        #expect(CleanDecisions.decision("Should I retry now, or should we wait?", topic: nil)?.options.map(\.answer) == ["retry now", "wait"])
        #expect(CleanDecisions.decision("Want me to fix it now, or later?", topic: nil)?.options.map(\.answer) == ["fix it now", "later"])
        #expect(CleanDecisions.decision("Which do you prefer, tabs or spaces?", topic: nil)?.options.map(\.answer) == ["tabs", "spaces"])
        #expect(CleanDecisions.decision("To be safe, should I rebuild or reuse the cache?", topic: nil)?.options.map(\.answer) == ["rebuild", "reuse the cache"])
    }

    @Test("what a dash sets before the question is not an answer, and the next thing is one subject")
    func aLeadInBeforeADashGoes() {
        let build = CleanDecisions.decision(
            "Both fixes need a new build before they reach the tablet — shall I cut a beta build now, or does the next release carry them?",
            topic: nil)
        #expect(build?.options.map(\.label) == ["Cut a beta build now", "The next release carries them"])
        let lead = CleanDecisions.decision("The cache is stale; should I clear it or rebuild?", topic: nil)
        #expect(lead?.options.map(\.answer) == ["clear it", "rebuild"])
        let tangled = CleanDecisions.decision("Since both builds are stale and shall I cut one now or wait?", topic: nil)
        #expect(tangled?.options.allSatisfy { !$0.label.lowercased().contains("shall i") } == true)
    }

    @Test("a statement setting the question up never rides on the first button")
    func aSetUpStatementLeavesTheFirstAnswer() {
        let cache = CleanDecisions.decision(
            "The only remaining judgement call is the 74M `vkd3d-proton.cache` (a stale Nov 8 shader cache) plus the 0-byte `state.db` — clear those too, or leave them?",
            topic: nil)
        #expect(cache?.options.map(\.label) == ["Clear those too", "Leave them"])
        let semi = CleanDecisions.decision(
            "Everything else is cleaned up and the build products are gone from both machines; push the branch, or keep it local?",
            topic: nil)
        #expect(semi?.options.map(\.label) == ["Push the branch", "Keep it local"])
        let offer = CleanDecisions.decision(
            "Fixing it needs a spend route or per-turn pricing for OpenCode history, with DeepSeek's own rates instead of `Rate.forModel`'s Claude fallback—want me to implement that?",
            topic: nil)
        #expect(offer?.isYesNo == true)
        let short = CleanDecisions.decision("Keep the cache — it's 74M — or clear it?", topic: nil)
        #expect(short?.options.count == 2)
    }

    @Test("an or that offers nothing to pick leaves Yes and No, or words")
    func anOrThatOffersNothingIsNoChoice() {
        #expect(CleanDecisions.decision("Should I push it or not?", topic: nil)?.isYesNo == true)
        #expect(CleanDecisions.decision("Can you run the migration, or should I?", topic: nil)?.options.isEmpty == true)
        #expect(CleanDecisions.decision("What should I call it, or should I leave the name?", topic: nil)?.options.isEmpty == true)
        #expect(CleanDecisions.decision("Does it fail on start, or does it hang?", topic: nil)?.options.map(\.answer) == ["it fails on start", "it hangs"])
    }

    @Test("a condition set before the question is never an answer, and a choice that will not read apart is answered in words")
    func aConditionIsNoAnswer() {
        let lapse = CleanDecisions.decision("If Premium lapses, do kept pictures stay open forever, or lock past 12?", topic: nil)
        #expect(lapse?.options.isEmpty == true)
        let retry = CleanDecisions.decision("If the build fails, retry, or give up?", topic: nil)
        #expect(retry?.options.map(\.label) == ["Retry", "Give up"])
        let ship = CleanDecisions.decision("Once it's green, should I ship it or wait?", topic: nil)
        #expect(ship?.options.map(\.answer) == ["ship it", "wait"])
    }

    @Test("numbers offered beside a number start the first answer at its own")
    func numbersAnswerAsNumbers() {
        #expect(CleanDecisions.decision("Free cap of 12 keeps, or 8?", topic: nil)?.options.map(\.label) == ["12 keeps", "8"])
        #expect(CleanDecisions.decision("Cap at 12, or 8?", topic: nil)?.options.map(\.label) == ["12", "8"])
    }

    @Test("short alternatives stay buttons; a sentence-long one is answered in words")
    func shortAlternativesOnly() {
        let start = CleanDecisions.decision("Start phase 1 now, or after the 7.0 iPhone review clears?", topic: nil)
        #expect(start?.options.map(\.label) == ["Start phase 1 now", "After the 7.0 iPhone review clears"])
        #expect(CleanDecisions.decision("A, B, or C?", topic: nil)?.options.map(\.label) == ["A", "B", "C"])
        let long = CleanDecisions.decision(
            "Rewrite the whole sync layer on top of the new engine with tests for every platform, or patch it?",
            topic: nil)
        #expect(long?.options.isEmpty == true)
        #expect(CleanDecisions.decision("Ship it today?", topic: nil)?.isYesNo == true)
    }

    @Test("every question the screenshot card misread reads as its own alternatives or words")
    func theCardsThreeQuestions() {
        let reply = """
            Built it.

            Free cap of 12 keeps, or 8?
            If Premium lapses, do kept pictures stay open forever, or lock past 12?
            Start phase 1 now, or after the 7.0 iPhone review clears?
            """
        let (decisions, _) = CleanDecisions.read(CleanText.blocks(reply))
        #expect(decisions.count == 3)
        for decision in decisions {
            #expect(decision.options.allSatisfy { !$0.label.hasPrefix("If ") && !$0.label.hasPrefix("Do ") })
            #expect(decision.options.allSatisfy { CleanText.words($0.label) <= CleanDecisions.longestLabel })
        }
    }

    @Test func anOpenQuestionHasNoButtonsAndAnOfferIsYesOrNo() {
        #expect(CleanDecisions.decision("Which port should it listen on?", topic: nil)?.options.isEmpty == true)
        #expect(CleanDecisions.decision("Want me to push it?", topic: nil)?.isYesNo == true)
    }

    @Test("a request to act is not a yes or no: one that waits for word back gets Done, any other words")
    func aRequestIsNotAYesOrNo() {
        let power = CleanDecisions.decision(
            "Can you power on the iPad mini and tell me when it's done?", topic: nil)
        #expect(power?.options.map(\.answer) == [Localized.text("Done")])
        #expect(CleanDecisions.decision("Could you paste the error from the log?", topic: nil)?.options.isEmpty == true)
        #expect(CleanDecisions.decision("Would you like me to push it?", topic: nil)?.isYesNo == true)
        #expect(CleanDecisions.decision("Unlock the iPad and let me know once it's awake?", topic: nil)?.options.count == 1)
    }

    @Test("a lone question's pick goes out alone, never with the question repeated after it")
    func aLonePickGoesOutAlone() {
        let lone = [CleanDecisions.decision("Want me to check which games have auto-update disabled?", topic: nil)!]
        #expect(CleanDecisions.answer([0: "No"], to: lone) == "No")
    }

    @Test("a pick changes the questions row, so a client that keeps equal rows still redraws it")
    func aPickIsPartOfTheRow() {
        let key = "pick-row-test:part"
        let decisions = [
            CleanDecisions.decision("Should I restart it or wait?", topic: nil)!,
            CleanDecisions.decision("Want me to push it?", topic: nil)!,
        ]
        let before = CleanAsking(key: key, chat: nil, decisions: decisions, active: true)
        CleanPicks.pick("wait", question: 0, in: key)
        defer { CleanPicks.clear(key) }
        let after = CleanAsking(key: key, chat: nil, decisions: decisions, active: true)
        #expect(before != after)
        #expect(after.picks == [0: "wait"])
        #expect(before.answer == "wait")
    }

    @Test("a reply leaking the model's template tags asks nothing")
    func leakedTemplateAsksNothing() {
        let leaked = "<assistant>\n<tool call>\n</assistant>\n</reasoning_end>Why do I keep doing this? To break it, I should make a decisive change: output a shell command?"
        let (decisions, rest) = CleanDecisions.read(CleanText.blocks(leaked))
        #expect(decisions.isEmpty)
        #expect(!rest.isEmpty)
    }

    @Test func picksBecomeOneLinePerQuestion() {
        let (decisions, _) = CleanDecisions.read(CleanText.blocks(reply))
        let answer = CleanDecisions.answer([0: "three columns (seasons, episodes, side pane)", 2: "Yes"], to: decisions)
        #expect(answer == "Show page: three columns (seasons, episodes, side pane)\nOrder: Yes")
    }
}

@Suite struct CleanLinedTests {
    @Test("bullets a model wrote on one line come back one to a line, and a dash inside a sentence stays")
    func inlineBulletsBreakOntoTheirOwnLines() {
        let flat = "Two of three builds passed. - Passed: the widget, the watch app. - Running: the Mac build (due 15:00). - After: tag 3.1.0."
        #expect(
            CleanCheck.unwrapped(flat)
                == "Two of three builds passed.\n- Passed: the widget, the watch app.\n- Running: the Mac build (due 15:00).\n- After: tag 3.1.0.")
        #expect(CleanCheck.unwrapped("Ship it - the tests pass.") == "Ship it - the tests pass.")
        let blocks = CleanText.blocks(CleanCheck.unwrapped(flat))
        #expect(blocks.filter(\.isItem).count == 3)
    }
}

@Suite struct CleanRulesTests {
    @Test func editedTakesOutFillerAndKeepsEveryOtherSentenceWordForWord() {
        let edited = CleanText.markdown(CleanRules.edited(CleanText.blocks(reply), isNarration: false))
        #expect(!edited.contains("Let me know"))
        #expect(!edited.contains("Sure!"))
        #expect(!edited.contains("In summary"))
        #expect(edited.hasPrefix("Yes, and the iPad can share most of it."))
        #expect(edited.contains("about 22% of the height"))
        #expect(edited.contains("```swift"))
        #expect(edited.contains("Order: Linux first"))
    }

    @Test func narrationOfWhatComesNextGoesWhenItCarriesNoFact() {
        let blocks = CleanText.blocks("Now the iPad side. Surveying the iOS detail controllers.")
        #expect(CleanRules.edited(blocks, isNarration: true).count == 1)
        #expect(CleanRules.edited(CleanText.blocks("Now the iPad side."), isNarration: true).isEmpty)
    }

    @Test(arguments: [CleanLevel.briefing, .telegram, .grunt])
    func eachStopStaysUnderItsWords(level: CleanLevel) {
        let result = CleanDesk.rules(reply, level: level, recipe: .standard)
        let questions = result.decisions.reduce(0) { $0 + CleanText.words($1.question) }
        let prose = CleanText.proseWords(CleanText.blocks(result.text).filter { !$0.isVerbatim })
        #expect(prose <= level.wordCeiling! + 1)
        #expect(result.wordsAfter == prose + questions)
        #expect(result.decisions.count == 3)
    }

    @Test func telegramCutsFourFifthsOfTheReplyAndLosesNoQuestion() {
        let recipe = CleanRecipe(
            level: .telegram, keeps: [], rules: "", smallerScreensShorter: false, tellsAgent: false, names: [:])
        let result = CleanDesk.rules(reply, level: .telegram, recipe: recipe)
        let prose = result.wordsAfter - result.decisions.reduce(0) { $0 + CleanText.words($1.question) }
        #expect(Double(prose) <= Double(result.wordsBefore) * 0.2)
        #expect(result.decisions.count == 3)
        #expect(!result.text.contains("```"))
    }

    @Test func keptCodeRidesAfterTheShortWords() {
        let result = CleanDesk.rules(reply, level: .grunt, recipe: .standard)
        #expect(result.text.hasPrefix("Yes, and the iPad can share most of it."))
        #expect(result.text.hasSuffix("```"))
    }

    @Test func aFallbackBlockThatOverspendsTheStopEndsAtASentenceBoundary() {
        let long = String(repeating: "the pass clusters tracks by album title within their containing folder, ", count: 12)
        let text =
            "The fix is shipped. The pass clusters tracks by album title within their containing folder, and \(long)the merge follows."
        let rules = CleanDesk.rules(text, level: .briefing, recipe: .standard)
        #expect(rules.wordsAfter < rules.wordsBefore)
        #expect(!rules.text.contains("…"))
        #expect(rules.text.hasPrefix("The fix is shipped."))
    }
}

@Suite struct CleanCheckTests {
    private var prose: [CleanBlock] { CleanDecisions.read(CleanText.blocks(reply)).rest }

    @Test func aRewriteThatInventsANumberIsThrownAway() {
        let verdict = CleanCheck.rewrite(
            "The iPad shares it; the hero takes 40% today.", source: prose, level: .telegram, keeps: [])
        #expect(verdict == .rejected("invented"))
    }

    @Test func aRewriteThatInventsAFileIsThrownAway() {
        let verdict = CleanCheck.rewrite(
            "Yes. The board lives in `Sources/Board.swift`.", source: prose, level: .telegram, keeps: [])
        #expect(verdict == .rejected("invented"))
    }

    @Test func aFaithfulRewriteStandsAndKeptNumbersComeBack() {
        let verdict = CleanCheck.rewrite(
            "Yes, the iPad shares most of it: a fixed header and scrolling columns replace one long page.",
            source: prose, level: .telegram, keeps: [.numbers])
        guard case .accepted(let blocks) = verdict else {
            Issue.record("rejected")
            return
        }
        let text = CleanText.markdown(blocks)
        #expect(text.contains("36%") && text.contains("2560×1440"))
    }

    @Test func aRewriteLongerThanTheStopAllowsIsThrownAway() {
        let long = Array(repeating: "Yes the iPad shares it.", count: 30).joined(separator: " ")
        #expect(CleanCheck.rewrite(long, source: prose, level: .grunt, keeps: []) == .rejected("long"))
    }

    @Test func aDroppedSentenceWithAFactOrAQuestionStays() {
        let blocks = CleanText.blocks("Done. The hero takes 36% now. Okay then. Ship it?")
        let kept = CleanCheck.applying(
            drop: ["The hero takes 36% now.", "Okay then.", "Ship it?"], to: blocks, keeps: [])
        #expect(CleanText.markdown(kept) == "Done. The hero takes 36% now. Ship it?")
    }
}

@Suite struct CleanAskTests {
    @Test func editedNeverOffersAModelASentenceWithAFact() throws {
        let ask = try #require(
            CleanAsk.make(blocks: CleanText.blocks(reply), level: .edited, rules: "", language: "English"))
        guard case .drop(let sentences) = ask.shape else {
            Issue.record("not a drop ask")
            return
        }
        #expect(!sentences.contains { $0.contains("36%") || $0.contains("?") })
        let answer = ask.read(#"{"drop": [1, "2", 99]}"#)
        #expect(answer?.drop == Set(sentences.prefix(2)))
    }

    @Test func aRewriteAskNeverCarriesCode() throws {
        let rest = CleanDecisions.read(CleanText.blocks(reply)).rest
        let ask = try #require(CleanAsk.make(blocks: rest, level: .telegram, rules: "No jargon.", language: "English"))
        #expect(!ask.user.contains("DetailBoard.columns"))
        #expect(ask.system.contains("No jargon."))
        let body = try #require(JSONSerialization.jsonObject(with: ask.body(model: "m")) as? [String: Any])
        #expect(body["reasoning_effort"] as? String == "none")
        #expect(ask.read("<think>x</think>{\"text\": \"Yes.\"}")?.text == "Yes.")
    }
}

@Suite struct CleanSettingTests {
    @Test func aRecipeRoundTripsAndFillsWhatAnOlderOneLacks() throws {
        var recipe = CleanRecipe.standard
        recipe.level = .telegram
        recipe.keeps = [.files, .numbers]
        recipe.names = ["grunt": "Caveman"]
        let data = try JSONEncoder().encode(recipe)
        #expect(try JSONDecoder().decode(CleanRecipe.self, from: data) == recipe)
        let old = try JSONDecoder().decode(CleanRecipe.self, from: Data(#"{"level": 2}"#.utf8))
        #expect(old.level == .briefing && old.keeps == CleanRecipe.standard.keeps && old.modelTidies)
        #expect(recipe.name(of: .grunt) == "Caveman")
    }

    @Test func aPhoneReadsOneStopShorterUnlessAChatWasPinched() {
        let recipe = CleanRecipe.standard
        #expect(recipe.level(chat: nil, surface: .small) == .briefing)
        #expect(recipe.level(chat: nil, surface: .regular) == .edited)
        #expect(recipe.level(chat: .telegram, surface: .small) == .telegram)
        var every = recipe
        every.level = .everyWord
        #expect(every.level(chat: nil, surface: .small) == .everyWord)
    }

    @Test func theAgentIsToldNothingAtEveryWordOrWhenTellingIsOff() {
        var recipe = CleanRecipe.standard
        #expect(CleanBrief.text(for: .everyWord, recipe: recipe) == nil)
        recipe.rules = "Lead with numbers."
        let brief = CleanBrief.text(for: .telegram, recipe: recipe)
        #expect(brief?.contains("at most two sentences") == true && brief?.contains("Lead with numbers.") == true)
        #expect(brief?.contains("Ask only when you cannot go on") == true)
        #expect(brief?.contains("Put any question you need answered last") == false)
        recipe.tellsAgent = false
        #expect(CleanBrief.text(for: .grunt, recipe: recipe) == nil)
    }
}

private final class FakeDevice: CleanDeviceModel, @unchecked Sendable {
    let name: String
    let place = "on this iPad"
    let isAvailable = true
    let mayTell = true
    let isWarm = false
    let answer: @Sendable (CleanAsk) -> CleanAnswer?
    private let lock = NSLock()
    private var asked = 0

    init(_ answer: @escaping @Sendable (CleanAsk) -> CleanAnswer?, name: String = "Apple Intelligence") {
        self.answer = answer
        self.name = name
    }

    var asks: Int { lock.withLock { asked } }

    func clean(_ ask: CleanAsk) async -> CleanAnswer? {
        lock.withLock { asked += 1 }
        return answer(ask)
    }
}

/// A clock a test moves by hand, so a retry's rest passes without waiting for it.
private final class MovingClock: @unchecked Sendable {
    var now = Date()
}

@Suite(.serialized) struct CleanDeskTests {
    private func desk(_ device: FakeDevice) -> CleanDesk {
        let desk = CleanDesk(helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
        desk.useDevice(device)
        return desk
    }

    private func settle(_ desk: CleanDesk, until done: () -> Bool) async {
        for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func theRulesAnswerAtOnceAndTheModelsVersionLandsChecked() async {
        let device = FakeDevice { _ in
            CleanAnswer(drop: [], text: "Yes, the iPad shares most of it with a fixed header and columns.", promptTokens: 900, answerTokens: 20)
        }
        let desk = desk(device)
        let first = desk.result(key: "a", text: reply, level: .telegram, recipe: .standard, eligible: true)
        #expect(first.result.writer == nil)
        await settle(desk) { desk.cost.accepted == 1 }
        let second = desk.result(key: "a", text: reply, level: .telegram, recipe: .standard, eligible: true)
        #expect(second.result.writer == "Apple Intelligence")
        #expect(second.result.text.hasPrefix("Yes, the iPad shares most of it with a fixed header"))
        #expect(device.asks == 1)
        #expect(desk.cost.promptTokens == 900)
    }

    @Test func aReplyAModelWillTidyIsHeldUntilItsVersionLands() async {
        let gate = NSLock()
        nonisolated(unsafe) var open = false
        let device = FakeDevice { _ in
            while !gate.withLock({ open }) { usleep(2_000) }
            return CleanAnswer(
                drop: [], text: "Yes, the iPad shares most of it with a fixed header and columns.", promptTokens: nil,
                answerTokens: nil)
        }
        let desk = desk(device)
        CleanChatLevels.set(.telegram, for: "chat-held")
        defer { CleanChatLevels.set(nil, for: "chat-held") }
        func shown(_ text: String, sealed: Bool) -> CleanShown {
            CleanTranscript.shown(
                text, key: "h", chat: "chat-held", surface: .regular, isAnswer: true, sealed: sealed, eligible: true,
                desk: desk)
        }
        let streaming = shown(String(reply.prefix(200)), sealed: false)
        #expect(streaming == CleanShown(text: "", bar: nil, decisions: []))
        let waiting = shown(reply, sealed: true)
        #expect(waiting == CleanShown(text: "", bar: nil, decisions: []))
        gate.withLock { open = true }
        await settle(desk) { desk.cost.accepted == 1 }
        let landed = shown(reply, sealed: true)
        #expect(landed.bar?.writer == "Apple Intelligence")
        #expect(landed.write)
        #expect(landed.text.hasPrefix("Yes, the iPad shares most of it"))
        let short = shown("Done, pushed.", sealed: true)
        #expect(short == .plain("Done, pushed."))
    }

    @Test func aFinishedReplyOpenedFromHistoryDrawsRulesAtOnceAndNeverChanges() async {
        let device = FakeDevice { _ in
            CleanAnswer(
                drop: [], text: "Yes, the iPad shares most of it with a fixed header and columns.", promptTokens: nil,
                answerTokens: nil)
        }
        let desk = desk(device)
        CleanChatLevels.set(.telegram, for: "chat-opened")
        defer { CleanChatLevels.set(nil, for: "chat-opened") }
        func shown() -> CleanShown {
            CleanTranscript.shown(
                reply, key: "o", chat: "chat-opened", surface: .regular, isAnswer: true, sealed: true, eligible: true,
                desk: desk)
        }
        let opened = shown()
        #expect(!opened.text.isEmpty)
        #expect(!opened.write)
        #expect(opened.bar?.writing == false)
        #expect(opened.bar?.writer == nil)
        try? await Task.sleep(for: .milliseconds(80))
        let again = shown()
        #expect(again == opened)
        #expect(device.asks == 0)
    }

    @Test func aModelsAcceptedVersionIsCachedOnDiskAndDrawnAtOnceByTheNextLaunch() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tailscode-clean-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("clean.json")
        let firstCache = CleanCache(url: file)
        let firstDevice = FakeDevice { _ in
            CleanAnswer(
                drop: [], text: "Yes, the iPad shares most of it with a fixed header and columns.", promptTokens: nil,
                answerTokens: nil)
        }
        let first = CleanDesk(
            helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: firstCache)
        first.useDevice(firstDevice)
        _ = first.result(key: "cached", text: reply, level: .telegram, recipe: .standard, eligible: true)
        await settle(first) { first.cost.accepted == 1 }
        firstCache.flush()
        #expect(firstDevice.asks == 1)

        let secondDevice = FakeDevice { _ in
            CleanAnswer(drop: [], text: "A different model answer.", promptTokens: nil, answerTokens: nil)
        }
        let second = CleanDesk(
            helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: CleanCache(url: file))
        second.useDevice(secondDevice)
        CleanChatLevels.set(.telegram, for: "chat-cached")
        defer { CleanChatLevels.set(nil, for: "chat-cached") }
        let shown = CleanTranscript.shown(
            reply, key: "cached", chat: "chat-cached", surface: .regular, isAnswer: true, sealed: true,
            eligible: false, desk: second)
        #expect(shown.bar?.writer == "Apple Intelligence")
        #expect(shown.bar?.writing == false)
        #expect(shown.text.hasPrefix("Yes, the iPad shares most of it"))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(secondDevice.asks == 0)
        second.isMuted = true
        _ = second.result(key: "other", text: reply, level: .telegram, recipe: .standard, eligible: false)
        #expect(second.cost.rules == 2)

        let third = CleanDesk(
            helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: CleanCache(url: file))
        third.useDevice(FakeDevice({ _ in nil }, name: "Another Model"))
        let otherModel = third.result(
            key: "cached", text: reply, level: .telegram, recipe: .standard, eligible: false)
        #expect(otherModel.result.writer == nil)
        #expect(otherModel.writing == false)
    }

    @Test func aChangedReplyOfTheSameLengthDoesNotReuseTheCachedVersion() async throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tailscode-clean-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("clean.json")
        let cache = CleanCache(url: file)
        let device = FakeDevice { _ in
            CleanAnswer(drop: [], text: "Yes, the iPad shares most of it with a fixed header and columns.", promptTokens: nil, answerTokens: nil)
        }
        let desk = CleanDesk(helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: cache)
        desk.useDevice(device)
        _ = desk.result(key: "same", text: reply, level: .telegram, recipe: .standard, eligible: true)
        await settle(desk) { desk.cost.accepted == 1 }
        cache.flush()
        let changed = String(reply.dropLast()) + "!"
        #expect(changed.utf8.count == reply.utf8.count)
        let other = CleanDesk(
            helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: CleanCache(url: file))
        other.useDevice(device)
        let shown = other.result(key: "same", text: changed, level: .telegram, recipe: .standard, eligible: false)
        #expect(shown.result.writer == nil)
        #expect(shown.writing == false)
    }

    @Test func aModelThatInventsKeepsTheRulesVersion() async {
        let device = FakeDevice { _ in CleanAnswer(drop: [], text: "Done in 3 days.", promptTokens: nil, answerTokens: nil) }
        let desk = desk(device)
        _ = desk.result(key: "b", text: reply, level: .grunt, recipe: .standard, eligible: true)
        await settle(desk) { desk.cost.rejected["invented"] == 1 }
        let again = desk.result(key: "b", text: reply, level: .grunt, recipe: .standard, eligible: true)
        #expect(again.result.writer == nil)
        #expect(device.asks == 1)
    }

    @Test func anAskThatCouldNotStartIsAskedAgainOnALaterShowAndTheRulesStandUntilItLands() async {
        let counter = NSLock()
        nonisolated(unsafe) var attempts = 0
        let device = FakeDevice { _ in
            let first = counter.withLock { attempts += 1; return attempts == 1 }
            guard first else {
                return CleanAnswer(
                    drop: [], text: "Yes, the iPad shares most of it with a fixed header and columns.",
                    promptTokens: nil, answerTokens: nil)
            }
            return nil
        }
        let clock = MovingClock()
        let desk = CleanDesk(
            clock: { clock.now }, helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
        desk.useDevice(device)
        _ = desk.result(key: "retry", text: reply, level: .telegram, recipe: .standard, eligible: true)
        await settle(desk) { desk.cost.rejected["no answer"] == 1 }
        let held = desk.result(key: "retry", text: reply, level: .telegram, recipe: .standard, eligible: true)
        #expect(held.writing == false)
        #expect(held.result.writer == nil)
        #expect(device.asks == 1)
        clock.now = clock.now.addingTimeInterval(NeuralGistPolicy.readinessHolds + 10)
        _ = desk.result(key: "retry", text: reply, level: .telegram, recipe: .standard, eligible: true)
        await settle(desk) { device.asks == 2 }
        let landed = desk.result(key: "retry", text: reply, level: .telegram, recipe: .standard, eligible: true)
        #expect(landed.result.writer == "Apple Intelligence")
    }

    @Test func anAskThatCouldNotStartIsNotTakenUpForever() async {
        let device = FakeDevice { _ in nil }
        let clock = MovingClock()
        let desk = CleanDesk(
            clock: { clock.now }, helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
        desk.useDevice(device)
        for round in 1...5 {
            _ = desk.result(key: "cap", text: reply, level: .telegram, recipe: .standard, eligible: true)
            await settle(desk) { (desk.cost.rejected["no answer"] ?? 0) >= min(round, CleanDesk.maxTries) }
            clock.now = clock.now.addingTimeInterval(NeuralGistPolicy.readinessHolds + 10)
        }
        #expect(device.asks == CleanDesk.maxTries)
    }

    @Test func aReplyNotMarkedEligibleNeverWakesTheModel() async {
        let device = FakeDevice { _ in nil }
        let desk = desk(device)
        _ = desk.result(key: "c", text: reply, level: .briefing, recipe: .standard, eligible: false)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(device.asks == 0)
    }

    @Test func rulesAloneNeverAskAModel() async {
        let device = FakeDevice { _ in nil }
        let desk = desk(device)
        var recipe = CleanRecipe.standard
        recipe.modelTidies = false
        #expect(desk.teller(for: recipe) == nil)
    }

    /// The processor time this thread has used, so a suite running beside a hundred others on a
    /// busy machine measures the rules' work and not its wait for a core.
    private static func threadNanoseconds() -> UInt64 {
        var spec = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &spec)
        return UInt64(spec.tv_sec) * 1_000_000_000 + UInt64(spec.tv_nsec)
    }

    /// An unoptimised build: the budget is loose here, and the device bench (`CleanDeviceBench`)
    /// measures the optimised cost on the hardware that pays it. A reply already tidied is
    /// answered from the desk's memo at a small fraction of that.
    @Test func theRulesStayWithinAFrameAndAHeldReplyIsNearlyFree() {
        let desk = desk(FakeDevice { _ in nil })
        desk.isMuted = true
        _ = CleanDesk.rules(reply, level: .briefing, recipe: .standard)
        var times: [UInt64] = []
        for round in 0..<60 {
            for level in CleanLevel.allCases.dropFirst() {
                let began = Self.threadNanoseconds()
                _ = desk.result(key: "warm\(round)", text: reply, level: level, recipe: .standard, eligible: false)
                times.append(Self.threadNanoseconds() - began)
            }
        }
        times.sort()
        let median = times[times.count / 2]
        let held = Self.threadNanoseconds()
        _ = desk.result(key: "warm59", text: reply, level: .telegram, recipe: .standard, eligible: false)
        let hit = Self.threadNanoseconds() - held
        print("CLEAN_RULES_WARM median=\(median)ns p90=\(times[times.count * 9 / 10])ns held=\(hit)ns")
        #expect(median < 8_000_000)
        #expect(hit * 10 < median)
    }

    @Test func theRulesCostAFewMillisecondsAReplyUnoptimised() {
        let desk = desk(FakeDevice { _ in nil })
        desk.isMuted = true
        let began = Self.threadNanoseconds()
        for (index, level) in CleanLevel.allCases.dropFirst().enumerated() {
            _ = desk.result(key: "cost\(index)", text: reply, level: level, recipe: .standard, eligible: false)
        }
        let perReply = Double(Self.threadNanoseconds() - began) / 4
        #expect(desk.cost.rules == 4)
        print("CLEAN_RULES_NS_PER_REPLY \(Int(perReply))")
        #expect(perReply < 5_000_000)
    }
}

@Suite(.serialized) struct CleanTranscriptTests {
    @Test func streamingWordsAreDrawnAsTheySettle() {
        let desk = CleanDesk(helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
        desk.isMuted = true
        CleanChatLevels.set(.briefing, for: "chat-stream")
        defer { CleanChatLevels.set(nil, for: "chat-stream") }
        let open = CleanTranscript.shown(
            reply, key: "s", chat: "chat-stream", surface: .regular, isAnswer: true, sealed: false, eligible: false,
            desk: desk)
        let settled = CleanTranscript.shown(
            reply, key: "s", chat: "chat-stream", surface: .regular, isAnswer: true, sealed: true, eligible: false,
            desk: desk)
        #expect(open.text == settled.text)
        #expect(open.bar == nil)
        #expect(CleanText.words(open.text) < CleanText.words(reply))
        let start = String(reply.prefix(60))
        let early = CleanTranscript.shown(
            start, key: "s", chat: "chat-stream", surface: .regular, isAnswer: true, sealed: false, eligible: false,
            desk: desk)
        #expect(early == .plain(start))
    }

    @Test func everyWordIsDrawnAsWritten() {
        let desk = CleanDesk(helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
        desk.isMuted = true
        CleanChatLevels.set(.everyWord, for: "chat-every")
        defer { CleanChatLevels.set(nil, for: "chat-every") }
        for sealed in [false, true] {
            let shown = CleanTranscript.shown(
                reply, key: "e", chat: "chat-every", surface: .regular, isAnswer: true, sealed: sealed,
                eligible: false, desk: desk)
            #expect(shown == .plain(reply))
        }
    }

    @Test func narrationGoesAtBriefingAndAReplyGetsItsBar() {
        let desk = CleanDesk(helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
        desk.isMuted = true
        CleanChatLevels.set(.briefing, for: "chat-test")
        defer { CleanChatLevels.set(nil, for: "chat-test") }
        let narration = CleanTranscript.shown(
            "Now the iPad side.", key: "n", chat: "chat-test", surface: .regular, isAnswer: false, sealed: true,
            eligible: false, desk: desk)
        #expect(narration.text.isEmpty)
        let shown = CleanTranscript.shown(
            reply, key: "r", chat: "chat-test", surface: .regular, isAnswer: true, sealed: true, eligible: false,
            desk: desk)
        #expect(shown.bar?.level == .briefing && shown.bar?.writer == nil)
        #expect(shown.decisions.count == 3)
        #expect(shown.bar?.line.hasPrefix("Briefing · ") == true)
    }

    @Test func aTidiedReplyIsWrittenARowAtATime() {
        let writes = [false, true, true, false]
        #expect(CleanWrite.window(writes) { _ in false } == CleanWrite.Window(live: 1, end: 2))
        #expect(CleanWrite.window(writes) { $0 == 1 } == CleanWrite.Window(live: 2, end: 3))
        #expect(CleanWrite.window(writes) { writes[$0] } == nil)
        #expect(CleanWrite.window([false, false]) { _ in false } == nil)
    }
}

/// The gate over real replies, which stay on the machine that has them: `CLEAN_CORPUS` names a JSON
/// array of reply strings, and the test reports each stop's words cut and what it kept. Without
/// it the test says nothing, because a repository is no place for somebody's conversations.
@Suite struct CleanCorpusGate {
    /// Questions set in bold as a label and answered in the same paragraph ("**Is it SwiftUI?** It
    /// was not…"): the agent asking itself, not the reader.
    static func boldLabels(_ text: String) -> Set<String> {
        let pattern = try! NSRegularExpression(pattern: #"\*\*([^*\n]+\?)\*\*[ \t]+\S"#)
        let range = NSRange(text.startIndex..., in: text)
        return Set(pattern.matches(in: text, range: range).compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } })
    }

    /// A shown line that ends on an ellipsis the reply never wrote: a sentence cut mid-clause.
    static func clipsMidSentence(_ shown: String, source: String) -> Bool {
        shown.components(separatedBy: "\u{2026}").count > source.components(separatedBy: "\u{2026}").count
    }

    /// Two shown sentences that open on the same six words: one reply said twice.
    static func repeatsASentence(_ shown: String) -> Bool {
        var seen: Set<String> = []
        for block in CleanText.blocks(shown) where !block.isVerbatim {
            for sentence in CleanText.sentences(block.body) {
                let words = CleanText.plain(sentence).lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                guard words.count >= 6 else { continue }
                if !seen.insert(words.prefix(6).joined(separator: " ")).inserted { return true }
            }
        }
        return false
    }

    @Test func eachStopOverRealReplies() throws {
        guard let path = ProcessInfo.processInfo.environment["CLEAN_CORPUS"] else { return }
        let replies = try JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        var everything = CleanRecipe.standard
        everything.keeps = Set(CleanKeep.allCases)
        for (name, recipe) in [("standard", CleanRecipe.standard), ("keepAll", everything)] {
        for level in CleanLevel.allCases.dropFirst() {
            var before = 0
            var after = 0
            var facts = 0
            var factsKept = 0
            var asked = 0
            var asking = 0
            var keptAll = 0
            var clipped = 0
            var repeated = 0
            for reply in replies {
                let result = CleanDesk.rules(reply, level: level, recipe: recipe)
                if Self.clipsMidSentence(result.text, source: reply) { clipped += 1 }
                if Self.repeatsASentence(result.text) { repeated += 1 }
                before += result.wordsBefore
                after += result.wordsAfter
                let source = CleanFacts(reply)
                let shown = CleanFacts(result.text + "\n" + result.decisions.map(\.question).joined(separator: "\n"))
                let wanted = source.numbers.union(source.files).union(source.links)
                let kept = wanted.intersection(shown.numbers.union(shown.files).union(shown.links))
                facts += wanted.count
                factsKept += kept.count
                if kept.count == wanted.count { keptAll += 1 }
                let labels = Self.boldLabels(reply)
                let questions = CleanText.sentences(CleanText.plain(reply)).filter { $0.hasSuffix("?") && !labels.contains($0) }.count
                let stillAsked = CleanText.sentences(CleanText.plain(result.text)).filter { $0.hasSuffix("?") }.count
                asked += questions
                asking += min(questions, result.decisions.count + stillAsked)
            }
            let cut = 1 - Double(after) / Double(max(before, 1))
            print(
                "CLEAN_GATE recipe=\(name) level=\(level.id) replies=\(replies.count) words=\(before)->\(after) cut=\(String(format: "%.1f", cut * 100))% facts=\(factsKept)/\(facts) repliesWithEveryFact=\(keptAll)/\(replies.count) questions=\(asking)/\(asked) clipped=\(clipped) repeated=\(repeated)"
            )
        }
        }
    }
}

@Suite struct CleanClipTests {
    @Test("a clip never ends inside an open parenthesis or on a dangling article")
    func cleanCut() {
        let line = "Fixed and merged so far: the sidebar's This Week pictures now open on a tap (and the rest of it follows later)"
        let cut = CleanText.clip(line, words: 16)
        #expect(cut == "Fixed and merged so far: the sidebar's This Week pictures now open on a tap\u{2026}")
        #expect(CleanText.clip("one two three the four", words: 4) == "one two three\u{2026}")
        #expect(CleanText.clip("short line", words: 16) == "short line")
    }
}

@Suite struct CleanLadderTests {
    @Test func eachStopKeepsNoMoreThanTheOneAboveIt() {
        let rungs = CleanLadder.rungs(reply, recipe: .standard)
        #expect(rungs.map(\.level) == CleanLevel.allCases)
        #expect(rungs.first?.kept == 1)
        #expect(rungs.first?.words == CleanText.words(reply))
        for (upper, lower) in zip(rungs, rungs.dropFirst()) {
            #expect(lower.words <= upper.words, "\(lower.level) keeps more than \(upper.level)")
        }
        #expect(rungs.allSatisfy { (0...1).contains($0.kept) })
    }

    @Test func aRungMatchesWhatTheRulesWriteAtThatStop() {
        for rung in CleanLadder.rungs(reply, recipe: .standard) where rung.level != .everyWord {
            #expect(rung.words == CleanDesk.rules(reply, level: rung.level, recipe: .standard).wordsAfter)
        }
    }

    @Test func anEmptyReplyKeepsAllOfNothing() {
        let rungs = CleanLadder.rungs("", recipe: .standard)
        #expect(rungs.count == CleanLevel.allCases.count)
        #expect(rungs.allSatisfy { $0.kept <= 1 && $0.kept >= 0 })
    }

    @Test func readingTimeIsSaidInSecondsThenMinutes() {
        #expect(CleanReceipt.seconds(reading: 0) == 0)
        #expect(CleanReceipt.seconds(reading: 238) == 60)
        #expect(CleanReceipt.duration(reading: 100).hasSuffix("s"))
        #expect(!CleanReceipt.duration(reading: 100).contains("min"))
        #expect(CleanReceipt.duration(reading: 476).contains("min"))
    }
}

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

    private func read(_ messages: [ChatMessage], at level: CleanLevel = .briefing, turnOpen: Bool = false) -> CleanUpdates {
        CleanUpdates.read(messages, level: level, name: level.title, turnOpen: turnOpen)
    }

    @Test func aRunOfStatusLinesReadsAsItsNewestUnderABar() {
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
        func note(_ id: String) -> ChatMessage {
            ChatMessage(
                id: id, role: .system, agentType: .claudeCode,
                parts: [
                    MessagePart(
                        id: "\(id)/note",
                        kind: .note(TranscriptNote(.workFinished("Tour builder", work: .agent, outcome: .completed))))
                ], createdAt: Date())
        }
        let messages = [message("q", "Go.", role: .user), answer, note("n0"), message("p1", "Builder at 3 of 9."), note("n1"),
            message("p2", "Builder at 6 of 9."), note("n2"), message("p3", "Builder at 9 of 9; reviewing next."), note("n3"),
            message("report", Array(repeating: "The review found nothing to change in the tour.", count: 8).joined(separator: " "))]
        let updates = read(messages)
        #expect(updates.hidden == ["n0", "p1", "n1", "p2", "n2"])
        #expect(updates.bars["p3"]?.folded == 2)
        #expect(read([message("q", "Go.", role: .user), answer, note("n0"), message("p1", "Builder at 3 of 9.")]) == .none)
    }

    @Test func theRunKeepsItsKeyAsNewLinesArrive() {
        let before = read([message("q", "Go.", role: .user), answer] + pings("m", 2)).bars["m2"]?.key
        let after = read([message("q", "Go.", role: .user), answer] + pings("m", 4)).bars["m4"]?.key
        #expect(before == after)
    }
}

@Suite struct CleanMarkTests {
    private func bar(key: String, chat: String?, suggestion: CleanLevel? = nil, folded: Int = 0) -> CleanBar {
        CleanBar(
            key: key, chat: chat, level: .briefing, name: "Briefing", wordsBefore: 400, wordsAfter: 60,
            writer: nil, place: nil, unfolded: CleanUnfold.isOpen(key), writing: false, suggestion: suggestion,
            folded: folded)
    }

    @Test func aPressOpensTheReplyAndASecondTidiesItAgain() {
        let key = "mark-\(UUID().uuidString)"
        let address = CleanMark.address(bar(key: key, chat: "chat with spaces & marks"))
        #expect(CleanMark.owns(address))
        #expect(CleanMark.press(address))
        #expect(CleanUnfold.isOpen(key))
        #expect(CleanMark.symbol(bar(key: key, chat: nil)) == "rectangle.compress.vertical")
        #expect(CleanMark.press(address))
        #expect(!CleanUnfold.isOpen(key))
        #expect(CleanMark.glyph(bar(key: key, chat: nil)) == "\u{2304}")
    }

    @Test func anOpenedReplyStaysOpenAcrossLaunches() {
        let key = "mark-\(UUID().uuidString)"
        CleanUnfold.toggle(key, chat: nil, level: .briefing)
        CleanUnfold.reload()
        #expect(CleanUnfold.isOpen(key))
        CleanUnfold.toggle(key, chat: nil, level: .briefing)
        CleanUnfold.reload()
        #expect(!CleanUnfold.isOpen(key))
    }

    @Test func anotherAddressIsLeftToTheBrowser() {
        let web = URL(string: "https://example.com/?key=x&level=2")!
        #expect(!CleanMark.owns(web))
        #expect(!CleanMark.press(web))
    }

    @Test func aLineWithAnOfferOrFoldedUpdatesKeepsItsRow() {
        #expect(CleanMark.fits(bar(key: "a", chat: "c")))
        #expect(!CleanMark.fits(bar(key: "a", chat: "c", suggestion: .edited)))
        #expect(!CleanMark.fits(bar(key: "a", chat: "c", folded: 3)))
    }
}

/// The reply and the re-ask behind the screenshot that showed one sentence twice, clipped, and an
/// old question line over the card asking it again.
@Suite struct CleanChoosingTests {
    private static let verdict = """
        I'd say no. A chat without 7TV, BTTV and FFZ emotes shows words like "KEKW" where the pictures should be, so it reads as broken, and those emotes are the headline in the subtitle, free in every rival app and art uploaded by other people (I couldn't find 7TV's API terms; [Chatterino](https://wiki.chatterino.com/Third_party_services/) loads them free). It would also break Embr's own rule that nothing about chat sits behind a purchase. The D42-style taste that fits is Hyper Low Latency: one stream a day for real, then it seals back to standard latency with "Keep Hyper Low Latency on" as the way to buy.

        Should I build a daily Hyper Low Latency taste, or an emote-free taste of the Founding Member looks in your own chat?
        """

    private static let reask = """
        That was a question about strategy, and choosing what to gate in a paid product is your decision under the money rules, so I haven't built anything.

        Should I build a daily Hyper Low Latency taste, or a try-on of the Founding Member looks in your own chat?
        """

    @Test("no. before a word ends a sentence; No. before a number does not")
    func noEndsASentence() {
        #expect(CleanText.sentences("I'd say no. A chat reads as broken.") == ["I'd say no.", "A chat reads as broken."])
        #expect(CleanText.sentences("See No. 5 in the list. Then ship.") == ["See No. 5 in the list.", "Then ship."])
    }

    @Test("an opinion that something reads as broken is not an error to keep; a broken command is")
    func errorsAreReports() {
        #expect(!CleanFacts.isAboutErrors("Without emotes it reads as broken."))
        #expect(CleanFacts.isAboutErrors("`swift build` is broken on Linux."))
        #expect(CleanFacts.isAboutErrors("The upload failed twice."))
    }

    @Test(arguments: [CleanLevel.briefing, .telegram, .grunt])
    func everyStopKeepsWholeSentencesOnceAndTheVerdictFirst(level: CleanLevel) {
        for keeps in [CleanRecipe.standard.keeps, Set(CleanKeep.allCases)] {
            var recipe = CleanRecipe.standard
            recipe.keeps = keeps
            let result = CleanDesk.rules(Self.verdict, level: level, recipe: recipe)
            #expect(!result.text.contains("\u{2026}"), "\(level) clipped: \(result.text)")
            #expect(!CleanCorpusGate.repeatsASentence(result.text), "\(level) repeated: \(result.text)")
            #expect(result.text.hasPrefix("I'd say no."))
            #expect(result.decisions.count == 1)
            #expect(result.wordsAfter <= result.wordsBefore)
        }
    }

    @Test("the sentence the question leans on stays beside the verdict")
    func theQuestionKeepsItsContext() {
        let result = CleanDesk.rules(Self.verdict, level: .telegram, recipe: .standard)
        #expect(result.text.contains("Hyper Low Latency: one stream a day"))
        #expect(CleanText.words(result.text) <= CleanLevel.telegram.wordCeiling!)
    }

    @Test("a kept link whose sentence did not fit rides alone, never the sentence again")
    func aKeptLinkRidesAlone() {
        var recipe = CleanRecipe.standard
        recipe.keeps = [.links]
        let result = CleanDesk.rules(Self.verdict, level: .telegram, recipe: recipe)
        #expect(result.text.contains("[Chatterino](https://wiki.chatterino.com/Third_party_services/)"))
        #expect(!result.text.contains("KEKW"))
    }

    @Test("a model's rewrite that already tells a kept sentence gets its link back, not the sentence")
    func aRewriteGetsTheLinkNotTheSentence() {
        let prose = CleanDecisions.read(CleanText.blocks(Self.verdict)).rest
        let verdict = CleanCheck.rewrite(
            "I'd say no: a chat without 7TV, BTTV and FFZ emotes shows words where the pictures should be, and those emotes are free in every rival app.",
            source: prose, level: .telegram, keeps: [.links])
        guard case .accepted(let blocks) = verdict else {
            Issue.record("rejected: \(verdict)")
            return
        }
        let text = CleanText.markdown(blocks)
        #expect(text.contains("[Chatterino](https://wiki.chatterino.com/Third_party_services/)"))
        #expect(!text.contains("KEKW"))
    }

    @Test("an older answer's questions stand down when the open answer asks them again")
    func aReaskedQuestionShowsOnce() {
        let older = ChatMessage(
            id: "a", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "a-x", kind: .text(Self.verdict))], createdAt: Date())
        let newer = ChatMessage(
            id: "b", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "b-x", kind: .text(Self.reask))], createdAt: Date())
        let other = ChatMessage(
            id: "c", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "c-x", kind: .text("Which port should the bridge listen on?"))], createdAt: Date())
        #expect(CleanTranscript.superseded([older, newer], open: "b:b-x") == ["a:a-x"])
        #expect(CleanTranscript.superseded([older, other], open: "c:c-x").isEmpty)
        #expect(CleanTranscript.superseded([older, newer], open: nil).isEmpty)
        let reading = CleanReading.of([older, newer], chat: "chat", surface: .regular, turnOpen: false)
        let shown = CleanShown(
            text: "", bar: nil, decisions: CleanDecisions.read(CleanText.blocks(Self.verdict)).decisions)
        #expect(reading.asking(shown, key: "a:a-x") == nil)
        #expect(reading.asking(shown, key: "b:b-x")?.active == true)
        let unrelated = CleanReading.of([older, other], chat: "chat", surface: .regular, turnOpen: false)
        #expect(reading.stamp(of: older) != unrelated.stamp(of: older))
    }
}
