import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("An agent's long catalog is a list to aim into, not an alphabet to scroll")
struct ModelChooserAgentCatalogTests {
    private static func hosted(
        _ id: String, _ name: String, agent: String = "opencode", named agentName: String = "opencode"
    ) -> ModelInfo {
        ModelInfo(
            id: id, name: name, providerID: agent, variants: ["low", "high"], contextWindow: nil,
            agentName: agentName)
    }

    /// opencode's catalog as a bridge lists it: the gate in front of every id and every name,
    /// one model behind several gates, dated snapshots beside their aliases.
    private static func opencode() -> [ModelInfo] {
        [
            hosted("deepseek/deepseek-v4-pro", "deepseek/DeepSeek V4 Pro"),
            hosted("ollama-cloud/deepseek-v4-pro:0813", "ollama-cloud/DeepSeek V4 Pro 0813"),
            hosted("ollama-cloud/deepseek-v4-pro", "ollama-cloud/deepseek-v4-pro"),
            hosted("opencode-go/deepseek-v4-pro", "opencode-go/DeepSeek V4 Pro"),
            hosted("openrouter/deepseek/deepseek-v4-pro", "openrouter/DeepSeek V4 Pro"),
            hosted("kimi-code/k3", "kimi-code/Kimi K3"),
            hosted("opencode-go/kimi-k3", "opencode-go/Kimi K3"),
            hosted("opencode-go/grok-4.7", "opencode-go/Grok 4.7"),
            hosted("openrouter/x-ai/grok-4.7", "openrouter/Grok 4.7"),
            hosted("xai/grok-4.7", "xai/Grok 4.7"),
            hosted("xai/grok-4.20-0309-reasoning", "xai/Grok 4.20 (Reasoning)"),
            hosted("ollama-cloud/beam", "ollama-cloud/Beam 1.0 501B A23B"),
            hosted("openrouter/cohere/command-a", "openrouter/Command A"),
            hosted("openrouter/cohere/command-a-plus", "openrouter/Command A+"),
        ]
    }

    /// The same catalog grown past the point a list is seen whole, the way a gateway grows it:
    /// every release of every line it ever served.
    private static func gateway() -> [ModelInfo] {
        var models = opencode()
        for version in ["4.1", "4.5", "4.8", "5", "5.5"] {
            let dashed = version.replacingOccurrences(of: ".", with: "-")
            models.append(
                hosted("openrouter/anthropic/claude-opus-\(dashed)", "openrouter/Claude Opus \(version)"))
            models.append(
                hosted("openrouter/anthropic/claude-sonnet-\(dashed)", "openrouter/Claude Sonnet \(version)"))
        }
        for version in ["5.1", "5.4", "5.6", "6"] {
            models.append(hosted("openrouter/openai/gpt-\(version)", "openrouter/GPT-\(version)"))
            models.append(hosted("openrouter/openai/gpt-\(version)-pro", "openrouter/GPT-\(version) Pro"))
        }
        for version in ["3.5", "3.6", "3.7", "3.8"] {
            models.append(hosted("openrouter/qwen/qwen\(version)-max", "openrouter/Qwen\(version) Max"))
        }
        for name in ["Aion", "Fugu", "Sonar", "Motif", "Reka", "Seed"] {
            models.append(hosted("openrouter/lab/\(name.lowercased())", "openrouter/\(name)"))
        }
        return models
    }

    private static func chooser(
        _ models: [ModelInfo], selected: ModelSelection? = nil, recents: [ModelSelection] = [],
        favorites: [ModelSelection] = [], engine: ChatEngine = .open
    ) -> ModelChooser {
        ModelChooser(
            sources: [
                ModelSource(
                    profileID: "arch", name: "arch", backend: .claudeCode,
                    models: models + [ModelInfo(id: "opus", name: "Opus", providerID: "anthropic")],
                    isCurrent: true, allowsServerDefault: true, acceptsAnyModelID: true,
                    engine: engine)
            ], selected: selected, recents: recents, favorites: favorites, pins: [])
    }

    private static func candidate(_ name: String, in chooser: ModelChooser) -> ModelCandidate? {
        chooser.candidates.first { $0.name == name }
    }

    @Test("A row is named by the model, and the gate it is served through is not in the name")
    func namesCarryNoGate() {
        let chooser = Self.chooser(Self.opencode())
        #expect(!chooser.candidates.contains { $0.name.contains("/") })
        #expect(Self.candidate("Kimi K3", in: chooser) != nil)
        #expect(Self.candidate("Beam 1.0 501B A23B", in: chooser) != nil)
    }

    @Test("A snapshot stamp printed in a provider's name does not rename the model")
    func snapshotStampNamesTheModel() throws {
        let lone = Self.chooser([
            Self.hosted("opencode-go/deepseek-v4.1-flash", "opencode-go/DeepSeek V4.1 Flash 1017")
        ])
        #expect(Self.candidate("DeepSeek V4.1 Flash", in: lone) != nil)
        let together = Self.chooser(
            Self.opencode() + [
                Self.hosted("opencode-go/deepseek-v4.1-flash", "opencode-go/DeepSeek V4.1 Flash 1017"),
                Self.hosted("ollama-cloud/deepseek-v4.1-flash", "ollama-cloud/DeepSeek V4.1 Flash"),
            ])
        #expect(Self.candidate("DeepSeek V4.1 Flash", in: together) != nil)
    }

    @Test("One model behind four gates is one row, and a dated snapshot is one of its doors")
    func gatesFold() throws {
        let chooser = Self.chooser(Self.opencode())
        let pro = try #require(Self.candidate("DeepSeek V4 Pro", in: chooser))
        #expect(pro.offers.count == 5)
        #expect(pro.providerNames == ["DeepSeek", "Ollama Cloud", "OpenCode Go", "OpenRouter"])
        #expect(chooser.candidates.filter { $0.name.lowercased().contains("deepseek") }.count == 1)
        #expect(chooser.doors.first { $0.providerID == "opencode" }?.count == 7)
        #expect(Self.candidate("Command A", in: chooser)?.offers.count == 1)
        #expect(Self.candidate("Command A+", in: chooser)?.offers.count == 1)
    }

    @Test("A folded row picks the model's own key, then a plan, and a gateway last")
    func ownKeyLeads() throws {
        let chooser = Self.chooser(Self.opencode())
        let pro = try #require(Self.candidate("DeepSeek V4 Pro", in: chooser))
        #expect(pro.selection.modelID == "deepseek/deepseek-v4-pro")
        #expect(pro.offers.last?.gate?.id == "openrouter")
        let cloud = pro.offers.filter { $0.gate?.id == "ollama-cloud" }.map(\.model.id)
        #expect(cloud == ["ollama-cloud/deepseek-v4-pro", "ollama-cloud/deepseek-v4-pro:0813"])
        #expect(pro.offers.map(\.gate?.id).firstIndex(of: "ollama-cloud") == 1)
        #expect(Self.candidate("Grok 4.7", in: chooser)?.selection.modelID == "xai/grok-4.7")
    }

    @Test("The gate a person picked a model through before is the gate its row picks again")
    func rememberedGateLeads() throws {
        let plan = ModelSelection(providerID: "opencode", modelID: "opencode-go/deepseek-v4-pro")
        let remembered = Self.chooser(Self.opencode(), recents: [plan])
        #expect(Self.candidate("DeepSeek V4 Pro", in: remembered)?.selection == plan)
        let gateway = ModelSelection(providerID: "opencode", modelID: "openrouter/deepseek/deepseek-v4-pro")
        let running = Self.chooser(Self.opencode(), selected: gateway, recents: [plan])
        #expect(Self.candidate("DeepSeek V4 Pro", in: running)?.selection == gateway)
    }

    @Test("A folded row says the gate a pick goes through and counts the rest")
    func secondLine() throws {
        var chooser = Self.chooser(Self.opencode())
        chooser.search("deepseek")
        let row = try #require(chooser.rows.first { $0.title == "DeepSeek V4 Pro" })
        #expect(row.detail == "DeepSeek +4")
        #expect(row.canExpand)
        chooser.setExpanded(true, at: chooser.rows.firstIndex(of: row))
        let doors = chooser.rows.filter(\.isNested)
        #expect(doors.map(\.title) == ["DeepSeek", "Ollama Cloud", "Ollama Cloud", "OpenCode Go", "OpenRouter"])
        #expect(doors.map(\.detail).contains("deepseek-v4-pro:0813"))
        chooser.search("beam")
        let beam = try #require(chooser.rows.first { $0.title == "Beam 1.0 501B A23B" })
        #expect(beam.detail == "Ollama Cloud  ·  beam")
    }

    @Test("An agent with a handful of models is one heading; a long one is a heading per house")
    func longAgentsDivide() {
        let short = Self.chooser(Array(Self.opencode().prefix(8)))
        #expect(short.sections.contains { $0.id == "·agent·opencode" && $0.title == "opencode" })
        var long = Self.chooser(Self.gateway())
        #expect(!long.sections.contains { $0.id == "·agent·opencode" })
        let titles = long.sections.map(\.title).filter { $0.hasPrefix("opencode · ") }
        #expect(
            titles == [
                "opencode · Claude", "opencode · GPT", "opencode · Grok", "opencode · DeepSeek",
                "opencode · Qwen", "opencode · Kimi", "opencode · Command", "opencode · Other",
            ])
        long.setDoor("opencode")
        #expect(long.sections.map(\.title).contains("DeepSeek"))
        #expect(!long.sections.contains { $0.title.hasPrefix("opencode · ") })
        long.search("deepseek pro")
        #expect(long.rows.first?.detail == "DeepSeek +4")
    }

    @Test("DeepSeek Harness's tuple ids fold under their clean name and its own provider")
    func providerTupleRowsAreClean() throws {
        let flash = Self.hosted(
            #"["deepseek-official","deepseek-flash"]"#, "DeepSeek-V4.1-Flash",
            agent: "deepseek-harness", named: "DeepSeek Harness")
        let pro = Self.hosted(
            #"["deepseek-official","deepseek-v4-pro"]"#, "DeepSeek-V4-Pro",
            agent: "deepseek-harness", named: "DeepSeek Harness")
        let chooser = Self.chooser([flash, pro])
        let candidate = try #require(Self.candidate("DeepSeek-V4.1-Flash", in: chooser))
        #expect(candidate.primary.gate?.id == "deepseek-official")
        #expect(candidate.primary.gate?.title == "DeepSeek")
        #expect(ModelGate.bareID(candidate.primary.model) == "deepseek-flash")
        #expect(!chooser.candidates.contains { $0.name.contains("[") || $0.name.contains("\"") })
        var searched = chooser
        searched.search("flash")
        let row = try #require(searched.rows.first { $0.title == "DeepSeek-V4.1-Flash" })
        #expect(row.detail == "deepseek-flash")
        #expect(!row.detail.contains("["))
    }

    @Test("Agents are listed in the order of their chips, the longest catalog first")
    func agentsStandAsTheirChipsDo() {
        let small = (1...3).map { Self.hosted("ollama-cloud/tune-\($0)b", "Tune \($0)B", agent: "omp", named: "Oh My Pi") }
        let chooser = Self.chooser(Self.gateway() + small)
        let agents = chooser.sections.compactMap { section -> String? in
            section.id.hasPrefix("·agent·") ? String(section.title.prefix(8)) : nil
        }
        #expect(agents.first == "opencode" && agents.last == "Oh My Pi")
        #expect(chooser.doors.map(\.title).prefix(2) == ["opencode", "Oh My Pi"])
    }

    @Test("The agent the chat is with is listed ahead of the server's own models")
    func chatsAgentLeads() {
        let any = Self.chooser(Self.gateway())
        let bound = Self.chooser(Self.gateway(), engine: .agent("opencode"))
        let families: (ModelChooser) -> [String] = { chooser in
            chooser.sections.filter(\.canCollapse).map(\.id)
        }
        #expect(families(any).first == "claude")
        #expect(families(bound).first == "·agent·opencode·claude")
    }

    @Test("A release a newer one replaced is put away under one heading that arrives shut")
    func earlierVersionsAreTucked() throws {
        var chooser = Self.chooser(Self.gateway())
        let earlier = try #require(chooser.sections.first { $0.id == "·earlier" })
        #expect(earlier.isCollapsed && earlier.count == 17)
        chooser.setCollapsed(false, section: "·agent·opencode·claude")
        let claude = chooser.rows.filter { $0.sectionID == "·agent·opencode·claude" }.map(\.title)
        #expect(claude == ["Claude Opus 5.5", "Claude Sonnet 5.5"])
        chooser.setAllCollapsed(false)
        #expect(chooser.hidden == 0)
        #expect(chooser.sections.first { $0.id == "·earlier" }?.isCollapsed == true)
        chooser.toggleSection("·earlier")
        #expect(chooser.rows.contains { $0.title == "Claude Opus 4.8" && $0.sectionID == "·earlier" })
        chooser.search("opus 4.8")
        #expect(chooser.rows.first?.title == "Claude Opus 4.8")
        #expect(chooser.rows.first?.sectionID == "·agent·opencode·claude")
        chooser.search("opus")
        let found = chooser.rows.filter { $0.sectionID == "·agent·opencode·claude" }.map(\.title)
        #expect(found.first == "Claude Opus 5.5" && found.count == 5)
    }

    @Test("What a person uses is never put away, and a short catalog puts nothing away")
    func usedModelsStay() {
        let old = ModelSelection(providerID: "opencode", modelID: "openrouter/anthropic/claude-opus-4-8")
        let starred = Self.chooser(Self.gateway(), favorites: [old])
        #expect(starred.sections.first { $0.id == "·earlier" }?.count == 16)
        let running = Self.chooser(Self.gateway(), selected: old)
        #expect(running.rows.contains { $0.title == "Claude Opus 4.8" && $0.sectionID != "·yours" })
        let short = Self.chooser(Self.opencode())
        #expect(!short.sections.contains { $0.id == "·earlier" })
    }

    @Test("A version that only might be newer retires nobody")
    func ambiguousVersionsStay() throws {
        let seven = try #require(ModelLineage.of("grok-4.7"))
        let twenty = try #require(ModelLineage.of("grok-4.20"))
        let five = try #require(ModelLineage.of("grok-5"))
        #expect(!ModelChooser.surelyNewer(twenty, than: seven))
        #expect(!ModelChooser.surelyNewer(seven, than: twenty))
        #expect(ModelChooser.surelyNewer(five, than: twenty))
        #expect(ModelChooser.surelyNewer(seven, than: try #require(ModelLineage.of("grok-4.6"))))
        let models = Self.gateway() + [
            Self.hosted("openrouter/x-ai/grok-4.20", "openrouter/Grok 4.20"),
            Self.hosted("xai/grok-4.6", "xai/Grok 4.6"),
        ]
        var chooser = Self.chooser(models)
        chooser.setCollapsed(false, section: "·agent·opencode·grok")
        let grok = chooser.rows.filter { $0.sectionID == "·agent·opencode·grok" }.map(\.title)
        #expect(grok == ["Grok 4.20", "Grok 4.20 (Reasoning)", "Grok 4.7"])
    }

    @Test("A gate typed beside a model's name is the gate the row picks through")
    func typedGateLeads() throws {
        var chooser = Self.chooser(Self.opencode())
        chooser.search("grok go")
        #expect(chooser.rows.map(\.title) == ["Grok 4.7"])
        let row = try #require(chooser.rows.first { $0.title == "Grok 4.7" })
        #expect(row.selection?.modelID == "opencode-go/grok-4.7")
        #expect(row.detail == "OpenCode Go +2")
        chooser.search("deepseek")
        let pro = try #require(chooser.rows.first { $0.title == "DeepSeek V4 Pro" })
        #expect(pro.selection?.modelID == "deepseek/deepseek-v4-pro")
        chooser.search("openrouter")
        #expect(chooser.rows.filter { !$0.isLiteral }.count == 4)
        #expect(
            chooser.rows.filter { !$0.isLiteral }.allSatisfy {
                $0.selection?.modelID.hasPrefix("openrouter/") == true
            })
    }

    @Test("A service the agents reach is a chip of its own, across every agent that reaches it")
    func servicesAreDoors() throws {
        let omp = [
            Self.hosted("opencode-go/grok-4.7", "Grok 4.7", agent: "omp", named: "Oh My Pi"),
            Self.hosted("xai-oauth/grok-4.7", "Grok 4.7", agent: "omp", named: "Oh My Pi"),
        ]
        var chooser = Self.chooser(Self.opencode() + omp)
        #expect(chooser.doors.prefix(3).map(\.title) == ["opencode", "Anthropic", "Oh My Pi"])
        let services = chooser.doors.filter { $0.gate != nil }
        #expect(services.map(\.title).prefix(2) == ["OpenCode Go", "OpenRouter"])
        #expect(services.map(\.count) == services.map(\.count).sorted(by: >))
        #expect(services.filter { $0.title == "xAI" }.count <= 1)
        let plan = try #require(services.first { $0.gate?.id == "opencode-go" })
        #expect(plan.count == 4 && plan.kind == .subscription)
        let narrowed = chooser.setDoor(plan.providerID)
        #expect(narrowed)
        let rows = chooser.rows.filter { !$0.isAuto }
        #expect(rows.allSatisfy { $0.selection?.modelID.hasPrefix("opencode-go/") == true })
        #expect(Set(rows.map(\.title)) == ["DeepSeek V4 Pro", "Kimi K3", "Grok 4.7"])
        #expect(rows.filter { $0.title == "Grok 4.7" }.count == 2)
        #expect(!rows.contains { $0.detail.contains("OpenCode Go") || $0.canExpand })
        #expect(chooser.summary.contains("via OpenCode Go"))
        #expect(chooser.briefing(door: plan.providerID) != nil)
    }

    @Test("Letters scattered through a name answer a typo, and only a typo")
    func scatteredLettersAreALastResort() {
        var chooser = Self.chooser(Self.gateway())
        chooser.search("grok")
        let found = chooser.rows.filter { !$0.isLiteral }
        #expect(!found.isEmpty && found.allSatisfy { $0.title.hasPrefix("Grok") })
        chooser.search("grk")
        #expect(chooser.rows.contains { $0.title.hasPrefix("Grok") })
    }

    @Test("A model an agent runs on the machine itself is listed with the machine's own")
    func localGates() throws {
        let models = Self.opencode() + [Self.hosted("ollama/qwen3:14b", "qwen3:14b", agent: "omp", named: "Oh My Pi")]
        let chooser = Self.chooser(models)
        let local = try #require(chooser.sections.first { $0.id == "·local" })
        #expect(local.rows.map(\.title) == ["qwen3:14b"])
        #expect(local.rows.first?.detail == "Oh My Pi")
    }

    @Test("A long list of the machine's own models is a heading to open")
    func longLocalListsFold() throws {
        let local = (1...12).map { Self.hosted("ollama/tune-\($0)", "tune-\($0)", agent: "omp", named: "Oh My Pi") }
        var chooser = Self.chooser(Self.gateway() + local)
        let section = try #require(chooser.sections.first { $0.id == "·local" })
        #expect(section.isCollapsed && section.count == 12 && section.rows.isEmpty)
        let opened = chooser.setCollapsed(false, section: "·local")
        #expect(opened)
        #expect(chooser.rows.filter { $0.sectionID == "·local" }.count == 12)
        let few = Self.chooser(Self.gateway() + local.prefix(3))
        #expect(few.sections.first { $0.id == "·local" }?.canCollapse == false)
    }

    @Test("The routes of a folded model are told apart by the gate each goes through")
    func routesNameTheGate() throws {
        let chooser = Self.chooser(Self.opencode())
        let grok = try #require(Self.candidate("Grok 4.7", in: chooser))
        let routes = chooser.routes(of: grok, uses: [:])
        #expect(routes.map(\.gate) == ["xAI", "OpenCode Go", "OpenRouter"])
        #expect(routes.first?.detail == "opencode · xAI · API key · never used here")
    }

    @Test("A door that lists a model twice is one route, and the release in hand stands for it")
    func routesAreSaidOnce() throws {
        let chooser = Self.chooser(Self.opencode())
        let pro = try #require(Self.candidate("DeepSeek V4 Pro", in: chooser))
        let routes = chooser.routes(of: pro, uses: [:])
        #expect(routes.map(\.gate) == ["DeepSeek", "Ollama Cloud", "OpenCode Go", "OpenRouter"])
        #expect(routes[1].selection.modelID == "ollama-cloud/deepseek-v4-pro")
        let dated = ModelSelection(providerID: "opencode", modelID: "ollama-cloud/deepseek-v4-pro:0813")
        let held = chooser.routes(of: pro, uses: [:], keeping: dated)
        #expect(held.count == 4 && held[1].selection == dated)
        let used = [dated.rawValue: ["arch": ModelRouteUse(chats: 3, last: 1)]]
        #expect(chooser.routes(of: pro, uses: used)[1].selection == dated)
    }

    @Test("A model served free, in preview or as the newest is the same model through one more door")
    func servingVariantsFold() throws {
        let chooser = Self.chooser(
            Self.opencode() + [
                Self.hosted("openrouter/liquid/lfm-3-1.7b:free", "openrouter/LFM3-1.7B (free)"),
                Self.hosted("openrouter/liquid/lfm-3-1.7b", "openrouter/LFM3-1.7B"),
                Self.hosted("opencode-go/hy4-preview", "opencode-go/Hy4 preview"),
                Self.hosted("opencode-go/hy4", "opencode-go/Hy4"),
                Self.hosted("openrouter/~deepseek/deepseek-v4-flash-latest", "openrouter/DeepSeek V4 Flash Latest"),
                Self.hosted("openrouter/deepseek/deepseek-v4-flash", "openrouter/DeepSeek V4 Flash"),
                Self.hosted("openrouter/z-ai/glm-5.3-flash:tee", "openrouter/GLM 5.3 Flash (TEE)"),
                Self.hosted("xai/grok-4.20-0309-non-reasoning", "xai/Grok 4.20 (Non-Reasoning)"),
            ])
        let liquid = try #require(Self.candidate("LFM3-1.7B", in: chooser))
        #expect(liquid.offers.count == 2 && liquid.selection.modelID == "openrouter/liquid/lfm-3-1.7b")
        let hy = try #require(Self.candidate("Hy4", in: chooser))
        #expect(hy.offers.map(\.selection.modelID) == ["opencode-go/hy4", "opencode-go/hy4-preview"])
        let flash = try #require(Self.candidate("DeepSeek V4 Flash", in: chooser))
        #expect(flash.offers.count == 2 && flash.selection.modelID == "openrouter/deepseek/deepseek-v4-flash")
        #expect(Self.candidate("GLM 5.3 Flash (TEE)", in: chooser)?.offers.count == 1)
        #expect(Self.candidate("Grok 4.20 (Reasoning)", in: chooser)?.offers.count == 1)
        #expect(Self.candidate("Grok 4.20 (Non-Reasoning)", in: chooser)?.offers.count == 1)
        let named = chooser.candidates.map { $0.name.lowercased() }
        #expect(!named.contains { $0.contains("(free)") || $0.contains("preview") || $0.contains("latest") })
    }

    @Test("A row a gateway renamed is still the row its id says, and a size left off is the one sized release")
    func idsAndSizesFold() throws {
        let chooser = Self.chooser(
            Self.opencode() + [
                Self.hosted("openrouter/nvidia/nemotron-3-ultra-550b-a55b:free", "openrouter/Nemotron 3 Ultra (free)"),
                Self.hosted("openrouter/nvidia/nemotron-3-ultra-550b-a55b", "openrouter/Nemotron 3 Ultra 550B A55B"),
                Self.hosted("ollama-cloud/nemotron-3-ultra", "ollama-cloud/nemotron-3-ultra"),
                Self.hosted("ollama-cloud/mistral-large-3:675b", "ollama-cloud/mistral-large-3:675b"),
                Self.hosted("openrouter/mistralai/mistral-large-3", "openrouter/Mistral Large 3"),
                Self.hosted("openrouter/mistralai/mistral-large", "openrouter/Mistral Large"),
                Self.hosted("openrouter/qwen/qwen3.5-27b", "openrouter/Qwen3.5 27B"),
                Self.hosted("openrouter/qwen/qwen3.5-35b-a3b", "openrouter/Qwen3.5 35B-A3B"),
                Self.hosted("ollama-cloud/qwen3.5", "ollama-cloud/qwen3.5"),
                Self.hosted("openrouter/~deepseek/deepseek-flash-latest:tee", "openrouter/DeepSeek Flash Latest (TEE)"),
                Self.hosted("openrouter/~deepseek/deepseek-flash-latest", "openrouter/DeepSeek Flash Latest"),
            ])
        let ultra = try #require(Self.candidate("Nemotron 3 Ultra 550B A55B", in: chooser))
        #expect(ultra.offers.count == 3)
        #expect(ultra.offers.last?.selection.modelID == "openrouter/nvidia/nemotron-3-ultra-550b-a55b:free")
        #expect(Self.candidate("Mistral Large 3", in: chooser)?.offers.count == 2)
        #expect(Self.candidate("Mistral Large", in: chooser)?.offers.count == 1)
        #expect(Self.candidate("qwen3.5", in: chooser)?.offers.count == 1)
        #expect(Self.candidate("Qwen3.5 27B", in: chooser)?.offers.count == 1)
        #expect(Self.candidate("DeepSeek Flash Latest", in: chooser)?.offers.count == 2)
    }

    @Test("opencode's own provider is a service by its own name, never the agent said twice")
    func zenIsNamed() {
        let chooser = Self.chooser(
            Self.opencode() + [Self.hosted("opencode/hy4-flash-free", "opencode/Hy4 flash Free")])
        let services = chooser.doors.filter { $0.gate != nil }.map(\.title)
        #expect(services.contains("OpenCode Zen") && !services.contains("OpenCode"))
    }
}
