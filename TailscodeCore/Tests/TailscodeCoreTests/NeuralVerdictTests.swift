import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

enum VerdictFixtures {
    typealias NF = NeuralTurnFixtures

    static func turn(_ kinds: [[MessagePart.Kind]], running: Bool = false, error: String? = nil, awaiting: NeuralAwaiting = .none) -> NeuralTurn {
        var messages = [NF.user(0)]
        for (offset, parts) in kinds.enumerated() {
            let last = offset == kinds.count - 1
            messages.append(NF.message(offset + 1, parts, streaming: running && last, error: last ? error : nil))
        }
        return NeuralTurns.partition(messages: messages, running: running, awaiting: awaiting)[0]
    }

    static func bash(_ command: String, ok: Bool = true, running: Bool = false) -> MessagePart.Kind {
        NF.bash(command, out: ok ? ["fine"] : ["Rows.swift:1: error: switch must be exhaustive"], status: running ? .running : ok ? .completed : .error)
    }

    static func edit(_ path: String, ok: Bool) -> MessagePart.Kind {
        .tool(ToolCall(
            id: UUID().uuidString, name: "Edit", status: ok ? .completed : .error,
            input: .object(["file_path": .string(path), "old_string": .string("a"), "new_string": .string("b")]),
            output: ok ? "updated" : "error: string to replace not found"))
    }

    static let steps = [
        "Done", "Fixed on retry", "Moved on", "Failed", "Hit an error", "Running", "Waiting for you", "Stuck", "Stopped",
    ]

    static func answer(_ n: Int, _ text: String = "Done.") -> [MessagePart.Kind] { [.text(text)] }

    /// The turn in the report that asked for this language: 74 calls filling two carts, four of
    /// them errors nothing retried, seven notes, then an answer that both carts are filled.
    static func carts() -> NeuralTurn {
        var messages = [NF.user(0, "fill my cart")]
        var n = 1
        var errors = 0
        for call in 0..<74 {
            var parts: [MessagePart.Kind] = []
            if call % 11 == 0, n < 40 { parts.append(.text("Checking the next store for soft food, step \(call).")) }
            let failing = [9, 23, 41, 58].contains(call)
            if failing { errors += 1 }
            if call % 2 == 0 || failing {
                parts.append(NF.bash(
                    "nalka cart add --store kamppi --item \(call)",
                    out: failing ? ["error: modal closed before the add landed"] : ["added"],
                    status: failing ? .error : .completed))
            } else {
                parts.append(NF.read("/tmp/wolt/page-\(call).json", out: ["{}"]))
            }
            messages.append(NF.message(n, parts, model: "fable"))
            n += 1
        }
        messages.append(NF.message(n, [.text("Both carts are filled and ready.")], model: "fable"))
        precondition(errors == 4)
        return NeuralTurns.partition(messages: messages, running: false)[0]
    }
}

/// A small deterministic generator, so a property's every case can be replayed from its seed.
struct VerdictRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
}

@Suite("Neural verdict: steps")
struct NeuralVerdictStepTests {
    typealias V = VerdictFixtures
    typealias NF = NeuralTurnFixtures

    @Test("BUILD_FIX: the failed build that was run again and passed is fixed, and the turn is done with 1 error on the way")
    func buildFix() throws {
        let turn = BrainFixtures.buildFix()
        let reading = NeuralVerdict.read(turn)
        let failed = try #require(turn.steps.firstIndex { $0.status == .failed })
        #expect(failed == 5)
        #expect(turn.steps[failed].fate == .fixed)
        #expect(reading.steps[failed].verdict == .fixed)
        #expect(reading.steps[failed].fixedBy == turn.steps[10].id)
        #expect(reading.steps[failed].fixedByNumber == 11)
        #expect(reading.steps[failed].error == "switch must be exhaustive")
        #expect(reading.verdict == .doneAfterErrors(1))
        #expect(reading.fixed == 1 && reading.movedOn == 0 && reading.failed == 0 && reading.firstFailedStepID == nil)
        #expect(reading.steps.filter { $0.verdict != .done }.count == 1)
        #expect(reading.onTheWay == "1 error on the way")
        #expect(reading.clause == "1 error on the way" && reading.clauseIsDetours && reading.tone == .quiet)
    }

    @Test("TURN: the failed mux was fixed at the next run of it")
    func demoTurn() throws {
        let turn = BrainFixtures.turn()
        let reading = NeuralVerdict.read(turn)
        let failed = try #require(turn.steps.firstIndex { $0.status == .failed })
        #expect(reading.steps[failed].verdict == .fixed)
        let by = try #require(reading.steps[failed].fixedByNumber)
        #expect(by > failed + 1)
        #expect(turn.steps[by - 1].title == "Bash" && turn.steps[by - 1].status == .ok)
        #expect(reading.verdict == .doneAfterErrors(1))
    }

    @Test("an error the agent went on past, in a turn that answered, is Moved on and the turn is Done")
    func movedOn() {
        let turn = V.turn([[V.bash("make", ok: false)], [V.bash("ls")], V.answer(3)])
        let reading = NeuralVerdict.read(turn)
        #expect(turn.steps[0].fate == .movedOn && turn.steps[0].isDetour && !turn.steps[0].failedTurn)
        #expect(reading.steps[0].verdict == .movedOn)
        #expect(reading.steps[0].tone == .quiet && reading.steps[0].word == "Moved on")
        #expect(reading.steps[0].sentence == "Moved on. It failed here (switch must be exhaustive) and the turn went on.")
        #expect(reading.verdict == .doneAfterErrors(1) && reading.verdict.isDone)
        #expect(reading.movedOn == 1 && reading.failed == 0 && reading.firstFailedStepID == nil)
        #expect(reading.clause == "1 error on the way" && reading.tone == .quiet)
        let last = V.turn([[V.bash("ls")], [V.bash("git push", ok: false)], V.answer(3, "The push was refused; log in first.")])
        #expect(NeuralVerdict.read(last).steps[1].verdict == .movedOn)
        #expect(NeuralVerdict.read(last).verdict == .doneAfterErrors(1))
    }

    @Test("an error the turn ended on, with no answer after it, fails the turn, and only that step is failed")
    func endedOn() {
        let turn = V.turn([[V.bash("make", ok: false)]])
        let reading = NeuralVerdict.read(turn)
        #expect(turn.steps[0].fate == .endedTurn && turn.steps[0].failedTurn)
        #expect(reading.steps[0].verdict == .failed)
        #expect(reading.verdict == .failed)
        #expect(reading.failed == 1 && reading.firstFailedStepID == turn.steps[0].id)
        #expect(reading.clause == "1 step failed" && !reading.clauseIsDetours)
        #expect(reading.tone == .danger && reading.word == "Failed")
        #expect(turn.reportedOutcome == .failed)
        let two = V.turn([[V.bash("a", ok: false)], [V.bash("b", ok: false)]])
        let twoReading = NeuralVerdict.read(two)
        #expect(twoReading.steps.map(\.verdict) == [.movedOn, .failed])
        #expect(twoReading.clause == "1 step failed")
        let together = V.turn([[V.bash("a", ok: false), V.bash("b", ok: false)]])
        #expect(NeuralVerdict.read(together).clause == "2 steps failed")
        let after = V.turn([[V.bash("make", ok: false)], [V.bash("ls")]])
        #expect(NeuralVerdict.read(after).steps[0].verdict == .movedOn)
        #expect(NeuralVerdict.read(after).verdict == .doneAfterErrors(1))
    }

    @Test("a running turn's fresh error is Hit an error, and turns quiet once the agent has moved on")
    func tryingAgain() {
        let fresh = V.turn([[V.bash("make", ok: false)]], running: true)
        let reading = NeuralVerdict.read(fresh)
        #expect(fresh.steps[0].fate == .open)
        #expect(reading.steps[0].verdict == .tryingAgain)
        #expect(reading.steps[0].word == "Hit an error" && reading.steps[0].tone == .attention)
        #expect(reading.verdict == .working)
        let moved = V.turn([
            [V.bash("make", ok: false)], [V.bash("a")], [V.bash("b")], [V.bash("c")], [V.bash("d", running: true)],
        ], running: true)
        #expect(NeuralVerdict.read(moved).steps[0].verdict == .movedOn)
        let near = V.turn([[V.bash("make", ok: false)], [V.bash("a")], [V.bash("b")]], running: true)
        #expect(NeuralVerdict.read(near).steps[0].verdict == .tryingAgain)
        let retried = V.turn([[V.bash("make", ok: false)], [V.bash("make", running: true)]], running: true)
        #expect(NeuralVerdict.read(retried).steps[0].verdict == .tryingAgain)
        let ended = V.turn([[V.bash("make", ok: false)]])
        #expect(NeuralVerdict.read(ended).steps[0].verdict == .failed)
    }

    @Test("a turn's ending settles its errors again: the same steps read open while running and moved on once answered")
    func resettles() {
        var turn = V.turn([[V.bash("make", ok: false)], [V.bash("ls")]], running: true)
        #expect(turn.steps[0].fate == .open)
        turn.outcome = .settled
        #expect(turn.steps[0].fate == .endedTurn || turn.steps[0].fate == .movedOn)
        turn.answerPartIDs = ["m9:p0"]
        #expect(turn.steps[0].fate == .movedOn)
        turn.outcome = .stopped
        #expect(turn.steps[0].fate == .movedOn)
    }

    @Test("a running turn whose error was fixed in flight reads fixed at once")
    func fixedWhileRunning() {
        let turn = V.turn([[V.bash("make", ok: false)], [V.bash("make")], [V.bash("ls", running: true)]], running: true)
        let reading = NeuralVerdict.read(turn)
        #expect(reading.steps[0].verdict == .fixed && reading.steps[0].fixedByNumber == 2)
        #expect(reading.verdict == .working)
    }

    @Test("a file step is fixed by the same tool passing on the same file, and otherwise the turn moved on")
    func files() {
        let fixed = V.turn([[V.edit("a.swift", ok: false)], [V.edit("a.swift", ok: true)]])
        #expect(fixed.steps[0].recovered)
        #expect(NeuralVerdict.read(fixed).steps[0].verdict == .fixed)
        #expect(NeuralVerdict.read(fixed).verdict == .doneAfterErrors(1))
        let other = V.turn([[V.edit("a.swift", ok: false)], [V.edit("b.swift", ok: true)]])
        #expect(!other.steps[0].recovered)
        #expect(NeuralVerdict.read(other).steps[0].verdict == .movedOn)
        let read = V.turn([
            [V.edit("a.swift", ok: false)], [.tool(ToolCall(id: "r", name: "Read", status: .completed, input: .object(["file_path": .string("a.swift")]), output: "x"))],
        ])
        #expect(NeuralVerdict.read(read).steps[0].verdict == .movedOn)
    }

    @Test("running, waiting, stalled and stopped steps have their verdicts, and done says nothing")
    func others() {
        let (waiting, id) = ReadoutFixtures.waitingTurn()
        let reading = NeuralVerdict.read(waiting)
        #expect(reading.steps.last?.verdict == .waiting && waiting.steps.last?.id == id)
        #expect(reading.verdict == .needsYou)
        let stalled = V.turn([[V.bash("sleep", running: true)]], running: true, awaiting: NeuralAwaiting(stalled: ["m1:p0"]))
        #expect(NeuralVerdict.read(stalled).steps[0].verdict == .stalled)
        #expect(NeuralVerdict.read(stalled).verdict == .stuck)
        let running = V.turn([[V.bash("sleep", running: true)]], running: true)
        #expect(NeuralVerdict.read(running).steps[0].verdict == .running)
        let stopped = NeuralTurns.partition(messages: [
            NF.user(0), NF.message(1, [NF.bash("sleep 9", status: .stopped)], finish: "abort"),
        ], running: false)[0]
        #expect(NeuralVerdict.read(stopped).steps[0].verdict == .stopped)
        #expect(NeuralVerdict.read(stopped).verdict == .stopped)
        let cut = NeuralTurns.partition(messages: [
            NF.user(0), NF.message(1, [V.bash("make", ok: false)], finish: "abort"),
        ], running: false)[0]
        #expect(cut.steps[0].fate == .cutOff)
        #expect(NeuralVerdict.read(cut).steps[0].verdict == .stopped && NeuralVerdict.read(cut).verdict == .stopped)
        #expect(!NeuralVerdict.Step.done.isMarked && NeuralVerdict.Step.fixed.isMarked && NeuralVerdict.Step.movedOn.isMarked)
    }

    @Test("the turn's other verdicts: an error on the last message fails it, no words is didn't answer")
    func turnVerdicts() {
        let errored = V.turn([[V.bash("ls")]], error: "provider error")
        #expect(NeuralVerdict.read(errored).verdict == .failed)
        #expect(NeuralVerdict.read(errored).clause == "Failed")
        let clean = V.turn([[V.bash("ls")]])
        #expect(NeuralVerdict.read(clean).verdict == .done)
        #expect(NeuralVerdict.read(clean).clause == nil)
    }

    @Test("every step verdict has the words, the tone and the chip the table gives")
    func table() {
        let verdicts = NeuralVerdict.Step.allCases
        #expect(verdicts.map(\.word) == V.steps)
        #expect(verdicts.map(\.tone) == [.quiet, .quiet, .quiet, .danger, .attention, .live, .attention, .attention, .quiet])
        #expect(verdicts.map(\.chipKind) == [.done, .fixed, .movedOn, .failed, .hitError, .running, .waiting, .stalled, .stopped])
        #expect(verdicts.filter(\.isDetour) == [.fixed, .movedOn])
        #expect(NeuralVerdict.Turn.done.word == "Done")
        #expect(NeuralVerdict.Turn.doneAfterErrors(1).word == "Done, 1 error on the way")
        #expect(NeuralVerdict.Turn.doneAfterErrors(3).word == "Done, 3 errors on the way")
        #expect(NeuralVerdict.Turn.doneAfterErrors(3).pillWord == "Done")
        #expect(NeuralVerdict.Turn.needsYou.word == "Needs you")
        #expect(NeuralVerdict.Turn.working.word == "Working")
        #expect(NeuralVerdict.Turn.stuck.word == "Stuck")
        #expect(NeuralVerdict.Turn.stopped.word == "Stopped")
        #expect(NeuralVerdict.Turn.didntAnswer.word == "Didn't answer")
        #expect(NeuralVerdict.Turn.failed.word == "Failed")
        #expect(NeuralVerdict.Turn.doneAfterErrors(1).tone == .quiet && NeuralVerdict.Turn.doneAfterErrors(1).pillTone == .quiet)
        #expect(NeuralVerdict.Turn.failed.tone == .danger)
        #expect(NeuralVerdict.Turn.done.tone == .quiet && NeuralVerdict.Turn.working.tone == .live)
        #expect(NeuralReading.errorsOnTheWay(3) == "3 errors on the way")
        #expect(NeuralReading.errorCount(1) == "1 error")
        #expect(NeuralReading.fixedAtStep(8) == "fixed an error at step 8")
    }

    @Test("the sentence under a fixed chip says where it failed and where it passed")
    func sentence() throws {
        let turn = BrainFixtures.buildFix()
        let reading = NeuralVerdict.step(at: 5, in: turn)
        #expect(reading.sentence == "Fixed on retry. It failed here (switch must be exhaustive) and passed at step 11.")
        #expect(NeuralVerdict.step(at: 0, in: turn).sentence == "Done")
        #expect(NeuralVerdict.step(at: 99, in: turn).verdict == .done)
        #expect(NeuralReading.fixedDetail(error: nil, number: 4) == "It failed here and passed at step 4.")
        #expect(NeuralReading.movedOnDetail(error: nil) == "It failed here and the turn went on.")
    }

    @Test("the model reads the verdicts once per change and answers for a step by id")
    func model() {
        let model = BrainFixtures.model(BrainFixtures.buildFix())
        #expect(model.turnVerdict == .doneAfterErrors(1))
        #expect(model.verdict(ofStep: model.steps[5].id)?.verdict == .fixed)
        #expect(model.verdict(ofStep: "nope") == nil)
        #expect(model.verdicts.steps.count == 14)
    }

    @Test("reading a 2,000-step turn is linear")
    func large() {
        let turn = NeuralTurn(id: "t", steps: StepListFixtures.synthetic(2_000), outcome: .settled)
        let clock = ContinuousClock()
        var reading: NeuralVerdict.TurnReading?
        let elapsed = clock.measure { reading = NeuralVerdict.read(turn) }
        #expect(reading?.steps.count == 2_000)
        #expect((reading?.detours ?? 0) > 0)
        let parts = elapsed.components
        #expect(Double(parts.seconds) + Double(parts.attoseconds) / 1e18 < 1)
    }
}

@Suite("Neural verdict: a turn that got there never reads as failed")
struct NeuralVerdictSweepTests {
    typealias A = AccountFixtures
    typealias V = VerdictFixtures
    typealias NF = NeuralTurnFixtures

    /// Every word and tone a done turn shows on the card, the account, the list, every readout,
    /// the head's nodes and the glyph away from the app.
    struct Shown {
        var strings: [String] = []
        /// The sentence an opened step says about itself, which tells what the step did, failing
        /// included; read for its tone, never for the word.
        var evidence: [String] = []
        var tones: [NeuralTone] = []
        var glyphFailed: Int?
        var ringZones: [NeuralZone] = []
        var edge: NeuralBrainCard.Edge = .settled
        var chipTones: [NeuralNodeTone] = []
    }

    static func shown(_ model: NeuralBrainModel, answer: String? = "Done.", readouts: Bool = true) -> Shown {
        var out = Shown()
        let now = Date(timeIntervalSince1970: 1_000_100)
        let card = model.brainCard(now: now)
        out.strings += card.headline.pieces.map(\.text) + [card.spoken, card.digest, card.thirdLine(fittingChars: 200)]
        out.tones += card.headline.pieces.compactMap(\.tone) + [card.edgeTone, card.eyeTone]
        out.tones += card.lights.map(\.ringTone).filter { $0 != .quiet }
        out.ringZones = card.ringZones
        out.edge = card.edge
        out.chipTones = card.chips.map(\.tone)
        out.strings += card.chips.map(\.label)

        let account = model.account(now: now, tz: A.utc, answer: answer, prompt: "Build it")
        out.strings += [account.header.verdictWord, account.header.pillWord, account.header.clause ?? "", account.header.detourWords ?? ""]
        out.tones.append(account.header.tone)
        let vitals = account.vitals(now: now)
        out.strings += [vitals.statusLine, vitals.sentence, vitals.counts]
        for item in account.items {
            guard case .work(let work) = item else { continue }
            out.strings += [work.words, work.line, work.detourWords ?? ""] + work.fixedWords + work.retries.map(\.label)
            out.tones += work.entries.map { $0.verdict.tone } + work.clauseList.map { $0.verdict.tone }
        }
        if let result = account.result {
            out.strings += result.checks.compactMap(\.retriesWords) + result.checks.map(\.title)
            out.tones += result.checks.map { $0.verdict.tone }
            if !result.unfixed.isEmpty { out.strings.append("unfixed in the result: fail") }
        }

        let list = model.stepList
        for row in list.rows {
            out.strings += [row.title, row.markWord ?? "", row.related?.label ?? ""]
            if row.markWord != nil { out.tones.append(row.markTone) }
        }
        out.strings += list.zoneChips.map(\.label) + [list.countLabel]

        if readouts {
            for step in model.steps {
                let readout = NeuralReadout.make(model: model, subject: .step(step.id), tz: A.utc)
                if let shown = readout.step {
                    out.strings += [shown.header.chip.plainWord, shown.header.chip.word, shown.subject.title]
                    out.strings += shown.relations.map(\.label)
                    out.evidence.append(shown.header.chip.detail ?? "")
                    out.tones.append(shown.header.chip.tone)
                }
            }
        }
        if let digest = NeuralReadout.make(model: model, subject: .digest, tz: A.utc).digest {
            out.strings += [digest.failuresTitle, digest.headline] + digest.failures.map(\.verdictWord) + digest.failures.map(\.label)
            if digest.failuresAreDanger { out.tones.append(.danger) }
            out.tones += digest.ticks.filter(\.isFailure).map { _ in .danger }
        }
        out.tones += model.nodeDrawsForTest()
        out.glyphFailed = model.glyphWire.failed
        return out
    }

    static func expectCalm(_ shown: Shown, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for text in shown.strings where text.lowercased().contains("fail") {
            Issue.record("\(label) says \"\(text)\"", sourceLocation: sourceLocation)
        }
        #expect(!shown.tones.contains(.danger), "\(label) wears danger", sourceLocation: sourceLocation)
        #expect(!shown.tones.contains(.attention), "\(label) wears attention", sourceLocation: sourceLocation)
        #expect(shown.glyphFailed == nil, "\(label) rings the glyph", sourceLocation: sourceLocation)
        #expect(shown.ringZones.isEmpty, "\(label) rings a zone", sourceLocation: sourceLocation)
        #expect(shown.edge == .settled, "\(label) edge is \(shown.edge)", sourceLocation: sourceLocation)
        #expect(!shown.chipTones.contains(.danger), "\(label) has a danger chip", sourceLocation: sourceLocation)
    }

    @Test("a fully fixed turn is calm in every string and tone of the card, account, list, readouts and head")
    func fixedSweep() {
        let model = AccountFixtures.model(AccountFixtures.messages())
        #expect(NeuralVerdict.read(model.turn).fixed == 1)
        Self.expectCalm(Self.shown(model, answer: "All built."), "a fixed turn")
    }

    @Test("CARTS: 74 calls, four errors nothing retried, then an answer, is Done with 4 errors on the way, and calm everywhere")
    func carts() throws {
        let turn = V.carts()
        let model = BrainFixtures.model(turn)
        let reading = model.verdicts
        #expect(turn.steps.filter { NeuralReading.isTool($0) }.count == 74)
        #expect(reading.verdict == .doneAfterErrors(4))
        #expect(reading.movedOn == 4 && reading.fixed == 0 && reading.failed == 0)
        let card = model.brainCard(now: Date(timeIntervalSince1970: 1_000_100))
        let clause = try #require(card.headline.piece(.detours))
        #expect(clause.text == "4 errors on the way" && clause.tone == .quiet)
        #expect(card.headline.piece(.failure) == nil)
        #expect(card.edge == .settled && card.edgeTone == .live)
        #expect(card.chips.allSatisfy { $0.tone == .zone })
        #expect(card.ringZones.isEmpty && card.lights.allSatisfy { $0.ring == nil })
        #expect(model.stepList.failedCount == 4)
        #expect(model.stepList.rows.filter { $0.mark == .movedOn }.count == 4)
        Self.expectCalm(Self.shown(model, answer: "Both carts are filled and ready.", readouts: false), "the carts turn")
    }

    @Test("PROPERTY: across 600 random turns, every turn that answered is done and calm, and only a turn that ended on an error unanswered is red")
    func property() {
        var random = VerdictRandom(seed: 0x7A11_5C0D)
        let commands = ["make", "swift build", "ls", "git push", "npm test", "rg foo", "cat a"]
        let files = ["a.swift", "b.swift", "c.swift"]
        var answeredSeen = 0
        var failedSeen = 0
        for case_ in 0..<600 {
            var messages = [NF.user(0)]
            let groups = 1 + random.below(24)
            for group in 0..<groups {
                var parts: [MessagePart.Kind] = []
                if random.chance(15) { parts.append(.text("Note \(group).")) }
                for _ in 0..<(1 + random.below(3)) {
                    let ok = !random.chance(25)
                    switch random.below(3) {
                    case 0:
                        let command = commands[random.below(commands.count)]
                        parts.append(NF.bash(command, out: ok ? ["fine"] : ["error: \(command) broke"], status: ok ? .completed : .error))
                    case 1: parts.append(V.edit(files[random.below(files.count)], ok: ok))
                    default: parts.append(NF.read(files[random.below(files.count)], out: ["x"]))
                    }
                }
                messages.append(NF.message(group + 1, parts, model: "fable"))
            }
            let answered = random.chance(60)
            if answered { messages.append(NF.message(groups + 1, [.text("All done.")], model: "fable")) }
            let turn = NeuralTurns.partition(messages: messages, running: false)[0]
            let reading = NeuralVerdict.read(turn)
            for (index, step) in turn.steps.enumerated() where step.status == .failed {
                let verdict = reading.steps[index].verdict
                #expect(verdict == .fixed || verdict == .movedOn || verdict == .failed, "case \(case_) step \(index)")
                #expect((verdict == .fixed) == step.recovered, "case \(case_) step \(index): fixed is a passing retry")
            }
            if answered {
                answeredSeen += 1
                #expect(reading.verdict.isDone, "case \(case_) answered but reads \(reading.verdict)")
                let model = BrainFixtures.model(turn)
                Self.expectCalm(Self.shown(model, readouts: case_ % 10 == 0), "case \(case_)")
            } else if reading.failed > 0 {
                failedSeen += 1
                #expect(reading.verdict == .failed && turn.reportedOutcome == .failed, "case \(case_)")
                let lastGroup = turn.steps.last { NeuralReading.isTool($0) }?.group
                for (index, step) in turn.steps.enumerated() where reading.steps[index].verdict == .failed {
                    #expect(step.group == lastGroup, "case \(case_): only the last call fails a turn")
                }
                let card = BrainFixtures.model(turn).brainCard(now: Date(timeIntervalSince1970: 1_000_100))
                #expect(card.edge == .failed && card.headline.piece(.failure)?.tone == .danger, "case \(case_)")
            }
        }
        #expect(answeredSeen > 300 && failedSeen > 20)
    }

    @Test("the glyph's failed mask is for the zone a failed turn failed in, and nothing else")
    func glyphMask() {
        let fixed = BrainFixtures.model(BrainFixtures.buildFix())
        #expect(fixed.glyphWire.failed == nil)
        #expect(fixed.glyph.dots.allSatisfy { $0.failureRing == nil })
        let broken = BrainFixtures.model(NeuralTurns.partition(messages: [
            NeuralTurnFixtures.user(0),
            NeuralTurnFixtures.message(1, [NeuralTurnFixtures.bash("false", out: ["boom"], status: .error)]),
        ], running: false)[0])
        #expect(broken.glyphWire.failed != nil)
        #expect(broken.glyph.dots.contains { $0.failureRing != nil })
        let files = BrainFixtures.model(VerdictFixtures.turn([[VerdictFixtures.edit("a", ok: false)], [VerdictFixtures.edit("a", ok: true)]]))
        #expect(files.glyphWire.failed == nil)
        let carts = NeuralGlyphWire(turn: VerdictFixtures.carts(), activity: nil)
        #expect(carts.failed == nil)
    }
}

extension NeuralBrainModel {
    /// The tones the nodes wear, for a test that sweeps them.
    func nodeDrawsForTest() -> [NeuralTone] {
        NeuralNodes.draws(model: self, time: 0, reduceMotion: false).compactMap { draw in
            switch draw.tone {
            case .danger: return .danger
            case .attention: return .attention
            case .live: return .live
            case .quiet: return .quiet
            case .zone: return nil
            }
        }
    }
}

@Suite("Neural verdict: the demo's errands")
struct NeuralVerdictDemoTests {
    @Test("the errands demo is Done with 3 errors on the way and calm everywhere, and red once it ends on one unanswered")
    func errands() throws {
        let turn = NeuralTurns.partition(messages: NeuralDemo.errands(), running: false)[0]
        let model = BrainFixtures.model(turn)
        #expect(model.verdicts.verdict == .doneAfterErrors(3))
        #expect(model.verdicts.movedOn == 3 && model.verdicts.failed == 0)
        NeuralVerdictSweepTests.expectCalm(
            NeuralVerdictSweepTests.shown(model, answer: "The docs are rebuilt and live."), "the errands demo")

        var cut = NeuralDemo.errands(answer: false)
        cut.removeLast(4)
        let ended = NeuralTurns.partition(messages: cut, running: false)[0]
        let reading = NeuralVerdict.read(ended)
        #expect(reading.verdict == .failed && reading.failed == 1 && reading.movedOn == 2)
        #expect(ended.reportedOutcome == .failed)
    }
}
