import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let macbook = PeerServerRef(id: "mac-id", name: "macbook")
private let archBox = PeerServerRef(id: "arch-id", name: "arch", address: "http://arch:4098")
private let heard = Date(timeIntervalSince1970: 1_800_000_000)

private let emptyGo = ModelRefusal(
    kind: .balance, provider: "opencode-go", providerName: "OpenCode Go",
    resetsAt: heard.addingTimeInterval(14 * 86400 + 3 * 3600), at: heard, words: "OpenCode Go has no balance.")
private let noXAI = ModelRefusal(kind: .signIn, provider: "xai", providerName: "xAI", at: heard, words: "Not signed in.")
private let busy = ModelRefusal(
    kind: .limit, provider: "openrouter", providerName: "OpenRouter", resetsAt: heard.addingTimeInterval(90), at: heard,
    words: "Limited.")

private func agentModel(_ id: String, _ name: String, agent: String = "opencode", refusal: ModelRefusal? = nil) -> ModelInfo {
    ModelInfo(id: id, name: name, providerID: agent, agentName: agent, refusal: refusal)
}

/// A fleet the size of the real one (662 models over two machines), with the real shapes: one
/// plan used up, one provider signed out, one limiting, local models and free ones.
private func fleet(refused: Bool = true) -> [PeerServerCatalog] {
    let families = [
        "GLM", "Qwen", "Kimi", "DeepSeek", "Grok", "Gemini", "GPT", "MiniMax", "MiMo", "Hy", "Step", "Mistral",
        "LongCat", "Muse", "SubQ", "Llama", "Phi", "Gemma", "Nemotron", "Command",
    ]
    var mac: [ModelInfo] = []
    var arch: [ModelInfo] = []
    for (index, family) in families.enumerated() {
        for version in 0..<3 {
            let slug = family.lowercased() + "-\(5 + version).\(index % 4)"
            let name = "\(family) \(5 + version).\(index % 4)"
            mac.append(agentModel("opencode-go/" + slug, name, refusal: refused ? emptyGo : nil))
            mac.append(agentModel("xai/" + slug, name + " X", refusal: refused ? noXAI : nil))
            for door in ["opencode-go", "ollama-cloud", "openrouter", "zai", "groq", "mistral", "together", "fireworks"] {
                let refusal: ModelRefusal? = refused ? (door == "opencode-go" ? emptyGo : door == "openrouter" ? busy : nil) : nil
                arch.append(agentModel(door + "/" + slug, name, refusal: refusal))
            }
            arch.append(agentModel("llama-swap/" + slug + "-gguf", name + " GGUF", agent: "omp"))
        }
    }
    mac.append(agentModel("opencode/flint-v1.1-free", "Flint"))
    mac.append(ModelInfo(id: "claude-opus-4-8", name: "Opus 4.8", providerID: "anthropic"))
    return [
        PeerServerCatalog(server: macbook, models: mac, takesCalls: true),
        PeerServerCatalog(server: archBox, models: arch, takesCalls: true),
    ]
}

@Suite struct PeerSelectorTests {
    @Test func aRefusedModelGoesBelowOneThatRunsAndOneModelIsOneRow() {
        let list = PeerCandidates.list(party: [], servers: fleet(), lead: nil, recents: [:], now: heard)
        let rows = PeerMention.answer("glm", in: list).models
        #expect(rows.count == PeerMention.modelLimit)
        #expect(rows.allSatisfy { $0.candidate.ready })
        #expect(Set(rows.map(\.candidate.chip.model)).count == rows.count)
        let refusedOnly = PeerCandidates.list(
            party: [], servers: [fleet()[0]], lead: nil, recents: [:], now: heard)
        let fallback = PeerMention.answer("glm", in: refusedOnly).models
        #expect(!fallback.isEmpty, "a refused model is still offered when nothing else matches")
        #expect(fallback.allSatisfy { $0.candidate.tone == .refused })
    }

    @Test func theSameModelOnTwoMachinesIsOfferedWhereItRuns() {
        let go = agentModel("opencode-go/glm-5.3", "GLM-5.3", refusal: emptyGo)
        let mac = PeerServerCatalog(server: macbook, models: [go], takesCalls: true)
        let arch = PeerServerCatalog(server: archBox, models: [agentModel("opencode-go/glm-5.3", "GLM-5.3")], takesCalls: true)
        let list = PeerCandidates.list(party: [], servers: [mac, arch], lead: nil, recents: [:], now: heard)
        let rows = PeerMention.answer("glm", in: list).models
        #expect(rows.map(\.candidate.chip.server.name) == ["arch"])
    }

    @Test func aRefusalPastItsResetIsForgotten() {
        let mac = PeerServerCatalog(server: macbook, models: [agentModel("xai/grok-5", "Grok 5", refusal: busy)], takesCalls: true)
        let soon = PeerCandidates.list(party: [], servers: [mac], lead: nil, recents: [:], now: heard)
        #expect(soon[0].tone == .warning && soon[0].ready)
        let later = PeerCandidates.list(party: [], servers: [mac], lead: nil, recents: [:], now: heard.addingTimeInterval(91))
        #expect(later[0].refusal == nil && later[0].tone == .plain)
    }

    @Test func theRowSaysWhyAndWhenInsteadOfItsDetail() {
        let mac = PeerServerCatalog(
            server: macbook,
            models: [
                agentModel("opencode-go/glm-5.3", "GLM-5.3", refusal: emptyGo),
                agentModel("xai/grok-4.7", "Grok 4.7", refusal: noXAI),
                agentModel("opencode/flint-v1.1-free", "Flint"),
            ], takesCalls: true)
        let list = PeerCandidates.list(party: [], servers: [mac], lead: nil, recents: [:], now: heard)
        #expect(list[0].note(now: heard) == "OpenCode Go has no balance left · resets in 14d 3h")
        #expect(list[1].note(now: heard) == "Not signed in to xAI on macbook")
        #expect(list[2].title == "Flint")
        #expect(!list[2].detail.contains("Flint"), "the title is not said twice: \(list[2].detail)")
        #expect(list[2].detail.hasSuffix("macbook"))
    }

    @Test func modelsSentLatelyWinATieAndAreWhatAtAloneOffers() {
        let defaults = UserDefaults(suiteName: "peer-recents-\(UUID().uuidString)")!
        let servers = fleet(refused: false)
        let all = PeerCandidates.list(party: [], servers: servers, lead: nil, recents: [:], now: heard)
        let qwen = all.first { $0.chip.model == "omp/llama-swap/qwen-6.1-gguf" }!
        let flint = all.first { $0.chip.model == "opencode/opencode/flint-v1.1-free" }!
        PeerRecents.record([qwen.chip], defaults)
        PeerRecents.record([flint.chip], defaults)
        let ranks = PeerRecents.ranks(defaults)
        #expect(ranks[PeerRecents.key(flint.chip)] == 0 && ranks[PeerRecents.key(qwen.chip)] == 1)
        let list = PeerCandidates.list(party: [], servers: servers, lead: nil, recents: ranks, now: heard)
        #expect(PeerMention.answer("qw", in: list).models.first?.candidate.chip.model == qwen.chip.model)
        let alone = PeerMention.answer("", in: list)
        #expect(alone.party.isEmpty)
        #expect(alone.models.map(\.candidate.chip.model) == [flint.chip.model, qwen.chip.model])
        for index in 0..<20 { PeerRecents.record([PeerChip(name: "m", model: "m\(index)", label: "m", server: macbook)], defaults) }
        #expect(PeerRecents.ranks(defaults).count == PeerRecents.limit)
    }

    @Test func everyClientReadsTheChipsFactsFromItsCatalogsTheSameWay() {
        let go = agentModel("opencode-go/glm-5.3", "GLM-5.3", refusal: emptyGo)
        let mac = PeerServerCatalog(server: macbook, models: [go, agentModel("xai/grok-4.7", "Grok", refusal: busy)], takesCalls: true)
        let away = PeerServerCatalog(server: archBox, models: [agentModel("opencode/flint", "Flint")], takesCalls: true, reachable: false)
        let chips = [
            PeerChip(name: "GLM-5.3", model: "opencode/opencode-go/glm-5.3", label: "GLM-5.3", server: macbook),
            PeerChip(name: "Grok", model: "opencode/xai/grok-4.7", label: "Grok", server: macbook),
            PeerChip(name: "Flint", model: "opencode/opencode/flint", label: "Flint", server: archBox),
            PeerChip(name: "Gone", model: "opencode/gone", label: "Gone", server: archBox),
        ]
        let facts = PeerLineFacts(lead: "Opus", chips: chips, catalogs: [mac, away], now: heard)
        #expect(facts.away == ["arch-id"])
        #expect(facts.unready == [3: .missing])
        #expect(facts.refused.keys.sorted() == [0, 1])
        #expect(PeerLine.blocksSend(facts), "a model that is not there holds the send")
        let refusedOnly = PeerLineFacts(lead: "Opus", chips: Array(chips.prefix(2)), catalogs: [mac], now: heard)
        #expect(!PeerLine.blocksSend(refusedOnly), "a refusal warns but lets the person try")
        let lines = PeerLine.lines(Array(chips.prefix(2)), facts: refusedOnly)
        #expect(lines.map(\.kind) == [.leads, .refused, .refused])
        #expect(lines[1].text.hasPrefix("✕ GLM-5.3 may fail: OpenCode Go has no balance left"))
        #expect(lines[2].text.hasPrefix("◌ Grok may fail: OpenRouter is limiting requests"))
    }

    @Test func aRunThatFailedOnARefusalSaysWhyInTheReadersWords() {
        var run = PeerRun(
            run: "glm#1", handle: "glm", name: "GLM-5.3", role: .work, model: "opencode/opencode-go/glm-5.3",
            machine: "macbook", server: "mac-id", state: .failed,
            failure: "OpenCode Go has no balance or plan left for this model.", startedAt: heard)
        #expect(PeerReading.line(run, now: heard) == "OpenCode Go has no balance or plan left for this model.")
        run.refusal = emptyGo
        #expect(PeerReading.line(run, now: heard) == "OpenCode Go has no balance left · resets in 14d 3h")
        run.refusal = ModelRefusal(kind: .other, at: heard, words: "Something new.")
        #expect(PeerReading.line(run, now: heard) == "OpenCode Go has no balance or plan left for this model.")
    }

    @Test func aSpentFreeAllowanceIsWordedForTheFreeRow() {
        let spent = ModelRefusal(
            kind: .free, provider: "opencode", providerName: "OpenCode Zen", at: heard,
            words: "OpenCode Zen's free models have reached their usage limit.")
        #expect(PeerReading.refusal(spent, machine: "macbook", now: heard) == "Free models on OpenCode Zen are used up")
        #expect(spent.blocks)
    }

    /// The whole `@` list over a fleet the size of the real one: building it when a mention opens,
    /// and answering every letter typed after it. Release numbers are in the commit; this holds the
    /// debug build to a bound a phone in release clears many times over.
    @Test func theListOfSixHundredModelsIsBuiltAndAnsweredFast() {
        let servers = fleet()
        var list: [PeerCandidate] = []
        let build = Bench.cheapest(of: 5) {
            list = PeerCandidates.list(party: [], servers: servers, lead: nil, recents: [:], now: heard)
        }
        #expect(list.count == 662)
        var keys: [Duration] = []
        for query in ["g", "gl", "glm", "q", "qw", "qwe", "qwen", "k", "ki", "kim", "kimi", "d", "de", "dee", "deep", "o", "op", "opu", "opus"] {
            keys.append(Bench.cheapest(of: 3) { _ = PeerMention.answer(query, in: list) })
        }
        let key = keys.sorted()[keys.count / 2]
        let worst = keys.max() ?? .zero
        print("peer-selector-bench build=\(build) keystroke median=\(key) worst=\(worst)")
        #expect(build < .milliseconds(40) * Bench.hostScale, "build \(build)")
        #expect(worst < .milliseconds(4) * Bench.hostScale, "keystroke \(worst)")
    }

    @Test func theChatOwnsItsNameAndDoorBeforeAnotherRowSpellItWell() {
        let own = agentModel("openrouter/z-ai/glm-5.3", "GLM 5.3", agent: "omp")
        let cloud = agentModel("ollama-cloud/glm-5.3", "GLM-5.3", agent: "omp")
        let elsewhereOpen = agentModel("openrouter/z-ai/glm-5.3", "openrouter/GLM-5.3")
        let elsewhereCloud = agentModel("ollama-cloud/glm-5.3", "ollama-cloud/GLM-5.3")
        let open54 = agentModel("openrouter/z-ai/glm-5.4", "GLM 5.4", agent: "omp")
        let cloud54 = agentModel("ollama-cloud/glm-5.4", "GLM-5.4", agent: "omp")
        let chatServer = PeerServerRef(id: "chat-server", name: "arch")
        let catalog = PeerServerCatalog(
            server: chatServer,
            models: [elsewhereCloud, elsewhereOpen, cloud, own, open54, cloud54],
            takesCalls: true)
        let lead = ModelSelection(providerID: "omp", modelID: "openrouter/z-ai/glm-5.3")
        let list = PeerCandidates.list(party: [], servers: [catalog], lead: lead, recents: [:], now: heard)
        let hyphen = PeerMention.answer("glm-5.3", in: list).models
        #expect(hyphen.first?.candidate.chip.model == own.selection.rawValue, "the name typed finds the door the chat runs: \(hyphen.map(\.candidate.chip.model))")
        #expect(hyphen.contains { $0.candidate.chip.model == cloud.selection.rawValue }, "the other door's row is still offered")
        let next = PeerMention.answer("glm-5.4", in: list).models
        #expect(next.first?.candidate.chip.model == open54.selection.rawValue, "the chat's door wins the next model too: \(next.map(\.candidate.chip.model))")
    }
}
