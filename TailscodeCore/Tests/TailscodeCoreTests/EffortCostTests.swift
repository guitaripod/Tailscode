import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Effort cost", .serialized)
struct EffortCostTests {
    private func defaults() -> UserDefaults {
        let suite = "effort-cost-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func feed(
        _ ledger: EffortCostLedger, model: String = "claude-opus-5-5", effort: String?,
        turns: Int, cost: Double, prefix: String = ""
    ) {
        for index in 0..<turns {
            ledger.record(
                turnID: "\(prefix)\(effort ?? "nil")-\(index)", model: model, effort: effort,
                cost: cost)
        }
    }

    @Test("A level with twenty turns of its own quotes their mean as measured")
    func measured() {
        let ledger = EffortCostLedger(defaults: defaults())
        feed(ledger, effort: "high", turns: 20, cost: 0.30)
        let quote = ledger.quote(model: "claude-opus-5-5", level: "high")
        #expect(quote?.measured == true)
        #expect(abs((quote?.dollars ?? 0) - 0.30) < 1e-9)
        #expect(quote?.turns == 20)
    }

    @Test("A few turns quote their own mean, marked as an estimate")
    func fewIsEstimate() {
        let ledger = EffortCostLedger(defaults: defaults())
        feed(ledger, effort: "low", turns: 4, cost: 0.1)
        #expect(ledger.quote(model: "claude-opus-5-5", level: "low") == nil)
        feed(ledger, effort: "low", turns: 1, cost: 0.1, prefix: "x")
        let quote = ledger.quote(model: "claude-opus-5-5", level: "low")
        #expect(quote?.measured == false)
        #expect(quote?.turns == 5)
    }

    @Test("A level never seen is scaled from the best-known level by tier")
    func scaled() {
        let ledger = EffortCostLedger(defaults: defaults())
        feed(ledger, effort: "medium", turns: 30, cost: 0.20)
        let max = ledger.quote(model: "claude-opus-5-5", level: "max")
        #expect(max?.measured == false)
        #expect(abs((max?.dollars ?? 0) - 0.68) < 1e-9, "0.20 × 3.4")
        let low = ledger.quote(model: "claude-opus-5-5", level: "Low")
        #expect(abs((low?.dollars ?? 0) - 0.12) < 1e-9, "case-blind, 0.20 × 0.6")
    }

    @Test("Nothing is quoted for an unknown model, the power, or an unknown word")
    func refuses() {
        let ledger = EffortCostLedger(defaults: defaults())
        feed(ledger, effort: "medium", turns: 30, cost: 0.20)
        #expect(ledger.quote(model: "gpt-9", level: "medium") == nil)
        #expect(ledger.quote(model: nil, level: "medium") == nil)
        #expect(ledger.quote(model: "claude-opus-5-5", level: Ultracode.effortLevel) == nil)
        #expect(ledger.quote(model: "claude-opus-5-5", level: "zesty") == nil)
        #expect(ledger.quote(model: "claude-opus-5-5", level: nil) == nil)
    }

    @Test("A turn counts once, and junk counts never")
    func idempotent() {
        let ledger = EffortCostLedger(defaults: defaults())
        for _ in 0..<10 {
            ledger.record(turnID: "same", model: "opus", effort: "high", cost: 1)
        }
        ledger.record(turnID: "zero", model: "opus", effort: "high", cost: 0)
        ledger.record(turnID: "nan", model: "opus", effort: "high", cost: .nan)
        ledger.record(turnID: "nomodel", model: " ", effort: "high", cost: 1)
        feed(ledger, model: "opus", effort: "high", turns: 3, cost: 1)
        #expect(ledger.quote(model: "opus", level: "high") == nil, "4 turns, below the quorum")
    }

    @Test("Provider prefixes and case do not split a model's book")
    func modelKeys() {
        let ledger = EffortCostLedger(defaults: defaults())
        feed(ledger, model: "anthropic/Claude-Opus-5-5", effort: "high", turns: 5, cost: 0.5)
        #expect(ledger.quote(model: "claude-opus-5-5", level: "high") != nil)
        #expect(ledger.quote(model: "claude-opus-5-5-20261101", level: "high") != nil)
    }

    @Test("The book survives a relaunch")
    func persists() {
        let store = defaults()
        feed(EffortCostLedger(defaults: store), effort: "high", turns: 6, cost: 0.4)
        #expect(EffortCostLedger(defaults: store).quote(model: "claude-opus-5-5", level: "high") != nil)
    }

    @Test("Only settled, priced assistant turns are noted")
    func notes() {
        let ledger = EffortCostLedger(defaults: defaults())
        for index in 0..<5 {
            let turn = ChatMessage(
                id: "a\(index)", role: .assistant, agentType: .claudeCode, createdAt: Date(),
                costUSD: 0.2, modelID: "opus", reasoningEffort: "high")
            ledger.note(turn)
            ledger.note(ChatMessage(
                id: "s\(index)", role: .assistant, agentType: .claudeCode, createdAt: Date(),
                isStreaming: true, costUSD: 9, modelID: "opus", reasoningEffort: "high"))
            ledger.note(ChatMessage(
                id: "u\(index)", role: .user, agentType: .claudeCode, createdAt: Date(),
                costUSD: 9, modelID: "opus", reasoningEffort: "high"))
        }
        for index in 0..<10 {
            ledger.note(ChatMessage(
                id: "n\(index)", role: .assistant, agentType: .claudeCode, createdAt: Date(),
                costUSD: 9, modelID: "opus", reasoningEffort: nil))
        }
        #expect(abs((ledger.quote(model: "opus", level: "high")?.dollars ?? 0) - 0.2) < 1e-9)
        #expect(ledger.quote(model: "opus", level: nil) == nil, "a turn with no level is left out")
    }

    @Test("The ladder carries each level's price when it knows the model")
    func rungsPriced() {
        let ledger = EffortCostLedger(defaults: defaults())
        feed(ledger, effort: "medium", turns: 25, cost: 0.20)
        Money.speaksDollarsOnly = true
        defer { Money.speaksDollarsOnly = false }
        let rungs = ModelDial.rungs(
            options: ["low", "medium", "high"], model: "claude-opus-5-5", ledger: ledger)
        let medium = rungs.first { $0.level == "medium" }
        let high = rungs.first { $0.level == "high" }
        #expect(medium?.caption.hasSuffix("avg $0.20 a turn") == true)
        #expect(high?.caption.hasSuffix("est. $0.32 a turn") == true)
        #expect(rungs.last?.caption == ModelDial.caption(nil), "the server's stop stays unpriced")
        #expect(
            ModelDial.rungs(options: ["low", "medium", "high"]).map(\.caption)
                == [
                    Localized.text("Super 2") + " · " + Localized.text("thinks it through"),
                    Localized.text("Super 1") + " · " + Localized.text("everyday edits and reads"),
                    Localized.text("answers, not thinking"), Localized.text("no level sent"),
                ])
    }

    @Test("The tip speaks once a run, for a clearly dearer level, until silenced")
    func tip() {
        let ledger = EffortCostLedger(defaults: defaults())
        let store = defaults()
        feed(ledger, effort: "medium", turns: 25, cost: 0.20)
        EffortCostTip.resetRun()
        #expect(
            EffortCostTip.notice(
                model: "claude-opus-5-5", from: "medium", to: "low", ledger: ledger, defaults: store)
                == nil, "cheaper is not news")
        #expect(
            EffortCostTip.notice(
                model: "claude-opus-5-5", from: "medium", to: "high", ledger: ledger, defaults: store)
                != nil)
        #expect(
            EffortCostTip.notice(
                model: "claude-opus-5-5", from: "medium", to: "max", ledger: ledger, defaults: store)
                == nil, "once a run")
        EffortCostTip.resetRun()
        EffortCostTip.silence(defaults: store)
        #expect(
            EffortCostTip.notice(
                model: "claude-opus-5-5", from: "medium", to: "max", ledger: ledger, defaults: store)
                == nil, "silenced for good")
        EffortCostTip.resetRun()
    }

    @Test("The tip says nothing without a price on both sides")
    func tipNeedsBoth() {
        let ledger = EffortCostLedger(defaults: defaults())
        EffortCostTip.resetRun()
        #expect(
            EffortCostTip.notice(
                model: "claude-opus-5-5", from: "low", to: "max", ledger: ledger, defaults: defaults())
                == nil)
        #expect(
            EffortCostTip.notice(
                model: "claude-opus-5-5", from: nil, to: "max", ledger: ledger, defaults: defaults())
                == nil)
        EffortCostTip.resetRun()
    }
}
