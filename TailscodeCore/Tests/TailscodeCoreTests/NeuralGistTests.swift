import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

enum GistFixtures {
    typealias NF = NeuralTurnFixtures

    /// Five rounds of a note and three commands: twenty steps, the third round's first command
    /// failing and its second passing.
    static func messages(rounds: Int = 5, answer: Bool = true, secret: Bool = false) -> [ChatMessage] {
        var out: [ChatMessage] = [NF.user(0, "ship the film")]
        for round in 0..<rounds {
            let note = secret && round == 0 ? "Round 0 with API_TOKEN=abcd1234 in hand." : "Round \(round) of the work is under way."
            out.append(NF.message(round * 2 + 1, [.text(note)], model: "fable"))
            let first = round == 2 ? NF.bash("make all", out: ["error: no rule"], status: .error) : NF.bash("ls \(round)", out: ["a"])
            let second = round == 2 ? NF.bash("make all", out: ["built"]) : NF.bash("pwd \(round)", out: ["/x"])
            out.append(NF.message(round * 2 + 2, [first, second, NF.edit("src/File\(round).swift", added: 4, removed: 1)], model: "fable"))
        }
        if answer { out.append(NF.message(rounds * 2 + 1, [.text("All shipped.")], model: "fable")) }
        return out
    }

    static func model(rounds: Int = 5, running: Bool = false, secret: Bool = false) -> NeuralBrainModel {
        BrainFixtures.model(
            NeuralTurns.partition(messages: messages(rounds: rounds, answer: !running, secret: secret), running: running)[0])
    }

    /// A turn the agent never spoke in, the way opencode runs one: calls with thoughts between
    /// them and no note anywhere, the answer still being written.
    static func quietMessages(calls: Int = 30, thoughts: Bool = false) -> [ChatMessage] {
        var parts: [MessagePart.Kind] = []
        for call in 0..<calls {
            if thoughts { parts.append(.reasoning("Considering call \(call) before making it.")) }
            parts.append(NF.bash("step \(call)", out: ["ok"]))
        }
        return [NF.user(0, "widen the cards"), NF.message(1, parts, streaming: true)]
    }

    static func quietModel(calls: Int = 30, thoughts: Bool = false) -> NeuralBrainModel {
        BrainFixtures.model(
            NeuralTurns.partition(messages: quietMessages(calls: calls, thoughts: thoughts), running: true)[0])
    }

    static func ask(_ model: NeuralBrainModel, told: NeuralGist? = nil, answer: String? = nil) -> NeuralGistAsk? {
        NeuralGistAsk.make(
            account: model.account(answer: answer), stepCount: model.steps.count,
            running: model.turn.outcome == .running, prompt: "ship the film", answer: answer, told: told,
            language: "English")
    }

    static func completion(_ content: String) -> Data {
        let body: [String: Any] = ["choices": [["message": ["role": "assistant", "content": content]]]]
        return try! JSONSerialization.data(withJSONObject: body)
    }

    static let written =
        #"{"title": "Shipping the film.", "now": "Everything shipped.", "stages": [{"says": "The agent looked around", "to": 6}, {"says": "built the project", "to": 13}, {"says": "Shipped it", "to": 19}]}"#

    static let helper = ImageGenHelper(address: "http://127.0.0.1:8081", model: "pennyroyal", label: "Pennyroyal")
    /// The same model where the person picked it, which puts it before the device's own.
    static let picked = ImageGenHelper(
        address: "http://127.0.0.1:8081", model: "pennyroyal", label: "Pennyroyal", chosenByHand: true)
    /// The same model on a machine of the person's network that no test runs on.
    static let elsewhere = ImageGenHelper(address: "http://10.255.255.254:8081", model: "pennyroyal", label: "Pennyroyal")
}

final class GistTransport: NeuralGistTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [Data] = []
    var answer = GistFixtures.completion(GistFixtures.written)
    var fails = false
    var fitsUnder: Int?

    var asked: [String] {
        lock.withLock {
            bodies.compactMap { data in
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                let messages = object?["messages"] as? [[String: Any]]
                return messages?.last?["content"] as? String
            }
        }
    }

    func post(_ url: URL, body: Data) async throws -> Data {
        lock.withLock { bodies.append(body) }
        if fails { throw URLError(.cannotConnectToHost) }
        if let fitsUnder, let last = asked.last, last.count > fitsUnder { throw NeuralGistTooLong() }
        return answer
    }
}

final class GistMemory: @unchecked Sendable {
    private let lock = NSLock()
    private var held = true
    private var looks = 0
    var inMemory: Bool {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
    var looked: Int { lock.withLock { looks } }
    func look() -> Bool { lock.withLock { looks += 1; return held } }
}

final class GistClock: @unchecked Sendable {
    private let lock = NSLock()
    private var held = Date(timeIntervalSince1970: 2_000_000)
    var now: Date { lock.withLock { held } }
    func advance(_ seconds: TimeInterval) { lock.withLock { held = held.addingTimeInterval(seconds) } }
}

@Suite("Ironwit in short")
struct NeuralGistTests {
    typealias G = GistFixtures

    private func eventually(_ what: @escaping @Sendable () -> Bool) async -> Bool {
        await waitUntil { what() }
    }

    private func desk(_ transport: any NeuralGistTransport, _ clock: GistClock, ready: Bool = true, on: Bool = true) -> NeuralGistDesk {
        NeuralGistDesk(
            transport: transport, clock: { clock.now }, helper: { G.helper }, isOn: { on },
            isReady: { _ in ready })
    }

    @Test func aShortTurnIsNotTold() {
        #expect(!NeuralGistPolicy.worthTelling(stepCount: 9))
        #expect(NeuralGistPolicy.worthTelling(stepCount: 10))
        #expect(G.ask(G.model(rounds: 2)) == nil)
    }

    @Test func stagesAskedForGrowWithTheTurn() {
        #expect(NeuralGistPolicy.stageBounds(stepCount: 20) == 2...3)
        #expect(NeuralGistPolicy.stageBounds(stepCount: 150) == 3...5)
        #expect(NeuralGistPolicy.stageBounds(stepCount: 280) == 5...7)
        #expect(NeuralGistPolicy.stageBounds(stepCount: 900) == 10...12)
        #expect(NeuralGistPolicy.stageBounds(stepCount: 1_641) == 16...18)
        #expect(NeuralGistPolicy.stageBounds(stepCount: 9_000) == 18...20)
    }

    @Test func aTurnTheAgentNeverSpokeInIsToldInPartsItNames() throws {
        let model = G.quietModel(calls: 120, thoughts: true)
        let ask = try #require(G.ask(model))
        let parts = try #require(ask.parts)
        let bounds = NeuralGistPolicy.stageBounds(stepCount: model.steps.count)
        #expect(bounds.contains(parts.count))
        #expect(parts.first?.from == 1 && parts.last?.to == model.steps.count)
        #expect(zip(parts, parts.dropFirst()).allSatisfy { $0.to + 1 == $1.from })
        #expect(ask.system.contains("exactly \(parts.count) names"))
        let names = parts.indices.map { "\"did part \($0 + 1)\"" }.joined(separator: ", ")
        let gist = try #require(
            ask.read(#"{"title": "Widening the cards", "now": "Widening the second card", "stages": [\#(names)]}"#, writer: "w", place: ""))
        #expect(gist.stages.count == parts.count && gist.stages.count > 1)
    }

    @Test func aNoteLessTurnWithNoThoughtsIsCutIntoEvenRunsRatherThanKeptWhole() throws {
        let model = G.quietModel(calls: 30)
        let ask = try #require(
            NeuralGistAsk.makeParted(
                account: model.account(), stepCount: model.steps.count, running: true,
                prompt: "widen the cards", answer: nil, language: "English"))
        let parts = try #require(ask.parts)
        #expect(parts.count > 1)
        #expect(parts.first?.from == 1 && parts.last?.to == model.steps.count)
        #expect(zip(parts, parts.dropFirst()).allSatisfy { $0.to + 1 == $1.from })
    }

    @Test func aTurnTheAgentSpokeInIsStillToldInItsOwnStages() throws {
        let ask = try #require(G.ask(G.model()))
        #expect(ask.parts == nil)
        #expect(ask.system.contains(#""stages": [{"says""#))
    }

    @Test func aTurnIsToldAgainOnlyWhenItGrewAndTheWaitPassed() {
        let told = (stepCount: 40, running: true)
        func due(_ steps: Int, running: Bool = true, since: TimeInterval?, took: TimeInterval? = 2, failed: Bool = false) -> Bool {
            NeuralGistPolicy.isDue(
                told: told, stepCount: steps, running: running, sinceLast: since, lastTook: took, failed: failed)
        }
        #expect(NeuralGistPolicy.isDue(told: nil, stepCount: 40, running: true, sinceLast: nil, lastTook: nil, failed: false))
        #expect(!due(43, since: 300))
        #expect(!due(60, since: 10))
        #expect(due(60, since: 21))
        #expect(!due(60, since: 60, took: 30))
        #expect(due(60, since: 241, took: 30))
        #expect(due(40, running: false, since: 1))
        #expect(
            NeuralGistPolicy.isDue(
                told: (stepCount: 40, running: false), stepCount: 42, running: true, sinceLast: 1, lastTook: 2,
                failed: false))
        #expect(!due(60, since: 30, failed: true))
        #expect(due(60, since: 91, failed: true))
    }

    @Test func theLogIsTheAccountInOrder() throws {
        let ask = try #require(G.ask(G.model(), answer: "All shipped."))
        #expect(ask.stepCount == 20)
        #expect(ask.ends == [1, 4, 5, 8, 9, 12, 13, 16, 17, 20])
        #expect(ask.user.contains("What the person asked: ship the film"))
        #expect(ask.user.contains("The session is finished."))
        #expect(ask.user.contains("1. SAID: Round 0 of the work is under way."))
        #expect(ask.user.contains("2-4. WORK: "))
        #expect(ask.user.contains("What it answered at the end: All shipped."))
        #expect(ask.system.contains("2 to 3 stages"))
        #expect(!ask.system.contains("Write the title"))
    }

    @Test func theAskTurnsThinkingOffForEveryServer() throws {
        let ask = try #require(G.ask(G.model(), answer: "All shipped."))
        let body = try #require(try JSONSerialization.jsonObject(with: ask.body(model: "qwen3.5:4b")) as? [String: Any])
        #expect(body["reasoning_effort"] as? String == "none")
        #expect((body["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false)
        let format = try #require(body["response_format"] as? [String: Any])
        let held = try #require((format["json_schema"] as? [String: Any])?["schema"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect(held["required"] as? [String] == ["now", "stages", "title"])
    }

    @Test func aRunningTurnSaysSoAndSendsNoAnswer() throws {
        let ask = try #require(G.ask(G.model(running: true), answer: "ignored"))
        #expect(ask.running)
        #expect(ask.user.contains("The session is still running."))
        #expect(!ask.user.contains("What it answered"))
    }

    @Test func aSecretInANoteNeverTravels() throws {
        let ask = try #require(G.ask(G.model(secret: true)))
        #expect(!ask.user.contains("abcd1234"))
        #expect(ask.user.contains("API_TOKEN="))
    }

    @Test func anotherLanguageIsAskedFor() {
        #expect(NeuralGistAsk.system(stages: 2...4, stepCount: 40, running: false, language: "Finnish").contains("in Finnish"))
    }

    @Test func aFinishedSessionIsAskedForItsOutcomeAndARunningOneForItsWork() {
        for ask in [
            { NeuralGistAsk.system(stages: 2...4, stepCount: 40, running: $0, language: nil) },
            { NeuralGistAsk.partedSystem(count: 3, running: $0, language: nil) },
        ] {
            #expect(ask(false).contains("The session is finished: answer the person."))
            #expect(!ask(false).contains("still running") && !ask(false).contains("-ing"))
            #expect(ask(true).contains("still running") && !ask(true).contains("session is finished"))
            #expect(!ask(true).contains("Example"))
        }
        #expect(
            NeuralGistAsk.system(stages: 2...4, stepCount: 40, running: true, language: nil)
                .contains("the last stage's \"to\" is always 40."))
    }

    @Test func aLongRunOfWorkSaysHowItBeganAndHowItEnded() throws {
        typealias NF = NeuralTurnFixtures
        func work(_ count: Int, says: (Int) -> String, failing: Int? = nil) throws -> NeuralAccount.Work {
            let calls = (1...count).map { index in
                NF.tool(
                    "Bash", ["command": .string("ls \(index)"), "description": .string(says(index))],
                    out: ["error: x"], status: index == failing ? .error : .completed)
            }
            let turn = NeuralTurns.partition(
                messages: [NF.user(0), NF.message(1, calls), NF.message(2, [.text("done")])], running: false)[0]
            let items = NeuralBrainModel(turn: turn).account(answer: "done", prompt: "p").items
            return try #require(items.lazy.compactMap { if case .work(let work) = $0 { work } else { nil } }.first)
        }
        let long = try work(12, says: { "Step \($0)" })
        #expect(NeuralGistAsk.did(long, limit: 300) == "Step 1; Step 2; Step 3; 6 more; Step 10; Step 11; Step 12")
        #expect(NeuralGistAsk.did(long, limit: 24) == "Step 1; 10 more; Step 12")
        #expect(NeuralGistAsk.did(try work(2, says: { "Step \($0)" }), limit: 300) == "Step 1; Step 2")
        let past = NeuralGistAsk.did(try work(3, says: { "Step \($0)" }, failing: 1), limit: 300)
        #expect(past == "Step 1; Step 2; Step 3 (1 error on the way)")
    }

    @Test func onlyStagesThatCarryWeightAreShownAgain() {
        let told = NeuralGist(
            title: "T", now: "N",
            stages: [
                .init(says: "Light", from: 1, to: 3), .init(says: "Heavy", from: 4, to: 60),
                .init(says: "Last", from: 61, to: 80),
            ], stepCount: 80, running: true, writer: "P", place: "arch", writtenAt: Date())
        let heavy = NeuralGistAsk.heavyStages(of: told, stepCount: 100, most: 4)
        #expect(heavy.map(\.says) == ["Heavy"])
    }

    @Test func anAnswerIsCheckedNotTrusted() throws {
        let ask = try #require(G.ask(G.model()))
        let gist = try #require(ask.read(completion: G.completion(G.written), writer: "Pennyroyal", place: "arch"))
        #expect(gist.title == "Shipping the film")
        #expect(gist.now == "Everything shipped.")
        #expect(gist.stages.map(\.says) == ["Looked around", "Built the project", "Shipped it"])
        #expect(gist.stages.map(\.to) == [8, 13, 20])
        #expect(gist.stages.map(\.from) == [1, 9, 14])
        #expect(gist.stepCount == 20)
        #expect(!gist.running)
    }

    @Test func anAnswerInAFenceAfterThinkingIsRead() throws {
        let ask = try #require(G.ask(G.model()))
        let wrapped = "<think>hm</think>\n```json\n" + G.written + "\n```"
        #expect(ask.read(wrapped, writer: "P", place: "arch") != nil)
    }

    @Test func whatIsNotATellingIsNoAnswer() throws {
        let ask = try #require(G.ask(G.model()))
        #expect(ask.read("Sure! Here is a summary.", writer: "P", place: "") == nil)
        #expect(ask.read(#"{"title": "T", "now": "N", "stages": []}"#, writer: "P", place: "") == nil)
        #expect(ask.read(#"{"title": "", "now": "N", "stages": [{"says": "A", "to": 20}]}"#, writer: "P", place: "") == nil)
    }

    @Test func stagesThatDoNotRiseAreDropped() throws {
        let ask = try #require(G.ask(G.model()))
        let text = #"{"title": "T", "now": "N", "stages": [{"says": "A", "to": 12}, {"says": "B", "to": 5}, {"says": "C", "to": 400}]}"#
        let gist = try #require(ask.read(text, writer: "P", place: ""))
        #expect(gist.stages.map(\.says) == ["A", "C"])
        #expect(gist.stages.map(\.to) == [12, 20])
    }

    @Test func tooManyStagesFoldIntoTheirHeavierNeighbours() {
        let stages = (0..<10).map { NeuralGist.Stage(says: "S\($0)", from: $0 * 10 + 1, to: $0 * 10 + ($0 == 4 ? 10 : 10)) }
        let folded = NeuralGistAsk.folded(stages, keepLast: true)
        #expect(folded.count == NeuralGistPolicy.mostStages)
        #expect(folded.first?.from == 1)
        #expect(folded.last?.to == 100)
        #expect(folded.last?.says == "S9")
        for (left, right) in zip(folded, folded.dropFirst()) { #expect(right.from == left.to + 1) }
    }

    @Test func aLongSentenceIsCutAtAWord() {
        let long = "Rebuilt the whole of the transcript pipeline from the ground up and verified every part of it twice"
        let cut = NeuralGistAsk.clean(long, limit: 60, period: false)
        #expect(cut.count <= 61)
        #expect(cut.hasSuffix("\u{2026}"))
        #expect(!cut.contains("  "))
    }

    @Test func aNameWithACapitalInsideKeepsItsCaseAtTheStart() {
        #expect(NeuralGistAsk.clean("iOS and tvOS were submitted", limit: 150, period: true) == "iOS and tvOS were submitted")
        #expect(NeuralGistAsk.clean("iPhone builds shipped", limit: 150, period: true) == "iPhone builds shipped")
        #expect(NeuralGistAsk.clean("shipped the build", limit: 150, period: true) == "Shipped the build")
    }

    @Test func aStageOpensItsPartOfTheAccount() {
        let account = G.model().account(answer: "All shipped.")
        let scoped = account.scoped(to: 5...12)
        let numbers = scoped.items.compactMap { NeuralGistAsk.lastNumber(of: $0) }
        #expect(numbers == [5, 8, 9, 12])
        #expect(scoped.utteranceCount == 2)
        #expect(scoped.answer == nil)
        #expect(scoped.result == nil)
        #expect(account.scoped(to: 17...20).answer != nil)
        let said = scoped.items.first { $0.isUtterance }
        #expect(said.flatMap { scoped.item(containing: $0.stepIDs[0]) } != nil)
    }

    @Test func thePaneCountsWhatTheModelOnlyNamed() throws {
        let model = G.model()
        let ask = try #require(G.ask(model))
        let gist = try #require(ask.read(completion: G.completion(G.written), writer: "Pennyroyal", place: "arch"))
        let reading = NeuralGistDesk.Reading(phase: .told, gist: gist, writer: "Pennyroyal", place: "arch", refreshing: false)
        let pane = try #require(NeuralGistPane.make(reading: reading, model: model))
        #expect(pane.title == "Shipping the film")
        #expect(pane.byline == "Pennyroyal on arch")
        #expect(pane.rows.map(\.stepCount) == [8, 5, 7])
        #expect(pane.rows.map(\.mark) == [.done, .done, .done])
        #expect(pane.rows[1].detours == 1 && pane.rows[1].failed == 0)
        #expect(pane.rows[1].detourWords == "1 error")
        #expect(pane.rows[1].ticks.count == 1)
        #expect(pane.rows[0].added == 8)
        #expect(pane.rows[0].tally != nil)
        #expect(abs(pane.rows.map(\.weight).reduce(0, +) - 1) < 0.0001)
        #expect(pane.row(containing: 10)?.index == 1)
        #expect(pane.rows[1].facts(of: 3).contains("9\u{2013}13"))
    }

    @Test func aTurnThatGrewKeepsItsLastStageOpen() throws {
        let small = G.model(rounds: 4, running: true)
        let ask = try #require(G.ask(small))
        let text = #"{"title": "T", "now": "Working.", "stages": [{"says": "Looked around", "to": 8}, {"says": "Building it", "to": 16}]}"#
        let gist = try #require(ask.read(text, writer: "P", place: "arch"))
        let grown = G.model(rounds: 5, running: true)
        let reading = NeuralGistDesk.Reading(phase: .told, gist: gist, writer: "P", place: "arch", refreshing: true)
        let pane = try #require(NeuralGistPane.make(reading: reading, model: grown))
        #expect(pane.rows.last?.to == 20)
        #expect(pane.rows.last?.mark == .now)
        #expect(pane.isRefreshing)
    }

    @Test func whileTheFirstTellingIsWrittenThePaneSaysWhoReads() throws {
        let reading = NeuralGistDesk.Reading(phase: .writing, gist: nil, writer: "Pennyroyal", place: "arch", refreshing: true)
        let pane = try #require(NeuralGistPane.make(reading: reading, model: G.model()))
        #expect(pane.isWriting)
        #expect(pane.title.contains("Pennyroyal"))
        #expect(pane.rows.isEmpty)
        #expect(NeuralGistPane.make(reading: .none, model: G.model()) == nil)
    }

    @Test func theDeskTellsATurnOnceAndKeepsIt() async {
        let transport = GistTransport()
        let clock = GistClock()
        let desk = desk(transport, clock)
        let model = G.model()
        #expect(desk.reading(for: "a").phase == .none)
        desk.want(key: "a", model: model, answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(desk.reading(for: "a").gist?.title == "Shipping the film")
        #expect(desk.reading(for: "a").gist?.writer == "Pennyroyal")
        desk.want(key: "a", model: model, answer: "All shipped.", prompt: "ship the film")
        clock.advance(600)
        desk.want(key: "a", model: model, answer: "All shipped.", prompt: "ship the film")
        try? await Task.sleep(for: .milliseconds(60))
        #expect(desk.requests == 1)
    }

    @Test func aRunningTurnIsToldAgainAsItGrowsAndOnceMoreWhenItEnds() async {
        let transport = GistTransport()
        transport.answer = G.completion(#"{"title": "T", "now": "Working.", "stages": [{"says": "Looked around", "to": 8}, {"says": "Building it", "to": 16}]}"#)
        let clock = GistClock()
        let desk = desk(transport, clock)
        desk.want(key: "a", model: G.model(rounds: 4, running: true))
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        desk.want(key: "a", model: G.model(rounds: 6, running: true))
        try? await Task.sleep(for: .milliseconds(60))
        #expect(desk.requests == 1)
        clock.advance(30)
        desk.want(key: "a", model: G.model(rounds: 6, running: true))
        #expect(await eventually { desk.requests == 2 && transport.asked.count == 2 })
        #expect(transport.asked.last?.contains("Stages told earlier:") == true)
        #expect(await eventually { !desk.reading(for: "a").refreshing })
        desk.want(key: "a", model: G.model(rounds: 6, running: false), answer: "All shipped.")
        #expect(await eventually { desk.requests == 3 })
        #expect(await eventually { desk.reading(for: "a").gist?.running == false })
    }

    @Test func aTellingNeverOutlivesATurnThatBeganAgain() async throws {
        let transport = GistTransport()
        let clock = GistClock()
        let desk = desk(transport, clock)
        desk.want(key: "a", model: G.model(), answer: "All shipped.")
        #expect(await eventually { desk.reading(for: "a").phase == .told })
        let told = try #require(desk.reading(for: "a").gist)
        let stale = NeuralGistDesk.Reading(phase: .told, gist: told, writer: "P", place: "arch", refreshing: false)
        #expect(NeuralGistPane.make(reading: stale, model: G.model(rounds: 3, running: true)) == nil)
        transport.answer = G.completion(#"{"title": "T", "now": "Working.", "stages": [{"says": "Looked around", "to": 8}, {"says": "Building it", "to": 12}]}"#)
        desk.want(key: "a", model: G.model(rounds: 3, running: true))
        #expect(await eventually { desk.reading(for: "a").gist?.stepCount == 12 })
        #expect(desk.reading(for: "a").gist?.running == true)
    }

    @Test func aTurnsModelIsHeldOnlyWhileATellingIsOwed() async {
        let transport = GistTransport()
        let clock = GistClock()
        let desk = desk(transport, clock)
        desk.want(key: "a", model: G.model(), answer: "All shipped.")
        #expect(await eventually { desk.reading(for: "a").phase == .told })
        #expect(await eventually { desk.heldModels == 0 })
        desk.want(key: "a", model: G.model(), answer: "All shipped.")
        #expect(desk.heldModels == 0)
        transport.answer = G.completion(#"{"title": "T", "now": "Working.", "stages": [{"says": "Looked around", "to": 8}, {"says": "Building it", "to": 16}]}"#)
        desk.want(key: "b", model: G.model(rounds: 4, running: true))
        #expect(await eventually { desk.reading(for: "b").gist?.isModelWritten == true })
        #expect(await eventually { desk.heldModels == 0 })
        desk.want(key: "b", model: G.model(rounds: 6, running: true))
        #expect(desk.heldModels == 1)
        clock.advance(NeuralGistDesk.fresh + 1)
        desk.want(key: "c", model: G.model(rounds: 2))
        #expect(desk.heldModels == 0)
        #expect(desk.requests == 2)
    }

    @Test func aModelThatIsNotInMemoryIsNeverAsked() async {
        let transport = GistTransport()
        let desk = desk(transport, GistClock(), ready: false)
        desk.want(key: "a", model: G.model())
        try? await Task.sleep(for: .milliseconds(80))
        #expect(desk.requests == 0)
        #expect(desk.reading(for: "a").gist?.isModelWritten == false)
    }

    @Test func aModelSwappedOutSinceItWasFoundIsNotLoadedByTheNextAsk() async {
        let transport = GistTransport()
        transport.answer = G.completion(#"{"title": "T", "now": "Working.", "stages": [{"says": "Looked around", "to": 8}, {"says": "Building it", "to": 16}]}"#)
        let clock = GistClock()
        let memory = GistMemory()
        let desk = NeuralGistDesk(
            transport: transport, clock: { clock.now }, helper: { G.helper }, isOn: { true },
            isReady: { _ in memory.look() })
        desk.want(key: "a", model: G.model(rounds: 4, running: true))
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(await eventually { !desk.reading(for: "a").refreshing })
        memory.inMemory = false
        clock.advance(30)
        desk.want(key: "a", model: G.model(rounds: 6, running: true))
        #expect(await eventually { memory.looked == 2 })
        try? await Task.sleep(for: .milliseconds(60))
        #expect(desk.requests == 1)
        clock.advance(30)
        desk.want(key: "a", model: G.model(rounds: 8, running: true))
        try? await Task.sleep(for: .milliseconds(60))
        #expect(memory.looked == 2)
        #expect(desk.requests == 1)
    }

    @Test func aModelWhoseContextIsFullIsAskedAgainWithAShorterLog() async throws {
        let transport = StretchTransport()
        transport.fitsUnder = 7_200
        let desk = desk(transport, GistClock())
        let model = G.model(rounds: 80)
        desk.want(key: "a", model: model)
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(transport.asked.first.map { $0.count > 7_200 } == true)
        #expect(transport.answered.count > 1)
        #expect(transport.answered.allSatisfy { $0.count <= 7_200 })
        LongTurn.expectWhole(try #require(desk.reading(for: "a").gist), steps: model.steps.count)
    }

    @Test func aContextThatNeverFitsGivesUpAtTheSmallestLog() async {
        let transport = GistTransport()
        transport.fitsUnder = 100
        let desk = desk(transport, GistClock())
        desk.want(key: "a", model: G.model(rounds: 120))
        #expect(await eventually { !desk.reading(for: "a").refreshing && desk.requests == 3 })
        try? await Task.sleep(for: .milliseconds(60))
        #expect(transport.asked.count == 3)
        #expect(desk.reading(for: "a").gist?.isModelWritten == false)
    }

    @Test func serversSayingTheirContextIsFullAreToldApartFromOtherErrors() {
        let full = [
            #"{"error":{"code":500,"message":"Context size has been exceeded.","type":"server_error"}}"#,
            #"{"error":{"code":400,"message":"the request exceeds the available context size, try increasing it","type":"exceed_context_size_error"}}"#,
            #"{"object":"error","message":"This model's maximum context length is 8192 tokens. However, you requested 9000 tokens."}"#,
            #"{"object":"error","message":"The input (9000 tokens) is longer than the model's context length (8192 tokens)."}"#,
            #"{"error":{"message":"the prompt is longer than the context length currently available to the model; shorten the prompt, adjust the context length in settings, or use a model with a longer context length","type":"invalid_request_error","param":null,"code":null}}"#,
        ]
        for body in full { #expect(NeuralGistTooLong.says(Data(body.utf8)), "\(body)") }
        #expect(!NeuralGistTooLong.says(Data(#"{"error":{"message":"Loading model"}}"#.utf8)))
        #expect(!NeuralGistTooLong.says(Data("upstream command exited prematurely".utf8)))
    }

    @Test func theSwitchOffAsksNothing() async {
        let transport = GistTransport()
        let desk = desk(transport, GistClock(), on: false)
        desk.want(key: "a", model: G.model())
        try? await Task.sleep(for: .milliseconds(60))
        #expect(desk.requests == 0)
        #expect(desk.writer == nil)
    }

    @Test func aModelThatDoesNotAnswerLeavesTheAccountAsItWas() async {
        let transport = GistTransport()
        transport.fails = true
        let clock = GistClock()
        let desk = desk(transport, clock)
        desk.want(key: "a", model: G.model())
        #expect(await eventually { desk.requests == 1 })
        #expect(await eventually { !desk.reading(for: "a").refreshing })
        #expect(desk.reading(for: "a").gist?.isModelWritten == false)
        clock.advance(30)
        desk.want(key: "a", model: G.model())
        try? await Task.sleep(for: .milliseconds(60))
        #expect(desk.requests == 1)
        transport.fails = false
        clock.advance(100)
        desk.want(key: "a", model: G.model())
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
    }

    @Test func aPlacedTellingShowsWithNoModelAndIsNeverAskedAgain() async throws {
        let transport = GistTransport()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        let model = G.model()
        let gist = try #require(NeuralGistDemo.film(for: model))
        #expect(gist.stages.count == 3)
        #expect(gist.stages.last?.to == 20)
        desk.place(gist, for: "demo", model: model)
        #expect(desk.reading(for: "demo").phase == .told)
        desk.want(key: "demo", model: model)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(desk.requests == 0)
        let pane = try #require(NeuralGistPane.make(reading: desk.reading(for: "demo"), model: model))
        #expect(pane.byline == NeuralGistDemo.writer)
        desk.forget("demo")
        #expect(desk.reading(for: "demo").phase == .none)
    }

    @Test func aTurnNobodyTellsHasAnOutlineOfItsOwnWords() throws {
        let model = G.model()
        let outline = try #require(
            NeuralGistOutline.make(
                account: model.account(answer: "All shipped. Every round built."), stepCount: model.steps.count,
                running: false, prompt: "ship the film\nand say when", answer: "All shipped. Every round built.",
                at: Date()))
        #expect(!outline.isModelWritten)
        #expect(outline.title == "Ship the film")
        #expect(outline.now == "All shipped.")
        #expect(outline.stages.count == NeuralGistPolicy.stageBounds(stepCount: 20).upperBound)
        #expect(outline.stages.first?.from == 1 && outline.stages.last?.to == 20)
        #expect(zip(outline.stages, outline.stages.dropFirst()).allSatisfy { $0.to + 1 == $1.from })
        #expect(outline.stages.allSatisfy { $0.says.hasPrefix("Round ") && $0.says.count <= NeuralGistOutline.stageLimit + 1 })
        let running = G.model(running: true)
        let live = try #require(
            NeuralGistOutline.make(
                account: running.account(), stepCount: running.steps.count, running: true, prompt: nil, answer: nil,
                at: Date()))
        #expect(live.title.isEmpty && live.now == "Round 4 of the work is under way.")
        #expect(NeuralGistOutline.make(
            account: G.model(rounds: 2).account(), stepCount: 8, running: false, prompt: nil, answer: nil, at: Date()) == nil)
    }

    @Test func withNoModelTheDeskHoldsTheOutlineAndAsksNobody() async throws {
        let transport = GistTransport()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        let model = G.model()
        desk.want(key: "a", model: model, answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").phase == .told })
        let reading = desk.reading(for: "a")
        #expect(reading.phase == .told && reading.gist?.isModelWritten == false && !reading.refreshing)
        #expect(desk.heldModels == 0)
        let line = try #require(desk.line(for: "a"))
        #expect(line.heading == NeuralGistWords.title && !line.isModelWritten)
        #expect(line.sentence == NeuralGistLine.journey(reading.gist?.stages ?? []) && line.sentence.contains(" \u{00B7} "))
        let pane = try #require(desk.pane(for: "a", model: model))
        #expect(!pane.isModelWritten && pane.heading == "Ship the film" && pane.byline.isEmpty)
        #expect(pane.rows.map(\.stepCount).reduce(0, +) == 20)
        #expect(pane.provenance == NeuralGistWords.outlineProvenance)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(desk.requests == 0)
        desk.isMuted = true
        #expect(desk.reading(for: "a").phase == .none && desk.line(for: "a") == nil)
    }

    @Test func thePaneIsCountedOnceForEachStateOfATurn() async throws {
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        var model = G.model()
        desk.want(key: "a", model: model, answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").phase == .told })
        let first = try #require(desk.pane(for: "a", model: model))
        model.browse(.click(model.steps[3].id, double: false))
        #expect(desk.pane(for: "a", model: model) == first)
        let grown = G.model(rounds: 6)
        desk.want(key: "a", model: grown, answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.pane(for: "a", model: grown)?.stepCount == 24 })
        _ = grown.account(answer: "Read.", prompt: nil)
        desk.want(key: "b", model: grown, answer: "Read.", prompt: nil)
        #expect(await eventually { desk.reading(for: "b").phase == .told })
    }

    @Test func aRunningTurnsOutlineIsNotReadAgainForEveryStep() async {
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        let four = G.model(rounds: 4, running: true)
        desk.want(key: "a", model: four)
        #expect(await eventually { desk.reading(for: "a").gist?.stepCount == 16 })
        let held = desk.reading(for: "a").gist
        let five = G.model(rounds: 5, running: true)
        desk.want(key: "a", model: five)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(desk.reading(for: "a").gist == held)
        #expect(desk.cost.outlines == 1)
        desk.want(key: "a", model: G.model(rounds: 6, running: true))
        #expect(await eventually { desk.reading(for: "a").gist?.stepCount == 24 })
        desk.want(key: "a", model: G.model(rounds: 6, running: false), answer: "All shipped.")
        #expect(await eventually { desk.reading(for: "a").gist?.running == false })
    }

    @Test func aCardSaysTheTurnInShortWhereItsFirstWordsStood() throws {
        let model = G.model()
        let card = model.brainCard(now: Date())
        #expect(card.quote?.words == "Round 0 of the work is under way." && card.told == nil)
        let outline = card.telling(NeuralGistLine(title: "Ship the film", sentence: "All shipped.", isModelWritten: false))
        #expect(outline.quote?.speaker == NeuralGistWords.title && outline.quote?.words == "All shipped." && outline.told == false)
        let told = card.telling(NeuralGistLine(title: "Shipping the film", sentence: "Everything shipped.", isModelWritten: true))
        #expect(told.quote?.speaker == "\(NeuralGistWords.mark) Shipping the film" && told.told == true)
        #expect(card.telling(nil) == card)
    }

    /// A chat this computer only watches was promised to stay on it.
    @Test func aTurnThatStaysHereIsShownToNoModelElsewhere() async {
        let transport = GistTransport()
        let desk = NeuralGistDesk(
            transport: transport, helper: { G.elsewhere }, isOn: { true }, isReady: { _ in true })
        func look(staysHere: Bool) {
            desk.want(key: "a", model: G.model(), answer: "All shipped.", bringsWords: true, staysHere: staysHere)
        }
        look(staysHere: true)
        #expect(await eventually { desk.reading(for: "a").gist != nil })
        try? await Task.sleep(for: .milliseconds(80))
        #expect(transport.asked.isEmpty && desk.reading(for: "a").gist?.isModelWritten == false)
        look(staysHere: false)
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(transport.asked.count == 1, "once a server has the chat it is told like any other")
    }

    /// Whose a turn is was settled when it was last shown. One that still waits as this computer's own chats
    /// come on show may be of one of them by now.
    @Test func aTurnStillWaitingAsTheChatsAreWatchedIsShownToNoModelElsewhere() async {
        let transport = GistTransport(), memory = GistMemory()
        memory.inMemory = false
        let desk = NeuralGistDesk(
            transport: transport, helper: { G.elsewhere }, isOn: { true },
            isReady: { _ in
                while !memory.look() { try? await Task.sleep(for: .milliseconds(5)) }
                return true
            })
        func look(_ key: String) { desk.want(key: key, model: G.model(), answer: "All shipped.", bringsWords: true) }
        look("told")
        look("waiting")
        #expect(await eventually { memory.looked > 0 })
        desk.keepAllHere()
        memory.inMemory = true
        #expect(await eventually { desk.reading(for: "told").gist?.isModelWritten == true })
        try? await Task.sleep(for: .milliseconds(80))
        #expect(transport.asked.count == 1)
        look("waiting")
        #expect(await eventually { transport.asked.count == 2 }, "shown again in a chat a server has, it is told")
    }

    @Test func aModelOnThisComputerTellsATurnThatStaysHere() async {
        let transport = GistTransport()
        let desk = NeuralGistDesk(
            transport: transport, helper: { G.helper }, isOn: { true }, isReady: { _ in true })
        NeuralGistLastTurn.want(messages: G.messages(), settled: true, staysHere: true, desk: desk)
        #expect(await eventually { transport.asked.count == 1 })
    }

    @Test func aModelOnTheInternetIsNeverTheWriter() {
        let desk = NeuralGistDesk(
            transport: GistTransport(), helper: { ImageGenHelper(address: "https://api.example.com", model: "m") },
            isOn: { true }, isReady: { _ in true })
        #expect(desk.writer == nil)
    }
}

@Suite struct NeuralGistFreeFormTests {
    @Test func qwengineRefusalLoosensTheAsk() throws {
        let refusal = #"{"error":{"code":"response_format_not_supported","message":"this response_format requires constrained output, which qwengine cannot guarantee; only {\"type\":\"text\"} is available","param":"response_format","type":"invalid_request_error"}}"#
        #expect(NeuralGistFreeForm.says(Data(refusal.utf8)))
        #expect(!NeuralGistTooLong.says(Data(refusal.utf8)))
        #expect(!NeuralGistFreeForm.says(Data(#"{"error":{"message":"request exceeds the available context size"}}"#.utf8)))
        let ask = NeuralGistAsk(
            system: "s", user: "u", stepCount: 3, running: false, from: 1, total: 3, kept: [], most: 3, ends: [3], parts: nil)
        let loose = try #require(NeuralGistFreeForm.loosened(ask.body(model: "optimus-crime")))
        let object = try #require(try JSONSerialization.jsonObject(with: loose) as? [String: Any])
        #expect(object["response_format"] == nil)
        #expect(object["model"] as? String == "optimus-crime")
        #expect((object["messages"] as? [[String: Any]])?.count == 2)
        #expect(NeuralGistFreeForm.loosened(loose) == nil)
    }
}
