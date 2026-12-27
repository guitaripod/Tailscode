import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("What goes into a sentence of the Journal, and what may come out")
struct JournalTextTests {
    private typealias Fixtures = JournalFixtures

    @Test("a change is said as a person would say it")
    func plain() {
        #expect(JournalText.plain("feat(ios): draw the tides") == "Draw the tides")
        #expect(JournalText.plain("fix!: keep the session") == "Keep the session")
        #expect(JournalText.plain("Note: this stays") == "This stays")
        #expect(JournalText.plain("Draw https://x.y") == "Draw https://x.y")
        #expect(JournalText.lead("Keep the session when the page reloads: it was lost before") == "Keep the session when the page reloads")
        #expect(JournalText.lead("Ship it: now") == "Ship it: now", "a head too short to stand alone keeps its tail")
    }

    @Test("cut at a word, with the mark that says something was cut")
    func clip() {
        #expect(JournalText.clip("one two three", 9) == "one two…")
        #expect(JournalText.clip("short", 9) == "short")
        #expect(JournalText.clip(String(repeating: "x", count: 20), 5) == "xxxxx…")
    }

    @Test("the few changes that stand for all are spread over the whole of the work, each once")
    func spread() {
        let many = (0..<40).map { "Change number \($0)" }
        let few = JournalText.spread(many, 6)
        #expect(few.count == 6 && few.first == many.first && few.last == many.last && Set(few).count == 6)
        #expect(JournalText.spread(["Same change", "same change", "tiny"], 6) == ["Same change"])
        #expect(JournalText.spread([], 6).isEmpty)
    }

    @Test("a number nobody gave the model never reaches the page, and one it was given does")
    func numbers() {
        #expect(JournalText.proven("Fixed 12 crashes", by: "Fixed crashes", as: .piece("x")) == nil)
        #expect(JournalText.proven("Fixed 12 crashes", by: "12 crashes gone", as: .piece("x")) == "Fixed 12 crashes.")
        #expect(JournalText.proven("Shipped 3.2", by: "version 3.21", as: .headline) == nil)
    }

    @Test("a sentence is one line, with no marks round it, and a headline has no full stop")
    func shape() {
        #expect(JournalText.proven("\"The map opens\nat once.\"", by: "", as: .headline) == "The map opens at once")
        #expect(JournalText.proven("- the map opened", by: "", as: .piece("x")) == "The map opened.")
        #expect(JournalText.proven("  ", by: "", as: .lede) == nil)
        #expect(JournalText.proven("…!?…", by: "", as: .lede) == nil)
        #expect(JournalText.proven(String(repeating: "long ", count: 30), by: "", as: .headline) == nil)
    }

    @Test("a name on the page is made of words the titles hold, and none says another at more length")
    func names() {
        let titles = "Tide charts for the week\nSign-in loops on older iPads"
        #expect(JournalText.names(["tide charts", "Tide charts for the week", "Sign-in", "Weather"], by: titles) == ["Tide charts", "Sign-in"])
        #expect(JournalText.names(["", "  "], by: titles).isEmpty)
        #expect(JournalText.names((0..<9).map { "w\($0)" }, by: (0..<9).map { "w\($0)" }.joined(separator: " ")).count == JournalText.namesShown)
    }

    @Test("an ask carries the title, the project and the changes, and a talk what was asked and answered")
    func asks() {
        let page = Fixtures.page(Fixtures.busy)
        guard let tide = page.piece("arch/s1"), var talk = page.talks.first else { return #expect(Bool(false)) }
        let ask = JournalAsk.piece(tide, language: nil)
        #expect(ask.evidence.contains("Called: Tide charts") && ask.evidence.contains("Project: harbor"))
        #expect(ask.evidence.contains("- Draw the week's tides as one curve"))
        #expect(!ask.evidence.contains("feat(ios)"))
        talk.question = "Which one?"
        let told = JournalAsk.piece(talk, language: "German")
        #expect(told.evidence.contains("Asked: Which one?") && told.evidence.contains("Answer: One that floats."))
        #expect(told.rules.contains("Write in German"))
        #expect(!ask.rules.contains("Write in"))
    }

    @Test("an ask is short enough for a model with four thousand tokens, whatever the chat was")
    func bounded() {
        let entries = (0..<400).map {
            Fixtures.entry("\($0)", String(repeating: "A very long subject indeed ", count: 40) + "\($0)", at: Fixtures.at(9), title: String(repeating: "Title ", count: 90))
        }
        let page = Fixtures.page(JournalEvidence(commits: entries))
        let ask = JournalAsk.piece(page.pieces[0], language: nil)
        #expect(ask.evidence.count + ask.rules.count < 3_000)
        #expect(JournalAsk.names(page.pieces).evidence.count < 1_000)
    }
}

@Suite("Which chats get a sentence, and in what order")
struct JournalPlanTests {
    private typealias Fixtures = JournalFixtures

    @Test("the top story first, then one from every other project, then the rest down the page")
    func order() {
        let page = Fixtures.page(Fixtures.busy)
        let plan = JournalPlan(page)
        #expect(plan.lead?.sessionID == "s1")
        #expect(plan.seconds.map(\.sessionID) == ["s3", "s2", "s4"])
        #expect(plan.rest.isEmpty)
        #expect(plan.ids.count == 4)
    }

    @Test("a page gets so many lines and no more, and no chat is asked about twice")
    func bounds() {
        let entries = (0..<60).flatMap { chat in
            (0..<2).map {
                Fixtures.entry(
                    "\(chat)-\($0)", "Change \($0)", at: Fixtures.at(Double(chat % 14)), chat: "c\(chat)", title: "Chat \(chat)",
                    project: "p\(chat % 9)")
            }
        }
        let talks = (0..<9).map { Fixtures.chat("t\($0)", "Talk \($0)", from: Fixtures.at(1), to: Fixtures.at(2)) }
        let plan = JournalPlan(Fixtures.page(JournalEvidence(commits: entries, chats: talks)))
        let all = [plan.lead].compactMap { $0 } + plan.seconds + plan.rest
        #expect(all.count <= JournalPlan.lines + 1)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.count { $0.changes.isEmpty } == JournalPlan.talks)
        #expect(plan.seconds.count == JournalPlan.ledeLines)
    }

    @Test("one change says itself better than a sentence about it would")
    func single() {
        let page = Fixtures.page(Fixtures.busy)
        #expect(page.piece("arch/s2").map(JournalPlan.isAsked) == false)
        #expect(page.piece("arch/s1").map(JournalPlan.isAsked) == true)
        #expect(page.piece("arch/s4").map(JournalPlan.isAsked) == true)
    }

    @Test("a day of talk alone is led by a talk")
    func talkOnly() {
        let page = Fixtures.page(JournalEvidence(chats: [Fixtures.chat("t", "Talk", from: Fixtures.at(1), to: Fixtures.at(2))]))
        #expect(JournalPlan(page).lead?.sessionID == "t")
        #expect(JournalPlan(Fixtures.page(JournalEvidence())).lead == nil)
    }
}
