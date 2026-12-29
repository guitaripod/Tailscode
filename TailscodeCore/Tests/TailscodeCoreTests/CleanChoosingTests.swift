import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct CleanMarkTests {
    private func bar(key: String, chat: String?) -> CleanBar {
        CleanBar(
            key: key, chat: chat, name: "Briefing", wordsBefore: 400, wordsAfter: 60,
            writer: nil, place: nil, unfolded: CleanUnfold.isOpen(key), writing: false, folded: 0)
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
        CleanUnfold.toggle(key)
        CleanUnfold.reload()
        #expect(CleanUnfold.isOpen(key))
        CleanUnfold.toggle(key)
        CleanUnfold.reload()
        #expect(!CleanUnfold.isOpen(key))
    }

    @Test func anotherAddressIsLeftToTheBrowser() {
        let web = URL(string: "https://example.com/?key=x&level=2")!
        #expect(!CleanMark.owns(web))
        #expect(!CleanMark.press(web))
    }

    @Test func theMenuMovesTheChatAStopAndLeavesOutTheStopsItHasRunOutOf() throws {
        let chat = "mark-chat-\(UUID().uuidString)"
        let address = CleanMark.address(bar(key: "mark-\(UUID().uuidString)", chat: chat))
        func acts() -> [CleanMark.Choice.Act] { CleanMark.choices(address, surface: .regular).map(\.act) }
        CleanChatLevels.set(.briefing, for: chat)
        defer { CleanChatLevels.set(nil, for: chat) }
        #expect(acts() == [.toggle, .shorter, .fuller])
        let fuller = try #require(CleanMark.take(.fuller, at: address, surface: .regular))
        #expect(fuller == CleanLevel.briefing.fuller())
        #expect(CleanMark.take(.shorter, at: address, surface: .regular) == .briefing)

        while CleanMark.take(.shorter, at: address, surface: .regular) != nil {}
        #expect(acts() == [.toggle, .fuller])
        while CleanMark.take(.fuller, at: address, surface: .regular) != nil {}
        #expect(acts() == [.toggle, .shorter])
    }

    @Test func theMenuOpensAReplyAndSaysSoOnceItIsOpen() {
        let key = "mark-\(UUID().uuidString)"
        let address = CleanMark.address(bar(key: key, chat: nil))
        #expect(CleanMark.choices(address, surface: .small).map(\.title) == ["Show all"])
        #expect(CleanMark.take(.toggle, at: address, surface: .small) == nil)
        #expect(CleanUnfold.isOpen(key))
        #expect(CleanMark.choices(address, surface: .small).map(\.title) == ["Show less"])
        CleanUnfold.toggle(key)
        #expect(CleanMark.choices(URL(string: "https://example.com")!, surface: .small).isEmpty)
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

    private static let twoLongSentences = """
        Tailscode 2.2 is ready but not submitted: the logos and borrowed names are gone from the app, store pictures and site, the levels are now Flare, Blaze, Inferno, Redline and Bluefire, and the store name is "Tailscode: Remote", because Apple's notice, which is only about Tailscode, does quote "icon or name", and the old title ranked in the US for neither "claude code" nor "claude code remote". What else: the live App Store event still says "Outer Rim", Embr's Twitch, 7TV and BTTV keywords carry the same risk, "Tailscode" sounding like Tailscale is the riskiest thing I kept, and a few Mac pictures are patched from other captures because screen capture broke on the MacBook.

        Submit 2.2 for iOS and Mac and pull the event now (Apple's deadline is 30 December): yes, or wait?
        """

    @Test("one digit in a long sentence keeps its clause, never the whole sentence")
    func aNumberDoesNotHoldALongSentence() {
        var recipe = CleanRecipe.standard
        recipe.keeps = [.code, .numbers]
        let rungs = CleanLadder.rungs(Self.twoLongSentences, recipe: recipe)
        let kept = Dictionary(uniqueKeysWithValues: rungs.map { ($0.level, $0.kept) })
        #expect(kept[.telegram]! < 0.75)
        #expect(kept[.grunt]! < 0.4)
        for level in [CleanLevel.telegram, .grunt] {
            let text = CleanDesk.rules(Self.twoLongSentences, level: level, recipe: recipe).text
            #expect(text.hasPrefix("Tailscode 2.2 is ready but not submitted"))
            #expect(text.contains("7TV and BTTV keywords carry the same risk."))
            #expect(!text.contains("patched from other captures"))
        }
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
