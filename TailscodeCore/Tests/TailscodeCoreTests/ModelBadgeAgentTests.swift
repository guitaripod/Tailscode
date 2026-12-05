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

    @Test("A model the agent no longer offers wears the agent like the ones it does")
    func unlistedModelWearsTheAgent() {
        let catalog = Self.catalog()
        #expect(Self.name("opencode/deepseek-v4-flash-free", through: "opencode", in: catalog)
            == "opencode · deepseek-v4-flash-free")
        #expect(Self.name("opencode-go/deepseek-v4.1-flash", through: "opencode", in: catalog)
            == "opencode · deepseek-v4.1-flash")
        #expect(Self.name("anthropic/claude-opus-4-8", through: "omp", in: catalog) == "Oh My Pi · Opus")
        #expect(Self.name("opus", through: nil, in: catalog) == "Opus", "Claude Code's own model wears no agent")
        let pick = ModelSelection(providerID: "opencode", modelID: "ollama/qwen38-nvfp4:latest")
        #expect(ModelBadge.word(for: pick, in: catalog) == "opencode · qwen38")
    }

    @Test("A name the agent prefixed with the model's door wears the name alone, and one that only repeats the id wears the id")
    func catalogNamesReadAsNames() {
        let catalog = Self.catalog()
        #expect(Self.name("xai/grok-4.6", through: "opencode", in: catalog) == "opencode · Grok 4.6")
        #expect(Self.name("ollama-cloud/gpt-oss:120b", through: "omp", in: catalog) == "Oh My Pi · gpt-oss-120b")
    }

    @Test("A session names its agent itself while no catalog has been read, and only for a model that agent hosts")
    func sessionNamesItsAgent() {
        let found = AgentSession(
            id: "ses_1", agentType: .claudeCode, title: "chat", directory: nil, createdAt: Date(),
            updatedAt: Date(), model: "opencode-go/kimi-k3", modelProviderID: "opencode",
            reasoningEffort: "max", agentID: "opencode", agentName: "opencode")
        #expect(ModelBadge.text(for: found, catalog: []) == "opencode · kimi-k3 max")
        #expect(ModelBadge.chip(for: found, catalog: [])?.name == "opencode · kimi-k3")
        let claude = AgentSession(
            id: "ses_2", agentType: .claudeCode, title: "chat", directory: nil, createdAt: Date(),
            updatedAt: Date(), model: "opus", reasoningEffort: "high")
        #expect(ModelBadge.text(for: claude, catalog: []) == "Opus high")
    }

    @Test("A model left at the level it starts on names no level")
    func unsetEffortSaysNothing() {
        let catalog = Self.catalog()
        let chip = ModelBadge.chip(model: "xai/grok-4.6", effort: "default", providerID: "opencode", catalog: catalog)
        #expect(chip?.effort == nil && chip?.name == "opencode · Grok 4.6")
        #expect(ModelBadge.chip(model: "opus", effort: " max ", providerID: nil, catalog: catalog)?.effort == "max")
        let pick = ModelSelection(providerID: "opencode", modelID: "xai/grok-4.6")
        #expect(ModelBadge.label(model: pick, effort: "default", catalog: catalog) == "opencode · Grok 4.6")
        #expect(ModelBadge.label(model: pick, effort: "high", catalog: catalog) == "opencode · Grok 4.6 · high")
    }
}
