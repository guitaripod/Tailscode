import CodingAgentKit
import Foundation

extension BrandMark {
    /// The mark of the company that made a model: the maker its server names as the model's
    /// family (a codename such as Optimus Crime says nothing of the Qwen it is), then its house's
    /// where the name is one the house table reads, then the maker a gateway files it under
    /// (`openrouter/nvidia/…`), then a word of its own name that only one maker uses. A model
    /// nobody here can place has no mark.
    public static func maker(id: String, name: String? = nil, providerID: String? = nil) -> BrandMark? {
        if let family = ModelFamilies.family(of: id, providerID: providerID),
            let mark = named(id: family, name: nil, providerID: nil)
        {
            return mark
        }
        return named(id: id, name: name, providerID: providerID)
    }

    /// The maker's mark for a model as it was picked: read off the row its server lists it by, whose
    /// own name may say more than the id, and never off the agent that hosts it, which is not who
    /// made it.
    public static func maker(of selection: ModelSelection, in catalog: [ModelInfo]) -> BrandMark? {
        let row = catalog.first {
            $0.id == selection.modelID && (selection.providerID.isEmpty || $0.providerID == selection.providerID)
        } ?? catalog.first { $0.id == selection.modelID }
        return maker(
            id: selection.modelID, name: row?.name,
            providerID: row?.agentName == nil ? selection.providerID : nil)
    }

    /// The maker read off a model's own words: its id, its catalog name and the door it is
    /// reached through.
    private static func named(id: String, name: String?, providerID: String?) -> BrandMark? {
        if id == DeviceChat.modelID { return .appleIntelligence }
        if let house = ModelNeedles.house(id: id, name: name, providerID: providerID) {
            return ModelNeedles.houses[house].mark
        }
        let segments = id.lowercased().split(separator: "/").map(String.init)
        for vendor in segments.dropFirst().dropLast() {
            if let mark = vendors[vendor.trimmingCharacters(in: CharacterSet(charactersIn: "~"))] { return mark }
        }
        let words = ModelNeedles.words(ModelNeedles.lastSegment(id)).union(ModelNeedles.words(name ?? ""))
        return lines.first { words.contains($0.word) }?.mark
    }

    /// The mark of a door: a provider a server reaches models through, a provider inside an agent,
    /// or an agent the server hosts, by the id each is filed under.
    public static func door(_ id: String) -> BrandMark? { doors[id.lowercased()] }

    /// The mark a heading wears: the house's for a house, with or without an agent in front of
    /// it, and the agent's own for an agent listed under one heading.
    public static func heading(_ sectionID: String) -> BrandMark? {
        let agent = "·agent·"
        guard sectionID.hasPrefix(agent) else { return house(keyed: sectionID) }
        let rest = sectionID.dropFirst(agent.count)
        guard let dot = rest.firstIndex(of: "·") else { return door(String(rest)) }
        return house(keyed: String(rest[rest.index(after: dot)...]))
    }

    private static func house(keyed key: String) -> BrandMark? {
        ModelNeedles.houses.first { $0.title.lowercased() == key }?.mark
    }

    private static let doors: [String: BrandMark] = [
        "anthropic": .anthropic, "claude": .claude, "claude-code": .claudeCode,
        "opencode": .openCode, "opencode-go": .openCode, "omp": .ohMyPi,
        "ollama": .ollama, "ollama-cloud": .ollama, "openrouter": .openRouter,
        "xai": .xAI, "xai-oauth": .xAI, "deepseek": .deepSeek, "deepseek-official": .deepSeek,
        "deepseek-harness": .deepSeek,
        "kimi": .kimi, "kimi-code": .kimi, "moonshot": .moonshot, "moonshotai": .moonshot,
        "hermes": .hermes, "gemini": .gemini, "google": .gemini, "antigravity-acp": .antigravity,
        "codex-acp": .codex, "openai": .openAI, "goose": .goose,
        "github-copilot": .copilot, "github-copilot-cli": .copilot, "github-models": .github,
        "qwen-code": .qwen, "alibaba": .qwen, "cursor": .cursor, "kiro": .kiro,
        "mistral": .mistral, "mistral-vibe": .mistral, "cohere": .cohere, "groq": .groq,
        "cerebras": .cerebras, "togetherai": .together, "together": .together,
        "deepinfra": .deepInfra, "huggingface": .huggingFace, "fireworks": .fireworks,
        "fireworks-ai": .fireworks, "nvidia": .nvidia, "perplexity": .perplexity,
        "amazon-bedrock": .bedrock, "google-vertex": .vertexAI, "google-vertex-anthropic": .vertexAI,
        "cloudflare-workers-ai": .cloudflare, "cloudflare-ai-gateway": .cloudflare,
        "vercel": .vercel, "novita": .novita, "novita-ai": .novita, "nebius": .nebius,
        "zai": .zai, "zai-coding-plan": .zai, "zhipuai": .zai, "zhipu": .zai, "minimax": .miniMax,
        "baidu": .baidu, "upstage": .upstage, "inception": .inception, "morph": .morph,
        "stepfun": .stepFun, DeviceChat.agentID: .appleIntelligence,
    ]

    private static let vendors: [String: BrandMark] = [
        "anthropic": .claude, "openai": .openAI, "google": .gemini, "x-ai": .grok,
        "deepseek": .deepSeek, "qwen": .qwen, "alibaba": .qwen, "moonshotai": .kimi,
        "z-ai": .zai, "meta": .meta, "meta-llama": .meta, "mistralai": .mistral,
        "cohere": .cohere, "microsoft": .microsoft, "amazon": .nova, "minimax": .miniMax,
        "tencent": .hunyuan, "nvidia": .nvidia, "perplexity": .perplexity, "liquid": .liquid,
        "xiaomi": .xiaomi, "aion-labs": .aionLabs, "sakana": .sakana, "stepfun": .stepFun,
        "upstage": .upstage, "baidu": .baidu, "bytedance": .byteDance, "bytedance-seed": .byteDance,
        "morph": .morph, "relace": .relace, "ibm-granite": .ibm, "nousresearch": .nous,
        "inception": .inception, "ai21": .ai21, "rekaai": .reka, "perceptron": .perceptron,
        "reflection": .reflection, "inclusionai": .ling, "fireworks": .fireworks,
        "openrouter": .openRouter, "huggingface": .huggingFace,
    ]

    /// Lines of models a maker names after the line and not after itself.
    private static let lines: [(word: String, mark: BrandMark)] = [
        ("nemotron", .nvidia), ("mimo", .xiaomi), ("lfm", .liquid), ("sonar", .perplexity),
        ("ernie", .baidu), ("doubao", .byteDance), ("solar", .upstage), ("granite", .ibm),
        ("hermes", .nous), ("muse", .meta), ("aion", .aionLabs), ("fugu", .sakana),
        ("mercury", .inception), ("jamba", .ai21), ("reka", .reka), ("relace", .relace),
        ("pixtral", .mistral), ("voxtral", .mistral),
        ("opus", .claude), ("sonnet", .claude), ("haiku", .claude), ("fable", .claude),
    ]
}

extension ModelChooserRow {
    /// The mark a row leads with: the maker's for a model, and for one of a model's other doors
    /// the door's, because under a model every line is the same model and the door is what
    /// differs.
    public var mark: MarkLook? {
        switch kind {
        case .auto:
            return nil
        case .candidate(let candidate):
            let model = candidate.primary.model
            return MarkLook.maker(
                id: model.id, name: candidate.name, providerID: model.agentName == nil ? model.providerID : nil)
        case .alternate(_, let offer):
            return offer.gate.flatMap { MarkLook.door($0.id) } ?? MarkLook.door(offer.providerID)
        case .literal(let selection):
            return MarkLook.maker(id: selection.modelID, providerID: selection.providerID)
        }
    }
}

extension ModelChooserSection {
    /// The mark the heading wears, where it is a house's or an agent's.
    public var mark: MarkLook? { MarkLook.heading(id) }
}

extension ModelDoor {
    /// The mark the door's chip wears: the service's for a provider inside the machine's agents,
    /// else the provider's or the agent's own.
    public var mark: MarkLook? {
        if let gate { return MarkLook.door(gate.id) }
        return MarkLook.door(providerID)
    }
}
