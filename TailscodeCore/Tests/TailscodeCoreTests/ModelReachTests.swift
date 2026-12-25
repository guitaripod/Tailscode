import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Providers in use")
struct ModelReachTests {
    private func agent(_ id: String, _ name: String, _ agent: String = "omp") -> ModelInfo {
        ModelInfo(
            id: id, name: name, providerID: agent,
            agentName: agent == "omp" ? "Oh My Pi" : "opencode")
    }

    private func pick(_ id: String, _ agent: String = "omp") -> ModelSelection {
        ModelSelection(providerID: agent, modelID: id)
    }

    private var catalog: [ModelInfo] {
        [
            ModelInfo(id: "opus", name: "Opus", providerID: "anthropic"),
            agent("llama-swap/optimus-crime", "Optimus Crime"),
            agent("opencode-go/kimi-k3", "Kimi K3"),
            agent("opencode-go/glm-5.4", "GLM 5.4"),
            agent("ollama-cloud/kimi-k3", "Kimi K3"),
            agent("ollama-cloud/cogito-2.1", "Cogito 2.1"),
            agent("openrouter/mistral-large", "Mistral Large", "opencode"),
            agent("openrouter/command-a", "Command A", "opencode"),
        ]
    }

    private func chooser(
        _ reached: Set<ModelSelection>, selected: ModelSelection? = nil, quotas: [UsageQuota] = []
    ) -> ModelChooser {
        ModelChooser(
            sources: [
                ModelSource(
                    profileID: "arch", name: "arch", backend: .claudeCode, models: catalog,
                    isCurrent: true, allowsServerDefault: false, acceptsAnyModelID: false,
                    isReachable: true)
            ], selected: selected, recents: [], favorites: [], quotas: quotas, pins: [], intel: nil,
            reached: reached)
    }

    private func names(_ chooser: ModelChooser) -> Set<String> {
        Set(chooser.rows.map(\.title))
    }

    private func away(_ chooser: ModelChooser) -> [ModelChooserSection] {
        chooser.sections.filter { $0.id.hasPrefix(ModelChooser.awayPrefix) }
    }

    private let inUse = [
        ModelSelection(providerID: "omp", modelID: "llama-swap/optimus-crime"),
        ModelSelection(providerID: "omp", modelID: "opencode-go/glm-5.4"),
    ]

    @Test("A provider nobody reaches for is one shut heading at the foot")
    func unusedProvidersArePutAway() {
        let list = chooser(Set(inUse))
        #expect(away(list).map(\.title) == ["OpenRouter", "Ollama Cloud"], "biggest first")
        #expect(!away(list).contains { !$0.isCollapsed || !$0.rows.isEmpty })
        #expect(away(list).map(\.count) == [2, 1], "Kimi K3 is listed where the plan in use runs it")
        #expect(names(list).isDisjoint(with: ["Cogito 2.1", "Mistral Large", "Command A"]))
        #expect(names(list).isSuperset(of: ["Opus", "Optimus Crime", "Kimi K3", "GLM 5.4"]))
        #expect(list.rows.first { $0.title == "Kimi K3" }?.canExpand == false)
        #expect(!list.doors.map(\.title).contains("Ollama Cloud"))
        #expect(!list.doors.map(\.title).contains("OpenRouter"))
        #expect(list.machines.map(\.count) == [4])
        #expect(list.allDoorsCount == 4)
    }

    @Test("Opening a heading lists what it brings, and opening everything leaves it shut")
    func opening() {
        var list = chooser(Set(inUse))
        list.setAllCollapsed(false)
        #expect(!away(list).contains { !$0.isCollapsed })
        #expect(list.foldAction?.title != Localized.text("Show %@ more", "3"))
        let router = away(list)[0].id
        let opened = list.setCollapsed(false, section: router)
        #expect(opened)
        #expect(names(list).isSuperset(of: ["Mistral Large", "Command A"]))
    }

    @Test("A search asks the whole catalog")
    func searching() {
        var list = chooser(Set(inUse))
        list.search("cogito")
        #expect(names(list).contains("Cogito 2.1"))
    }

    @Test("A search and the pane beside it pick through a provider in use unless another is named")
    func routes() throws {
        var list = chooser(Set(inUse))
        list.search("kimi")
        let row = try #require(list.rows.first { $0.title == "Kimi K3" })
        #expect(row.selection == pick("opencode-go/kimi-k3"))
        #expect(!row.canExpand)
        let inspector = try #require(list.inspector(for: row, slots: [], uses: [:], speed: { _ in nil }))
        #expect(inspector.routes.map(\.selection) == [pick("opencode-go/kimi-k3")])
        list.search("kimi ollama")
        #expect(list.rows.first { $0.title == "Kimi K3" }?.selection == pick("ollama-cloud/kimi-k3"))
    }

    @Test("With nothing to read, or nothing used on a server, everything is listed")
    func nothingToGoBy() {
        #expect(away(chooser([])).isEmpty)
        let elsewhere = chooser([ModelSelection(providerID: "anthropic", modelID: "opus")])
        #expect(away(elsewhere).isEmpty)
        #expect(elsewhere.allDoorsCount == 7)
    }

    @Test("The model the chat runs keeps its provider")
    func running() {
        let list = chooser(Set(inUse), selected: pick("ollama-cloud/cogito-2.1"))
        #expect(away(list).map(\.title) == ["OpenRouter"])
        #expect(names(list).contains("Cogito 2.1"))
    }

    @Test("The server's own models are never put away")
    func ownModels() {
        #expect(names(chooser(Set(inUse))).contains("Opus"))
    }

    @Test("Where every used way in is at a wall, the other ways stay to get round it")
    func roundTheWall() {
        let spent = UsageQuota(
            providerName: "opencode go", subtitle: "", source: "test", live: true,
            gauges: [
                UsageQuota.Gauge(
                    key: "monthly", label: "Monthly", fraction: 1,
                    resetsAt: Date().addingTimeInterval(7_200), trustedReset: true)
            ], details: [])
        let list = chooser(Set(inUse), quotas: [spent])
        #expect(list.rows.first { $0.title == "Kimi K3" }?.canExpand == true)
    }

    @Test("A chat or a pick older than the window no longer keeps its provider")
    func window() {
        let now = Date()
        func chat(_ model: String, daysAgo: Double) -> AgentSession {
            AgentSession(
                id: model, agentType: .claudeCode, title: "t", createdAt: now,
                updatedAt: now.addingTimeInterval(-daysAgo * 86_400), model: model,
                modelProviderID: "omp")
        }
        let reached = ModelReach.lately(
            chats: [chat("xai-oauth/grok-4.7", daysAgo: 2), chat("ollama-cloud/kimi-k3", daysAgo: 45)],
            now: now)
        #expect(reached.contains(pick("xai-oauth/grok-4.7")))
        #expect(!reached.contains(pick("ollama-cloud/kimi-k3")))
    }

    @Test("A provider is one word however it is reached")
    func services() {
        #expect(
            ModelReach.service(of: pick("xai-oauth/grok-4.7"))
                == ModelReach.service(of: pick("xai/grok-4.7", "opencode")))
        #expect(
            ModelReach.service(of: pick("opencode/big-pickle", "opencode"))
                == ModelReach.service(of: ModelOffer(model: agent("opencode/big-pickle", "B", "opencode"))))
    }
}
