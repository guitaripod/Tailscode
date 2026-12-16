import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Every chat with one agent names its model the same way")
struct ModelBadgeAgentTests {
    private static func catalog() -> [ModelInfo] {
        [
            ModelInfo(
                id: "xai/grok-4.6", name: "xai/Grok 4.6", providerID: "opencode",
                variants: ["low", "high", "default"], contextWindow: nil, agentName: "opencode"),
            ModelInfo(
                id: "opencode-go/deepseek-v4.1-flash", name: "opencode-go/DeepSeek V4.1 Flash 1017",
                providerID: "opencode", variants: ["low", "high", "max", "default"], contextWindow: nil,
                agentName: "opencode"),
            ModelInfo(
                id: "ollama-cloud/gpt-oss:120b", name: "gpt-oss:120b", providerID: "omp",
                variants: ["off", "low"], contextWindow: nil, agentName: "Oh My Pi"),
            ModelInfo(id: "opus", name: "Opus", providerID: "anthropic"),
        ]
    }

    private static func name(_ model: String, through agent: String?, in catalog: [ModelInfo]) -> String? {
        ModelBadge.chip(model: model, effort: nil, providerID: agent, catalog: catalog)?.name
    }

    @Test("A chat nobody has read the model of wears its agent's name, never the server's placeholder")
    func unnamedModelWearsTheAgent() {
        #expect(Self.name("default", through: "opencode", in: Self.catalog()) == "opencode")
        #expect(Self.name("default", through: "omp", in: Self.catalog()) == "Oh My Pi")
        let cold = ModelBadge.chip(
            model: "default", effort: "", providerID: "opencode", catalog: [], agent: "opencode")
        #expect(cold?.name == "opencode" && cold?.effort == nil)
    }

    @Test("A model the agent no longer offers is named like the ones it does")
    func unlistedModelIsNamedLikeTheListed() {
        let catalog = Self.catalog()
        #expect(Self.name("opencode/deepseek-v4-flash-free", through: "opencode", in: catalog)
            == "deepseek-v4-flash-free")
        #expect(Self.name("opencode-go/deepseek-v4.1-flash", through: "opencode", in: catalog)
            == "deepseek-v4.1-flash")
        #expect(Self.name("anthropic/claude-opus-4-8", through: "omp", in: catalog) == "Opus")
        #expect(Self.name("opus", through: nil, in: catalog) == "Opus", "Claude Code's own model wears no agent")
        let pick = ModelSelection(providerID: "opencode", modelID: "ollama/qwen38-nvfp4:latest")
        #expect(ModelBadge.word(for: pick, in: catalog) == "qwen38")
    }

    @Test("Asked for, the agent stands in front of every model it runs, listed or not")
    func theAgentStandsInFrontWhenAskedFor() {
        let catalog = Self.catalog()
        func word(_ model: String, through agent: String) -> String {
            ModelBadge.word(
                for: ModelSelection(providerID: agent, modelID: model), in: catalog, namingAgent: true)
        }
        #expect(word("xai/grok-4.6", through: "opencode") == "opencode · Grok 4.6")
        #expect(word("ollama-cloud/gpt-oss:120b", through: "omp") == "Oh My Pi · gpt-oss-120b")
        #expect(word("opencode/deepseek-v4-flash-free", through: "opencode") == "opencode · deepseek-v4-flash-free")
        #expect(word("anthropic/claude-opus-4-8", through: "omp") == "Oh My Pi · Opus")
        #expect(word("ollama/qwen38-nvfp4:latest", through: "opencode") == "opencode · qwen38")
        #expect(word("default", through: "opencode") == "opencode")
        #expect(
            ModelBadge.agentWord(agent: "opencode", unlisted: "opencode-go/kimi-k3", namingAgent: true)
                == "opencode · kimi-k3")
    }

    @Test("A list with room names the agent first whatever the setting, so two agents' rows for one model differ")
    func aRoomyRowAlwaysNamesItsAgent() {
        let pick = ModelSelection(providerID: "opencode", modelID: "xai/grok-4.6")
        #expect(ModelBadge.fullName(for: pick, in: Self.catalog()) == "opencode · Grok 4.6")
    }

    @Test("A name the agent prefixed with the model's door wears the name alone, and one that only repeats the id wears the id")
    func catalogNamesReadAsNames() {
        let catalog = Self.catalog()
        #expect(Self.name("xai/grok-4.6", through: "opencode", in: catalog) == "Grok 4.6")
        #expect(Self.name("ollama-cloud/gpt-oss:120b", through: "omp", in: catalog) == "gpt-oss-120b")
    }

    @Test("A session's model is named the same while no catalog has been read")
    func sessionNamesItsModelCold() {
        let found = AgentSession(
            id: "ses_1", agentType: .claudeCode, title: "chat", directory: nil, createdAt: Date(),
            updatedAt: Date(), model: "opencode-go/kimi-k3", modelProviderID: "opencode",
            reasoningEffort: "max", agentID: "opencode", agentName: "opencode")
        #expect(ModelBadge.text(for: found, catalog: []) == "kimi-k3 max")
        #expect(ModelBadge.chip(for: found, catalog: [])?.name == "kimi-k3")
        let claude = AgentSession(
            id: "ses_2", agentType: .claudeCode, title: "chat", directory: nil, createdAt: Date(),
            updatedAt: Date(), model: "opus", reasoningEffort: "high")
        #expect(ModelBadge.text(for: claude, catalog: []) == "Opus high")
    }

    @Test("A model left at the level it starts on names no level")
    func unsetEffortSaysNothing() {
        let catalog = Self.catalog()
        let chip = ModelBadge.chip(model: "xai/grok-4.6", effort: "default", providerID: "opencode", catalog: catalog)
        #expect(chip?.effort == nil && chip?.name == "Grok 4.6")
        #expect(ModelBadge.chip(model: "opus", effort: " max ", providerID: nil, catalog: catalog)?.effort == "max")
        let pick = ModelSelection(providerID: "opencode", modelID: "xai/grok-4.6")
        #expect(ModelBadge.label(model: pick, effort: "default", catalog: catalog) == "Grok 4.6")
        #expect(ModelBadge.label(model: pick, effort: "high", catalog: catalog) == "Grok 4.6 · high")
    }

    @Test("A model an agent files as a provider tuple wears its own name, never the tuple's JSON")
    func providerTupleIsNamedCleanly() {
        let id = #"["deepseek-official","deepseek-flash"]"#
        let model = ModelInfo(
            id: id, name: "DeepSeek-V4.1-Flash", providerID: "deepseek-harness",
            variants: ["off", "low", "high", "max"], contextWindow: nil, agentName: "DeepSeek Harness")
        let pick = ModelSelection(providerID: "deepseek-harness", modelID: id)
        #expect(ModelBadge.word(for: pick, in: [model]) == "DeepSeek-V4.1-Flash")
        #expect(ModelBadge.fullName(for: pick, in: [model]) == "DeepSeek Harness · DeepSeek-V4.1-Flash")
        #expect(
            ModelBadge.chip(model: id, effort: "high", providerID: "deepseek-harness", catalog: [model])
                == ModelChip(name: "DeepSeek-V4.1-Flash", family: .deepseek, effort: "high"))
        #expect(ModelBadge.shortName(id) == "deepseek-flash")
        #expect(ModelBadge.shortName("deepseek-harness/\(id)") == "deepseek-flash")
        #expect(ModelBadge.agentWord(agent: "DeepSeek Harness", unlisted: id, namingAgent: false) == "deepseek-flash")
        #expect(
            ModelBadge.agentWord(agent: "DeepSeek Harness", unlisted: id, namingAgent: true)
                == "DeepSeek Harness · deepseek-flash")
        #expect(ModelNeedles.tuple(id)?.provider == "deepseek-official")
        #expect(ProviderIdentity.displayName("deepseek-official") == "DeepSeek")
        #expect(
            ModelDoorKind.of(pick, in: [model]) == .key)
    }
}
