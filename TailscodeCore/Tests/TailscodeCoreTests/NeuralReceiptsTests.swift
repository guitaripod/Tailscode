import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Receipts")
struct NeuralReceiptsTests {
    typealias NF = NeuralTurnFixtures

    private func turn(_ calls: [MessagePart.Kind], answer: String) -> (NeuralTurn, String) {
        var messages = [NF.user(0)]
        for (offset, call) in calls.enumerated() { messages.append(NF.message(offset + 1, [call])) }
        messages.append(NF.message(calls.count + 1, [.text(answer)]))
        return (NeuralTurns.partition(messages: messages, running: false)[0], answer)
    }

    private func read(_ calls: [MessagePart.Kind], _ answer: String) -> NeuralReceipts.Reading {
        let (turn, text) = turn(calls, answer: answer)
        return NeuralReceipts.read(answer: text, steps: turn.steps)
    }

    private func standings(_ reading: NeuralReceipts.Reading) -> [NeuralReceipts.Kind: NeuralReceipts.Standing] {
        Dictionary(uniqueKeysWithValues: reading.claims.map { ($0.kind, $0.standing) })
    }

    @Test func aChainedCommandBacksEveryClaimItRuns() {
        let reading = read(
            [NF.bash("cd ~/Dev/x && swift test && git commit -m 'Fix' && git push", out: ["To github.com:me/x.git", "   1a2b3c4..5d6e7f8  master -> master"])],
            "Fixed it. All 4,395 tests pass, and the fix is committed and pushed.")
        #expect(standings(reading) == [.tests: .backed, .commit: .backed, .push: .backed])
        #expect(reading.claims.first { $0.kind == .push }?.evidence == "1a2b3c4..5d6e7f8 master -> master")
        #expect(reading.claims.first { $0.kind == .push }?.number == 1)
        #expect(reading.doubtWords == nil)
        #expect(reading.tally == "3 claims · 3 backed")
    }

    @Test func aClaimWithNoRunOfItsKindIsNotShown() {
        let reading = read([NF.bash("swift build", out: ["Build complete!"])], "Built successfully and pushed to master.")
        #expect(standings(reading) == [.build: .backed, .push: .unbacked])
        #expect(reading.doubtWords == "1 claim not shown")
        #expect(reading.claims.first { $0.kind == .push }?.reason == "Nothing in this turn shows a push")
    }

    @Test func theLastRunStandsSoAFailingSuiteContradictsThePass() {
        let reading = read(
            [
                NF.bash("swift test", out: ["Test run with 12 tests passed"]),
                NF.bash("swift test", out: ["Rows.swift:1: error: switch must be exhaustive"], status: .error),
            ],
            "The tests pass.")
        #expect(standings(reading) == [.tests: .contradicted])
        #expect(reading.claims[0].number == 2)
        #expect(reading.doubtWords == "1 claim contradicted")
    }

    @Test func aRetryThatPassedBacksTheClaim() {
        let reading = read(
            [
                NF.bash("cargo test", out: ["error: 1 failed"], status: .error),
                NF.bash("cargo test", out: ["test result: ok. 40 passed"]),
            ],
            "Tests are green now.")
        #expect(standings(reading) == [.tests: .backed])
        #expect(reading.claims[0].evidence == "test result: ok. 40 passed")
    }

    @Test func plansConditionsQuestionsAndDenialsClaimNothing() {
        let answers = [
            "I'll push once the tests pass.",
            "If the build succeeds, it can be installed.",
            "Should I push this?",
            "Nothing was committed, pushed or installed.",
            "I didn't push, and the tests are not passing yet.",
            "Once you've pulled, run the install script.",
            "The installed binary still reports 1.2.0.",
            "It was already pushed earlier.",
            "```\ngit push\npushed to origin\n```",
        ]
        for answer in answers {
            #expect(read([], answer).isEmpty, "\(answer)")
        }
    }

    @Test func aDenialSilencesOnlyItsClauseUntilAButTurns() {
        let reading = read([NF.bash("git commit -m x", out: ["[master 1a2b3c4] x"])], "Committed, but not pushed.")
        #expect(standings(reading) == [.commit: .backed])
        let turned = read([], "Not pushed, but committed.")
        #expect(standings(turned) == [.commit: .unbacked])
        let listed = read([], "Build is clean, no warnings, and the tests pass.")
        #expect(standings(listed) == [.build: .unbacked, .tests: .unbacked])
    }

    @Test func workHandedToAnAgentIsLeftToItOnlyWhereItNamesTheWork() {
        let reading = read([NF.task("Run the suite and push", out: ["All green, pushed."])], "Pushed, and the tests pass.")
        #expect(standings(reading) == [.push: .delegated, .tests: .delegated])
        #expect(reading.doubtWords == nil)
        let reviewed = read(
            [NF.task("Review the diff for any switch that is still not exhaustive", out: ["No other switch is affected."])],
            "It's pushed.")
        #expect(standings(reviewed) == [.push: .unbacked])
        #expect(reviewed.claims[0].shown == "It's pushed.")
        #expect(reviewed.claims[0].verdictWords == "Not shown")
    }

    @Test func scriptsSshAndShellsAreReadForWhatTheyRun() {
        #expect(NeuralReceipts.kinds(of: "scripts/install-linuxapp.sh --origin") == [.install])
        #expect(NeuralReceipts.kinds(of: "ssh mac 'cd ~/scratch/x && xcodebuild test -scheme X'") == [.tests])
        #expect(NeuralReceipts.kinds(of: "bash -c \"make && make install\"") == [.build, .install])
        #expect(NeuralReceipts.kinds(of: "git tag 1.4.0 && git push origin 1.4.0") == [.release, .push])
        #expect(NeuralReceipts.kinds(of: "npx wrangler deploy") == [.deploy])
        #expect(NeuralReceipts.kinds(of: "cargo install --path .") == [.install])
        #expect(NeuralReceipts.kinds(of: "gh release create 2.0.1 --notes x") == [.release])
        #expect(NeuralReceipts.kinds(of: ".build/debug/TailscodeLinux --selftest") == [.tests])
        #expect(NeuralReceipts.kinds(of: "git status && rg push") == [])
    }

    @Test func aBuildClaimIsBackedByATestRunThatPassed() {
        let reading = read([NF.bash("swift test", out: ["ok"])], "It compiles and the tests pass.")
        #expect(standings(reading) == [.build: .backed, .tests: .backed])
    }

    @Test func eachKindIsClaimedOnceByItsFirstSentence() {
        let reading = read(
            [NF.bash("git push", out: ["done"])],
            "- **Pushed** to origin.\n- Installed 1.4.0 on arch.\n\nEverything is pushed.")
        #expect(reading.claims.map(\.kind) == [.push, .install])
        #expect(reading.claims[0].quote == "Pushed to origin.")
        #expect(reading.tally == "2 claims · 1 backed · 1 not shown")
    }

    @Test func theAccountListsTheClaimsAndTheCardSaysOnlyTheDoubt() {
        let (turn, answer) = turn([NF.bash("swift test", out: ["ok"])], answer: "Tests pass and it is installed.")
        let model = NeuralBrainModel(turn: turn)
        let account = model.account(answer: answer, prompt: "go")
        #expect(account.result?.receipts.claims.map(\.kind) == [.tests, .install])
        let card = model.brainCard(now: Date()).vouched(model.receipts(answer: answer))
        #expect(card.headline.piece(.claims)?.text == "1 claim not shown")
        #expect(card.headline.piece(.claims)?.tone == .attention)
        let clean = model.brainCard(now: Date()).vouched(model.receipts(answer: "The tests pass."))
        #expect(clean.headline.piece(.claims) == nil)
    }

    @Test func anAnswerReportingAnEarlierTurnsWorkIsBackedByItsLedger() {
        let messages = [
            NF.user(0),
            NF.message(1, [NF.bash("git commit -qm x && git push", out: ["main -> main"])]),
            NF.message(2, [.text("Waiting on the build.")]),
            NF.user(3, "[tailscode-server] Your last turn did not end by itself"),
            NF.message(4, [NF.bash("swift test", out: ["boom"], status: .error)]),
            NF.message(5, [.text("It's committed and pushed, and the tests pass.")]),
        ]
        let turns = NeuralTurns.partition(messages: messages, running: false)
        let last = turns[turns.count - 1]
        let ledger = NeuralReceipts.ledger(before: last.id, in: messages)
        #expect(ledger.runs[.push]?.ok == true)
        #expect(ledger.runs[.tests] == nil)
        var model = NeuralBrainModel(turn: last)
        model.vouch(answer: "It's committed and pushed, and the tests pass.", messages: messages)
        #expect(model.receiptsLedger == ledger)
        let reading = model.receiptsReading
        #expect(model.brainCard.headline.piece(.claims)?.text == "1 claim contradicted")
        #expect(standings(reading) == [.commit: .backed, .push: .backed, .tests: .contradicted])
        #expect(reading.claims.first { $0.kind == .push }?.reason == "Backed by an earlier turn")
        #expect(model.account(answer: "It's committed and pushed, and the tests pass.").result?.receipts == reading)
    }
}
