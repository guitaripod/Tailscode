import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A turn's page in short")
struct NeuralBriefTests {
    typealias A = AccountFixtures
    typealias NF = NeuralTurnFixtures

    private func gist(_ stages: [(String, Int, Int)], steps: Int) -> NeuralGist {
        NeuralGist(
            title: "Build it", now: "Building.",
            stages: stages.map { NeuralGist.Stage(says: $0.0, from: $0.1, to: $0.2) }, stepCount: steps,
            running: true, writer: "", place: "", writtenAt: Date(timeIntervalSince1970: 0))
    }

    private func pane(_ model: NeuralBrainModel, _ stages: [(String, Int, Int)]) throws -> NeuralGistPane {
        let reading = NeuralGistDesk.Reading(
            phase: .told, gist: gist(stages, steps: model.steps.count), writer: "", place: "", refreshing: false)
        return try #require(NeuralGistPane.make(reading: reading, model: model))
    }

    @Test("what changed and what went wrong are read while the turn still runs")
    func running() throws {
        let model = A.model(A.messages(answer: false), running: true)
        #expect(model.account().result == nil)
        let brief = NeuralBrief.make(model: model, pane: nil)
        #expect(brief.changes.map(\.fileName) == ["Rows.swift"])
        let trouble = try #require(brief.troubles.first)
        #expect(brief.troubles.count == 1 && trouble.line == "error: no rule")
        #expect(brief.facts.contains { $0.kind == .changed && $0.figure == "1" && $0.detail == "+3 \u{2212}1" })
        #expect(brief.facts.contains { $0.kind == .errors && $0.figure == "1" })
        #expect(brief.stages.isEmpty)
    }

    @Test("an error the agent got past is quiet, and one it is on now leads and is not")
    func order() throws {
        let past = NeuralBrief.make(model: A.model(), pane: nil)
        #expect(past.troubles.map(\.isOpen) == [false])
        #expect(past.facts.first { $0.kind == .errors }?.tone == .quiet)
        var messages = A.messages(answer: false)
        messages.append(NF.message(8, [NF.bash("swift test", out: ["error: 2 failures"], status: .error)], model: "fable"))
        let now = NeuralBrief.make(model: A.model(messages, running: true), pane: nil)
        #expect(now.troubles.count == 2)
        #expect(now.troubles.first?.line == "error: 2 failures" && now.troubles.first?.isOpen == true)
        #expect(now.facts.first { $0.kind == .errors }?.tone == .danger)
        #expect(now.facts.first { $0.kind == .checks }?.figure == "1/2")
    }

    @Test("a stage says how long it took, and the one the turn is in does not")
    func stages() throws {
        let model = A.model(A.messages(answer: false), running: true)
        let count = model.steps.count
        let told = try pane(model, [("Looked around", 1, 4), ("Built it", 5, count)])
        let brief = NeuralBrief.make(model: model, pane: told)
        #expect(brief.stages.count == 2)
        #expect(brief.stages[0].took != nil && brief.stages[1].took == nil)
        #expect(brief.stages[0].facts.hasPrefix(try #require(brief.stages[0].took)))
        #expect(brief.stage(containing: 5)?.row.says == "Built it")
    }

    @Test("every note and every run of work is under one stage, in order, and no thought is")
    func moments() throws {
        let model = A.model()
        let account = A.account(model)
        let whole = NeuralBrief.moments(of: account, in: nil)
        #expect(whole.map(\.kind) == [.work, .said, .work, .said, .work])
        let count = model.steps.count
        for cut in 1..<count {
            let before: [NeuralBrief.Moment] = NeuralBrief.moments(of: account, in: 1...cut)
            let parts = before + NeuralBrief.moments(of: account, in: (cut + 1)...count)
            #expect(parts == whole, "cut after step \(cut)")
        }
    }

    @Test("a stage cut short says the whole note, and the note is not said twice")
    func titles() throws {
        let model = A.model()
        let account = A.account(model)
        let note = try #require(NeuralBrief.moments(of: account, in: nil).first { $0.kind == .said })
        let told = try pane(model, [(note.text.prefix(6) + "\u{2026}", 1, model.steps.count)])
        let stage = try #require(NeuralBrief.make(model: model, pane: told).stages.first)
        #expect(stage.title == note.text)
        #expect(!NeuralBrief.moments(of: account, in: stage).contains { $0.id == note.id })
    }

    @Test("a turn without steps has nothing to say")
    func empty() {
        let model = NeuralBrainModel(turn: NeuralTurn(id: "-", steps: [], outcome: .settled))
        #expect(NeuralBrief.make(model: model, pane: nil) == .none)
    }
}
